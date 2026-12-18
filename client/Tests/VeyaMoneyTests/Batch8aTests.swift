import Foundation
import Testing
@testable import VeyaMoney

/// The rest of auto-logging, sections A to H of `docs/edge-cases.md` (batch 8a). Each test is named by its row.
@MainActor
struct Batch8aTests {
    private func parse(_ text: String) -> ParsedAlert? { AlertParser.parse(text) }

    private static var india: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }

    /// A moment in India time.
    private func ist(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 10, _ minute: Int = 0) -> Date {
        Self.india.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// "28 Oct 2026" for a day some days back, in India time.
    private func written(daysAgo: Int) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Kolkata")
        formatter.dateFormat = "dd MMM yyyy"
        return formatter.string(from: Date().addingTimeInterval(-Double(daysAgo) * 86_400))
    }

    private func freshStore() -> AppStore {
        let store = AppStore()
        store.deletedAlerts = [:]
        store.txns = []
        return store
    }

    // MARK: A13

    /// A13: word for word the same SMS, with no reference, time or balance: a repeat within two minutes, a new
    /// payment later. Each later one has its own fingerprint, so merging two iPhones' copies keeps both.
    @Test func a13IdenticalSMSLaterIsANewPayment() throws {
        let store = freshStore()
        let chai = "Rs 20 debited from A/c XX0937 to CHAI POINT -HDFC Bank"
        store.logAlert(chai, via: .sms, received: ist(2026, 12, 1, 10, 0))
        store.logAlert(chai, via: .sms, received: ist(2026, 12, 1, 10, 1))
        #expect(store.txns.count == 1)
        store.logAlert(chai, via: .sms, received: ist(2026, 12, 1, 11, 0))
        #expect(store.txns.count == 2)
        store.logAlert(chai, via: .sms, received: ist(2026, 12, 1, 11, 2))
        #expect(store.txns.count == 2)
        let hashes = Set(store.txns.map { $0.rawHash ?? Txn.alertHash($0.rawText ?? "") })
        #expect(hashes.count == 2)
        #expect(SyncEngine.twins(in: store.txns).isEmpty)
        // Pasted again, it's the one already there.
        store.logAlert(chai, via: .paste)
        #expect(store.txns.count == 2)

        // With a balance (or a reference, or a time) the same words are always the same payment.
        let withBalance = "Rs 30 debited from A/c XX0937 to CHAI POINT. Avl Bal Rs 1,000 -HDFC Bank"
        store.logAlert(withBalance, via: .sms, received: ist(2026, 12, 2, 10, 0))
        store.logAlert(withBalance, via: .sms, received: ist(2026, 12, 2, 12, 0))
        #expect(store.txns.filter { $0.total == 30 }.count == 1)
        #expect(!Ledger.indistinct(try #require(AlertParser.parse("Rs 30 debited from A/c XX0937 at 10:15 to CHAI POINT"))))
        #expect(!Ledger.indistinct(try #require(AlertParser.parse("Rs 30 debited from A/c XX0937 to CHAI POINT. UPI Ref 412345678901"))))
    }

    /// A20: "gone quiet" follows your own rhythm: three times your usual gap, between two days and a week.
    @Test func a20QuietFollowsYourRhythm() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let day: TimeInterval = 86_400
        var settings = AppSettings()
        settings.smsCapture = true
        // Paying about every 18 hours: quiet after two days (3 × 18 h is 54 h, more than the two-day floor).
        let daily = (0..<10).map { now.timeIntervalSince1970 - Double(10 - $0) * 0.75 * day }
        #expect(CaptureLog.wait(.sms, arrivals: daily) == 3 * 0.75 * day)
        let last = Date(timeIntervalSince1970: daily.last!)
        #expect(CaptureLog.quietSince(.sms, settings, last: last, now: last + 2.5 * day, arrivals: daily) == last)
        #expect(CaptureLog.quietSince(.sms, settings, last: last, now: last + 2 * day, arrivals: daily) == nil)
        // Several a day: never sooner than two days.
        let busy = (0..<10).map { now.timeIntervalSince1970 - Double($0) * 3600 }
        #expect(CaptureLog.wait(.sms, arrivals: busy) == 2 * day)
        // Once every few days, or too little to go on: the week stands.
        let rare = (0..<10).map { now.timeIntervalSince1970 - Double($0) * 4 * day }
        #expect(CaptureLog.wait(.sms, arrivals: rare) == 7 * day)
        #expect(CaptureLog.wait(.sms, arrivals: Array(daily.prefix(3))) == 7 * day)
        #expect(AutoLogState.Way.sms.nudge(after: 2 * day)?.title == "No bank SMS logged for 2 days")
        #expect(AutoLogState.Way.sms.nudge(after: 7 * day)?.title == "No bank SMS logged this week")
    }

    /// A24: several bank SMS pasted at once (payments from before the app) each log on their own date.
    @Test func a24PasteSeveralAlertsAtOnce() {
        let pasted = """
        Rs 450.00 debited from HDFC Bank A/c XX0937 on 02-11-26 to VPA swiggy@icici

        Rs 1,200.00 debited from HDFC Bank A/c XX0937 on 05-11-26 to VPA zomato@icici. UPI Ref 412345678901
        Your OTP is 123456

        Rs 50,000.00 credited to HDFC Bank A/c XX0937 on 01-11-26 by NEFT from PIXEL LABS SALARY
        """
        #expect(AppStore.splitAlerts(pasted).count == 4)
        // One message per line, with no blank lines between.
        #expect(AppStore.splitAlerts("Rs 450 debited from A/c XX0937 to VPA swiggy@icici\nRs 300 debited from A/c XX0937 to VPA uber@icici").count == 2)
        // One SMS that wraps over lines stays one.
        #expect(AppStore.splitAlerts("Rs 450 debited from A/c XX0937\nto VPA swiggy@icici. Avl Bal Rs 1,000").count == 1)

        let store = freshStore()
        let result = store.logPastedAlerts(pasted)
        #expect(result.added == 3)
        #expect(store.txns.contains { $0.total == 450 && $0.day == 2 })
        #expect(store.txns.contains { $0.total == 50_000 && $0.kind == .income })
        // Pasted again: nothing new.
        #expect(store.logPastedAlerts(pasted).added == 0)
        #expect(!AppStore.holdingToasts)
    }

    /// A15: closed as the doc says ("Nothing to fix for dated SMS. Undated ones can't be placed better."). A dated
    /// SMS that comes days late lands on its own date; an undated one on the day it came.
    @Test func a15DelayedSMSKeepsItsDate() throws {
        let store = freshStore()
        store.logAlert("Rs 640 debited from A/c XX0937 on 25-11-26 to VPA uber@icici -HDFC Bank", via: .sms, received: ist(2026, 11, 28, 9))
        let dated = try #require(store.txns.first)
        #expect(dated.day == 25)
        store.logAlert("Rs 810 debited from A/c XX0937 to VPA ola@icici -HDFC Bank", via: .sms, received: ist(2026, 11, 28, 9))
        #expect(store.txns.first { $0.total == 810 }?.day == 28)
    }

    // MARK: E5

    /// E5: paid at 23:58 on the last day, read after midnight: last month's bill or EMI is ticked, not this month's.
    @Test func e5LastMonthsPaymentTicksLastMonth() throws {
        let store = freshStore()
        store.bills = [Bill(id: "b-act", name: "ACT Fibernet", amount: 1_180, due: 28, paid: false, source: "HDFC", repeats: "Monthly", category: .bills)]
        store.planner.emis = [EMI(id: "e-car", name: "Car loan", amount: 4_500, day: 1, monthsLeft: 6)]
        // Two minutes before this month began, in India time.
        let parts = Self.india.dateComponents([.year, .month], from: Date())
        let monthStart = Self.india.date(from: parts)!
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Kolkata")
        formatter.dateFormat = "dd-MM-yy HH:mm:ss"
        let paid = formatter.string(from: monthStart.addingTimeInterval(-120))

        store.logAlert("Rs 1,180.00 debited from HDFC Bank A/c XX0937 on \(paid) to ACT FIBERNET", via: .sms)
        let bill = try #require(store.txns.first)
        #expect(bill.monthsAgo == 1)
        #expect(bill.billID == "b-act")
        #expect(bill.status == .logged)
        #expect(store.bills[0].paid == false)

        store.logAlert("Rs 4,500.00 debited from HDFC Bank A/c XX0937 on \(paid) towards Loan EMI", via: .sms)
        #expect(store.txns.first { $0.total == 4_500 }?.billID == "emi-e-car")
        #expect(store.planner.emis[0].monthsLeft == 5)
        #expect(store.planner.emis[0].paidThisMonth == false)

        // This month's payment of the same bill ticks this month's.
        store.logAlert("Rs 1,180.00 debited from HDFC Bank A/c XX0937 to ACT FIBERNET. UPI Ref 412345678901", via: .sms)
        #expect(store.bills[0].paid)
    }

    // MARK: G6

    /// G6: paying the card bill takes it off the amount due, once for both sides of the payment.
    @Test func g6CardBillComesOffTheDue() throws {
        let store = freshStore()
        var card = OwnAccount(bank: .hdfc, digits: "1234")
        card.kind = .creditCard
        card.card = CardLimits(limit: 50_000, available: 37_655, due: 12_345, minimumDue: 620, date: Date().addingTimeInterval(-5 * 86_400))
        store.accountDigits.update(card)
        store.accountDigits.update(OwnAccount(bank: .hdfc, digits: "0937"))

        store.logAlert("Payment of Rs 5,000.00 received towards your HDFC Bank Credit Card XX1234. Thank you", via: .sms)
        let after = try #require(store.accountDigits.account(.hdfc, digits: "1234")?.card)
        #expect(after.due == 7_345)
        #expect(after.minimumDue == 0)
        // The bank's side of the same payment pairs with it and takes nothing more off.
        store.logAlert("Rs 5,000.00 debited from HDFC Bank A/c XX0937 towards HDFC Bank Credit Card XX1234 bill payment", via: .sms)
        #expect(store.accountDigits.account(.hdfc, digits: "1234")?.card?.due == 7_345)
    }

    // MARK: F7

    /// F7: a renewed card's old digits merge into the new card (its payments move, its old dues go), or retire.
    @Test func f7MergeOrRetireAnOldCard() throws {
        let store = freshStore()
        store.logAlert("Rs 800 spent on HDFC Bank Credit Card XX1234 at SWIGGY", via: .sms)
        store.logAlert("Rs 900 spent on HDFC Bank Credit Card XX9876 at ZOMATO", via: .sms)
        var old = try #require(store.accountDigits.account(.hdfc, digits: "1234"))
        old.card = CardLimits(due: 5_000)
        store.accountDigits.update(old)
        let oldRow = try #require(store.txns.first { $0.total == 800 })
        #expect(oldRow.accountID == "hdfc-1234")
        #expect(store.replacements(for: "hdfc-1234").map(\.id) == ["hdfc-9876"])

        store.retireAccount("hdfc-1234", into: "hdfc-9876")
        #expect(store.accountDigits.account(id: "hdfc-1234") == nil)
        #expect(store.txn(oldRow.id)?.accountID == "hdfc-9876")
        #expect(!store.accountRows.contains { $0.card?.due == 5_000 })

        store.retireAccount("hdfc-9876")
        #expect(store.accountDigits.account(id: "hdfc-9876") == nil)
        #expect(store.txns.count == 2)
    }

    // MARK: H7

    /// H7: one merchant, many kinds of spend: the suggestion follows that merchant's history, by amount.
    @Test func h7CategoryFromTheMerchantsHistory() throws {
        let store = freshStore()
        var prime = Txn(id: "p1", title: "Amazon", total: 149, share: 149, category: .fun, source: "HDFC SMS", day: 1, minute: 600, monthsAgo: 1)
        prime.rawHash = "x1"
        var order = Txn(id: "p2", title: "Amazon", total: 2_400, share: 2_400, category: .shopping, source: "HDFC SMS", day: 3, minute: 600, monthsAgo: 1)
        order.rawHash = "x2"
        var groceries = Txn(id: "p3", title: "Amazon", total: 650, share: 650, category: .groceries, source: "HDFC SMS", day: 5, minute: 600, monthsAgo: 1)
        groceries.rawHash = "x3"
        store.txns = [prime, order, groceries]
        #expect(store.categoryFromHistory("Amazon", amount: 149) == .fun)
        #expect(store.categoryFromHistory("Amazon", amount: 1_999) == .shopping)
        #expect(store.categoryFromHistory("AMAZON", amount: 700) == .groceries)
        #expect(store.categoryFromHistory("Croma", amount: 700) == nil)

        store.logAlert("Rs 149.00 spent on HDFC Bank Card XX1234 at AMAZON", via: .sms)
        #expect(store.txns.first?.category == .fun)
    }

    // MARK: H9

    /// H9: a category learnt from a payment to a UPI ID belongs to that UPI ID, not everyone with the same name.
    @Test func h9RulesKeyOnTheUPIID() throws {
        let store = freshStore()
        store.rules = [Rule(id: "r1", match: "Rahul", category: .health, groupID: nil, enabled: true, upi: "rahul@okicici")]
        #expect(store.ruleFor("Rahul", counterparty: "Rahul@OKICICI")?.category == .health)
        #expect(store.ruleFor("Rahul", counterparty: "rahul.s@ybl") == nil)
        #expect(store.ruleFor("Rahul")?.category == .health)
        // A rule by name alone (from before) still matches both.
        store.rules.append(Rule(id: "r2", match: "Rahul", category: .food, groupID: nil, enabled: true))
        #expect(store.ruleFor("Rahul", counterparty: "rahul.s@ybl")?.category == .food)
        #expect(store.ruleFor("Rahul", counterparty: "rahul@okicici")?.category == .health)

        // Picking a category in review learns it for that UPI ID.
        store.rules = []
        store.logAlert("Rs 500.00 debited from HDFC Bank A/c XX0937 to VPA rahul@okicici", via: .sms)
        let id = try #require(store.txns.first?.id)
        store.setCategory(id, .health)
        #expect(store.rules.first?.upi == "rahul@okicici")
        #expect(store.ruleFor(store.txn(id)?.title ?? "", counterparty: "rahul@ybl") == nil)
    }

    // MARK: B14 · B15 · B16 · B13

    /// B14: the bank asking whether a payment was you isn't a payment.
    @Test func b14QuestionWithReplyIsNotAPayment() {
        #expect(parse("Did you make a txn of Rs 25,000 at XYZ STORE on your HDFC Bank Card XX1234? Reply YES or NO") == nil)
        #expect(parse("ICICI Bank: Txn of INR 25,000 attempted at XYZ on Card XX1234. Reply Y if done by you, N to block") == nil)
        // A real alert with the usual "Not you?" line still logs.
        #expect(parse("Rs 450 spent on HDFC Bank Card XX1234 at SWIGGY on 02-12-26. Not you? Call 18002586161")?.amount == 450)
    }

    /// B15: tax taken at source is tax paid: not spending, and no review.
    @Test func b15TDSIsTaxNotSpending() throws {
        let alert = try #require(parse("TDS of Rs 500.00 deducted on FD interest from your A/c XX0937 on 02-12-26 -HDFC Bank"))
        #expect(alert.isTax)
        #expect(alert.direction == .debit)
        #expect(!alert.isInvestment && !alert.isFee)
        #expect(alert.name == "Tax deducted (TDS)")

        let store = freshStore()
        store.logAlert("TDS of Rs 500.00 deducted on FD interest from your A/c XX0937 -HDFC Bank", via: .sms)
        let row = try #require(store.txns.first)
        #expect(row.status == .logged)
        #expect(row.notSpending)
        #expect(row.excludeReason == "Tax deducted")
    }

    /// B16: points or vouchers worth money count only when an account or card is credited with it.
    @Test func b16RewardPointsCountOnlyWhenCredited() throws {
        #expect(parse("Dear Customer, 2500 reward points worth Rs 500 redeemed on your HDFC Bank Credit Card XX1234 for an Amazon voucher") == nil)
        #expect(parse("You have redeemed 1000 points for vouchers worth Rs 250. -SBI Card") == nil)
        let credited = try #require(parse("Rs 500 credited to your HDFC Bank Credit Card XX1234 against redemption of reward points"))
        #expect(credited.direction == .credit)
        #expect(!credited.isInvestment)
        #expect(credited.isCashback)
        // A spend that mentions the points it earned is still the spend.
        #expect(parse("Rs 500 spent on HDFC Bank Card XX1234 at AMAZON. You earned 25 reward points")?.amount == 500)
    }

    /// B13: a cheque still clearing isn't money in; a returned one undoes its row by number, or adds nothing.
    @Test func b13ChequeClearingAndReturn() throws {
        #expect(parse("Cheque 123456 for Rs 5,000.00 deposited in your A/c XX0937 has been sent for clearing. -HDFC Bank") == nil)
        let cleared = try #require(parse("Cheque 123456 for Rs 5,000.00 has been cleared and credited to your A/c XX0937. -HDFC Bank"))
        #expect(cleared.direction == .credit)
        #expect(cleared.cheque == "123456")
        let returned = try #require(parse("Cheque 123456 for Rs 5,000.00 deposited in your A/c XX0937 has been returned unpaid. Reason: Funds insufficient. -HDFC Bank"))
        #expect(returned.chequeReturned)
        // The bank's charge for a bounce is a charge, not the return.
        #expect(parse("Rs 590.00 debited from A/c XX0937 towards cheque return charges. -HDFC Bank")?.chequeReturned == false)

        let store = freshStore()
        store.logAlert("Cheque 654321 for Rs 5,000.00 has been cleared and credited to your A/c XX0937 from RAHUL SHARMA. -HDFC Bank", via: .sms)
        let id = try #require(store.txns.first?.id)
        #expect(store.txns.first?.note.contains("654321") == true)
        let line = store.logAlert("Cheque 654321 for Rs 5,000.00 deposited in your A/c XX0937 has been returned unpaid. -HDFC Bank", via: .sms)
        #expect(line.contains("came back unpaid"))
        #expect(store.txns.count == 1)
        #expect(store.txn(id)?.kind == .transfer)
        // A return with nothing logged for it adds nothing.
        store.logAlert("Cheque 111222 for Rs 2,000.00 deposited in your A/c XX0937 has been returned unpaid. -HDFC Bank", via: .sms)
        #expect(store.txns.count == 1)
    }

    /// B17: the first payment from an account the app hasn't seen, when it knows yours, asks whether it's yours.
    @Test func b17NewAccountAsksOnce() throws {
        let store = freshStore()
        store.logAlert("Rs 300 debited from HDFC Bank A/c XX0937 to VPA uber@icici", via: .sms)
        // The very first account is yours without asking.
        #expect(store.txns.first?.note.contains("Is it yours") == false)
        store.logAlert("Rs 1,500 spent on HDFC Bank Credit Card XX4321 at AMAZON", via: .sms)
        let first = try #require(store.txns.first { $0.total == 1_500 })
        #expect(first.status == .review)
        #expect(first.note.contains("Is it yours"))
        #expect(first.note.contains("4321"))
        // Asked once: the next one from it isn't.
        store.logAlert("Rs 700 spent on HDFC Bank Credit Card XX4321 at FLIPKART", via: .sms)
        #expect(store.txns.first { $0.total == 700 }?.note.contains("Is it yours") == false)
    }

    /// B19: debit, credit and balance words in seven more Indian languages.
    @Test func b19OtherIndianLanguages() throws {
        let cases: [(String, ParsedAlert.Direction, Int, Int)] = [
            ("உங்கள் A/c XX0937 இல் ரூ.500.00 பற்று வைக்கப்பட்டது. இருப்பு ரூ.12,000.00 -SBI", .debit, 500, 12_000),
            ("మీ A/c XX0937 నుండి రూ.500 డెబిట్ అయింది. బ్యాలెన్స్ రూ.12,000 -SBI", .debit, 500, 12_000),
            ("ನಿಮ್ಮ A/c XX0937 ಗೆ ರೂ.2,000 ಜಮಾ ಆಗಿದೆ. ಬಾಕಿ ರೂ.14,000 -Canara Bank", .credit, 2_000, 14_000),
            ("तुमच्या खाते XX0937 मधून रु.500 नावे झाले. शिल्लक रु.12,000 -Bank of Maharashtra", .debit, 500, 12_000),
            ("আপনার A/c XX0937 থেকে টাকা 500 ডেবিট হয়েছে। ব্যালেন্স টাকা 12,000 -SBI", .debit, 500, 12_000),
            ("તમારા A/c XX0937 માં રૂ.2,000 જમા થયા. બેલેન્સ રૂ.14,000 -Bank of Baroda", .credit, 2_000, 14_000),
            ("നിങ്ങളുടെ A/c XX0937 ൽ നിന്ന് രൂ.500 ഡെബിറ്റ് ചെയ്തു. ബാലൻസ് രൂ.12,000 -SBI", .debit, 500, 12_000),
        ]
        for (sms, direction, amount, balance) in cases {
            let alert = try #require(AlertParser.parse(sms), "\(sms)")
            #expect(alert.direction == direction, "\(sms)")
            #expect(alert.amount == amount, "\(sms)")
            #expect(alert.balance == balance, "\(sms)")
        }
    }

    // MARK: C6 · C10 · C11

    /// C6: a withdrawal and its charge in one SMS log as two rows.
    @Test func c6ChargeInTheSameSMSIsItsOwnRow() throws {
        let alert = try #require(parse("Rs 10,000.00 withdrawn from A/c XX0937 at ATM. Charges Rs 23.60 incl GST. -HDFC Bank"))
        #expect(alert.amount == 10_000)
        #expect(alert.charge == 24)
        #expect(alert.isATM)
        let named = try #require(parse("Rs 10,000.00 withdrawn from A/c XX0937 at ATM. ATM charges Rs 21 -HDFC Bank"))
        #expect(named.isATM && !named.isFee)
        #expect(named.charge == 21)
        // A fee alert alone, or an amount that already includes its charge, has no second row.
        #expect(parse("Annual fee of Rs 499 + GST Rs 89.82 billed to your Credit Card XX1234")?.charge == nil)
        #expect(parse("Rs 1,020 debited from A/c XX0937 including charges Rs 20 to IRCTC")?.charge == nil)

        let store = freshStore()
        store.logAlert("Rs 10,000.00 withdrawn from A/c XX0937 at ATM. Charges Rs 23.60 incl GST. -HDFC Bank", via: .sms)
        #expect(store.txns.count == 2)
        let fee = try #require(store.txns.first { $0.total == 24 })
        #expect(fee.category == .bills)
        #expect(fee.status == .logged)
        #expect(fee.fromAlert)
        #expect(store.txns.contains { $0.kind == .atm && $0.total == 10_000 })
        // The same SMS again adds neither.
        store.logAlert("Rs 10,000.00 withdrawn from A/c XX0937 at ATM. Charges Rs 23.60 incl GST. -HDFC Bank", via: .sms)
        #expect(store.txns.count == 2)
    }

    /// C10: a currency outside the common ones, in capitals on a card alert, is read instead of dropping the SMS.
    @Test func c10AnyCurrencyCodeOnACardAlert() throws {
        let omr = try #require(parse("OMR 12.500 spent on your ICICI Bank Credit Card XX1234 at LULU MUSCAT on 02-12-26"))
        #expect(omr.currency == "OMR")
        #expect(omr.foreignAmount == 12.5)
        #expect(omr.amount == 0)
        #expect(parse("Txn of TRY 450.00 on HDFC Bank Card XX1234 at GRAND BAZAAR")?.currency == "TRY")
        #expect(parse("Your Card XX1234 was used for 1,200.00 DKK at TIVOLI")?.currency == "DKK")
        // "TOP" or "ALL" as words, or no card, aren't a currency.
        #expect(AlertParser.foreignAmount(in: "Rs 450 paid to TOP 10 STORE from A/c XX0937") == nil)
    }

    /// C11: a dollar sign with letters before it isn't the US dollar.
    @Test func c11DollarSignWithLetters() {
        #expect(AlertParser.foreignAmount(in: "S$ 45.00 spent on Card XX1234 at CHANGI")?.code == "SGD")
        #expect(AlertParser.foreignAmount(in: "A$45.00 spent on Card XX1234 at SYDNEY")?.code == "AUD")
        #expect(AlertParser.foreignAmount(in: "HK$ 300 spent on Card XX1234")?.code == "HKD")
        #expect(AlertParser.foreignAmount(in: "NZ$ 30 spent on Card XX1234")?.code == "NZD")
        #expect(AlertParser.foreignAmount(in: "$12.99 spent on Card XX1234 at NETFLIX")?.code == "USD")
        #expect(AlertParser.foreignAmount(in: "US$12.99 spent on Card XX1234")?.code == "USD")
    }

    // MARK: E6 · E7 · E8

    /// E6: with two dates, the one next to the debit or credit word; a due date never wins.
    @Test func e6TwoDatesPreferThePaymentsOwn() throws {
        let now = ist(2026, 12, 17, 18)
        let due = try #require(AlertParser.alertDate(in: "Statement due date 05-01-27. Rs 2,000 spent on Card XX1234 on 10-12-26 at AMAZON", now: now))
        #expect(Self.india.component(.day, from: due) == 10)
        let value = try #require(AlertParser.alertDate(in: "Value Dt 12-12-26. Your A/c XX0937 credited Rs 5,000 on 11-12-26 by NEFT", now: now))
        #expect(Self.india.component(.day, from: value) == 11)
        let paid = try #require(AlertParser.alertDate(in: "Payment of Rs 5,000 received on 14-12-26 towards your card XX1234. Next due by 03-01-27", now: now))
        #expect(Self.india.component(.day, from: paid) == 14)
        // One date: as before.
        let one = try #require(AlertParser.alertDate(in: "Rs 450 debited from A/c XX0937 on 02-12-26", now: now))
        #expect(Self.india.component(.day, from: one) == 2)
    }

    /// E7: a day-first reading days away from when the SMS came, where month-first fits, falls back to arrival.
    @Test func e7MonthFirstDateFallsBackToArrival() throws {
        let read = try #require(AlertParser.alertDateRead(in: "USD 12.99 spent on Card XX1234 on 03/04/26 at NETFLIX", now: ist(2026, 12, 17)))
        #expect(read.swappable)
        #expect(AlertParser.alertDateRead(in: "Rs 450 debited on 17/04/26", now: ist(2026, 12, 17))?.swappable == false)
        #expect(Ledger.swapDayAndMonth(ist(2026, 4, 3)).map { Self.india.component(.month, from: $0) } == 3)

        let store = freshStore()
        // Arrived on 4 March; "03/04/26" read day-first is 3 April, a month off; month-first is 4 March.
        let arrived = ist(2026, 3, 4, 10)
        store.logAlert("Rs 1,099 spent on HDFC Bank Card XX1234 at APPLE.COM on 03/04/26", via: .sms, received: arrived)
        let row = try #require(store.txns.first)
        #expect(row.day == 4)
        #expect(row.monthsAgo == DayCalendar.anchor - (2026 * 12 + 2))
        // A real delay (neither reading near arrival) keeps the SMS's own date.
        store.logAlert("Rs 2,000 spent on HDFC Bank Card XX1234 at CROMA on 04/02/26", via: .sms, received: ist(2026, 2, 12, 10))
        let late = try #require(store.txns.first { $0.total == 2_000 })
        #expect(late.day == 4)
    }

    /// C12: an amount above ₹10 crore (what the server takes) waits in review saying why, and is held back.
    @Test func c12TooBigAmountWaitsInReview() throws {
        let store = freshStore()
        store.logAlert("Rs 25,00,00,000 debited from HDFC Bank A/c XX0937 to VPA swiggy@icici", via: .sms)
        let row = try #require(store.txns.first)
        #expect(row.total == 250_000_000)
        #expect(row.tooBigToSave)
        #expect(row.status == .review)
        #expect(row.note.contains("10 crore"))
        // Exactly ₹10 crore is fine.
        store.logAlert("Rs 10 crore credited to HDFC Bank A/c XX0937 from ACME HOLDINGS", via: .sms)
        #expect(store.txns.first { $0.total == 100_000_000 }?.tooBigToSave == false)
        #expect(SyncEngine.tooBig(["total": 10_000_000_001, "kind": "expense"]))
        #expect(!SyncEngine.tooBig(["total": 10_000_000_000, "kind": "expense"]))
    }

    /// E8: an SMS dated more than about 35 days before it came goes to review with a note.
    @Test func e8VeryOldDateGoesToReview() throws {
        let store = freshStore()
        store.logAlert("Rs 450.00 debited from HDFC Bank A/c XX0937 on \(written(daysAgo: 50)) to VPA swiggy@icici", via: .sms)
        let old = try #require(store.txns.first)
        #expect(old.status == .review)
        #expect(old.note.contains("more than a month"))
        // A card bill (normally logged on its own) waits too.
        store.logAlert("Payment of Rs 9,000 received towards your HDFC Bank Credit Card XX1234 on \(written(daysAgo: 60))", via: .sms)
        #expect(store.txns.first { $0.total == 9_000 }?.status == .review)
        // A recent date is placed as usual, and a pasted old alert isn't held back.
        store.logAlert("Rs 300.00 debited from HDFC Bank A/c XX0937 on \(written(daysAgo: 10)) to VPA zomato@icici", via: .sms)
        #expect(store.txns.first { $0.total == 300 }?.note.contains("more than a month") == false)
        store.logAlert("Rs 700.00 debited from HDFC Bank A/c XX0937 on \(written(daysAgo: 50)) to VPA uber@icici", via: .paste)
        #expect(store.txns.first { $0.total == 700 }?.note.contains("more than a month") == false)
    }
}

/// C12 through a save, in the suite that owns the stub server (it runs one test at a time).
extension CaptureSafetyTests {
    /// A request's body, wherever URLProtocol put it.
    /// A push answer that applies every change but `refuse`, which it skips as not valid. It runs on URLProtocol's
    /// thread, so it's built away from the main actor.
    nonisolated private static func pushReply(pushed: Box<[[String]]>, refuse: Box<String?>) -> (URLRequest) -> (Int, String) {
        { request in
            guard request.url?.path == "/v1/sync/push" else { return (200, "{}") }
            let changes = body(of: request)["changes"] as? [[String: Any]] ?? []
            let ids = changes.compactMap { $0["id"] as? String }
            pushed.value.append(ids)
            let rejected = ids.filter { $0 == refuse.value }
            let applied = ids.filter { $0 != refuse.value }.map { #"{"entity":"txn","id":"\#($0)","version":1}"# }
            let refusals = rejected.map { #"{"entity":"txn","id":"\#($0)","reason":"total: an amount above ₹10 crore"}"# }
            return (200, #"{"applied":[\#(applied.joined(separator: ","))],"conflicts":[],"rejected":[\#(refusals.joined(separator: ","))]}"#)
        }
    }

    nonisolated private static func body(of request: URLRequest) -> [String: Any] {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read <= 0 { break }
                data.append(buffer, count: read)
            }
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    /// C12: a payment too big for the server is never sent; one the server skips as not valid (it applies the rest)
    /// waits in review saying why, and isn't sent again unchanged.
    @Test func c12HeldBackRowsAndServerRefusals() async throws {
        let pushed = Box<[[String]]>([])
        let refuse = Box<String?>(nil)
        StubServer.catchAll = true
        StubServer.reply = Self.pushReply(pushed: pushed, refuse: refuse)
        URLProtocol.registerClass(StubServer.self)
        defer { URLProtocol.unregisterClass(StubServer.self); StubServer.reset() }

        let userID = "test-\(UUID().uuidString)"
        defer { OfflineCache.remove(userID: userID) }
        #expect(OfflineCache.write(["me": ["id": userID, "name": "Asha"], "records": [String: Any](), "cursor": 0,
                                    "groupSummaries": [Any](), "people": [Any](), "groups": [String: Any](),
                                    "fullPullAt": 0, "pending": [String: Any]()], userID: userID))
        let session = APIClient.Session(accessToken: "a", refreshToken: "refresh-token-0123456789", userID: userID)
        let api = APIClient(loadSession: { session }, protectedDataAvailable: { true }, inBackground: { true })
        let store = AppStore()
        store.deletedAlerts = [:]
        let sync = SyncEngine(api: api, store: store)
        #expect(await sync.ensureLoaded(inBackground: true))

        store.logAlert("Rs 25,00,00,000 debited from HDFC Bank A/c XX0937 to VPA swiggy@icici", via: .sms)
        store.logAlert("Rs 450.00 debited from HDFC Bank A/c XX0937 to VPA zomato@icici", via: .sms)
        store.logAlert("Rs 300.00 debited from HDFC Bank A/c XX0937 to VPA uber@icici", via: .sms)
        let huge = try #require(store.txns.first { $0.total == 250_000_000 }?.id)
        let fine = try #require(store.txns.first { $0.total == 450 }?.id)
        let odd = try #require(store.txns.first { $0.total == 300 }?.id)
        refuse.value = odd

        await sync.save()
        let first = pushed.value.flatMap { $0 }
        #expect(first.contains(fine))
        #expect(first.contains(odd))
        #expect(!first.contains(huge))
        // The one turned down waits in review, saying why; the rest went through.
        let refused = try #require(store.txn(odd))
        #expect(refused.status == .review)
        #expect(refused.note.contains("couldn\u{2019}t save"))

        // Putting it in review changed it, so it may go once more; after that, with nothing changed, neither
        // held-back row is sent again.
        await sync.save()
        pushed.value = []
        await sync.save()
        #expect(pushed.value.flatMap { $0 }.isEmpty)
        #expect(store.txn(huge) != nil)
        #expect(store.txn(odd) != nil)
    }
}
