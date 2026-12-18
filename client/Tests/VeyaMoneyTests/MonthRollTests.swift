import Foundation
import Testing
@testable import VeyaMoney

/// What starts afresh when the month changes, and what stays.
@MainActor
struct MonthRollTests {
    private let rent = Bill(id: "b", name: "Rent", amount: 25_000, due: 5, paid: true, source: "Added by you", repeats: "Monthly", category: .bills)

    private func renews(_ text: String, passed: Int) -> String {
        MonthRoll.subscription(Subscription(id: "s", name: "Netflix", amount: 649, renews: text, groupID: nil), passed: passed).renews
    }
    /// "5 Dec" for a month counted back from this one.
    private func date(_ ago: Int) -> String { "5 \(Planner.monthNames[(DayCalendar.anchor - ago) % 12])" }

    @Test func aRecordSpeaksForOneMonth() {
        let stamped = MonthRoll.stamp(Wire.object(rent), entity: "bill")
        #expect((stamped as? JSON)?["forMonth"] as? String == DayCalendar.monthText(DayCalendar.anchor))
        #expect(MonthRoll.passed(stamped, savedIn: DayCalendar.anchor - 3) == 0)
        #expect(MonthRoll.passed(["forMonth": DayCalendar.monthText(DayCalendar.anchor - 1)], savedIn: nil) == 1)
        // Saved before `forMonth`: the month the server stored it. Not known, or ahead: this month.
        #expect(MonthRoll.passed(JSON(), savedIn: DayCalendar.anchor - 2) == 2)
        #expect(MonthRoll.passed(JSON(), savedIn: nil) == 0)
        #expect(MonthRoll.passed(JSON(), savedIn: DayCalendar.anchor + 1) == 0)
        // Payments have their own dates.
        #expect((MonthRoll.stamp(JSON(), entity: "txn") as? JSON)?["forMonth"] == nil)
    }

    @Test func billsAndEMIsAreUnpaidAgain() {
        #expect(MonthRoll.bill(rent, passed: 0).paid)
        #expect(!MonthRoll.bill(rent, passed: 1).paid)
        let bike = EMI(id: "e", name: "Bike", amount: 4_850, day: 15, monthsLeft: 3, paidThisMonth: true)
        #expect(MonthRoll.emi(bike, passed: 0).paidThisMonth)
        #expect(!MonthRoll.emi(bike, passed: 1).paidThisMonth)
        #expect(MonthRoll.emi(bike, passed: 1).monthsLeft == 3)
        let done = EMI(id: "e", name: "Phone", amount: 2_000, day: 15, monthsLeft: 0, paidThisMonth: true)
        #expect(MonthRoll.emi(done, passed: 1).paidThisMonth)
    }

    @Test func incomesSkipsAndSavingsStartOver() {
        let salary = Income(id: "i", name: "Salary", amount: 80_000, day: 1, receivedThisMonth: true)
        #expect(MonthRoll.income(salary, passed: 1)?.receivedThisMonth == false)
        var bonus = salary
        bonus.frequency = .once
        #expect(MonthRoll.income(bonus, passed: 0) == bonus)
        #expect(MonthRoll.income(bonus, passed: 1) == nil)
        let milk = Recurring(id: "r", title: "Milk", amount: 900, kind: .expense, category: .groceries, source: "Cash", day: 5, skipped: true)
        #expect(MonthRoll.recurring(milk, passed: 0).skipped)
        #expect(!MonthRoll.recurring(milk, passed: 1).skipped)
        let saved = SavingsEntry(id: "s", title: "Emergency fund", amount: 5_000, day: 2)
        #expect(MonthRoll.saving(saved, passed: 0) == saved)
        #expect(MonthRoll.saving(saved, passed: 1) == nil)
    }

    @Test func subscriptionsRenewThisMonth() {
        #expect(renews(date(1), passed: 1) == date(0))
        #expect(renews(date(3), passed: 3) == date(0))
        // Older versions never moved it on: two months old, in a record saved this month.
        #expect(renews(date(2), passed: 0) == date(0))
        #expect(renews(date(0), passed: 0) == date(0))
        // Already next month's.
        #expect(renews(date(-1), passed: 0) == date(-1))
        #expect(renews("soon", passed: 1) == "soon")
    }

    private func cash(_ id: String, _ total: Int, _ kind: TxnKind, ago: Int) -> Txn {
        Txn(id: id, title: id, total: total, share: total, category: .other, source: "Cash", day: 3, minute: 0, kind: kind, monthsAgo: ago)
    }

    @Test func cashCarriesOver() {
        let store = AppStore()
        store.txns = [cash("atm", 3_000, .atm, ago: 2), cash("tea", 500, .expense, ago: 2), cash("auto", 5_000, .expense, ago: 1), cash("gift", 200, .income, ago: 0)]
        #expect(store.cashCarriedOver(1_000, months: 0) == 1_000)
        // 1,000 + 3,000 − 500, and then more spent than there was: it stops at nothing.
        #expect(store.cashCarriedOver(1_000, months: 2) == 0)
        store.txns.removeAll { $0.id == "auto" }
        store.cashAtMonthStart = store.cashCarriedOver(1_000, months: 2)
        #expect(store.cashInHand == 3_700)
    }

    @Test func untickingOnlyTakesBackThisMonth() {
        let store = AppStore()
        store.bills = [rent]
        store.planner.emis = [EMI(id: "bike", name: "Bike", amount: 4_850, day: 15, monthsLeft: 3, paidThisMonth: true)]
        func paid(_ id: String, _ bill: String, ago: Int) -> Txn {
            Txn(id: id, title: id, total: 100, share: 100, category: .bills, source: "Manual", day: 5, minute: 0, billID: bill, monthsAgo: ago)
        }
        store.txns = [paid("rent-now", "b", ago: 0), paid("rent-before", "b", ago: 1), paid("bike-now", "emi-bike", ago: 0), paid("bike-before", "emi-bike", ago: 1)]
        store.toggleBillPaid("b")
        store.toggleEMIPaid("bike")
        #expect(store.txns.map(\.id) == ["rent-before", "bike-before"])
        #expect(store.planner.emis[0].monthsLeft == 4)
        store.deleteEMI("bike")
        #expect(store.txns.map(\.id) == ["rent-before", "bike-before"])
    }
}
