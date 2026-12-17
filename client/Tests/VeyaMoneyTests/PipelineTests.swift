import Foundation
import Testing
@testable import VeyaMoney

/// The whole path from a message to a Logger row: real-looking SMS text through `AppStore.logAlert` (and alert
/// emails and screenshots), with the reader, the account learning and the ledger all taking part. Named by the cases in
/// `checklist.md` (repo root) where one applies.
@MainActor
struct PipelineTests {
    // MARK: Helpers

    /// A store with nothing in it and no pushes.
    private func makeStore() -> AppStore {
        let store = AppStore()
        store.deletedAlerts = [:]
        store.settings.notifyReview = false
        store.settings.notifyIncome = false
        store.settings.notifyBudgets = false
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

    /// The 27th of last month, as banks write it, and its day.
    private func lastMonth() -> (text: String, day: Int) {
        let start = india.date(from: india.dateComponents([.year, .month], from: Date())) ?? Date()
        let date = india.date(byAdding: .day, value: -1, to: start) ?? start
        let parts = india.dateComponents([.year, .month], from: date)
        return (String(format: "27-%02d-%02d", parts.month ?? 1, (parts.year ?? 2000) % 100), 27)
    }

    private func own(_ store: AppStore, _ accounts: OwnAccount...) {
        store.accountDigits = OwnAccounts(accounts)
    }

    // MARK: Everyday alerts

    @Test func salary() throws {
        let store = makeStore()
        store.logAlert("Dear Customer, your A/c XX0937 is credited with INR 85,000.00 on \(day()) by NEFT-PIXEL LABS PVT LTD SALARY NOV. Avl Bal INR 1,02,340.00 -HDFC Bank", via: .sms)
        #expect(store.txns.count == 1)
        let row = try #require(store.txns.first)
        #expect(row.kind == .income)
        #expect(row.incomeType == .salary)
        #expect(row.status == .logged)
        #expect(row.source == "HDFC SMS")
        #expect(row.accountID == "hdfc-0937")
        #expect(store.moneyIn(monthsAgo: 0) == 85_000)
        #expect(store.balances["hdfc-0937"]?.amount == 102_340)
    }

    @Test func swiggyUPISpend() throws {
        let store = makeStore()
        store.logAlert("Rs.450.00 debited from A/c XX0937 on \(day()) to VPA swiggy@icici (UPI Ref No 433412345678). Avl Bal Rs 12,000.00 -HDFC Bank", via: .sms)
        let row = try #require(store.txns.first)
        #expect(store.txns.count == 1)
        #expect(row.kind == .expense)
        #expect(row.title == "Swiggy")
        #expect(row.category == .food)
        #expect(row.total == 450)
        // Counted as personal straight away, and still in To review (edge case P1).
        #expect(row.status == .logged)
        #expect(row.toReview == true)
        #expect(row.accountID == "hdfc-0937")
        #expect(store.totalSpend == 450)
        #expect(store.reviewTxns.count == 1)
    }

    @Test func j1SameSMSTwice() {
        let store = makeStore()
        let sms = "Rs.450.00 debited from A/c XX0937 on \(day()) to VPA swiggy@icici (UPI Ref No 433412345678). Avl Bal Rs 12,000.00 -HDFC Bank"
        store.logAlert(sms, via: .sms)
        store.logAlert(sms, via: .sms)
        store.logAlert(sms, via: .paste)
        #expect(store.txns.count == 1)
    }

    /// One card payment, told twice: the bank's SMS and its alert email (worded differently).
    @Test func j1SMSPlusEmailForOneCoffee() throws {
        let store = makeStore()
        store.logAlert("Rs 280.00 spent on HDFC Bank Credit Card XX1234 at STARBUCKS on \(day()). Avl Lmt: Rs 48,520", via: .sms)
        store.logAlert("Dear Customer, Thank you for using your HDFC Bank Credit Card ending 1234 for Rs 280.00 at STARBUCKS on \(day()).", via: .email)
        #expect(store.txns.count == 1)
        let row = try #require(store.txns.first)
        #expect(row.title == "Starbucks")
        #expect(row.accountID == "hdfc-1234")

        // The email first, then the SMS.
        let other = makeStore()
        other.logAlert("Dear Customer, Thank you for using your HDFC Bank Credit Card ending 1234 for Rs 310.00 at STARBUCKS on \(day()).", via: .email)
        other.logAlert("Rs 310.00 spent on HDFC Bank Credit Card XX1234 at STARBUCKS on \(day()). Avl Lmt: Rs 48,210", via: .sms)
        #expect(other.txns.count == 1)
    }

    @Test func j2TwoRealChais() {
        let store = makeStore()
        store.logAlert("Rs 30.00 debited from A/c XX0937 to VPA chaiwala@ybl on \(day()). UPI Ref 111122223333 -HDFC Bank", via: .sms)
        store.logAlert("Rs 30.00 debited from A/c XX0937 to VPA chaiwala@ybl on \(day()). UPI Ref 444455556666 -HDFC Bank", via: .sms)
        #expect(store.txns.count == 2)
        #expect(store.txns.allSatisfy { $0.total == 30 && $0.kind == .expense })
    }

    // MARK: Credit cards (H1, H2, J4, H10)

    @Test func cardSpendThenBillPaidFromSavings() throws {
        let store = makeStore()
        store.logAlert("Rs.1,200.00 spent on HDFC Bank Credit Card XX1234 at AMAZON on \(day(1)). Avl Lmt: Rs 48,800", via: .sms)
        store.logAlert("Rs 25,000.00 debited from A/c XX0937 towards HDFC Credit Card XX1234 bill payment on \(day()). Avl Bal Rs 40,210 -HDFC Bank", via: .sms)
        store.logAlert("Payment of Rs 25,000.00 received towards your HDFC Bank Credit Card XX1234 on \(day()). Thank you. Avl Lmt Rs 73,800", via: .sms)

        #expect(store.txns.count == 2)
        let spend = try #require(store.txns.first { $0.total == 1_200 })
        #expect(spend.kind == .expense && !spend.notSpending)
        #expect(spend.accountID == "hdfc-1234")
        let bill = try #require(store.txns.first { $0.total == 25_000 })
        #expect(bill.notSpending)
        #expect(bill.pairedHash != nil)
        #expect(!store.isCounted(bill))
        #expect(store.accountDigits.account(.hdfc, digits: "1234")?.kind == .creditCard)
        #expect(store.accountDigits.account(.hdfc, digits: "1234")?.card?.available == 73_800)
        #expect(store.balances["hdfc-0937"]?.amount == 40_210)
    }

    private let bankSide = "Rs 25,000.00 debited from A/c XX0937 towards HDFC Credit Card XX1234 bill payment. Avl Bal Rs 40,210 -HDFC Bank"
    private let cardSide = "Payment of Rs 25,000.00 received towards your HDFC Bank Credit Card XX1234. Thank you. Avl Lmt Rs 73,800"

    /// One row, not spending, however the two sides of a card bill arrive.
    private func expectOneBill(_ store: AppStore) {
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.pairedHash != nil)
        #expect(store.txns.allSatisfy { !store.isCounted($0) && $0.kind != .income })
        #expect(store.totalSpend == 0 && store.reviewSpend.amount == 0)
    }

    @Test func h2j4CardBillBankSideFirst() {
        let store = makeStore()
        store.logAlert(bankSide, via: .sms)
        store.logAlert(cardSide, via: .sms)
        expectOneBill(store)
    }

    @Test func h2j4CardBillCardSideFirst() {
        let store = makeStore()
        store.logAlert(cardSide, via: .sms)
        store.logAlert(bankSide, via: .sms)
        expectOneBill(store)
    }

    @Test func h2j4CardBillWithKnownAccounts() throws {
        for cardFirst in [false, true] {
            let store = makeStore()
            own(store, OwnAccount(bank: .hdfc, digits: "0937"), OwnAccount(bank: .hdfc, digits: "1234", kind: .creditCard))
            let bank = try #require(AlertParser.parse(bankSide, ownDigits: store.accountDigits))
            #expect(bank.isSelfTransfer || bank.isCardBill)
            let card = try #require(AlertParser.parse(cardSide, ownDigits: store.accountDigits))
            #expect(card.instrument == .creditCard)
            for sms in cardFirst ? [cardSide, bankSide] : [bankSide, cardSide] { store.logAlert(sms, via: .sms) }
            expectOneBill(store)
        }
    }

    /// The bank's side doesn't say "credit card", so it reads as money moving between two accounts of yours.
    @Test func h2j4CardBillThatReadsAsATransfer() {
        for cardFirst in [false, true] {
            let store = makeStore()
            own(store, OwnAccount(bank: .hdfc, digits: "0937"), OwnAccount(bank: .hdfc, digits: "1234", kind: .creditCard))
            let bank = "Rs 25,000.00 transferred from A/c XX0937 to Card XX1234 on \(day()). -HDFC Bank"
            for sms in cardFirst ? [cardSide, bank] : [bank, cardSide] { store.logAlert(sms, via: .sms) }
            expectOneBill(store)
        }
    }

    /// A card bill and a transfer between two banks of yours, the same amount the same day, stay two rows.
    @Test func j5TransferDoesNotPairWithACardBill() {
        let store = makeStore()
        own(store, OwnAccount(bank: .hdfc, digits: "0937"), OwnAccount(bank: .icici, digits: "4411"))
        store.logAlert(bankSide, via: .sms)
        store.logAlert("ICICI Bank Acct XX4411 credited with Rs 25,000.00 on \(day()) by IMPS from A/c XX0937. Avl Bal Rs 9,000", via: .sms)
        #expect(store.txns.count == 2)
    }

    @Test func h2CardSideOfAnUnknownCardIsACreditCard() throws {
        let alert = try #require(AlertParser.parse("We have received payment of Rs 25,000.00 on your HDFC Bank Card XX1234. Thank you."))
        #expect(alert.isCardBill)
        #expect(alert.instrument == .creditCard)
        // The bank's own debit stays the savings account's.
        let debit = try #require(AlertParser.parse(bankSide))
        #expect(debit.instrument != .creditCard)
    }

    @Test func h10StatementAndDueReminderTeachTheCard() {
        let store = makeStore()
        let statement = "Your HDFC Bank Credit Card XX1234 statement is generated. Total Amount Due Rs 12,345.00, Min Amt Due Rs 620.00. Credit Limit Rs 50,000. Pay by 20th of the month."
        #expect(AlertParser.parse(statement) == nil)
        // The Shortcuts action lets it through, though it isn't a payment.
        #expect(AlertParser.cardDues(in: statement) != nil)
        #expect(AlertParser.cardDues(in: "Rs.450.00 debited from A/c XX0937 to VPA swiggy@icici -HDFC Bank") == nil)
        store.logAlert(statement, via: .sms)
        #expect(store.txns.isEmpty)
        let card = store.accountDigits.account(.hdfc, digits: "1234")
        #expect(card?.kind == .creditCard)
        #expect(card?.card?.due == 12_345)
        #expect(card?.card?.minimumDue == 620)
        #expect(card?.card?.limit == 50_000)

        // A reminder for a card already known updates its dues, and still logs nothing.
        store.logAlert("Reminder: Total Amt Due Rs 9,999.00 and Min Amt Due Rs 500.00 on your HDFC Bank Credit Card XX1234 is due soon. Please pay now.", via: .sms)
        #expect(store.txns.isEmpty)
        #expect(store.accountDigits.account(.hdfc, digits: "1234")?.card?.due == 9_999)

        // An OTP naming a card teaches nothing.
        let other = makeStore()
        other.logAlert("123456 is your OTP for txn of Rs 2,500.00 at AMAZON on ICICI Bank Credit Card XX5566. Avl Lmt Rs 20,000. Do not share.", via: .sms)
        #expect(other.accountDigits.isEmpty && other.txns.isEmpty)
    }

    // MARK: Transfers and cash

    @Test func h15TransferBetweenTwoOfYourBanks() throws {
        let store = makeStore()
        own(store, OwnAccount(bank: .hdfc, digits: "0937"), OwnAccount(bank: .icici, digits: "4411"))
        store.logAlert("Rs 5,000.00 transferred from A/c XX0937 to A/c XX4411 via IMPS on \(day()). Avl Bal Rs 7,000 -HDFC Bank", via: .sms)
        store.logAlert("ICICI Bank Acct XX4411 credited with Rs 5,000.00 on \(day()) by IMPS from A/c XX0937. Avl Bal Rs 9,000", via: .sms)
        #expect(store.txns.count == 1)
        let row = try #require(store.txns.first)
        #expect(row.kind == .transfer)
        #expect(row.pairedHash != nil)
        #expect(store.totalSpend == 0 && store.moneyIn(monthsAgo: 0) == 0)
        #expect(store.balances["hdfc-0937"]?.amount == 7_000)
        #expect(store.balances["icici-4411"]?.amount == 9_000)
    }

    @Test func h19ATMThenCashNotDispensed() throws {
        let store = makeStore()
        store.logAlert("Rs 5,000.00 withdrawn at ATM from A/c XX0937 on \(day()). Avl Bal Rs 20,000 -HDFC Bank", via: .sms)
        #expect(store.txns.first?.kind == .atm)
        #expect(store.cashInHand == 5_000)
        store.logAlert("Rs 5,000.00 credited to your A/c XX0937 on \(day()) as ATM cash not dispensed reversal. Avl Bal Rs 25,000 -HDFC Bank", via: .sms)
        #expect(store.txns.count == 1)
        let row = try #require(store.txns.first)
        #expect(row.kind == .transfer)
        #expect(store.cashInHand == 0)
        #expect(store.moneyIn(monthsAgo: 0) == 0)
    }

    // MARK: Not payments

    @Test func dOTPPromoAndFailedLogNothing() {
        let store = makeStore()
        for sms in [
            "123456 is your OTP for txn of Rs 2,500.00 at AMAZON on HDFC Bank Card XX1234. Valid for 5 mins. Do not share it with anyone.",
            "Get flat Rs 500 cashback on your HDFC Credit Card! Shop now at www.hdfcbank.com/offers. T&C apply",
            "Your UPI transaction of Rs 450.00 to swiggy@icici has failed. Amount if debited will be reversed in 3-5 working days. -HDFC Bank",
        ] {
            #expect(store.logAlert(sms, via: .sms) == "Couldn't find a payment in that message.")
        }
        #expect(store.txns.isEmpty)
        #expect(store.accountDigits.isEmpty)
    }

    // MARK: Savings, refunds, dates

    @Test func h22SIPByNACH() throws {
        let store = makeStore()
        store.logAlert("Rs 5,000.00 debited from A/c XX0937 on \(day()) towards NACH-ZERODHA BROKING SIP. Avl Bal Rs 15,000 -HDFC Bank", via: .sms)
        let row = try #require(store.txns.first)
        #expect(store.txns.count == 1)
        #expect(row.notSpending)
        #expect(row.status == .logged)
        #expect(!store.isCounted(row))
        #expect(store.reviewSpend.amount == 0)
    }

    @Test func h6RefundTakesThePurchasesCategory() throws {
        let store = makeStore()
        store.logAlert("Rs 1,499.00 spent on HDFC Bank Debit Card XX5678 at MYNTRA on \(day(2)). Avl Bal Rs 12,000 -HDFC Bank", via: .sms)
        let purchase = try #require(store.txns.first)
        #expect(purchase.kind == .expense)
        store.logAlert("Refund of Rs 1,499.00 from MYNTRA credited to your A/c XX0937 on \(day()). Avl Bal Rs 13,499 -HDFC Bank", via: .sms)
        #expect(store.txns.count == 2)
        let refund = try #require(store.txns.first { $0.kind == .refund })
        #expect(refund.total == 1_499)
        #expect(refund.category == purchase.category)
        #expect(store.moneyIn(monthsAgo: 0) == 0)
    }

    @Test func i1LateAlertLandsInLastMonth() throws {
        let store = makeStore()
        let (date, dayOfMonth) = lastMonth()
        store.logAlert("Rs 640.00 debited from A/c XX0937 on \(date) to VPA zomato@hdfcbank. UPI Ref 998877. -HDFC Bank", via: .sms)
        let row = try #require(store.txns.first)
        #expect(row.monthsAgo == 1)
        #expect(row.day == dayOfMonth)
        #expect(store.reviewSpend.amount == 0)
    }

    // MARK: People

    @Test func h35GroupFriendPaysYouBack() throws {
        let store = makeStore()
        store.people["kabir"] = Person(id: "kabir", name: "Kabir Rao", initials: "KR", upi: "kabir.rao@okaxis, 9876543210@ybl")
        store.groups["goa"] = FinGroup(id: "goa", name: "Goa", colorIndex: 0, members: ["me", "kabir"], tripMode: false, simplifyDebts: true, meta: "")
        store.groupOrder = ["goa"]
        store.groupExpenses = [GroupExpense(id: "dinner", groupID: "goa", title: "Dinner", amount: 1_000, paidBy: "me",
                                            splits: ["me": 500, "kabir": 500], day: 1, category: .food)]
        #expect(store.debtsOwedToMe(by: "kabir").first?.amount == 500)

        // From his second UPI ID.
        let sms = "Rs 500.00 credited to your A/c XX0937 from VPA 9876543210@ybl on \(day()). UPI Ref 556677. -HDFC Bank"
        store.logAlert(sms, via: .sms)
        let row = try #require(store.txns.first)
        #expect(row.personID == "kabir")
        #expect(row.status == .review)
        store.markPaidBack(row.id, groupID: "goa", person: "kabir")
        #expect(store.debtsOwedToMe(by: "kabir").isEmpty)
        #expect(store.moneyIn(monthsAgo: 0) == 0)

        // The same SMS again doesn't log it a second time.
        let count = store.txns.count
        store.logAlert(sms, via: .sms)
        #expect(store.txns.count == count)
    }

    // MARK: Other banks, languages and currencies

    @Test func e2UnknownBank() throws {
        let store = makeStore()
        store.logAlert("Dear Customer, Rs 750.00 has been debited from your account XX7788 on \(day()) to VPA bigbasket@okicici. Avl Bal Rs 8,250.00 - Saraswat Co-op Bank", via: .sms)
        let row = try #require(store.txns.first)
        #expect(row.kind == .expense)
        #expect(row.total == 750)
        #expect(row.source == "Bank SMS")
        #expect(row.title == "Big Basket")
        #expect(row.accountID == "otherBank-7788")
        #expect(store.balances["otherBank-7788"]?.amount == 8_250)
    }

    @Test func c5HindiDebit() throws {
        let store = makeStore()
        store.logAlert("आपके खाते XX0937 से रु 450.00 डेबिट किए गए हैं। उपलब्ध शेष रु 12,000.00 -SBI", via: .sms)
        let row = try #require(store.txns.first)
        #expect(row.kind == .expense)
        #expect(row.total == 450)
        #expect(row.source == "SBI SMS")
        #expect(store.balances["sbi-0937"]?.amount == 12_000)
    }

    @Test func b8ForeignSpend() throws {
        let store = makeStore()
        store.logAlert("USD 12.99 spent on HDFC Bank Credit Card XX1234 at NETFLIX.COM on \(day()). Avl Lmt: Rs 47,000", via: .sms)
        let row = try #require(store.txns.first)
        #expect(row.status == .review)
        #expect(row.share == 0)
        #expect(row.note.contains("12.99"))
        #expect(store.totalSpend == 0)

        // With the rupee amount given, that's what counts.
        let other = makeStore()
        other.logAlert("INR 1,105.32 (USD 12.99) spent on HDFC Bank Credit Card XX1234 at NETFLIX.COM on \(day()). Avl Lmt: Rs 47,000", via: .sms)
        #expect(other.txns.first?.total == 1_105)
        #expect(other.txns.first?.note.contains("12.99") == true)
    }

    @Test func l1ScreenshotThenItsSMS() {
        let store = makeStore()
        store.logScreenshot(lines: ["Paid to", "Swiggy", "₹450", "swiggy@icici", "UPI transaction ID", "433412345678", "From: HDFC Bank 0937"])
        store.logAlert("Rs.450.00 debited from A/c XX0937 on \(day()) to VPA swiggy@icici (UPI Ref No 433412345678). Avl Bal Rs 12,000.00 -HDFC Bank", via: .sms)
        #expect(store.txns.count == 1)
    }

    // MARK: E12, G12. Several UPI IDs

    @Test func e12SeveralOwnUPIIDs() throws {
        let mine = "me@okhdfc, me.work@ybl"
        let out = try #require(AlertParser.parse("Rs 2,000.00 debited from A/c XX0937 to VPA me.work@ybl on \(day()). UPI Ref 1111. -HDFC Bank", ownUPI: mine))
        #expect(out.isSelfTransfer)
        let into = try #require(AlertParser.parse("Rs 2,000.00 credited to A/c XX4411 from VPA me@okhdfc on \(day()). -ICICI Bank", ownUPI: "me@okhdfc me.work@ybl"))
        #expect(into.isSelfTransfer)
        // Your own UPI ID named as the payer, with a shop on the other side, isn't a transfer.
        let shop = try #require(AlertParser.parse("Your VPA me@okhdfc debited Rs 450.00 to swiggy@icici on \(day()). -HDFC Bank", ownUPI: mine))
        #expect(!shop.isSelfTransfer)

        let store = makeStore()
        store.settings.upi = mine
        store.logAlert("Rs 2,000.00 debited from A/c XX0937 to VPA me.work@ybl on \(day()). UPI Ref 1111. -HDFC Bank", via: .sms)
        #expect(store.txns.first?.kind == .transfer)
        #expect(store.reviewSpend.amount == 0)
    }

    @Test func e12PaymentLinksUseTheFirstID() {
        #expect(Ledger.mainUPI("me@okhdfc, me.work@ybl") == "me@okhdfc")
        #expect(Ledger.mainUPI(" me@okhdfc ") == "me@okhdfc")
        #expect(Ledger.mainUPI("") == "")
        let store = makeStore()
        store.settings.upi = "me@okhdfc me.work@ybl"
        store.people["kabir"] = Person(id: "kabir", name: "Kabir Rao", initials: "KR", upi: "kabir@okaxis;kabir2@ybl")
        #expect(store.upi("me") == "me@okhdfc")
        #expect(store.upi("kabir") == "kabir@okaxis")
        // The server keeps one: the list survives a load while it holds that one.
        #expect(SyncEngine.upiList(saved: "me@okhdfc, me.work@ybl", server: "me@okhdfc") == "me@okhdfc, me.work@ybl")
        #expect(SyncEngine.upiList(saved: "me@okhdfc, me.work@ybl", server: "new@oksbi") == "new@oksbi")
        #expect(SyncEngine.upiList(saved: "me@okhdfc", server: nil) == "")
    }

    @Test func g12FriendWithSeveralUPIIDs() {
        let store = makeStore()
        store.people["rs"] = Person(id: "rs", name: "Rahul Sharma", initials: "RS", upi: "rahul.s@okhdfc rsharma@ybl")
        store.people["rv"] = Person(id: "rv", name: "Rahul Verma", initials: "RV", upi: "rahulv@okicici")
        store.logAlert("Rs 800.00 credited to your A/c XX0937 from VPA rsharma@ybl on \(day()). UPI Ref 4545. -HDFC Bank", via: .sms)
        #expect(store.txns.first?.personID == "rs")
    }

    // MARK: E11. One account or card switched off

    @Test func e11AddOnCardSwitchedOff() throws {
        let store = makeStore()
        store.logAlert("Rs 2,000.00 spent on HDFC Bank Credit Card XX9001 at SHOPPERS STOP on \(day()). Avl Lmt: Rs 30,000", via: .sms)
        store.logAlert("Rs 500.00 spent on HDFC Bank Credit Card XX1234 at CROMA on \(day()). Avl Lmt: Rs 48,000", via: .sms)
        for i in store.txns.indices { store.txns[i].status = .logged }
        // A row from before accounts were recorded.
        var old = store.txns[0]
        old = Txn(id: "old", title: "Old", total: 100, share: 100, category: .other, source: "HDFC SMS", day: old.day, minute: 0)
        store.txns.append(old)
        #expect(store.txns.first { $0.total == 2_000 }?.accountID == "hdfc-9001")
        #expect(store.totalSpend == 2_600)

        store.setAccountCounted("hdfc-9001", false)
        #expect(store.totalSpend == 600)
        #expect(store.accountRows.first { $0.id == "hdfc-9001" }?.counted == false)
        #expect(store.accountRows.first { $0.id == "hdfc-1234" }?.counted == true)
        // The bank's switch still covers every HDFC row.
        store.accountIncluded[.hdfc] = false
        #expect(store.totalSpend == 0)
        store.accountIncluded[.hdfc] = true
        store.setAccountCounted("hdfc-9001", true)
        #expect(store.totalSpend == 2_600)

        // The row's account and the switch travel with the synced records; older rows read without one.
        store.setAccountCounted("hdfc-9001", false)
        let row = try #require(store.txns.first { $0.total == 2_000 })
        #expect(try Wire.decode(Txn.self, from: Wire.object(row)).accountID == "hdfc-9001")
        var bare = Wire.object(row) as? [String: Any] ?? [:]
        bare["accountID"] = nil
        #expect(try Wire.decode(Txn.self, from: bare).accountID == nil)
        var extras = SettingsExtras()
        extras.setAccounts(store.accountDigits, balances: store.balances, included: store.accountIncluded)
        let round = try Wire.decode(SettingsExtras.self, from: Wire.object(extras))
        #expect(round.accounts.account(id: "hdfc-9001")?.excluded == true)
        #expect(round.accounts.account(id: "hdfc-1234")?.excluded == nil)
    }

    @Test func e11AccountLearntBeforeItsBankKeepsItsRows() {
        let store = makeStore()
        store.accountDigits = OwnAccounts([OwnAccount(bank: .hdfc, digits: "7788")])
        var row = Txn(id: "r", title: "Shop", total: 300, share: 300, category: .other, source: "Bank SMS", day: store.today, minute: 0)
        row.accountID = "otherBank-7788"
        store.txns = [row]
        store.setAccountCounted("hdfc-7788", false)
        #expect(!store.accountCounts(row))
    }

    // MARK: J11. Deleted alerts across iPhones

    @Test func j11DeletedAlertsSync() throws {
        let sms = "Rs 749.00 spent on HDFC Bank Debit Card XX5678 at MYNTRA on \(day()). Avl Bal Rs 9,000 -HDFC Bank"
        let phone = makeStore()
        phone.logAlert(sms, via: .sms)
        phone.deleteTxn(phone.txns[0].id)
        #expect(phone.deletedAlerts.count == 1)

        // Saved with the settings, read on another iPhone.
        var extras = SettingsExtras()
        extras.deletedAlerts = phone.deletedAlerts
        let synced = try Wire.decode(SettingsExtras.self, from: Wire.object(extras))
        let other = makeStore()
        other.keepDeletedAlerts(other.deletedAlerts.merging(synced.deletedAlerts ?? [:]) { max($0, $1) })
        other.logAlert(sms, via: .sms)
        #expect(other.txns.isEmpty)

        // Settings saved before the list existed still read.
        let old = try Wire.decode(SettingsExtras.self, from: ["cashAtMonthStart": 0, "reminded": [String]()])
        #expect(old.deletedAlerts == nil)

        // Kept to the latest 500, none older than 120 days.
        let now = Date()
        var many: [String: Date] = [:]
        for i in 0..<600 { many["h\(i)"] = now.addingTimeInterval(-Double(i) * 60) }
        many["ancient"] = now.addingTimeInterval(-121 * 86_400)
        let capped = AppStore.capped(many, now: now)
        #expect(capped.count == 500)
        #expect(capped["h0"] != nil && capped["h499"] != nil && capped["h500"] == nil && capped["ancient"] == nil)

        // What an older version kept on the iPhone (a plain list) still reads.
        UserDefaults.standard.set(["abc", "def"], forKey: AppStore.deletedAlertsKey)
        #expect(Set(AppStore.savedDeletedAlerts().keys) == ["abc", "def"])
        UserDefaults.standard.removeObject(forKey: AppStore.deletedAlertsKey)
    }

    // MARK: Cases the other suites don't name

    @Test func a10SMSAndEmailForOneAlert() {
        let store = makeStore()
        store.logAlert("Rs.1,299.00 debited from A/c XX0937 on \(day()) to VPA myntra@icici. Avl Bal Rs 9,000.00 -HDFC Bank", via: .sms)
        store.logAlert("Dear Customer, Rs.1299.00 has been debited from account **0937 to VPA myntra@icici on \(day()). HDFC Bank", via: .email)
        #expect(store.txns.count == 1)
    }

    @Test func a13SourceSwitchedOff() {
        let store = makeStore()
        store.settings.smsCapture = false
        let reply = store.logAlert("Rs.450.00 debited from A/c XX0937 on \(day()) to VPA swiggy@icici. -HDFC Bank", via: .sms)
        #expect(store.txns.isEmpty)
        #expect(reply.contains("turned off"))
    }

    @Test func h21CardlessAndUPICashWithdrawal() throws {
        let store = makeStore()
        store.logAlert("Rs 2,000.00 withdrawn from A/c XX0937 on \(day()) via UPI cash withdrawal (ICCW) at ATM ID S1BW000123. Avl Bal Rs 18,000.00 -HDFC Bank", via: .sms)
        let row = try #require(store.txns.first)
        #expect(row.kind == .atm)
        #expect(row.total == 2_000)
        store.logAlert("Cardless cash withdrawal of Rs.1,000 from A/c XX4821 on \(day()). -SBI", via: .sms)
        #expect(store.txns.first?.kind == .atm)
        #expect(store.txns.first?.total == 1_000)
    }

    @Test func h29SalaryWithoutTheWordIsRememberedAfterReview() throws {
        let store = makeStore()
        store.planner.incomes = [Income(id: "pay", name: "Salary", amount: 80_000, day: 1)]
        store.logAlert("Your A/c XX0937 is credited with Rs 80,000.00 on \(day(35)) by NEFT from PIXEL LABS PVT LTD. -HDFC Bank", via: .sms)
        let first = try #require(store.txns.first)
        // The first time, a plain credit waits in Review; confirming it as income remembers the sender.
        if first.status == .review { store.convert(first.id, to: .income) }
        #expect(store.planner.incomes[0].sender?.contains("PIXEL LABS") == true)
    }
}
