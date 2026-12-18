import Foundation
import Testing
@testable import VeyaMoney

/// Plan choices that used to be saved and do nothing (S18 envelopes, S20 sinking funds).
@MainActor
struct PlanFollowThroughTests {
    private func envelopeStore(empty: EnvelopeEmpty, leftover: EnvelopeLeftover) -> AppStore {
        let store = AppStore()
        var s = PlanStyleSettings()
        s.envelopes = [.food: 5_000, .shopping: 3_000, .fun: 2_000]
        s.whenEmpty = empty
        s.leftover = leftover
        store.planner.styleSettings = s
        store.planner.style = .envelopes
        let buckets = [PlanBucket(id: "spending", name: "Spending", percent: 80), PlanBucket(id: "savings", name: "Savings", percent: 20, isSavings: true)]
        store.planner.plan = MoneyPlan(name: "Envelopes", buckets: buckets, mapping: Planner.defaultMapping(buckets))
        return store
    }

    @Test func leftoverRollsIntoNextMonthsEnvelope() {
        let store = envelopeStore(empty: .stop, leftover: .rollOver)
        let list = store.envelopes(spend: [.food: 1_000], lastMonth: [.food: 4_000, .shopping: 3_500])
        let food = list.first { $0.category == .food }
        #expect(food?.rolledOver == 1_000 && food?.limit == 6_000 && food?.left == 5_000)
        // Overspent last month: nothing rolls over (and nothing is taken off).
        #expect(list.first { $0.category == .shopping }?.limit == 3_000)
        #expect(list.first { $0.category == .fun }?.rolledOver == 2_000)
        // Starting fresh instead: no roll-over.
        let fresh = envelopeStore(empty: .stop, leftover: .toSavings).envelopes(spend: [:], lastMonth: [.food: 4_000])
        #expect(fresh.allSatisfy { $0.rolledOver == 0 })
    }

    @Test func anEmptyEnvelopeBorrowsFromTheFullest() {
        let store = envelopeStore(empty: .borrow, leftover: .toSavings)
        let list = store.envelopes(spend: [.fun: 3_500, .food: 1_000, .shopping: 2_500], lastMonth: [:])
        let fun = list.first { $0.category == .fun }
        let food = list.first { $0.category == .food }
        // Fun is ₹1,500 over; Food has the most left, so it lends it. The total stays the same.
        #expect(fun?.left == 0 && fun?.borrowedFrom == [.food])
        #expect(food?.limit == 3_500 && food?.lentTo == [.fun])
        #expect(list.reduce(0) { $0 + $1.limit } == 10_000)
        // "Stop me" doesn't move money.
        let stop = envelopeStore(empty: .stop, leftover: .toSavings).envelopes(spend: [.fun: 3_500], lastMonth: [:])
        #expect(stop.first { $0.category == .fun }?.left == -1_500)
    }

    @Test func aSinkingFundHasABalanceThatItsBillDrawsOn() {
        let store = AppStore()
        store.addBill(name: "Health insurance", amount: 12_000, due: 10, every: .yearly, from: store.monthIndex + 3)
        let billID = store.bills[0].id
        // Yearly bills are offered as funds already tied to them.
        let offered = store.fundsFromYearlyCosts
        #expect(offered.map(\.billID) == [billID])
        var fund = offered[0]
        fund.on = true
        store.planner.styleSettings.funds = [fund]
        let perMonth = store.fundPerMonth(fund)
        #expect(perMonth == 4_000)
        store.putAside(fund.id)
        store.putAside(fund.id)  // once a month
        #expect(store.planner.styleSettings.funds[0].saved == 4_000)
        #expect(store.savedThisMonth == 4_000)
        // What's left is spread over the months left.
        #expect(store.fundPerMonth(store.planner.styleSettings.funds[0]) == 2_667)
        // Paying the bill takes what the fund holds.
        store.markBillPaid(billID)
        #expect(store.planner.styleSettings.funds[0].saved == 0)
    }

    @Test func leftoverToSavingsCountsOnceAsSaved() {
        let store = envelopeStore(empty: .stop, leftover: .toSavings)
        store.txns = [Txn(id: "t", title: "Dinner", total: 4_000, share: 4_000, category: .food, source: "UPI", day: 3, minute: 600, monthsAgo: 1)]
        // Last month: food 1,000 left, shopping 3,000, fun 2,000.
        #expect(store.envelopeLeftoverLastMonth == 6_000)
        store.settleEnvelopeLeftover()
        store.settleEnvelopeLeftover()
        #expect(store.savedThisMonth == 6_000)
    }
}

/// Searching and filtering a group's expenses (R7).
@MainActor
struct GroupSearchTests {
    @Test func byNamePersonCategoryAndAmount() {
        let store = AppStore()
        store.people = ["p1": Person(id: "p1", name: "Rahul Mehta", initials: "RM", upi: ""),
                        "p2": Person(id: "p2", name: "Priya Shah", initials: "PS", upi: "")]
        let dinner = GroupExpense(id: "e1", groupID: "g", title: "Dinner at Toit", amount: 3_200, paidBy: "p1",
                                  splits: ["me": 1_600, "p1": 1_600], day: 3, category: .food, note: "birthday")
        let cab = GroupExpense(id: "e2", groupID: "g", title: "Cab", amount: 1_140, paidBy: "me", splits: ["me": 570, "p2": 570],
                               day: 4, category: .travel)
        let match = { (e: GroupExpense, q: String, p: String?, c: VeyaMoney.Category?) in store.groupExpenseMatches(e, query: q, person: p, category: c) }
        #expect(match(dinner, "toit", nil, nil) && !match(cab, "toit", nil, nil))
        #expect(match(dinner, "Birthday", nil, nil))
        #expect(match(dinner, "rahul", nil, nil) && !match(cab, "rahul", nil, nil))
        #expect(match(cab, "₹1,140", nil, nil) && match(cab, "570", nil, nil) && !match(dinner, "570", nil, nil))
        #expect(match(cab, "", "p2", nil) && !match(dinner, "", "p2", nil))
        #expect(match(dinner, "", nil, .food) && !match(cab, "", nil, .food))
        #expect(match(dinner, "dinner 3200", "p1", .food))
        #expect(match(cab, "", nil, nil))
    }
}

/// A group's history and recently deleted items, as the server sends them (R5, R6).
@MainActor
struct GroupHistoryTests {
    @Test func eventsReadAsLines() {
        let line = { (kind: String, payload: [String: Any]) in AppStore.eventLine(kind: kind, payload: payload, actor: "Sam", amount: { "₹\($0)" }) }
        #expect(line("expense.added", ["title": "Wi-Fi", "amount": 120_000]) == "Sam added Wi-Fi · ₹1200")
        #expect(line("expense.edited", ["title": "Wi-Fi", "amount": 150_000]) == "Sam edited Wi-Fi · ₹1500")
        #expect(line("expense.deleted", ["title": "Wi-Fi"]) == "Sam deleted Wi-Fi")
        #expect(line("expense.restored", ["title": "Wi-Fi"]) == "Sam brought back Wi-Fi")
        #expect(line("settlement.added", ["from": "Rahul", "to": "Priya", "amount": 50_000]) == "Sam recorded Rahul paying Priya · ₹500")
        #expect(line("member.joined", ["name": "Tara"]) == "Tara joined")
        #expect(line("something.new", [:]) == nil)
    }

    @Test func deletedItemsAreRead() {
        let items = SyncEngine.deletedItems([
            ["id": "e1", "title": "Wi-Fi", "amount": 120_000, "deletedAt": "2026-12-10T10:00:00.000Z"],
            ["id": "g1", "name": "Flat", "total": 900_000],
            ["title": "no id"],
        ])
        #expect(items.map(\.id) == ["e1", "g1"])
        #expect(items.map(\.title) == ["Wi-Fi", "Flat"])
        #expect(items.map(\.amount) == [1_200, 9_000])
        #expect(items[0].deletedAt != nil)
    }
}

/// A group expense that repeats every month (R4).
@MainActor
struct GroupRepeatTests {
    private func store(members: [String] = ["me", "p1"]) -> AppStore {
        let store = AppStore()
        store.groups["flat"] = FinGroup(id: "flat", name: "Flat", colorIndex: 0, members: members, tripMode: false, simplifyDebts: true, meta: "")
        var rent = GroupExpense(id: "rent", groupID: "flat", title: "Rent", amount: 30_000, paidBy: "me",
                                splits: ["me": 15_000, "p1": 15_000], day: 1, category: .bills, monthsAgo: 1)
        rent.repeatMonthly = true
        store.groupExpenses = [rent]
        return store
    }

    @Test func thisMonthsCopyIsAddedOnceWithTheSameSplit() {
        let s = store()
        s.runGroupRepeats()
        s.runGroupRepeats()
        let copies = s.groupExpenses.filter { $0.repeatOf == "rent" }
        #expect(copies.count == 1)
        #expect(copies.first?.id == AppStore.repeatID(of: "rent", month: DayCalendar.monthText(DayCalendar.anchor)))
        #expect(copies.first?.splits == ["me": 15_000, "p1": 15_000] && copies.first?.monthsAgo == 0 && copies.first?.day == 1)
        // Your share is on Home, like any group expense you paid.
        #expect(s.txns.first { $0.groupExpenseID == copies.first?.id }?.share == 15_000)
        // Another phone makes the same id, so the server keeps one.
        #expect(AppStore.repeatID(of: "rent", month: "2027-01") == AppStore.repeatID(of: "rent", month: "2027-01"))
        #expect(AppStore.repeatID(of: "rent", month: "2027-01") != AppStore.repeatID(of: "rent", month: "2027-02"))
        #expect(AppStore.repeatID(of: "rent", month: "2027-01").range(of: #"^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$"#, options: .regularExpression) != nil)
    }

    @Test func stopsWhenTurnedOffOrSomeoneLeft() {
        let off = store()
        off.setExpenseRepeats("rent", false)
        #expect(off.groupExpenses.count == 1)
        let left = store(members: ["me"])
        left.runGroupRepeats()
        #expect(left.groupExpenses.count == 1)
        // Turning it on from a copy turns on its template.
        let s = store()
        s.runGroupRepeats()
        let copy = s.groupExpenses.first { $0.repeatOf == "rent" }!
        s.setExpenseRepeats(copy.id, false)
        #expect(s.groupExpenses.first { $0.id == "rent" }?.repeatMonthly == nil)
    }
}

/// Moving over from Splitwise (R10).
@MainActor
struct SplitwiseImportTests {
    private let csv = """
    Date,Description,Category,Cost,Currency,Aarav Shah,Priya,Rohan
    2026-10-02,"Dinner, Toit",Dining out,900.00,INR,600.00,-300.00,-300.00
    2026-10-05,Cab,Taxi,301.00,INR,-100.33,200.67,-100.34
    2026-10-08,Hotel in Paris,Hotel,100.00,EUR,50.00,-50.00,0.00
    2026-10-09,Payment,Payment,300.00,INR,-300.00,0.00,300.00

    2026-12-17,Total balance, , ,INR,200.00,-100.00,-100.00
    """

    @Test func readsTheExport() throws {
        let export = try SplitwiseExport.parse(csv)
        #expect(export.names == ["Aarav Shah", "Priya", "Rohan"])
        #expect(export.rows.count == 3)
        #expect(export.skipped == 1)
        #expect(export.rows[0].title == "Dinner, Toit" && export.rows[0].nets == [600, -300, -300] && export.rows[0].cost == 900)
        // Rounded to rupees and still adding up to zero.
        #expect(export.rows[1].nets.reduce(0, +) == 0)
        #expect(export.rows[2].isPayment)
        #expect(throws: SplitwiseExport.Failure.notSplitwise) { try SplitwiseExport.parse("Name,Amount\nx,1") }
    }

    @Test func becomesAGroupWithTheSameBalances() throws {
        let export = try SplitwiseExport.parse(csv)
        let store = AppStore()
        store.people = ["me": store.me]
        let id = store.importSplitwise(export, me: 0, name: "Goa")
        let group = try #require(store.groups[id])
        #expect(group.members.count == 3)
        #expect(Set(group.members.dropFirst().map { store.name($0) }) == ["Priya", "Rohan"])
        let expenses = store.groupExpenses.filter { $0.groupID == id }
        #expect(expenses.count == 2)
        #expect(store.settlements.filter { $0.groupID == id }.count == 1)
        // The rows' balance in paise: you're owed ₹199.67, Priya owes ₹99.33 and Rohan ₹100.34. In whole rupees that
        // adds up to zero as ₹200, -₹99 and -₹101 (the rupee over goes to whoever was rounded furthest, SW6).
        let nets = store.nets(id)
        #expect(nets["me"] == 200)
        #expect(group.members.dropFirst().map { nets[$0] ?? 0 }.sorted() == [-101, -99])
        let dinner = try #require(expenses.first { $0.title == "Dinner, Toit" })
        #expect(dinner.category == .food && dinner.paidBy == "me" && dinner.splits.values.reduce(0, +) == dinner.amount)
        // History, not this month's spending.
        #expect(store.txns.isEmpty)
    }
}
