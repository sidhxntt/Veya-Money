import Foundation
import Testing
@testable import VeyaMoney

/// Getting an alert into the app (`checklist.md`, section A). The Shortcuts actions themselves need iOS to
/// run them, so these check the pieces they're made of: the queue that keeps an alert nobody could log yet,
/// the trigger words, and the sync merge that drops the same alert logged on two iPhones.
@MainActor
struct CaptureTests {
    private func scratchQueue() -> CaptureQueue {
        CaptureQueue(file: FileManager.default.temporaryDirectory.appending(path: "capture-\(UUID().uuidString)/pending.json"))
    }

    private func smsRow(_ id: String, raw: String, day: Int = 2, status: TxnStatus = .review, source: String = "HDFC SMS") -> Txn {
        Txn(id: id, title: "Swiggy", total: 450, share: 450, category: .food, source: source, day: day, minute: 600,
            status: status, rawHash: Txn.alertHash(raw))
    }

    /// The app closed or not loaded yet: an alert that can't go into an account is kept, and logged once it can.
    @Test func a1ClosedAppAlertIsLoggedOnceTheAccountLoads() {
        let queue = scratchQueue()
        defer { queue.clear() }
        let sms = "Rs.450.00 debited from A/c XX0937 on 02-12-26 to VPA swiggy@icici. Avl Bal Rs 12,000.00 -HDFC Bank"
        queue.add(PendingCapture(kind: .alert(text: sms, fromEmail: false)))
        #expect(queue.items.count == 1)

        // What SyncEngine.logQueued does once the account is in the store.
        let store = AppStore()
        for item in queue.items { item.log(in: store) }
        queue.remove(Set(queue.items.map(\.id)))
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.total == 450)
        #expect(queue.items.isEmpty)
    }

    /// Signed out or mid-onboarding: screenshots wait too, survive a relaunch (they're on disk), and the same
    /// alert handed over twice is logged once.
    @Test func a2SignedOutCapturesWaitOnDisk() {
        let queue = scratchQueue()
        defer { queue.clear() }
        let sms = "Sent Rs.1,200.00 From HDFC Bank A/C *0937 To Kabir R On 02/12/26 Ref 433812345678"
        queue.add(PendingCapture(kind: .alert(text: sms, fromEmail: false)))
        queue.add(PendingCapture(kind: .alert(text: sms, fromEmail: false)))
        queue.add(PendingCapture(kind: .screenshot(lines: ["₹320", "Paid to Blue Tokai", "Completed", "Google Pay"])))

        let reopened = CaptureQueue(file: queue.file)
        #expect(reopened.items.count == 3)
        let store = AppStore()
        for item in reopened.items { item.log(in: store) }
        #expect(store.txns.count == 2)
        #expect(store.txns.contains { $0.total == 1_200 })
        #expect(store.txns.contains { $0.total == 320 && $0.source == "Screenshot" })
    }

    /// A queue an older version wrote can hold an Apple Pay tap, which this version no longer logs: it's
    /// skipped, and everything else in the file still logs.
    @Test func a3OldApplePayTapInTheQueueIsSkipped() throws {
        let queue = scratchQueue()
        defer { queue.clear() }
        let sms = "Sent Rs.1,200.00 From HDFC Bank A/C *0937 To Kabir R On 02/12/26 Ref 433812345678"
        queue.add(PendingCapture(kind: .alert(text: sms, fromEmail: false)))
        let data = try Data(contentsOf: queue.file)
        var rows = try #require(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        var tap = rows[0]
        tap["id"] = UUID().uuidString
        tap["kind"] = ["applePay": ["merchant": "Blue Tokai", "amount": "₹320.00", "card": "HDFC Visa"]]
        rows.insert(tap, at: 0)
        try JSONSerialization.data(withJSONObject: rows).write(to: queue.file)

        let reopened = CaptureQueue(file: queue.file)
        #expect(reopened.items.count == 1)
        let store = AppStore()
        for item in reopened.items { item.log(in: store) }
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.total == 1_200)
    }

    /// What an older version synced while it logged Apple Pay taps still reads: "applePay" switches and
    /// balances are skipped, an old "Apple Pay" row shows and counts under Cash, UPI & manual entries, and
    /// the old settings switch is ignored.
    @Test func a12OldApplePayDataStillReadsAndCounts() throws {
        let old: [String: Any] = [
            "accountIncluded": ["applePay": false, "cash": true, "hdfc": true],
            "sourcesIncluded": ["applePay": false, "screenshots": false],
            "balances": ["applePay": ["amount": 1, "day": 2, "monthsAgo": 0], "hdfc": ["amount": 12_000, "day": 2, "monthsAgo": 0]],
            "accountBalances": ["applePay": ["amount": 1, "day": 2, "monthsAgo": 0]],
            "accountDigits": ["hdfc": "0937"],
        ]
        let extras = try Wire.decode(SettingsExtras.self, from: old)
        #expect(extras.allIncluded == [.cash: true, .hdfc: true, .screenshots: false])
        #expect(extras.balances[.hdfc]?.amount == 12_000)
        #expect(extras.accounts.list.map(\.id) == ["hdfc-0937"])

        var settingsJSON = try #require(Wire.object(AppSettings()) as? [String: Any])
        settingsJSON["applePayCapture"] = false
        #expect(try Wire.decode(AppSettings.self, from: settingsJSON).smsCapture)

        let tap = Txn(id: "a-tap", title: "Blue Tokai", total: 320, share: 320, category: .food, source: "Apple Pay",
                      day: 2, minute: 600, status: .logged, rawHash: Txn.alertHash("Apple Pay · Blue Tokai · ₹320.00"))
        let row = try Wire.decode(Txn.self, from: Wire.object(tap))
        #expect(row.source == "Apple Pay")
        #expect(AccountKey.forSource("Apple Pay") == .cash)
        #expect(Ledger.channel(of: "Apple Pay") == .other)

        let store = AppStore()
        store.accountIncluded = extras.allIncluded
        store.balances = extras.allBalances
        store.txns = [row]
        #expect(store.accountCounts(row))
        #expect(store.totalSpend == 320)
        // It's listed under Cash, UPI & manual entries, which is what turns it off.
        #expect(store.shownSourceKeys.contains(.cash))
        store.accountIncluded[.cash] = false
        #expect(store.totalSpend == 0)
    }

    /// The three recommended triggers between them reach alerts however they're worded.
    @Test func a4BroadTriggersReachEveryWording() {
        let alerts = [
            "Sent Rs.500.00 From HDFC Bank A/C *0937 To Swiggy On 02/12/26",
            "Paid Rs.200 to Ramesh Kirana from Paytm Balance. Txn ID 2611220001",
            "Rs.118.00 deducted from your A/c XX4421 towards SMS charges -Kotak",
            "INR 1,499.00 charged on your ICICI Bank Credit Card XX9001 at NETFLIX",
            "Rs.2000 withdrawn at ATM S1AN0123 from A/c XX0937 on 02-12-26. Avl Bal Rs 10,000",
            "INR 5,000.00 transferred from A/c XX0937 to A/c XX5555 via IMPS",
            "Dear UPI user A/C X1234 debited by 20.0 on date 02Dec26 trf to ZOMATO Refno 433812345678 -SBI",
            "Your A/C XXXXX1234 Credited INR 25,000.00 on 01/12/26 -Deposit by transfer from PIXEL LABS -SBI",
            "INR 640.00 spent using ICICI Bank Card XX9001 on 02-Dec-26 on AMAZON. Avl Limit: INR 80,000",
        ]
        for alert in alerts {
            #expect(!CaptureLog.smsChannels(in: alert).isEmpty, "No trigger word in: \(alert)")
        }
        #expect(CaptureLog.smsChannels(in: "Rs.450 debited from A/c XX0937") == [.smsRs, .smsAccount])
        #expect(CaptureLog.smsChannels(in: "INR500 spent on card") == [.smsINR])
        // "yours" isn't "Rs": a chat doesn't light the Rs row.
        #expect(CaptureLog.smsChannels(in: "See you at 8, yours truly").isEmpty)
        // And a chat that sets the automation off stops before anything loads.
        #expect(AlertParser.parse("See you at 8, yours truly") == nil)
    }

    /// A long alert split into two SMS: the first part logs; the second has no amount and logs nothing.
    @Test func a6SecondPartOfALongAlertLogsNothing() {
        let first = "Rs.450.00 debited from A/c XX0937 on 02-12-26 to VPA swiggy@icici (UPI Ref No 433812345678)."
        let second = "Avl Bal Rs 12,000.00. Not you? Call 18002586161 to block your account -HDFC Bank"
        #expect(AlertParser.parse(first)?.amount == 450)
        #expect(AlertParser.parse(second) == nil)
    }

    /// Email alerts aren't turned away by default: none arrive until you add the Email automation.
    @Test func a9EmailLoggingIsOnByDefault() {
        #expect(AppSettings().emailCapture)
    }

    /// Two iPhones each logged the same SMS before either synced: the merge keeps one, the same one on both.
    @Test func a11SameAlertFromTwoPhonesKeepsOne() {
        let sms = "Rs.450.00 debited from A/c XX0937 on 02-12-26 to VPA swiggy@icici. Avl Bal Rs 12,000.00 -HDFC Bank"
        let phoneA = smsRow("b-row", raw: sms, status: .logged)
        let phoneB = smsRow("a-row", raw: sms)
        // The one you've already sorted stays, whichever order they come in.
        #expect(SyncEngine.twins(in: [phoneA, phoneB]) == ["a-row"])
        #expect(SyncEngine.twins(in: [phoneB, phoneA]) == ["a-row"])

        // A different alert, or the same text weeks apart, isn't a twin.
        let other = smsRow("c-row", raw: sms + " ")
        #expect(SyncEngine.twins(in: [phoneA, other]).isEmpty)
        var later = smsRow("d-row", raw: sms)
        later.monthsAgo = 1
        #expect(SyncEngine.twins(in: [phoneA, later]).isEmpty)

        // A row split with a group is never dropped; screenshots (one phone only) are left alone, and so are
        // Apple Pay rows an older version logged.
        var split = smsRow("0-row", raw: sms)
        split.groupExpenseID = "g1"
        #expect(SyncEngine.twins(in: [phoneA, split]) == ["b-row"])
        let shotA = smsRow("e-row", raw: "₹320 · Paid to Blue Tokai", source: "Screenshot")
        let shotB = smsRow("f-row", raw: "₹320 · Paid to Blue Tokai", source: "Screenshot")
        #expect(SyncEngine.twins(in: [shotA, shotB]).isEmpty)
        let tapA = smsRow("g-row", raw: "Apple Pay · Blue Tokai · ₹320.00", source: "Apple Pay")
        let tapB = smsRow("h-row", raw: "Apple Pay · Blue Tokai · ₹320.00", source: "Apple Pay")
        #expect(SyncEngine.twins(in: [tapA, tapB]).isEmpty)
    }
}
