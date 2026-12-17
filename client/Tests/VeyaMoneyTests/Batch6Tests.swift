import Foundation
import Testing
@testable import VeyaMoney

/// Review and learning (`docs/edge-cases.md`, rows P1, P2, J2, H3, H4, H5, H6, P7, P8, S15): payments count as
/// soon as they're logged, what review teaches survives a reload, payees the SMS doesn't name are named once,
/// and budget warnings fire when a review answer moves a category.
@MainActor
struct Batch6Tests {
    // MARK: Helpers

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

    /// Today as banks write it ("17-12-26").
    private func today() -> String {
        let parts = india.dateComponents([.year, .month, .day], from: Date())
        return String(format: "%02d-%02d-%02d", parts.day ?? 1, parts.month ?? 1, (parts.year ?? 2000) % 100)
    }

    /// What a reload leaves of every row: the SMS text stays on the phone that read it, and each row goes to the
    /// server and back (money in paise there).
    private func reload(_ store: AppStore) throws {
        store.txns = try store.txns.map { t in
            var copy = t
            copy.rawHash = t.rawText.map(Txn.alertHash) ?? t.rawHash
            copy.rawText = nil
            return try Wire.decode(Txn.self, from: Paise.fromServer(Paise.toServer(Wire.object(copy))))
        }
        store.rules = try store.rules.map { try Wire.decode(Rule.self, from: Paise.fromServer(Paise.toServer(Wire.object($0)))) }
    }

    private func budgetKey(_ category: VeyaMoney.Category, _ level: String) -> String {
        "budget-alert-\(DayCalendar.monthText(DayCalendar.anchor))-\(category.rawValue)-\(level)"
    }

    private func resetBudgetAlerts(_ category: VeyaMoney.Category) {
        for level in ["80", "over"] { UserDefaults.standard.removeObject(forKey: budgetKey(category, level)) }
    }

    // MARK: P1. Counted as soon as it's logged

    @Test func p1PlainPaymentCountsAsSoonAsItIsLogged() throws {
        let store = makeStore()
        store.logAlert("Rs.450.00 debited from A/c XX0937 on \(today()) to VPA swiggy@icici (UPI Ref No 433412345678). -HDFC Bank", via: .sms)
        let row = try #require(store.txns.first)
        #expect(row.status == .logged)
        #expect(row.toReview == true)
        // In the month's total and its category straight away, and still in To review.
        #expect(store.totalSpend == 450)
        #expect(store.spendByCategory(monthsAgo: 0)[.food] == 450)
        #expect(store.reviewTxns.map(\.id) == [row.id])
        #expect(store.reviewSpend.amount == 0)
        #expect(store.loggedTxns(monthsAgo: 0).map(\.id) == [row.id])

        // Keeping it only takes it out of To review.
        store.keepPersonal(row.id, quiet: true)
        #expect(store.reviewTxns.isEmpty)
        #expect(store.totalSpend == 450)
    }

    @Test func p1ReviewStillChangesIt() throws {
        let store = makeStore()
        store.logAlert("Rs.450.00 debited from A/c XX0937 on \(today()) to VPA swiggy@icici (UPI Ref No 433412345678). -HDFC Bank", via: .sms)
        store.logAlert("Rs.1,200.00 debited from A/c XX0937 on \(today()) to VPA zomato@hdfcbank (UPI Ref No 433412345679). -HDFC Bank", via: .sms)
        #expect(store.totalSpend == 1_650)
        let swiggy = try #require(store.txns.first { $0.title == "Swiggy" })
        let zomato = try #require(store.txns.first { $0.title == "Zomato" })
        store.convert(swiggy.id, to: .transfer)
        #expect(store.totalSpend == 1_200)
        store.ignoreReview(zomato.id)
        #expect(store.totalSpend == 0)
        #expect(store.reviewTxns.isEmpty)
    }

    @Test func p1MoneyInStillWaits() throws {
        let store = makeStore()
        store.logAlert("Rs 2,000.00 credited to your A/c XX0937 from VPA rahul.k@okhdfc on \(today()). UPI Ref 556677. -HDFC Bank", via: .sms)
        let row = try #require(store.txns.first)
        #expect(row.status == .review)
        #expect(store.moneyIn(monthsAgo: 0) == 0)
    }

    // MARK: P2. What review learns, after a reload

    @Test func p2ParsedPartsAreKeptOnTheRowAndSync() throws {
        let store = makeStore()
        store.logAlert("Rs.450.00 debited from A/c XX0937 on \(today()) to VPA swiggy@icici (UPI Ref No 433412345678). -HDFC Bank", via: .sms)
        try reload(store)
        let row = try #require(store.txns.first)
        #expect(row.rawText == nil)
        #expect(row.counterparty == "swiggy@icici")
        #expect(row.digits == "0937")
        #expect(row.reference == "433412345678")
        #expect(store.savedParts(of: row) == "To swiggy@icici · A/c ••0937 · Ref 433412345678")
        // The SMS text itself never goes in the record.
        let record = try #require(Wire.object(row) as? [String: Any])
        #expect(record["rawText"] == nil)
    }

    @Test func p2CategoryForANamelessPaymentIsLearntAfterAReload() throws {
        let store = makeStore()
        let alert = { (amount: Int, raw: String) -> ParsedAlert in
            var a = ParsedAlert(direction: .debit, amount: amount, name: "Payment", raw: raw)
            a.counterparty = "kirana.shop@ybl"
            return a
        }
        store.ingest(alert(300, "Rs 300 debited from A/c XX0937 to kirana.shop@ybl. Ref 1"), source: "HDFC SMS")
        try reload(store)
        store.setCategory(store.txns[0].id, .groceries)
        store.ingest(alert(180, "Rs 180 debited from A/c XX0937 to kirana.shop@ybl. Ref 2"), source: "HDFC SMS")
        #expect(store.txns.first?.category == .groceries)
    }

    @Test func p2ReferenceIsRead() {
        #expect(AlertParser.reference(in: "Rs 450 debited from A/c XX1234. Ref 4321") == "4321")
        #expect(AlertParser.reference(in: "UPI Ref No 433412345678. Avl Bal Rs 12,000") == "433412345678")
        #expect(AlertParser.reference(in: "NEFT credit. UTR: HDFCN52026121712345") == "HDFCN52026121712345")
        #expect(AlertParser.reference(in: "Rs 450 debited. Avl bal Rs 1,200") == nil)
    }

    // MARK: J2. A salary's sender, learnt from review after a reload

    @Test func j2ConfirmedIncomeTeachesItsSenderAfterAReload() throws {
        let store = makeStore()
        store.planner.incomes = [Income(id: "pay", name: "Salary", amount: 85_000, day: 1)]
        store.logAlert("Rs 85,000.00 credited to your A/c XX0937 from PIXEL LABS PVT LTD on \(today()). Ref 99887766 -HDFC Bank", via: .sms)
        let first = try #require(store.txns.first)
        #expect(first.status == .review)
        try reload(store)
        store.convert(first.id, to: .income)
        #expect(store.planner.incomes[0].sender == "PIXEL LABS PVT LTD")

        // Next month's logs itself.
        store.planner.incomes[0].receivedThisMonth = false
        store.logAlert("Rs 85,200.00 credited to your A/c XX0937 from PIXEL LABS PVT LTD on \(today()). Ref 99887799 -HDFC Bank", via: .sms)
        let second = try #require(store.txns.first)
        #expect(second.id != first.id)
        #expect(second.status == .logged)
        #expect(second.kind == .income)
    }

    // MARK: H3, H4, H6. Naming a payee once

    @Test func h3OpaqueUPIIDIsNamedOnce() throws {
        let store = makeStore()
        store.logAlert("Rs.120.00 debited from A/c XX0937 on \(today()) to VPA q81234567@ybl (UPI Ref No 512345678901). -HDFC Bank", via: .sms)
        let first = try #require(store.txns.first)
        #expect(store.canNamePayee(first))
        try reload(store)
        store.namePayee(first.id, as: "Sharma Kirana")
        #expect(store.txn(first.id)?.title == "Sharma Kirana")
        store.setCategory(first.id, .groceries)

        store.logAlert("Rs.85.00 debited from A/c XX0937 on \(today()) to VPA q81234567@ybl (UPI Ref No 512345678902). -HDFC Bank", via: .sms)
        let next = try #require(store.txns.first)
        #expect(next.id != first.id)
        #expect(next.title == "Sharma Kirana")
        #expect(next.category == .groceries)

        // A named UPI ID isn't asked about.
        store.logAlert("Rs.450.00 debited from A/c XX0937 on \(today()) to VPA swiggy@icici (UPI Ref No 433412345678). -HDFC Bank", via: .sms)
        #expect(store.txns.first.map(store.canNamePayee) == false)
    }

    @Test func h4NamelessDebitIsNamedOnceAndMatchedByAccountAmountAndDay() throws {
        let store = makeStore()
        store.logAlert("Rs 450.00 debited from A/c XX1234 on \(today()). Ref 4321 -SBI", via: .sms)
        let first = try #require(store.txns.first)
        #expect(first.title == "Payment")
        #expect(store.canNamePayee(first))
        try reload(store)
        store.namePayee(first.id, as: "House help")
        #expect(store.rules.first?.match == "₹450 from ••1234")

        store.logAlert("Rs 450.00 debited from A/c XX1234 on \(today()). Ref 4399 -SBI", via: .sms)
        #expect(store.txns.first?.title == "House help")
        // Another amount, or another account, isn't the same payee.
        store.logAlert("Rs 700.00 debited from A/c XX1234 on \(today()). Ref 4400 -SBI", via: .sms)
        #expect(store.txns.first?.title == "Payment")
        store.logAlert("Rs 450.00 debited from A/c XX5678 on \(today()). Ref 4401 -SBI", via: .sms)
        #expect(store.txns.first?.title == "Payment")
    }

    @Test func h4DayOfTheMonthIsMatchedWithinAFewDays() throws {
        let rule = PayeeKey.nameless(digits: "1234", amount: 450, day: 5).rule(id: "r", name: "House help", category: .bills)
        #expect(PayeeKey.nameless(digits: "1234", amount: 450, day: 7).fits(rule))
        #expect(!PayeeKey.nameless(digits: "1234", amount: 450, day: 12).fits(rule))
        let monthEnd = PayeeKey.nameless(digits: "1234", amount: 450, day: 30).rule(id: "r2", name: "Rent", category: .bills)
        #expect(PayeeKey.nameless(digits: "1234", amount: 450, day: 1).fits(monthEnd))
    }

    @Test func h6GatewayOnlyIsNamedOnceAndRememberedByAmount() throws {
        let store = makeStore()
        store.logAlert("Rs 499.00 spent on HDFC Bank Card XX1234 at RAZORPAY SOFTWARE on \(today()). Avl Lmt Rs 50,000", via: .sms)
        let first = try #require(store.txns.first)
        #expect(first.title == "Razorpay")
        #expect(store.canNamePayee(first))
        try reload(store)
        store.namePayee(first.id, as: "Cult Fit")
        store.setCategory(first.id, .health)

        store.logAlert("Rs 499.00 spent on HDFC Bank Card XX1234 at RAZORPAY SOFTWARE on \(today()). Ref 2. Avl Lmt Rs 49,501", via: .sms)
        #expect(store.txns.first?.title == "Cult Fit")
        #expect(store.txns.first?.category == .health)
        store.logAlert("Rs 999.00 spent on HDFC Bank Card XX1234 at RAZORPAY SOFTWARE on \(today()). Avl Lmt Rs 48,502", via: .sms)
        #expect(store.txns.first?.title == "Razorpay")
    }

    // MARK: H5. Your own UPI ID written first

    @Test func h5OwnUPIIDIsNeverThePayee() throws {
        let sms = "Rs 250.00 debited from A/c XX0937 on \(today()). UPI txn from sid.g@okaxis to chaipoint@ybl. -HDFC Bank"
        let alert = try #require(AlertParser.parse(sms, ownUPI: "sid.g@okaxis"))
        #expect(alert.counterparty == "chaipoint@ybl")
        #expect(!alert.isSelfTransfer)
        #expect(!alert.name.lowercased().contains("sid"))

        let store = makeStore()
        store.settings.upi = "sid.g@okaxis"
        store.logAlert(sms, via: .sms)
        #expect(store.txns.first?.counterparty == "chaipoint@ybl")
    }

    // MARK: P7. Clearing the inbox can be undone

    @Test func p7ClearingTheInboxKeepsWhatCountsAndCanBeUndone() async throws {
        let store = makeStore()
        store.logAlert("Rs.450.00 debited from A/c XX0937 on \(today()) to VPA swiggy@icici (UPI Ref No 433412345678). -HDFC Bank", via: .sms)
        store.logAlert("Rs 2,000.00 credited to your A/c XX0937 from VPA rahul.k@okhdfc on \(today()). UPI Ref 556677. -HDFC Bank", via: .sms)
        let payment = try #require(store.txns.first { $0.kind == .expense })
        let credit = try #require(store.txns.first { $0.kind == .income })
        #expect(store.reviewTxns.count == 2)

        store.clearReviewInbox()
        #expect(store.reviewTxns.isEmpty)
        // The counted payment stays; the credit waiting for an answer goes, and won't come back from its SMS.
        #expect(store.txn(payment.id)?.status == .logged)
        #expect(store.totalSpend == 450)
        #expect(store.txn(credit.id) == nil)
        #expect(!store.deletedAlerts.isEmpty)

        let undo = try #require(Toasts.shared.queue.first { $0.id == "inbox-cleared" }?.perform)
        try await undo()
        #expect(store.reviewTxns.count == 2)
        #expect(store.txn(credit.id)?.status == .review)
        #expect(store.deletedAlerts.isEmpty)
        Toasts.shared.remove("inbox-cleared")
    }

    // MARK: P8. Reviewed late

    @Test func p8SettleUpIsDatedWhenTheMoneyMoved() throws {
        let store = makeStore()
        store.people["kabir"] = Person(id: "kabir", name: "Kabir Rao", initials: "KR", upi: "kabir@okicici")
        store.groups["goa"] = FinGroup(id: "goa", name: "Goa", colorIndex: 0, members: ["me", "kabir"], tripMode: false, simplifyDebts: true, meta: "")
        store.groupOrder = ["goa"]
        store.groupExpenses = [GroupExpense(id: "dinner", groupID: "goa", title: "Dinner", amount: 1_000, paidBy: "me",
                                            splits: ["me": 500, "kabir": 500], day: 1, category: .food)]
        var paid = Txn(id: "in", title: "Kabir Rao", total: 500, share: 0, category: .other, source: "HDFC SMS", day: 3, minute: 600,
                       status: .review, kind: .income, personID: "kabir", monthsAgo: 1)
        paid.rawHash = "abc"
        store.txns = [paid]
        store.markPaidBack("in", groupID: "goa", person: "kabir")
        let settlement = try #require(store.settlements.first)
        #expect(settlement.day == 3)
        #expect(settlement.monthsAgo == 1)
        let row = try #require(store.txns.first { $0.settlementID == settlement.id })
        #expect(row.day == 3 && row.monthsAgo == 1 && row.minute == 600)
    }

    // MARK: S15. Budget warnings when a category's total changes

    @Test func s15KeepingARowFromReviewChecksTheBudget() {
        let store = makeStore()
        store.settings.notifyBudgets = true
        store.budgets[.health] = 1_000
        resetBudgetAlerts(.health)
        store.txns = [Txn(id: "r", title: "Apollo Pharmacy", total: 900, share: 900, category: .health, source: "HDFC SMS",
                          day: 1, minute: 600, status: .review)]
        store.keepPersonal("r", quiet: true)
        #expect(UserDefaults.standard.bool(forKey: budgetKey(.health, "80")))
        resetBudgetAlerts(.health)
    }

    @Test func s15ChangingACategoryChecksTheBudget() {
        let store = makeStore()
        store.settings.notifyBudgets = true
        store.budgets[.gifts] = 1_000
        resetBudgetAlerts(.gifts)
        store.txns = [Txn(id: "r", title: "Archies", total: 1_200, share: 1_200, category: .other, source: "Card", day: 1, minute: 600)]
        store.setCategory("r", .gifts)
        #expect(UserDefaults.standard.bool(forKey: budgetKey(.gifts, "over")))
        resetBudgetAlerts(.gifts)
    }
}
