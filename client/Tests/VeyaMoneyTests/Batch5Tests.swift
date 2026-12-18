import Foundation
import Testing
@testable import VeyaMoney

/// Silent wrong answers (`docs/edge-cases.md`, rows B12, D7, D8, I20, I21, J7, K4, K5 and K6): SMS that used to log
/// something wrong without asking. Each now reads right, or waits in review when it can't be sure.
@MainActor
struct Batch5Tests {
    private func parse(_ text: String) -> ParsedAlert? { AlertParser.parse(text) }

    /// A store with nothing in it, no pushes and no prints from other tests.
    private func makeStore() -> AppStore {
        let store = AppStore()
        store.deletedAlerts = [:]
        store.settings.notifyReview = false
        store.settings.notifyIncome = false
        store.settings.notifyBudgets = false
        AlertPrints.clear()
        return store
    }

    private var india: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Ledger.india
        return calendar
    }

    /// A day as banks write it ("02-12-26"), `daysAgo` days before today in India.
    private func day(_ daysAgo: Int = 0) -> String {
        let date = india.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        let parts = india.dateComponents([.year, .month, .day], from: date)
        return String(format: "%02d-%02d-%02d", parts.day ?? 1, parts.month ?? 1, (parts.year ?? 2000) % 100)
    }

    // MARK: B12. A debit that bounced

    @Test(arguments: [
        "ACH debit of Rs 5,000 towards Bajaj Finance returned unpaid",
        "NACH debit of Rs 5,000.00 for BAJAJ FINANCE LTD from A/c XX0937 has been returned due to insufficient balance -HDFC Bank",
        "Your ECS for Rs 5,000 towards loan EMI has bounced. Bounce charges will be levied.",
        "Cheque no 123456 for Rs 10,000 presented on your A/c XX0937 dishonoured for insufficient funds",
    ])
    func b12BouncedDebitIsNotAPayment(_ sms: String) {
        #expect(AlertParser.isBounced(sms.lowercased()))
        #expect(parse(sms) == nil)
    }

    /// The EMI isn't ticked off, nothing is logged, and the line says it bounced.
    @Test func b12BouncedEMIStaysUnpaid() {
        let store = makeStore()
        store.planner.emis = [EMI(id: "bajaj", name: "Bajaj Finance", amount: 5_000, day: 5, monthsLeft: 10)]
        let line = store.logAlert("ACH debit of Rs 5,000 towards Bajaj Finance returned unpaid", via: .sms, sender: "VM-HDFCBK")
        #expect(store.txns.isEmpty)
        #expect(!store.planner.emis[0].paidThisMonth)
        #expect(store.planner.emis[0].monthsLeft == 10)
        #expect(line.contains("bounced"))
        #expect(line.contains("Bajaj Finance EMI"))
    }

    /// The bank's charge for the bounce comes in its own SMS, and that one is logged, as a charge.
    @Test func b12BounceChargeIsLogged() throws {
        let sms = "Rs 590.00 debited from A/c XX0937 towards NACH return charges incl GST on \(day()). -HDFC Bank"
        #expect(!AlertParser.isBounced(sms.lowercased()))
        let alert = try #require(parse(sms))
        #expect(alert.direction == .debit)
        #expect(alert.isFee)
        let store = makeStore()
        store.logAlert(sms, via: .sms, sender: "VM-HDFCBK")
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.status == .logged)
        #expect(store.txns.first?.category == .bills)
    }

    /// A debit that went out and then came back: the EMI it ticked off is unpaid again.
    @Test func b12ReturnedEMIDebitUnticksTheEMI() {
        let store = makeStore()
        store.planner.emis = [EMI(id: "bajaj", name: "Bajaj Finance", amount: 5_000, day: 5, monthsLeft: 10)]
        store.logAlert("Rs 5,000.00 debited from A/c XX0937 towards ACH D- BAJAJ FINANCE LTD. -HDFC Bank", via: .sms, sender: "VM-HDFCBK")
        #expect(store.planner.emis[0].paidThisMonth)
        #expect(store.planner.emis[0].monthsLeft == 9)
        let line = store.logAlert("ACH debit of Rs 5,000 to BAJAJ FINANCE LTD returned unpaid. Rs 5,000 credited back to A/c XX0937. -HDFC Bank",
                                  via: .sms, sender: "VM-HDFCBK")
        #expect(store.txns.count == 1)
        #expect(!store.planner.emis[0].paidThisMonth)
        #expect(store.planner.emis[0].monthsLeft == 10)
        #expect(store.txns.first.map(store.isCounted) == false)
        #expect(line.contains("unpaid again"))
    }

    // MARK: D7. Dr and Cr

    @Test func d7DrAndCrAreDirections() throws {
        let out = try #require(parse("Rs 450 Dr. from A/C XX1234 and Cr. to shop@ybl"))
        #expect(out.direction == .debit)
        #expect(out.amount == 450)
        #expect(out.counterparty == "shop@ybl")
        let into = try #require(parse("Rs 2,000 Cr. to A/c XX1234 from rahul@okaxis on \(day())"))
        #expect(into.direction == .credit)
        #expect(parse("A/c XX1234 Dr Rs 300 for UPI to chai@ybl")?.direction == .debit)
        // A balance's own Dr or Cr says nothing about the payment.
        #expect(parse("Rs 450 debited from A/c XX1234 to shop@ybl. Bal Rs 5,000 Cr")?.direction == .debit)
        // A doctor isn't a debit.
        #expect(parse("Rs 800 received from Dr Mehta in A/c XX1234")?.direction == .credit)
    }

    // MARK: D8. A reversal told from the debit side

    @Test func d8ReversalIsMoneyBackWhicheverSideItsToldFrom() throws {
        let alert = try #require(parse("Transaction of Rs 450 at SWIGGY has been reversed"))
        #expect(alert.direction == .credit)
        #expect(alert.isRefund)
        #expect(parse("Rs 450 debited from your A/c XX0937 at SWIGGY on \(day()) has been reversed")?.direction == .credit)
        #expect(parse("Payment of Rs 1,299 to AMAZON refunded to your A/c XX0937")?.direction == .credit)
        // The bank's fee for a reversal is still money out.
        #expect(parse("Rs 100 debited from A/c XX0937 towards reversal charges")?.direction == .debit)
    }

    // MARK: J7. A temporary credit taken back

    @Test func j7TemporaryCreditTakenBackIsMoneyOut() throws {
        let alert = try #require(parse("Temporary credit of Rs 4,999 reversed from your A/c XX0937 -HDFC Bank"))
        #expect(alert.direction == .debit)
        #expect(alert.isTakenBack)
        #expect(!alert.isRefund)
        #expect(!alert.isChargeback)
        let given = try #require(parse("Rs 4,999 credited to your A/c XX0937 as temporary credit for your dispute on AMAZON txn -HDFC Bank"))
        #expect(given.direction == .credit)
        #expect(!given.isTakenBack)
    }

    /// It cancels the first credit instead of logging a second refund.
    @Test func j7TakingBackCancelsTheTemporaryCredit() {
        let store = makeStore()
        store.logAlert("Rs 4,999 credited to your A/c XX0937 as temporary credit for your dispute on AMAZON txn -HDFC Bank",
                       via: .sms, sender: "VM-HDFCBK")
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.kind == .refund)
        let line = store.logAlert("Temporary credit of Rs 4,999 reversed from your A/c XX0937 -HDFC Bank", via: .sms, sender: "VM-HDFCBK")
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.kind == .transfer)
        #expect(store.spendEntries(monthsAgo: 0).isEmpty)
        #expect(line.contains("took it back"))
    }

    /// With no credit to undo, it waits in review.
    @Test func j7TakingBackWithNothingToUndoWaitsInReview() {
        let store = makeStore()
        store.logAlert("Temporary credit of Rs 4,999 reversed from your A/c XX0937 -HDFC Bank", via: .sms, sender: "VM-HDFCBK")
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.status == .review)
        #expect(store.txns.first?.kind == .expense)
        #expect(store.txns.first?.note.contains("temporary credit") == true)
    }

    // MARK: I20, I21. Short codes and words in a shop's name

    @Test(arguments: [
        "Rs 450 spent at CAFE MG RD on HDFC Bank Card XX1234",
        "Rs 450 spent at CAFE MG RD from A/c XX1234",
        "Rs 320 spent on Card XX1234 at SIP AND BITE CAFE",
        "Rs 1,200 paid to SWEEP N SHINE CLEANERS from A/c XX0937",
        "Rs 800 spent at MATURE SKIN CLINIC on Card XX1234",
        "Rs 650 spent on Card XX1234 at REDEEM GAMES",
        "Rs 900 spent on Card XX1234 at FD CAFE BANDRA",
        "Rs 240 spent at NSE ROAD TEA STALL on Card XX1234",
    ])
    func i20ShortCodesInAShopArentInvesting(_ sms: String) throws {
        let alert = try #require(parse(sms))
        #expect(alert.direction == .debit)
        #expect(!alert.isInvestment)
    }

    /// The café is spending that asks, not money saved without a look.
    @Test func i20CafeOnMGRoadIsSpending() {
        let store = makeStore()
        store.logAlert("Rs 450 spent at CAFE MG RD on HDFC Bank Card XX1234", via: .sms, sender: "VM-HDFCBK")
        #expect(store.txns.first?.notSpending == false)
        #expect(store.txns.first?.excludeReason != "Saved or invested")
    }

    @Test(arguments: [
        "SIP of Rs 5,000 in HDFC MF debited from A/c XX0937",
        "Rs 1,000 debited from A/c XX0937 towards BSE STAR MF",
        "Rs 2,000 debited from A/c XX0937 by NACH-BSE LIMITED",
        "Rs 25,000 credited to A/c XX0937: redemption of 120 units of XYZ Fund",
        "Rs 20,000 debited from A/c XX0937 and swept into FD XX5555",
        "Rs 1,05,000 credited to A/c XX0937 being maturity proceeds of your deposit",
        "Rs 3,000 debited from A/c XX0937 towards your RD",
    ])
    func i21InvestmentsNextToFundWordsStillCount(_ sms: String) throws {
        #expect(try #require(parse(sms)).isInvestment)
    }

    // MARK: K4. References of any shape

    @Test func k4ReferencesOfAnyShapeAreRead() {
        #expect(AlertPrint.reference(in: "NEFT of Rs 25,000 credited to beneficiary RAHUL. UTR HDFCN52024121712345678") == "HDFCN52024121712345678")
        #expect(AlertPrint.reference(in: "Rs 750 spent on Card XX1234 at CROMA. Approval code 482913") == "482913")
        #expect(AlertPrint.reference(in: "Rs 750 debited. Txn ID: AB12CD34") == "AB12CD34")
        #expect(AlertPrint.reference(in: "Info: UPI/P2M/433412345678/SWIGGY") == "433412345678")
        #expect(AlertPrint.reference(in: "UPI Ref No 433412345678") == "433412345678")
        #expect(AlertPrint.reference(in: "RRN 612345678901 at AMAZON") == "612345678901")
        // "For your reference" names none.
        #expect(AlertPrint.reference(in: "Rs 500 debited. Keep this for your reference") == nil)
    }

    /// Two messages with one UTR are one payment, whatever the reference looks like.
    @Test func k4SameUTRIsOnePayment() {
        let bank = AlertPrint("Rs 25,000 debited from A/c XX0937 for NEFT to RAHUL. UTR HDFCN52024121712345678")
        let other = AlertPrint("NEFT of Rs 25,000 credited to beneficiary RAHUL. UTR HDFCN52024121712345678")
        let next = AlertPrint("NEFT of Rs 25,000 credited to beneficiary RAHUL. UTR HDFCN52024121799999999")
        #expect(bank.samePayment(as: other, minutesApart: 300, namesFit: false))
        #expect(!bank.samePayment(as: next, minutesApart: 0, namesFit: true))
    }

    // MARK: K5. A 12-digit number that isn't a reference

    @Test func k5UnlabelledNumberIsNotAReference() {
        #expect(AlertPrint.reference(in: "Rs 1,499 debited from A/c XX0937 for BESCOM consumer no 123456789012") == nil)
        #expect(AlertPrint.reference(in: "Rs 5,000 paid towards loan a/c 123456789012") == nil)
    }

    /// Next month's payment, same amount and same consumer number, is a second payment.
    @Test func k5NextMonthsFixedPaymentIsLogged() {
        let store = makeStore()
        store.logAlert("Rs 1,499.00 debited from A/c XX0937 on \(day(31)) for BESCOM consumer no 123456789012. -HDFC Bank", via: .sms, sender: "VM-HDFCBK")
        store.logAlert("Rs 1,499.00 debited from A/c XX0937 on \(day()) for BESCOM consumer no 123456789012. -HDFC Bank", via: .sms, sender: "VM-HDFCBK")
        #expect(store.txns.count == 2)
    }

    /// A labelled reference settles it only within three days.
    @Test func k5ReferenceCountsOnlyWithinThreeDays() {
        let first = AlertPrint("Rs 1,499 debited from A/c XX0937. Ref 1234567")
        let reworded = AlertPrint("You paid Rs 1,499 from your HDFC account. Ref 1234567")
        #expect(first.samePayment(as: reworded, minutesApart: 2 * 1440, namesFit: false))
        #expect(!first.samePayment(as: reworded, minutesApart: 5 * 1440, namesFit: false))
    }

    // MARK: K6. NEFT in two steps

    @Test func k6InitiatedIsANotice() {
        #expect(parse("NEFT of Rs 25,000 to RAHUL SHARMA initiated from A/c XX0937. UTR HDFCN52024121712345678") == nil)
        #expect(parse("Your IMPS transaction of Rs 25,000 to RAHUL SHARMA has been initiated -HDFC Bank") == nil)
        // One that says the money left is the payment.
        #expect(parse("Rs 25,000 debited from A/c XX0937 for NEFT initiated to RAHUL SHARMA")?.direction == .debit)
    }

    /// The notice logs nothing; the beneficiary's SMS hours later is the payment, logged once.
    @Test func k6InitiatedThenCreditedToBeneficiaryLogsOnce() {
        let store = makeStore()
        store.logAlert("NEFT of Rs 25,000 to RAHUL SHARMA initiated from A/c XX0937 on \(day(1)) 10:15. -HDFC Bank", via: .sms, sender: "VM-HDFCBK")
        #expect(store.txns.isEmpty)
        store.logAlert("Rs 25,000 credited to beneficiary RAHUL SHARMA on \(day(1)) 15:40 by NEFT from A/c XX0937. -HDFC Bank", via: .sms, sender: "VM-HDFCBK")
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.kind == .expense)
    }

    /// A debit and the beneficiary's SMS hours apart are one payment: by UTR, or without one by the name.
    @Test(arguments: [" UTR HDFCN52024121712345678.", ""])
    func k6DebitThenCreditedToBeneficiaryLogsOnce(_ utr: String) {
        let store = makeStore()
        store.logAlert("Rs 25,000 debited from A/c XX0937 on \(day(1)) 10:15 for NEFT to RAHUL SHARMA.\(utr) -HDFC Bank", via: .sms, sender: "VM-HDFCBK")
        store.logAlert("Rs 25,000 credited to beneficiary RAHUL SHARMA on \(day(1)) 15:40 by NEFT from A/c XX0937.\(utr) -HDFC Bank", via: .sms, sender: "VM-HDFCBK")
        #expect(store.txns.count == 1)
    }
}
