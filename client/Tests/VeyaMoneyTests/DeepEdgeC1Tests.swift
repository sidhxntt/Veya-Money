import Foundation
import Testing
@testable import VeyaMoney

/// Group expenses and settle-ups from "Veya Money: deeper edge cases" (GE1 to GE15, RP3). Each test names its row.
@MainActor
struct DeepEdgeC1Tests {
    private func makeStore(members: [String] = ["me", "asha", "bilal"]) -> AppStore {
        let store = AppStore()
        store.deletedAlerts = [:]
        store.settings.notifyBudgets = false
        for id in members where id != "me" { store.people[id] = Person(id: id, name: id.capitalized, initials: "X", upi: "") }
        store.groups["flat"] = FinGroup(id: "flat", name: "Flat", colorIndex: 0, members: members, tripMode: false, simplifyDebts: false, meta: "")
        store.groupOrder = ["flat"]
        return store
    }

    /// Asha's ₹900 dinner, a third each, added on her phone.
    private func ashas(_ id: String = "e1", amount: Int = 900, splits: [String: Int]? = nil, monthsAgo: Int = 0) -> GroupExpense {
        var expense = GroupExpense(id: id, groupID: "flat", title: "Dinner", amount: amount, paidBy: "asha",
                                   splits: splits ?? ["me": 300, "asha": 300, "bilal": 300], day: 1, category: .food, monthsAgo: monthsAgo)
        expense.addedByOther = true
        return expense
    }

    // MARK: GE1, GE2

    @Test func ge1AFriendsExpenseGetsYourShareRowOnce() throws {
        let store = makeStore()
        store.groupExpenses = [ashas()]
        #expect(store.followGroupShares(gone: []))
        let row = try #require(store.txns.first)
        #expect(row.groupExpenseID == "e1")
        #expect(row.share == 300)
        #expect(row.total == 900)
        #expect(row.source == "Group")
        // The same id on any of your phones, and only one row however often it runs.
        #expect(row.id == AppStore.shareRowID(of: "e1"))
        #expect(!store.followGroupShares(gone: []))
        #expect(store.txns.count == 1)
        // Only this month's: older ones are the group's alone.
        store.groupExpenses.append(ashas("old", monthsAgo: 2))
        store.followGroupShares(gone: [])
        #expect(store.txns.count == 1)
    }

    @Test func ge2AnEditFollowsAndADeletionUnlogs() throws {
        let store = makeStore()
        store.groupExpenses = [ashas()]
        store.followGroupShares(gone: [])
        // Asha makes it ₹1,200, with you down for ₹500.
        store.groupExpenses = [ashas(amount: 1_200, splits: ["me": 500, "asha": 400, "bilal": 300])]
        store.followGroupShares(gone: [])
        #expect(store.txns.first?.share == 500)
        #expect(store.txns.first?.total == 1_200)
        // She deletes it: a row that was only your share goes.
        store.groupExpenses = []
        store.followGroupShares(gone: ["e1"])
        #expect(store.txns.isEmpty)
    }

    @Test func ge2YourBankPaymentGoesBackToPersonal() throws {
        let store = makeStore()
        store.groupExpenses = [GroupExpense(id: "e1", groupID: "flat", title: "Dinner", amount: 900, paidBy: "me",
                                            splits: ["me": 300, "asha": 300, "bilal": 300], day: 1, category: .food)]
        var paid = Txn(id: "bank", title: "SWIGGY", total: 900, share: 300, category: .food, source: "HDFC SMS", day: 1, minute: 600,
                       groupID: "flat", groupExpenseID: "e1")
        paid.rawHash = "abc"
        store.txns = [paid]
        // Someone takes you out of the split, and someone else pays: what the bank said stays, as yours alone.
        store.groupExpenses[0].paidBy = "asha"
        store.groupExpenses[0].splits = ["asha": 450, "bilal": 450]
        store.followGroupShares(gone: [])
        let row = try #require(store.txns.first)
        #expect(row.groupExpenseID == nil)
        #expect(row.share == 900)
        #expect(row.source == "HDFC SMS")
    }

    @Test func ge1ADeletedShareRowStaysDeleted() throws {
        let store = makeStore()
        store.groupExpenses = [ashas()]
        store.followGroupShares(gone: [])
        let id = try #require(store.txns.first?.id)
        store.deleteTxn(id)
        // GE3: Asha's expense stays in the group.
        #expect(store.groupExpenses.count == 1)
        store.followGroupShares(gone: [])
        #expect(store.txns.isEmpty)
        #expect(store.unloggedShares == ["e1"])
        // Once the expense is gone, there's nothing to remember.
        store.groupExpenses = []
        store.followGroupShares(gone: ["e1"])
        #expect(store.unloggedShares.isEmpty)
    }

    // MARK: GE4

    @Test func ge4SeveralPayersOweWholeRupeesThatAddUp() {
        // ₹100 owed to three people who paid ₹100 each: ₹34, ₹33, ₹33, the leftover rupee to the first.
        #expect(AppStore.apportion(100, among: ["a": 100, "b": 100, "c": 100]) == ["a": 34, "b": 33, "c": 33])
        // The biggest remainder first: the same answer the server gives (test/edgecases3-c1.test.ts).
        #expect(AppStore.apportion(10, among: ["a": 1, "b": 2]) == ["a": 3, "b": 7])
        let store = makeStore()
        var bill = GroupExpense(id: "e", groupID: "flat", title: "Trip", amount: 1_000, paidBy: "me",
                                splits: ["me": 334, "asha": 333, "bilal": 333], day: 1, category: .travel)
        bill.payments = [ExpensePayment(id: "p1", person: "me", amount: 700, method: "UPI"),
                         ExpensePayment(id: "p2", person: "asha", amount: 300, method: "UPI")]
        store.groupExpenses = [bill]
        let fromBilal = store.debts("flat", simplified: false).filter { $0.from == "bilal" }.reduce(0) { $0 + $1.amount }
        #expect(fromBilal == 333)
    }

    // MARK: GE7

    @Test func ge7EqualRemaindersGoByTheGroupsOrderAndTakeTurns() {
        let weights: [String: Double] = ["me": 1, "asha": 1, "bilal": 1]
        let order = ["me", "asha", "bilal"]
        #expect(AppStore.wholeParts(weights, total: 100, order: order) == ["me": 34, "asha": 33, "bilal": 33])
        #expect(AppStore.wholeParts(weights, total: 100, order: order, rotate: 1) == ["me": 33, "asha": 34, "bilal": 33])
        // The same every time it's worked out.
        for _ in 0..<20 { #expect(AppStore.wholeParts(weights, total: 100, order: order, rotate: 1)["asha"] == 34) }
    }

    @Test func ge7SavingAgainKeepsTheSplitAsItWas() {
        let thirds: [String: Double] = ["me": 1, "asha": 1, "bilal": 1]
        // Saved earlier with Bilal taking the extra rupee: still a fair rounding, so it stays.
        #expect(AppStore.stillFits(["me": 33, "asha": 33, "bilal": 34], weights: thirds, total: 100))
        // The percents really changed (34/33/33 to 33/33/34): worked out afresh.
        #expect(!AppStore.stillFits(["me": 33, "asha": 33, "bilal": 34], weights: ["me": 34, "asha": 33, "bilal": 33], total: 100))
        #expect(!AppStore.stillFits(["me": 50, "asha": 50], weights: thirds, total: 100))
    }

    // MARK: GE11

    @Test func ge11PaiseFromAnOlderRowStillAddUp() {
        let parts = AppStore.wholeRupees(["me": 5_050, "asha": 5_050], total: 101)
        #expect(parts.values.reduce(0, +) == 101)
        #expect(AppStore.wholeRupees(["me": 30_000, "asha": 60_000], total: 900) == ["me": 300, "asha": 600])
        let shared = SharedPeople(members: [["id": "m-me", "name": "Me", "role": "owner", "extra": JSON(), "userId": "u-me", "leftAt": NSNull()],
                                           ["id": "m-asha", "name": "Asha", "role": "member", "extra": JSON(), "userId": "u-asha", "leftAt": NSNull()]],
                                  myMemberID: "m-me", myUserID: "u-me", kittyID: "kitty")
        let row: JSON = ["id": "e", "title": "Cab", "amount": 10_100, "category": "Travel", "spentOn": "2026-12-01", "createdBy": "u-asha",
                         "createdByName": "Asha", "extra": JSON(), "items": [JSON](),
                         "payers": [["memberId": "m-asha", "amount": 10_100]],
                         "splits": [["memberId": "m-me", "amount": 5_050], ["memberId": "m-asha", "amount": 5_050]]]
        let expense = shared.expense(row, id: "e", groupID: "g")
        #expect(expense.amount == 101)
        #expect(expense.splits.values.reduce(0, +) == 101)
        // GE15: who added it, by the name kept with it.
        #expect(expense.addedByName == "Asha")
        #expect(expense.addedByOther == true)
    }

    // MARK: GE6

    @Test func ge6ARefundComesOffWhoeverGotItBack() throws {
        let store = makeStore()
        var bill = GroupExpense(id: "e", groupID: "flat", title: "Hotel", amount: 3_000, paidBy: "me",
                                splits: ["me": 1_000, "asha": 1_000, "bilal": 1_000], day: 1, category: .travel)
        bill.payments = [ExpensePayment(id: "p1", person: "me", amount: 2_000, method: "UPI"),
                         ExpensePayment(id: "p2", person: "asha", amount: 1_000, method: "UPI")]
        store.groupExpenses = [bill]
        store.refund("e", amount: 600, to: "asha")
        let after = try #require(store.groupExpenses.first)
        #expect(after.amount == 2_400)
        #expect(after.paidAmounts == ["me": 2_000, "asha": 400])
        #expect(after.splits.values.reduce(0, +) == 2_400)
        // All of it back isn't a refund: the sheet offers to delete the expense instead.
        store.refund("e", amount: 2_400)
        #expect(store.groupExpenses.first?.amount == 2_400)
    }

    // MARK: RP3

    @Test func rp3SomeoneLeftTheSplitAndTheGroupCarriesOn() throws {
        let store = makeStore(members: ["me", "asha"])  // Bilal has left
        var rent = GroupExpense(id: "rent", groupID: "flat", title: "Rent", amount: 30_000, paidBy: "me",
                                splits: ["me": 10_000, "asha": 10_000, "bilal": 10_000], day: 1, category: .bills, monthsAgo: 1)
        rent.repeatMonthly = true
        store.groupExpenses = [rent]
        store.runGroupRepeats()
        // Not added with Bilal in it; marked for the month, so the group hears it once.
        #expect(store.groupExpenses.count == 1)
        #expect(store.groupExpenses.first?.repeatHeld == DayCalendar.monthText(store.monthIndex))
        #expect(store.repeatLeavers(rent) == ["bilal"])
        store.repeatWithoutLeavers("rent")
        let copy = try #require(store.groupExpenses.first { $0.monthsAgo == 0 })
        #expect(copy.splits == ["me": 15_000, "asha": 15_000])
        #expect(copy.repeatMonthly == true)
        // The old month keeps its split (it's history), and stops repeating.
        let old = try #require(store.groupExpenses.first { $0.id == "rent" })
        #expect(old.splits["bilal"] == 10_000)
        #expect(old.repeatMonthly == nil)
        store.runGroupRepeats()
        #expect(store.groupExpenses.count == 2)
    }

    // MARK: GE14

    @Test func ge14SomeoneElsesGroupIsLeftNotDeleted() throws {
        let store = makeStore()
        store.groups["flat"]?.leaveOnly = true
        store.groupExpenses = [ashas()]
        // You owe Asha ₹300: settle up first.
        store.askDeleteGroup("flat")
        #expect(store.confirm == nil)
        store.groupExpenses = []
        store.askDeleteGroup("flat")
        let ask = try #require(store.confirm)
        #expect(ask.title == "Leave Flat?")
        #expect(ask.actionLabel == "Leave group")
    }

    // MARK: GE10

    @Test func ge10AnAbsurdlyLongAmountIsRefusedNotACrash() {
        #expect(rupees(String(repeating: "9", count: 40)) > Txn.saveLimit)
        #expect(rupees("1,00,000") == 100_000)
    }
}
