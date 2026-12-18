import Foundation
import Testing
@testable import VeyaMoney

/// Who sent the SMS (`docs/edge-cases.md`, rows A10, A11, F3, Q3, B11, J3 and K3). The automation can pass the
/// sender; a bank's registered header is trusted, a person isn't, and promotions are dropped.
@MainActor
struct SenderTests {
    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date())!
    }

    /// A10, A11: reading the sender.
    @Test func a10SendersAreReadByTheirHeader() {
        #expect(SMSSender("VM-HDFCBK") == .bank(.hdfc, header: "HDFCBK"))
        #expect(SMSSender("JD-SBIUPI-S") == .bank(.sbi, header: "SBIUPI"))
        #expect(SMSSender("ad-icicit-t") == .bank(.icici, header: "ICICIT"))
        #expect(SMSSender("HDFCBK") == .bank(.hdfc, header: "HDFCBK"))
        #expect(SMSSender("AX-SWIGGY-S") == .business(header: "SWIGGY"))
        #expect(SMSSender("VM-OFFERS-P") == .promotional)
        #expect(SMSSender("+91 98765 43210") == .person)
        #expect(SMSSender("rahul@icloud.com") == .person)
        #expect(SMSSender("Rahul") == .person)
        #expect(SMSSender("MOM") == .person)
        #expect(SMSSender("MOTHER") == .person)
        #expect(SMSSender("Jo-Ann") == .person)
        #expect(SMSSender("Bob") == .person)
        #expect(SMSSender("Rahul Kotak") == .person)
        // Someone who saved their bank's header as a contact still gets its alerts.
        #expect(SMSSender("HDFC Bank") == .bank(.hdfc, header: nil))
        // Older automations pass only the message.
        #expect(SMSSender(nil) == nil)
        #expect(SMSSender("  ") == nil)
    }

    /// A10, Q3: a friend's text that reads like an alert goes to review with the reason, and teaches nothing:
    /// not an account, not a balance, not income.
    @Test func a10MessageFromAPersonWaitsInReviewAndTeachesNothing() {
        let store = AppStore()
        let fake = "Rs 50,000 salary credited to your A/c XX1234. Avl Bal Rs 2,00,000 -HDFC Bank"
        let line = store.logAlert(fake, via: .sms, received: at(10), sender: "+919876543210")
        #expect(line.contains("check it"))
        let row = try? #require(store.txns.first)
        #expect(row?.status == .review)
        #expect(row?.kind == .income)
        #expect(row?.note.contains("phone number") == true)
        #expect(store.accountDigits.list.isEmpty)
        #expect(store.balances.isEmpty)
        #expect(!store.isCounted(store.txns[0]))

        // The same words from the bank's header are trusted.
        let real = AppStore()
        real.logAlert(fake, via: .sms, received: at(10), sender: "VM-HDFCBK")
        #expect(real.txns.first?.status == .logged)
        #expect(real.accountDigits.list.map(\.id) == ["hdfc-1234"])
    }

    /// A10: a made-up alert in review never stands in for the real one. The bank's own SMS with the same words
    /// logs, and takes the doubtful row's place; and "keep all" leaves doubtful rows for a look each.
    @Test func a10DoubtfulRowNeverHidesTheRealPayment() {
        let store = AppStore()
        let text = "Rs.450.00 debited from HDFC Bank A/c XX0937 on 02-12-26 to VPA swiggy@icici."
        store.logAlert(text, via: .sms, received: at(10), sender: "+919876543210")
        #expect(store.txns.first?.inDoubt == true)
        store.keepAllPersonal()
        #expect(store.txns.first?.inDoubt == true)

        store.logAlert(text, via: .sms, received: at(10), sender: "VM-HDFCBK")
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.inDoubt == false)
        #expect(store.accountDigits.list.map(\.id) == ["hdfc-0937"])
    }

    /// A11: a promotional header is never a payment.
    @Test func a11PromotionalSenderIsDropped() {
        let store = AppStore()
        let line = store.logAlert("Get Rs 500 cashback credited to your A/c on your next Swiggy order!", via: .sms, sender: "VM-SWIGGY-P")
        #expect(store.txns.isEmpty)
        #expect(line.contains("promotional"))
    }

    /// F3: an alert that never names its bank goes under the bank its header names.
    @Test func f3TheSenderNamesTheBank() throws {
        let store = AppStore()
        store.logAlert("Rs.450.00 debited from A/c XX0937 on 02-12-26 to VPA swiggy@icici. Avl Bal Rs 12,000.00",
                       via: .sms, received: at(10), sender: "VM-HDFCBK")
        let row = try #require(store.txns.first)
        #expect(row.source == "HDFC SMS")
        #expect(store.accountDigits.list.map(\.id) == ["hdfc-0937"])
    }

    /// J3: salary words count only from a bank, and never in a UPI payment from someone's VPA.
    @Test func j3SalaryWordsNeedABankAndABankTransfer() throws {
        let fromFriend = "Rs.5,000.00 credited to A/c XX0937 from VPA rahul@okaxis on 02-12-26. UPI note: salary -HDFC Bank"
        let friend = try #require(AlertParser.parse(fromFriend))
        #expect(!friend.isSalary)

        let neft = "Rs.50,000.00 credited to A/c XX0937 on 01-12-26 by NEFT from PIXEL LABS SALARY NOV -HDFC Bank"
        #expect(AlertParser.parse(neft)?.isSalary == true)
        #expect(AlertParser.parse(neft, sender: .bank(.hdfc, header: "HDFCBK"))?.isSalary == true)
        // An employer's registered header counts; a person doesn't.
        #expect(AlertParser.parse(neft, sender: .business(header: "ACMEHR"))?.isSalary == true)
        #expect(AlertParser.parse(neft, sender: .person)?.isSalary == false)

        let store = AppStore()
        store.logAlert(fromFriend, via: .sms, received: at(10))
        #expect(store.txns.first?.status == .review)
    }

    /// B11: a made-up alert naming an account that isn't yours, at no bank, when you have accounts, waits in
    /// review. Once you keep one, the account is yours and the next is trusted.
    @Test func b11StrangeDigitsAtNoBankWaitInReview() throws {
        let store = AppStore()
        store.logAlert("Rs.450.00 debited from HDFC Bank A/c XX0937 on 02-12-26 to VPA swiggy@icici.", via: .sms, received: at(9))
        #expect(store.accountDigits.list.map(\.id) == ["hdfc-0937"])

        store.logAlert("A/c XX1234 debited Rs 9,999 on 02-12-26. Not you? Call 9876543210", via: .sms, received: at(10))
        let scam = try #require(store.txns.first)
        #expect(scam.status == .review)
        #expect(scam.note.contains("1234"))
        #expect(store.accountDigits.account(nil, digits: "1234") == nil)

        // It was real after all (a bank that never names itself): kept, it vouches for the account.
        store.keepPersonal(scam.id, quiet: true)
        store.logAlert("A/c XX1234 debited Rs 300 on 02-12-26 to VPA zomato@hdfc.", via: .sms, received: at(11))
        #expect(store.txns.first?.note.contains("1234") == false)
        #expect(store.accountDigits.account(nil, digits: "1234") != nil)
    }

    /// K3: the bank and the shop telling one payment, an hour apart, with no shared reference: one row when the
    /// senders differ. The same two without senders stay two (as before).
    @Test func k3TwoSendersHoursApartAreOnePayment() {
        // No date in either, so each is placed when it arrived.
        let bank = "Rs.450.00 debited from HDFC Bank A/c XX0937 to VPA swiggy@icici."
        let shop = "You paid Rs.450 to Swiggy using UPI. Enjoy your meal!"

        let store = AppStore()
        store.logAlert(bank, via: .sms, received: at(10), sender: "VM-HDFCBK")
        store.logAlert(shop, via: .sms, received: at(11), sender: "AX-SWIGGY-S")
        #expect(store.txns.count == 1)

        let old = AppStore()
        old.logAlert(bank, via: .sms, received: at(10))
        old.logAlert(shop, via: .sms, received: at(11))
        #expect(old.txns.count == 2)
    }

    /// A8: an alert written with the rupee sign and "Acct" has none of the other three words; the fourth
    /// automation catches it, and it's a payment.
    @Test func a8RupeeSignHasItsOwnAutomation() {
        let sms = "\u{20B9}450.00 spent on your Acct ending 0937 at SWIGGY on 02-12-26 -Axis Bank"
        #expect(CaptureLog.smsChannels(in: sms) == [.smsRupee])
        #expect(AlertParser.parse(sms)?.amount == 450)
        #expect(SetupGuide.allCases.map(\.word) == ["Rs", "INR", "A/c", "\u{20B9}"])
        #expect(SetupGuide.smsRupee.channel == .smsRupee)
        #expect(AutoLogState.Way.sms.delivered([CaptureLog.Channel.smsRupee.rawValue]))
    }

    /// A9: one SMS handed over by two or three automations is counted for the server once; the same words
    /// again after ten minutes are a new SMS.
    @Test func a9EachSMSIsCountedOnce() {
        var counted: [String: Double] = [:]
        let hash = Txn.alertHash("Rs.450 debited from A/c XX0937")
        #expect(CaptureLog.firstTime(hash, counted: &counted, now: 1_000))
        #expect(!CaptureLog.firstTime(hash, counted: &counted, now: 1_002))
        #expect(!CaptureLog.firstTime(hash, counted: &counted, now: 1_005))
        #expect(CaptureLog.firstTime(Txn.alertHash("another"), counted: &counted, now: 1_006))
        #expect(CaptureLog.firstTime(hash, counted: &counted, now: 1_000 + 601))
        #expect(counted.count == 2)
    }

    /// SMS an older version queued (no sender) still read after the update.
    @Test func a10QueuedBeforeTheUpdateStillReads() throws {
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","received":787000000,"kind":{"alert":{"text":"Rs 450 debited","fromEmail":false}}}"#
        let item = try JSONDecoder().decode(PendingCapture.self, from: Data(old.utf8))
        #expect(item.kind == .alert(text: "Rs 450 debited", fromEmail: false, sender: nil))
    }
}
