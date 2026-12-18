import Foundation
import Testing
@testable import VeyaMoney

/// Bills that aren't monthly, overdue ones and yearly subscriptions (edge cases S6, S10, S11).
@MainActor
struct BillScheduleTests {
    private func bill(_ id: String = "b", due: Int = 5, repeats: BillEvery = .monthly, from: Int? = nil, paid: Bool = false,
                      skipped: Bool? = nil) -> Bill {
        Bill(id: id, name: "Rent", amount: 1_000, due: due, paid: paid, source: "Added by you", repeats: repeats.rawValue,
             category: .bills, fromMonth: from.map(Bill.monthText), skipped: skipped)
    }
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return c
    }
    private func at(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }
    /// January 2027 as a month index.
    private let jan27 = 2027 * 12

    @Test func dueOnlyInItsOwnMonths() {
        let quarterly = bill(repeats: .quarterly, from: jan27)
        #expect([0, 1, 2, 3, 6, -3].map { quarterly.isDue(inMonth: jan27 + $0) } == [true, false, false, true, true, true])
        let yearly = bill(repeats: .yearly, from: jan27 + 2)
        #expect(yearly.isDue(inMonth: jan27 + 2) && yearly.isDue(inMonth: jan27 + 14) && !yearly.isDue(inMonth: jan27 + 3))
        let once = bill(repeats: .once, from: jan27)
        #expect(once.isDue(inMonth: jan27) && !once.isDue(inMonth: jan27 + 12))
        // Bills from before (no month): every month, as they were.
        #expect(bill(repeats: .yearly).isDue(inMonth: jan27 + 5))
        #expect(yearly.nextDue(from: jan27) == jan27 + 2)
        #expect(once.nextDue(from: jan27 + 1) == nil)
    }

    @Test func anUnpaidBillStaysOwedPastItsDayUntilPaidOrSkipped() {
        let rent = bill(due: 5)
        #expect(rent.isOwed(inMonth: jan27) && rent.isOverdue(inMonth: jan27, today: 9))
        #expect(!rent.isOverdue(inMonth: jan27, today: 5))
        #expect(!bill(due: 5, paid: true).isOwed(inMonth: jan27))
        #expect(!bill(due: 5, skipped: true).isOwed(inMonth: jan27))
        // A one-off bill from an earlier month that was never paid is still owed, and overdue whatever the day.
        let once = bill(due: 20, repeats: .once, from: jan27 - 1)
        #expect(once.isOwed(inMonth: jan27) && once.isOverdue(inMonth: jan27, today: 1))
        // A quarterly bill isn't owed in a month it isn't due.
        #expect(!bill(repeats: .quarterly, from: jan27 + 1).isOwed(inMonth: jan27))

        let emi = EMI(id: "e", name: "Bike", amount: 4_000, day: 3, monthsLeft: 5)
        #expect(emi.isOwed && emi.isOverdue(today: 4))
        var holiday = emi
        holiday.skipped = true
        #expect(!holiday.isOwed)
    }

    @Test func stillDueKeepsOverdueBillsAndLeavesOutOtherMonthsAndSkips() {
        let store = AppStore()
        let month = store.monthIndex
        // Due yesterday (or today on the 1st): owed either way, and it must not drop out once its day passes.
        let late = bill("late", due: max(1, store.today - 1))
        store.bills = [late,
                       bill("quarter", due: 1, repeats: .quarterly, from: month + 1),
                       bill("skipped", due: 1, skipped: true),
                       bill("once", due: 1, repeats: .once, from: month - 1)]
        store.planner.emis = [EMI(id: "e", name: "Bike", amount: 4_000, day: 1, monthsLeft: 5)]
        #expect(store.stillDue == 1_000 + 1_000 + 4_000)
        #expect(Set(store.upcomingFixed.map(\.id)) == ["blate", "bonce", "ee"])
        #expect(store.upcomingFixed.first { $0.id == "bonce" }?.overdue == true)
        #expect(store.billsOwed.first.map(store.isOverdue) == true)
        #expect(store.billsLater.map(\.id) == ["quarter"])
        store.skipEMI("e")
        #expect(store.stillDue == 2_000)
    }

    @Test func remindersOnlyInDueMonthsAndNotWhenSkipped() {
        let quarterly = bill("q", due: 10, repeats: .quarterly, from: jan27 + 1)
        let skipped = bill("s", due: 10, skipped: true)
        let list = Notifications.billReminders(bills: [quarterly, skipped], emis: [], now: at(2027, 1, 2), calendar: calendar, amount: { "\($0)" })
        // The quarterly one in February only; the skipped one not in January, but again in February.
        #expect(list.filter { $0.id.hasPrefix("bill-q-") }.allSatisfy { $0.id.contains("2027-2-") })
        #expect(list.contains { $0.id.hasPrefix("bill-q-") })
        #expect(!list.contains { $0.id.hasPrefix("bill-s-2027-1-") })
        #expect(list.contains { $0.id.hasPrefix("bill-s-2027-2-") })
    }

    @Test func monthRollEndsPaidOneOffsAndClearsSkips() {
        let paidOnce = bill(repeats: .once, from: DayCalendar.anchor - 1, paid: true)
        #expect(MonthRoll.billEnded(paidOnce, passed: 1))
        #expect(!MonthRoll.billEnded(paidOnce, passed: 0))
        #expect(!MonthRoll.billEnded(bill(repeats: .once, from: DayCalendar.anchor - 1), passed: 1))
        #expect(MonthRoll.bill(bill(skipped: true), passed: 1).skipped == nil)
        #expect(MonthRoll.bill(bill(skipped: true), passed: 0).skipped == true)
        // A yearly bill from before months existed counts from the month it was saved in.
        #expect(MonthRoll.bill(bill(repeats: .yearly), passed: 2).fromMonth == Bill.monthText(DayCalendar.anchor - 2))
        let emi = EMI(id: "e", name: "Bike", amount: 1, day: 1, monthsLeft: 3, skipped: true)
        #expect(MonthRoll.emi(emi, passed: 1).skipped == nil)
    }

    @Test func aYearlySubscriptionKeepsItsMonth() {
        let name = Planner.monthNames[(DayCalendar.anchor - 3) % 12]
        let yearly = Subscription(id: "s", name: "Prime", amount: 1_499, renews: "5 \(name)", groupID: nil, yearly: true)
        #expect(MonthRoll.subscription(yearly, passed: 1).renews == "5 \(name)")
        let store = AppStore()
        store.subscriptions = [yearly]
        // Not this month: nothing due, and it says it's yearly.
        #expect(store.renewalDay(yearly) == nil)
        #expect(store.subscriptionLine(yearly).hasPrefix("Yearly · renews 5 \(name)"))
        store.addSubscription(name: "Domain", amount: 900, renewsDay: 3, yearly: true, month: store.monthIndex + 2)
        #expect(store.subscriptions.last?.renews == "3 \(Planner.monthNames[(store.monthIndex + 2) % 12])")
        #expect(store.subscriptions.last?.yearly == true)
    }

    @Test func addingAndChangingHowOftenABillRepeats() {
        let store = AppStore()
        store.addBill(name: "Insurance", amount: 18_000, due: 12, every: .yearly, from: store.monthIndex + 3)
        let id = store.bills[0].id
        #expect(store.bills[0].fromMonth == Bill.monthText(store.monthIndex + 3))
        #expect(!store.isOwed(store.bills[0]))
        store.setBillRepeats(id, .monthly)
        #expect(store.bills[0].fromMonth == nil && store.isOwed(store.bills[0]))
        store.setBillRepeats(id, .quarterly)
        #expect(store.bills[0].fromMonth == Bill.monthText(store.monthIndex))
    }
}

/// Plan and goal alerts that fire (S27), and Save first's payday step (S19).
@MainActor
struct PlanAlertTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return c
    }
    private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }
    private let nudge = Notifications.GoalNudge(id: "g", name: "Goa trip", thisMonth: 2_000, nextMonth: 1_500, by: "Mar 2027")

    private func reminders(paydayDone: Bool = false, goals: [Notifications.GoalNudge]? = nil, now: Date) -> [Notifications.PlanReminder] {
        Notifications.planReminders(paydays: [28, 1, 28], payday: ("Add ₹5,000 to Goa trip", true), paydayDone: paydayDone,
                                    goals: goals ?? [nudge], now: now, calendar: calendar, amount: { "₹\($0)" })
    }

    @Test func paydayAndGoalRemindersAreScheduled() {
        let list = reminders(now: at(2027, 1, 10))
        #expect(list.map(\.fire) == [at(2027, 1, 20, 19), at(2027, 1, 28, 9, 30), at(2027, 2, 1, 9, 30), at(2027, 2, 20, 19), at(2027, 2, 28, 9, 30)])
        #expect(list[0].title == "Goa trip is behind" && list[0].body == "Add ₹2000 this month to reach it by Mar 2027.")
        #expect(list[1].title == "Payday: move your savings" && list[1].canAdd && list[1].link == "veyamoney://payday")
        #expect(list[3].body.hasPrefix("Add ₹1500"))
        #expect(Set(list.map(\.id)).count == list.count)
    }

    @Test func doneOrCoveredThisMonthIsLeftOut() {
        let covered = Notifications.GoalNudge(id: "g", name: "Goa trip", thisMonth: 0, nextMonth: 1_500, by: "Mar 2027")
        let list = reminders(paydayDone: true, goals: [covered], now: at(2027, 1, 10))
        #expect(list.map(\.fire) == [at(2027, 2, 1, 9, 30), at(2027, 2, 20, 19), at(2027, 2, 28, 9, 30)])
        // No plan and no goals: nothing at all.
        #expect(Notifications.planReminders(paydays: [1], payday: nil, paydayDone: false, goals: [], now: at(2027, 1, 10),
                                            calendar: calendar, amount: { "\($0)" }).isEmpty)
    }

    private func saveFirstStore() -> AppStore {
        let store = AppStore()
        store.planner.incomes = [Income(id: "i", name: "Salary", amount: 50_000, day: 1)]
        store.goals = [Goal(id: "g1", name: "Goa", target: 50_000, saved: 0, groupID: nil, contributions: []),
                       Goal(id: "g2", name: "Laptop", target: 80_000, saved: 1_000, groupID: nil, contributions: [])]
        var settings = PlanStyleSettings()
        settings.saveFirstPercent = 20
        settings.saveFirstGoals = ["goal:g1", "goal:g2"]
        let buckets = [PlanBucket(id: "spending", name: "Spending", percent: 80), PlanBucket(id: "savings", name: "Savings", percent: 20, isSavings: true)]
        store.planner.plan = MoneyPlan(name: "Save first", buckets: buckets, mapping: Planner.defaultMapping(buckets))
        store.planner.style = .saveFirst
        store.planner.styleSettings = settings
        return store
    }

    @Test func saveFirstAddsToThePickedGoalsOnceAMonth() {
        let store = saveFirstStore()
        #expect(store.paydayPassed)
        #expect(store.paydayMessage?.canAdd == true)
        #expect(store.paydayMessage?.body.contains("Goa and Laptop") == true)
        store.saveFirstNow()
        #expect(store.goals.map(\.saved) == [5_000, 6_000])
        #expect(store.savedThisMonth == 10_000)
        #expect(store.saveFirstDone)
        #expect(store.goals[0].contributions.first?.month == DayCalendar.monthText(DayCalendar.anchor))
        store.saveFirstNow()
        #expect(store.goals.map(\.saved) == [5_000, 6_000])
        // The "Add to goals" button on the reminder does the same through its link, once you say yes: any link,
        // web page or QR code can open that address, so it never adds by itself (RP10).
        let other = saveFirstStore()
        other.handle(URL(string: "veyamoney://payday/save")!)
        #expect(!other.saveFirstDone)
        other.confirm?.action()
        #expect(other.goals.map(\.saved) == [5_000, 6_000])
    }

    @Test func aGoalBehindForTheMonthIsNudged() {
        let store = AppStore()
        store.goals = [Goal(id: "g", name: "Bike", target: 9_000, saved: 0, groupID: nil, contributions: []),
                       Goal(id: "done", name: "Phone", target: 1_000, saved: 1_000, groupID: nil, contributions: [])]
        let date = Calendar(identifier: .gregorian).date(byAdding: .month, value: 2, to: store.todayDate)!
        store.planner.goalDates = ["g": date, "done": date]
        #expect(store.goalNudges.map(\.id) == ["g"])
        #expect(store.goalNudges.first?.thisMonth == 3_000)
        #expect(store.goalNudges.first?.nextMonth == 4_500)
        store.addToGoal("g", amount: 3_000)
        #expect(store.goalNudges.first?.thisMonth == 0)
    }

    @Test func aBucketAheadOfPaceSaysSoOnce() throws {
        let store = AppStore()
        store.settings.notifyPlan = true
        store.planner.incomes = [Income(id: "i", name: "Salary", amount: 30_000, day: 1)]
        let buckets = [PlanBucket(id: "needs", name: "Needs", percent: 70), PlanBucket(id: "wants", name: "Wants", percent: 30)]
        store.planner.plan = MoneyPlan(name: "70/30", buckets: buckets, mapping: Planner.defaultMapping(buckets))
        let wants = buckets[1]
        let expected = store.expectedByToday(wants)
        let spend = max(expected * 6 / 5 + 600, expected + 600)
        // Only meaningful from the 7th, while there's room left in the bucket: otherwise it says nothing.
        try #require(store.today >= 7 && spend < store.target(wants))
        let key = "plan-pace-\(DayCalendar.monthText(store.monthIndex))-wants"
        UserDefaults.standard.removeObject(forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }
        store.txns = [Txn(id: "t", title: "Shoes", total: spend, share: spend, category: .shopping, source: "UPI", day: store.today, minute: 600)]
        store.checkPlanPace()
        #expect(UserDefaults.standard.bool(forKey: key))
    }
}

/// Goals tied to real money that can also go down (T2, T3, T5).
@MainActor
struct GoalMoneyTests {
    private func store(saved: Int = 0) -> AppStore {
        let store = AppStore()
        store.goals = [Goal(id: "g", name: "Car", target: 100_000, saved: saved, groupID: nil, contributions: [])]
        return store
    }

    @Test func takingOutAndDeletingAnEntry() throws {
        let s = store()
        s.addToGoal("g", amount: 5_000)
        #expect(s.goals[0].contributions.last?.source == nil)  // typed in: self-reported
        s.takeOut("g", amount: 2_000)
        #expect(s.goals[0].saved == 3_000)
        #expect(s.goals[0].contributions.last?.amount == -2_000)
        #expect(s.savedThisMonth == 3_000)
        // Never more than is in it.
        s.takeOut("g", amount: 9_000)
        #expect(s.goals[0].saved == 0 && s.savedThisMonth == 0)
        // Deleting the take-outs puts the money back; deleting the wrong amount takes it away.
        for entry in s.goals[0].contributions where entry.amount < 0 { s.deleteContribution("g", id: try #require(entry.id)) }
        #expect(s.goals[0].saved == 5_000)
        let added = try #require(s.goals[0].contributions.first?.id)
        s.deleteContribution("g", id: added)
        #expect(s.goals[0].saved == 0 && s.goals[0].contributions.isEmpty)
    }

    @Test func aSIPsBankSMSFillsTheGoalTiedToIt() {
        let s = store()
        s.bills = [Bill(id: "sip", name: "Axis SIP", amount: 5_000, due: 5, paid: false, source: "Added by you", repeats: "Monthly", category: .bills)]
        s.planner.investmentBills = ["sip"]
        s.linkGoal("g", bill: "sip")
        var t = Txn(id: "t1", title: "Axis SIP", total: 5_000, share: 5_000, category: .other, source: "HDFC", day: 5, minute: 600)
        t.rawHash = "abc"
        s.txns = [t]
        _ = s.linkRecurring("t1")
        #expect(s.goals[0].saved == 5_000)
        #expect(s.goals[0].contributions.last?.fromBank == true)
        #expect(s.goalSources(s.goals[0]) == (bank: 5_000, typed: 0))
        // Counted once as saved, and as this goal's.
        #expect(s.savedThisMonth == 5_000)
        #expect(s.planner.savings.first?.goalID == "g")
        // Marked unpaid by hand: it comes back out.
        s.markBillPaid("sip")
        #expect(s.goals[0].saved == 0 && s.goals[0].contributions.isEmpty)
        // Ticked by hand: in, but not as the bank's.
        s.markBillPaid("sip")
        #expect(s.goals[0].saved == 5_000 && s.goals[0].contributions.last?.source == "bill")
    }

    @Test func aRuleFillsAGoalFromMoneySaved() {
        let s = store()
        s.rules = [Rule(id: "r", match: "Recurring deposit", category: .other, groupID: nil, enabled: true, goalID: "g")]
        var t = Txn(id: "t2", title: "Recurring deposit", total: 3_000, share: 0, category: .other, source: "SBI", day: 3, minute: 600)
        t.rawHash = "def"
        s.txns = [t]
        s.feedGoal(fromSaving: "t2")
        s.feedGoal(fromSaving: "t2")
        #expect(s.goals[0].saved == 3_000)
        #expect(s.goals[0].contributions.count == 1)
    }
}
