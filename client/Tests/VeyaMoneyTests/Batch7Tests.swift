import Foundation
import Testing
@testable import VeyaMoney

/// Seeing breakage early (edge cases P9, P10, P11): word lists the server can change, counts of SMS the app
/// couldn't read, and one SMS someone chooses to send, digits masked.
struct Batch7Tests {
    /// A bank rewords its debit alerts to "drawn from", which the app's own lists don't know.
    private let reworded = "Rs 450.00 drawn from A/c XX1234 at SWIGGY on 02-12-26. Avl Bal Rs 12,000.00 -HDFC Bank"

    /// Reads an SMS with these word lists, only for this call (other tests running alongside keep theirs).
    private func read(_ text: String, with words: AlertWords) -> ParsedAlert? {
        AlertWords.$override.withValue(words) { AlertParser.parse(text) }
    }

    // MARK: P9 word lists from the server

    @Test func p9ServerWordsReadABanksNewWordingWithoutARelease() {
        #expect(AlertWords().version == 0)
        #expect(AlertWords()[.debit] == AlertWords.builtIn[.debit])
        // The app's own lists: not a payment it can read.
        #expect(read(reworded, with: AlertWords()) == nil)

        let server: [String: Any] = ["version": 3, "lists": ["debit": ["add": [#"\bdrawn\s+from\b"#]]]]
        let words = AlertWords(server: server)
        #expect(words.version == 3)
        let alert = read(reworded, with: words)
        #expect(alert?.direction == .debit)
        #expect(alert?.amount == 450)
        #expect(alert?.name == "Swiggy")
        // What it already read still reads the same.
        let plain = "Rs.450.00 debited from A/c XX0937 on 02-12-26 to VPA swiggy@icici. Avl Bal Rs 12,000.00 -HDFC Bank"
        #expect(read(plain, with: words) == read(plain, with: AlertWords()))
    }

    @Test func p9AReplacementOnlyAppliesToTheListsItWasWrittenFor() {
        // A bank adds a footer about "upcoming" bills to every alert: the advance-notice list drops the word, on apps
        // whose own lists are the ones the fix was written for.
        let notice = #"\b(?:will|shall|would)\s+be\s+(?:auto[- ]?)?(?:debited|deducted|charged|credited)\b|pre[- ]?debit"#
        let sms = "Rs 450.00 debited from A/c XX1234 at SWIGGY on 02-12-26. See your upcoming bills in the app. -HDFC Bank"
        #expect(read(sms, with: AlertWords()) == nil)
        let forThese = AlertWords(server: ["version": 4, "maxBuiltIn": AlertWords.builtInVersion, "lists": ["notice": ["pattern": notice]]])
        #expect(read(sms, with: forThese)?.amount == 450)
        // Written for older lists than this app's: the app keeps its own.
        let forOlder = AlertWords(server: ["version": 4, "maxBuiltIn": AlertWords.builtInVersion - 1, "lists": ["notice": ["pattern": notice]]])
        #expect(forOlder[.notice] == AlertWords.builtIn[.notice])
        #expect(read(sms, with: forOlder) == nil)
    }

    @Test func p9ABrokenOrUnknownListFallsBackToTheAppsOwn() {
        let words = AlertWords(server: ["version": 5, "lists": [
            "debit": ["add": ["(unclosed"]], "credit": ["pattern": "[broken"], "payee": ["add": ["x"]],
        ]])
        #expect(words.version == 5)
        #expect(words[.debit] == AlertWords.builtIn[.debit])
        #expect(words[.credit] == AlertWords.builtIn[.credit])
        #expect(AlertWords(server: ["lists": ["debit": ["add": ["x"]]]]).version == 0)
        #expect(AlertWords(server: nil) == AlertWords())
    }

    @Test func p9TheServersListsAreKeptForOfflineAndDroppedWhenItSendsNone() {
        // A pattern that matches no real SMS, so readers running alongside see no difference.
        AlertWords.keep(["version": 7, "lists": ["debit": ["add": [#"\bzzqxv\b"#]]]])
        #expect(UserDefaults.standard.data(forKey: AlertWords.storageKey) != nil)
        #expect(AlertWords.current.version == 7)
        #expect(AlertWords.current[.debit].contains("zzqxv"))
        AlertWords.keep(NSNull())
        #expect(UserDefaults.standard.data(forKey: AlertWords.storageKey) == nil)
        #expect(AlertWords.current == AlertWords())
    }

    // MARK: P10 counting what couldn't be read

    @Test func p10EachUnreadSMSHasAReason() {
        #expect(AlertParser.unreadReason(reworded) == .noDirection)
        #expect(AlertParser.unreadReason("Your A/c XX1234 has been debited towards SWIGGY on 02-12-26. -HDFC Bank") == .noAmount)
        #expect(AlertParser.unreadReason("  ") == .empty)
        #expect(AlertParser.unreadReason("483920 is your OTP for a txn of Rs 450 at SWIGGY on HDFC Bank card XX1234. Do not share.") == .otp)
        #expect(AlertParser.unreadReason("Get flat Rs 500 cashback on your HDFC Bank card! Use code SAVE500. T&C apply") == .offer)
        #expect(AlertParser.unreadReason("Rs 450 will be debited from A/c XX1234 on 05-12-26 for Netflix. -HDFC Bank") == .notice)
        #expect(AlertParser.unreadReason("Rs.450.00 debited from A/c XX0937 on 02-12-26 to VPA swiggy@icici. -HDFC Bank") == nil)
        #expect(AlertParser.notAPaymentReason("txn of rs 450 failed at swiggy") == .failed)
        #expect(AlertParser.isNotAPayment("txn of rs 450 failed at swiggy"))
    }

    @Test func p10CountedUnderItsBankAndOnlyWhenItComesFromOne() {
        let text = "Your A/c XX1234 has been debited towards SWIGGY. -HDFC Bank"
        #expect(AlertParser.unreadBank(text, sender: SMSSender("VM-HDFCBK")) == "hdfc")
        #expect(AlertParser.unreadBank("Your A/c XX1234 has been debited", sender: SMSSender("AX-ICICIT-S")) == "icici")
        #expect(AlertParser.unreadBank(text, sender: nil) == "hdfc")
        #expect(AlertParser.unreadBank("Amount debited from A/c XX1234 towards rent", sender: nil) == "unknown")
        #expect(AlertParser.unreadBank("Your order total is Rs 450", sender: SMSSender("JD-ZOMATO")) == "other")
        // A friend, a promotion, or a chat that says Rs: not counted.
        #expect(AlertParser.unreadBank(text, sender: SMSSender("+919812345678")) == nil)
        #expect(AlertParser.unreadBank(text, sender: SMSSender("VM-HDFCBK-P")) == nil)
        #expect(AlertParser.unreadBank("Can you send me Rs 500 for dinner?", sender: nil) == nil)
    }

    @Test func p10OneSMSCountsOnceAndOnlyTheBankAndReasonGo() {
        var unread: [String: Int] = [:]
        var counted: [String: Double] = [:]
        let now: Double = 1_000_000
        // The "Rs", "INR" and "A/c" automations all hand it over: counted once.
        for _ in 0..<3 {
            _ = CaptureLog.tallyUnread(reworded, sender: SMSSender("VM-HDFCBK"), into: &unread, counted: &counted, now: now)
        }
        #expect(unread == ["hdfc|no_direction": 1])
        // A payment it can read, and a friend's message: not counted.
        let readable = "Rs.450.00 debited from A/c XX0937 on 02-12-26 to VPA swiggy@icici. -HDFC Bank"
        #expect(!CaptureLog.tallyUnread(readable, sender: SMSSender("VM-HDFCBK"), into: &unread, counted: &counted, now: now))
        #expect(!CaptureLog.tallyUnread("Rs 500 for dinner? A/c XX1234", sender: SMSSender("+919812345678"), into: &unread, counted: &counted, now: now))
        // Another unread one from SBI, with no sender.
        #expect(CaptureLog.tallyUnread("Dear SBI user, A/c X5678 debited towards rent", sender: nil, into: &unread, counted: &counted, now: now + 1))
        #expect(unread == ["hdfc|no_direction": 1, "sbi|no_amount": 1])

        unread["hdfc|no_direction"] = 900
        let payload = CaptureLog.unreadBody(unread, words: 3)
        #expect(payload?.sent == ["hdfc|no_direction": 500, "sbi|no_amount": 1])
        let body = payload?.body ?? [:]
        #expect(body["words"] as? Int == 3)
        let items = body["items"] as? [[String: Any]] ?? []
        #expect(items.count == 2)
        #expect(items.first?["bank"] as? String == "hdfc")
        #expect(items.first?["reason"] as? String == "no_direction")
        #expect(items.first?["count"] as? Int == 500)
        // Never the message, an amount, digits or a name.
        let sent = String(data: (try? JSONSerialization.data(withJSONObject: body)) ?? Data(), encoding: .utf8) ?? ""
        for piece in ["SWIGGY", "Swiggy", "450", "1234", "5678", "rent", "drawn"] { #expect(!sent.contains(piece)) }
        #expect(CaptureLog.unreadBody([:], words: 0) == nil)
    }

    // MARK: P11 sending one SMS, by choice

    @Test func p11EveryDigitIsMaskedBeforeItCanGo() {
        let sms = "Rs.1,450.50 debited from A/c XX0937 on 02-12-26 to VPA kabir.9812@okicici. Ref 334455667788 -HDFC Bank"
        let masked = SMSReport.masked(sms)
        #expect(masked == "Rs.X,XXX.XX debited from A/c XXXXXX on XX-XX-XX to VPA kabir.XXXX@okicici. Ref XXXXXXXXXXXX -HDFC Bank")
        #expect(SMSReport.masked("रु ४५० डेबिट, खाता १२३४") == "रु XXX डेबिट, खाता XXXX")
        let digits = masked.filter(\.isNumber)
        #expect(digits.isEmpty)
    }

    @Test func p11OnlyTheMaskedTextBankProblemAndWordsGo() {
        let sms = "Rs.1,450.50 debited from A/c XX0937 on 02-12-26 to VPA swiggy@icici. -HDFC Bank"
        let payload = SMSReport.payload(sms, problem: .amount, words: 2)
        #expect(Set(payload.keys) == ["text", "bank", "problem", "words"])
        #expect(payload["text"] as? String == SMSReport.masked(sms))
        #expect(payload["bank"] as? String == "hdfc")
        #expect(payload["problem"] as? String == "amount")
        #expect(payload["words"] as? Int == 2)
        let sentDigits = (payload["text"] as? String ?? "").filter(\.isNumber)
        #expect(sentDigits.isEmpty)
        #expect(SMSReport.payload("debited from your account", problem: .missed, words: 0)["bank"] as? String == "unknown")
    }
}
