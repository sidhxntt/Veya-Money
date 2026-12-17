import Foundation
import Testing
@testable import VeyaMoney

/// Goals & plans and Groups rows from sections R, S, T and U of `docs/edge-cases.md`, one test per row, named by
/// its ID. None of them depend on the day of the month the suite runs on.
@MainActor
struct Batch11Tests {
    // MARK: Helpers

    private func makeStore() -> AppStore {
        let store = AppStore()
        store.deletedAlerts = [:]
        store.settings.notifyReview = false
        store.settings.notifyIncome = false
        store.settings.notifyBudgets = false
        store.txns = []
        store.goals = []
        store.groups = [:]
        store.groupExpenses = []
        store.settlements = []
        store.lent = []
        store.bills = []
        store.subscriptions = []
        store.recurring = []
        store.budgets = [:]
        store.planner = PlannerState()
        return store
    }

    /// ₹1,00,000 a month on 50/30/20: Needs 50,000, Wants 30,000, Savings 20,000.
    private func planned(_ store: AppStore) {
        store.planner.incomes = [Income(id: "pay", name: "Salary", amount: 100_000, day: 1)]
        let buckets = Planner.buckets(for: Planner.presets[0])
        store.planner.plan = MoneyPlan(name: "50/30/20", buckets: buckets, mapping: Planner.defaultMapping(buckets))
    }

    @discardableResult
    private func spend(_ store: AppStore, _ amount: Int, _ category: VeyaMoney.Category = .food, status: TxnStatus = .logged,
                       monthsAgo: Int = 0) -> Txn {
        let t = Txn(id: UUID().uuidString, title: "Shop", total: amount, share: amount, category: category, source: "UPI",
                    day: 1, minute: store.tick(), status: status, monthsAgo: monthsAgo)
        store.txns.insert(t, at: 0)
        return t
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }

    // MARK: - S. The money plan

    @Test func s1IncomeThatIsntMonthly() {
        let bonus = Income(id: "b", name: "Bonus", amount: 120_000, day: 10, frequency: .yearly, month: 3)
        #expect(bonus.amount(inMonth: 3) == 120_000)
        #expect(bonus.amount(inMonth: 4) == 0)
        let dividend = Income(id: "d", name: "Dividend", amount: 9_000, day: 5, frequency: .quarterly, month: 2)
        #expect([2, 5, 8, 11].allSatisfy { dividend.amount(inMonth: $0) == 9_000 })
        #expect([1, 3, 4, 12].allSatisfy { dividend.amount(inMonth: $0) == 0 })
        let tutoring = Income(id: "t", name: "Tutoring", amount: 6_000, day: 1, frequency: .fortnightly)
        #expect(tutoring.amount(inMonth: 7) == 13_000)
        // A new month keeps them (only "Just this month" goes), and the record reads back.
        #expect(MonthRoll.income(bonus, passed: 1) != nil)
        let back = try? Wire.decode(Income.self, from: Wire.object(bonus))
        #expect(back?.frequency == .yearly && back?.month == 3)
        #expect(bonus.cadence == "Once a year in Mar")
        // The store counts it in this month only when it lands this month.
        let store = makeStore()
        let thisMonth = Calendar(identifier: .gregorian).component(.month, from: Date())
        store.planner.incomes = [Income(id: "b", name: "Bonus", amount: 50_000, day: 1, frequency: .yearly, month: thisMonth % 12 + 1)]
        #expect(store.monthlyIncome == 0)
        store.saveIncome(id: "b", name: "Bonus", amount: 50_000, day: 1, frequency: .yearly, month: thisMonth)
        #expect(store.monthlyIncome == 50_000)
    }

    @Test func s3PlanStartedMidMonth() {
        #expect(PlanMath.startFraction(started: date(2026, 12, 15), now: date(2026, 12, 20)) == 17.0 / 31.0)
        #expect(PlanMath.startFraction(started: date(2026, 11, 15), now: date(2026, 12, 20)) == 1)
        #expect(PlanMath.startFraction(started: date(2026, 12, 1), now: date(2026, 12, 20)) == 1)
        #expect(PlanMath.startFraction(started: nil, now: date(2026, 12, 20)) == 1)

        let store = makeStore()
        planned(store)
        let needs = store.plan!.buckets[0], savings = store.plan!.buckets[2]
        #expect(store.target(needs) == 50_000)
        // Started on the 15th of this month: spending targets cover only the days since, savings stay whole.
        var parts = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: Date())
        parts.day = 15
        store.planner.planStarted = Calendar(identifier: .gregorian).date(from: parts)
        #expect(store.target(needs) < 50_000 && store.target(needs) > 20_000)
        #expect(store.target(savings) == 20_000)
        #expect(store.partialFirstMonth != nil)
        // Turning a plan on for the first time remembers the day; the record carries it.
        let other = makeStore()
        planned(other)
        let plan = other.planner.plan!
        other.planner.plan = nil
        other.savePlan(plan)
        #expect(other.planner.planStarted != nil)
        var copy = PlannerState()
        PlanDoc(other.planner).apply(to: &copy)
        #expect(copy.planStarted == other.planner.planStarted)
    }

    @Test func s5PaymentsWaitingInReviewCountStraightAway() {
        let store = makeStore()
        planned(store)
        let before = store.safeToSpend
        spend(store, 2_000, .food, status: .review)
        #expect(store.waitingSpend == 2_000)
        #expect(store.safeToSpend == before - 2_000)
        // Once confirmed it's counted once, not twice.
        store.txns[0].status = .logged
        #expect(store.waitingSpend == 0)
        #expect(store.safeToSpend == before - 2_000)
    }

    @Test func s7OverspentSaysByHowMuch() {
        let store = makeStore()
        planned(store)
        // Needs and Wants allow 80,000 between them.
        spend(store, 50_000, .bills)
        spend(store, 35_000, .shopping)
        #expect(store.safeToSpend == 0)
        #expect(store.overspent == 5_000)
        #expect(store.safeToSpendNote?.contains("over the plan") == true)
    }

    @Test func s8YoureOwedShowsBesideSafeToSpend() {
        let store = makeStore()
        planned(store)
        store.people["a"] = Person(id: "a", name: "Asha", initials: "A", upi: "", gender: .female)
        store.people["b"] = Person(id: "b", name: "Bilal", initials: "B", upi: "", gender: .male)
        let group = store.createGroup(name: "Flat", colorIndex: 0, members: ["a", "b"], tripMode: false)
        let before = store.safeToSpend
        store.addGroupExpense(groupID: group, title: "Electricity", amount: 3_000, paidBy: "me",
                              splits: ["me": 1_000, "a": 1_000, "b": 1_000], category: .bills, source: "UPI")
        #expect(store.owedToYou == 2_000)
        // Only your share is spending; what's owed isn't taken off (or added to) safe to spend.
        #expect(store.safeToSpend == before - 1_000)
        #expect(store.safeToSpendNote?.contains("owed") == true)
    }

    @Test func s9FixedCostsEarlyInTheMonth() {
        // Rent of 15,000 on the 1st in a 30,000 bucket, on the 2nd of a 30-day month.
        #expect(PlanMath.expected(target: 30_000, fixedPaid: 15_000, fixedDue: 0, day: 2, days: 30) == 16_000)
        // A bill still to come is left out of the everyday pace.
        #expect(PlanMath.expected(target: 30_000, fixedPaid: 0, fixedDue: 15_000, day: 15, days: 30) == 7_500)
        // Before the 5th, the rest of the month runs at last month's pace, not three days stretched out.
        #expect(PlanMath.projectedFlexible(spent: 5_000, day: 2, days: 30, lastMonth: 15_000, lastMonthDays: 30) == 19_000)
        #expect(PlanMath.projectedFlexible(spent: 5_000, day: 2, days: 30, lastMonth: nil, lastMonthDays: 30) == 75_000)
        #expect(PlanMath.projectedFlexible(spent: 10_000, day: 10, days: 30, lastMonth: 15_000, lastMonthDays: 30) == 30_000)

        // The store's pace for a bucket counts paid rent in full.
        let store = makeStore()
        planned(store)
        let needs = store.plan!.buckets[0]
        let straight = store.target(needs) * store.today / store.daysInMonth(ago: 0)
        spend(store, 20_000, .bills)
        #expect(store.expectedByToday(needs) >= 20_000)
        #expect(store.expectedByToday(needs) >= straight)
    }

    @Test func s13EMITickedByHandThenItsSMSDaysLater() {
        let store = makeStore()
        store.planner.emis = [EMI(id: "car", name: "Car loan", amount: 12_000, day: 5, monthsLeft: 24)]
        store.toggleEMIPaid("car")
        // The tick logged a row dated today; move it a week back, as if ticked then.
        if let row = store.txns.firstIndex(where: { $0.billID == "emi-car" }) { store.txns[row].day = 1 }
        let rows = store.txns.count
        var alert = ParsedAlert(direction: .debit, amount: 12_000, name: "HDFC BANK",
                                raw: "EMI of Rs 12,000.00 for Loan A/c XX4321 debited from A/c XX0937. Thank you.")
        alert.isEMI = true
        _ = store.ingest(alert, source: "HDFC SMS")
        #expect(store.txns.count == rows)
        #expect(store.txns.first { $0.billID == "emi-car" }?.fromAlert == true)
        #expect(store.planner.emis[0].monthsLeft == 23)  // counted off once, not twice
    }

    @Test func s16CategoryBudgetsFitInsideTheirBucket() {
        let store = makeStore()
        planned(store)  // Wants: 30,000
        store.setBudget(.food, limit: 20_000)
        #expect(store.budgets[.food] == 20_000)
        store.setBudget(.shopping, limit: 15_000)
        #expect(store.budgets[.shopping] == 10_000)  // all that's left in Wants
        store.setBudget(.fun, limit: 1_000)
        #expect(store.budgets[.fun] == nil)  // nothing left
        // Without a plan, budgets stand on their own.
        let free = makeStore()
        free.setBudget(.shopping, limit: 15_000)
        #expect(free.budgets[.shopping] == 15_000)
    }

    @Test func s17LastMonthsLeftoverRollsOverOrGoesToAGoal() {
        let store = makeStore()
        planned(store)
        // Last month: 30,000 of Needs' 50,000 and 10,000 of Wants' 30,000.
        spend(store, 30_000, .bills, monthsAgo: 1)
        spend(store, 10_000, .shopping, monthsAgo: 1)
        #expect(store.lastMonthLeftover == 40_000)
        let before = store.safeToSpend
        store.rollOverLeftover()
        #expect(store.safeToSpend == before + 40_000)
        #expect(store.lastMonthLeftover == nil)  // asked once a month
        var copy = PlannerState()
        PlanDoc(store.planner).apply(to: &copy)
        #expect(copy.monthEnd?.kind == .rollOver)

        let other = makeStore()
        planned(other)
        spend(other, 30_000, .bills, monthsAgo: 1)
        other.goals = [Goal(id: "trip", name: "Trip", target: 100_000, saved: 0, groupID: nil, contributions: [])]
        other.sendLeftover(toGoal: "trip")
        #expect(other.goals[0].saved == 50_000)
        #expect(other.savedThisMonth == 50_000)
        #expect(other.lastMonthLeftover == nil)
    }

    @Test func s25TransferToYourOwnSavingsCountsAsSaved() {
        let store = makeStore()
        let t = Txn(id: "tr", title: "To my savings", total: 10_000, share: 0, category: .other, source: "HDFC SMS",
                    day: 1, minute: 600, kind: .transfer)
        store.txns = [t]
        #expect(store.savedThisMonth == 0)
        store.setCountsAsSaving("tr", true)
        #expect(store.countsAsSaving("tr"))
        #expect(store.savedThisMonth == 10_000)
        store.setCountsAsSaving("tr", false)
        #expect(store.savedThisMonth == 0)
        store.setCountsAsSaving("tr", true)
        store.deleteTxn("tr")
        #expect(store.savedThisMonth == 0)
    }

    // MARK: - T. Goals

    private func monthsFromNow(_ months: Int) -> Date {
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.date(from: calendar.dateComponents([.year, .month], from: Date())) ?? Date()
        return calendar.date(byAdding: .month, value: months, to: start) ?? start
    }

    @discardableResult
    private func goal(_ store: AppStore, _ name: String, target: Int, saved: Int = 0, in months: Int? = nil) -> String {
        let id = "go-\(name)"
        store.goals.append(Goal(id: id, name: name, target: target, saved: saved, groupID: nil, contributions: []))
        if let months { store.planner.goalDates[id] = monthsFromNow(months) }
        return id
    }

    @Test func t4EachAmountIsDated() {
        let store = makeStore()
        let id = goal(store, "Bike", target: 90_000)
        store.addToGoal(id, amount: 5_000)
        let added = store.goals[0].contributions[0]
        #expect(added.date != nil)
        #expect(store.addedThisMonth(store.goals[0], at: 0))
        #expect(store.addedOn(added) != nil)
        // An amount from before entries were dated still reads, with no date.
        let old = try? Wire.decode(Contribution.self, from: ["who": "You", "amount": 500] as [String: Any])
        #expect(old != nil && old?.date == nil)
        // An amount dated in an earlier month is "Earlier", whatever was counted this month.
        store.goals[0].contributions = [Contribution(who: "You", amount: 1_000, date: monthsFromNow(-2))]
        #expect(!store.addedThisMonth(store.goals[0], at: 0))
    }

    @Test func t7DatePassedOffersANewOne() {
        let store = makeStore()
        let id = goal(store, "Laptop", target: 80_000, saved: 30_000, in: -2)
        #expect(store.isOverdue(store.goals[0]))
        store.moveGoalDate(id, monthsFromNow: 6)
        #expect(!store.isOverdue(store.goals[0]))
        #expect(store.goalSchedule(store.goals[0])?.months == 7)
        // A reached goal isn't overdue.
        let done = goal(store, "Phone", target: 10_000, saved: 10_000, in: -1)
        #expect(!store.isOverdue(store.goals.first { $0.id == done }!))
    }

    @Test func t8GoalYearsAwayShowsGrowthAndPrices() {
        let outlook = GoalMath.monthly(left: 1_200_000, months: 60)
        #expect(outlook.plain == 20_000)
        #expect(outlook.futureCost > 1_200_000)            // prices rise
        #expect(outlook.invested < outlook.futureCost / 60) // growth helps
        #expect(outlook.invested > 15_000)

        let store = makeStore()
        let near = goal(store, "Trip", target: 100_000, in: 12)
        let far = goal(store, "House", target: 2_000_000, in: 48)
        #expect(store.longGoalOutlook(store.goals.first { $0.id == near }!) == nil)
        #expect(store.longGoalOutlook(store.goals.first { $0.id == far }!) != nil)
    }

    @Test func t9EmergencyFundIsASwitch() {
        let store = makeStore()
        let old = goal(store, "Emergency stash", target: 100_000)
        let rainy = goal(store, "Rainy day", target: 300_000)
        #expect(store.emergencyFund?.id == old)  // older goals still go by the name
        store.setEmergencyFund(rainy, true)
        #expect(store.emergencyFund?.id == rainy)
        #expect(store.goals.first { $0.id == old }?.isEmergencyFund == false)
        store.setEmergencyFund(rainy, false)
        #expect(store.emergencyFund == nil)
    }

    @Test func t12FinishedGoalHasTwoEndings() {
        let store = makeStore()
        let id = goal(store, "Camera", target: 50_000, saved: 50_000)
        store.spentGoal(id)
        #expect(store.goals[0].isArchived)
        #expect(store.rankedGoals.isEmpty)
        #expect(store.finishedGoals.map(\.id) == [id])
        store.reopenGoal(id)
        store.keepSaving(id, newTarget: 80_000)
        #expect(store.goals[0].target == 80_000 && !store.goals[0].isArchived)
        // A target at or under what's saved isn't a raise.
        store.keepSaving(id, newTarget: 40_000)
        #expect(store.goals[0].target == 80_000)
    }

    @Test func t13DeletingAGoalTakesThisMonthsAmountsWithIt() {
        let store = makeStore()
        let id = goal(store, "Sofa", target: 40_000)
        store.addToGoal(id, amount: 4_000)
        #expect(store.savedThisMonth == 4_000)
        store.deleteGoal(id)
        #expect(store.savedThisMonth == 0)
    }

    @Test func t14GoalsBySoonestDateThenYourOwnOrder() {
        let store = makeStore()
        let far = goal(store, "Far", target: 100_000, in: 30)
        let undated = goal(store, "Someday", target: 100_000)
        let near = goal(store, "Near", target: 100_000, in: 6)
        #expect(store.rankedGoals.map(\.id) == [near, far, undated])
        store.rankGoals([undated, far, near])
        #expect(store.rankedGoals.map(\.id) == [undated, far, near])
        var copy = PlannerState()
        PlanDoc(store.planner).apply(to: &copy)
        #expect(copy.goalsRanked == true)
        store.rankGoalsByDate()
        #expect(store.rankedGoals.map(\.id) == [near, far, undated])
    }

    // MARK: - U. The Invest plan

    private func answered(_ store: AppStore, age: Int? = 32) {
        var answers = InvestAnswers()
        for question in InvestQuestion.allCases { answers.picks[question] = 1 }
        store.planner.invest = answers
        store.setAge(age)
    }

    @Test func u7TaxIsSaidToBeLeftOut() {
        #expect(InvestMath.notice.contains("Tax isn't considered"))
        #expect(InvestMath.notice.contains("isn't investment advice"))
    }

    @Test func u8AgeIsAskedNotAssumed() {
        let store = makeStore()
        planned(store)
        answered(store, age: nil)
        #expect(store.investPlan == nil)
        store.setAge(30)
        #expect(store.investPlan != nil)
    }

    @Test func u11DatedGoalsFundedSoonestFirstOrYourOrder() {
        let store = makeStore()
        planned(store)
        answered(store)
        // Small enough that the plan's savings cover both, so both get a slice.
        let far = goal(store, "Far", target: 30_000, in: 30)
        let near = goal(store, "Near", target: 12_000, in: 6)
        func order() -> [String] { store.investPlan?.slices.map(\.id).filter { $0.hasPrefix("goal-") } ?? [] }
        #expect(order() == ["goal-\(near)", "goal-\(far)"])
        store.rankGoals([far, near])
        #expect(order() == ["goal-\(far)", "goal-\(near)"])
    }

    @Test func u13AskAgainAfterAYearOrANewEMI() {
        let now = Date()
        #expect(InvestMath.recheck(answeredOn: now, emisThen: [], emisNow: [], now: now) == nil)
        #expect(InvestMath.recheck(answeredOn: now.addingTimeInterval(-400 * 86_400), emisThen: [], emisNow: [], now: now) != nil)
        #expect(InvestMath.recheck(answeredOn: now, emisThen: ["car"], emisNow: ["car", "home"], now: now) != nil)

        let store = makeStore()
        planned(store)
        answered(store)
        store.saveInvestAnswers(store.planner.invest!)
        #expect(store.investRecheck == nil)
        store.planner.emis = [EMI(id: "home", name: "Home loan", amount: 20_000, day: 5, monthsLeft: 120)]
        #expect(store.investRecheck != nil)
        store.keepInvestAnswers()
        #expect(store.investRecheck == nil)
    }

    @Test func u15IdleCashIsMentionedOnceAMonth() {
        #expect(InvestMath.idle(cash: 500_000, emergencyTarget: 300_000, monthlyNeeds: 50_000) == 200_000)
        #expect(InvestMath.idle(cash: 320_000, emergencyTarget: 300_000, monthlyNeeds: 50_000) == nil)

        let store = makeStore()
        planned(store)
        answered(store)
        store.balances = ["hdfc": AccountBalance(amount: 5_000_000, day: 1)]
        #expect(store.idleCash != nil)
        store.dismissIdleCash()
        #expect(store.idleCash == nil)
    }

    // MARK: - R. Groups

    /// A flat with Asha and Bilal.
    private func flat(_ store: AppStore) -> String {
        store.people["a"] = Person(id: "a", name: "Asha Rao", initials: "AR", upi: "asha@okhdfc", gender: .female)
        store.people["b"] = Person(id: "b", name: "Bilal Khan", initials: "BK", upi: "", gender: .male)
        return store.createGroup(name: "Flat", colorIndex: 0, members: ["a", "b"], tripMode: false)
    }

    @Test func r8RecordAPaymentBetweenTwoOthers() {
        let store = makeStore()
        let group = flat(store)
        store.addGroupExpense(groupID: group, title: "Wi-Fi", amount: 900, paidBy: "a", splits: ["me": 300, "a": 300, "b": 300],
                              category: .bills, source: "UPI")
        #expect(store.debts(group).contains { $0.from == "b" && $0.to == "a" && $0.amount == 300 })
        let rows = store.txns.count
        store.recordPaymentBetween(groupID: group, from: "b", to: "a", amount: 300)
        #expect(!store.debts(group).contains { $0.from == "b" })
        #expect(store.txns.count == rows)  // nothing in your Logger
        // Not for payments you're part of: those go through Settle up.
        store.recordPaymentBetween(groupID: group, from: "me", to: "a", amount: 300)
        #expect(store.settlements.count == 1)
    }

    @Test func r9AGroupPushRefreshesTheGroup() {
        #expect(Notifications.isGroupActivity("veyamoney://group/1234"))
        #expect(!Notifications.isGroupActivity("veyamoney://months"))
        #expect(!Notifications.isGroupActivity(nil))
    }

    @Test func r13AGroupRemembersItsSplitNumbers() {
        let store = makeStore()
        store.people["p"] = Person(id: "p", name: "Priya", initials: "P", upi: "", gender: .female)
        let home = store.createGroup(name: "Home", colorIndex: 0, members: ["p"], tripMode: false, defaultSplit: .percent)
        #expect(store.defaultSplitValues(home, members: ["me", "p"]) == nil)
        store.rememberDefaultSplit(home, kind: .percent, values: ["me": 60, "p": 40])
        #expect(store.groups[home]?.defaultValues == ["me": 60, "p": 40])
        #expect(store.defaultSplitValues(home, members: ["me", "p"]) == ["me": "60", "p": "40"])
        // Percentages that don't make 100, or another kind of split, aren't kept.
        store.rememberDefaultSplit(home, kind: .percent, values: ["me": 70, "p": 40])
        store.rememberDefaultSplit(home, kind: .shares, values: ["me": 2, "p": 1])
        #expect(store.groups[home]?.defaultValues == ["me": 60, "p": 40])
        // They travel with the group, as the other members' phones read it.
        let extra = GroupExtra(meta: "", presence: [:], memberOrder: ["me", "p"], who: nil, defaults: ["me": 60, "p": 40])
        let back = try? Wire.decode(GroupExtra.self, from: Wire.object(extra))
        #expect(back?.defaults == ["me": 60, "p": 40])
    }

    @Test func r17DeletingAGroupWithBalancesSaysWhatsOpen() {
        let store = makeStore()
        let group = flat(store)
        #expect(store.openBalancesLine(group) == nil)
        store.addGroupExpense(groupID: group, title: "Groceries", amount: 1_200, paidBy: "me", splits: ["me": 400, "a": 400, "b": 400],
                              category: .groceries, source: "UPI")
        let line = store.openBalancesLine(group)
        #expect(line?.contains("Asha Rao owes you ₹400") == true)
        store.askDeleteGroup(group)
        #expect(store.confirm?.message.contains("Still open") == true)
        #expect(store.confirm?.actionLabel == "Delete anyway")
        #expect(store.groups[group] != nil)  // nothing goes until you say so
    }

    @Test func r19SettleUpConfirmedByTheBank() {
        let store = makeStore()
        let group = flat(store)
        store.addGroupExpense(groupID: group, title: "Dinner", amount: 1_500, paidBy: "a", splits: ["me": 500, "a": 500, "b": 500],
                              category: .food, source: "UPI")
        store.recordSettlement(groupID: group, from: "me", to: "a", amount: 500, method: "UPI")
        #expect(store.settlements[0].bankConfirmed == nil)
        let rows = store.txns.count
        var alert = ParsedAlert(direction: .debit, amount: 500, name: "Asha Rao",
                                raw: "Rs 500.00 debited from A/c XX0937 to VPA asha@okhdfc (ASHA RAO). UPI Ref 412345678901")
        alert.counterparty = "asha@okhdfc"
        _ = store.ingest(alert, source: "HDFC SMS")
        #expect(store.settlements[0].bankConfirmed == true)
        #expect(store.txns.count == rows)  // not a second row waiting in review
        #expect(store.txns.first { $0.settlementID == store.settlements[0].id }?.rawHash != nil)
        // The flag travels with the settle-up to everyone in the group.
        let extra = SettlementExtra(kind: .settle, day: 3, monthsAgo: 0, bankConfirmed: true)
        let back = try? Wire.decode(SettlementExtra.self, from: Wire.object(extra))
        #expect(back?.bankConfirmed == true)
        let old = try? Wire.decode(SettlementExtra.self, from: ["kind": "settle", "day": 3, "monthsAgo": 0] as [String: Any])
        #expect(old != nil && old?.bankConfirmed == nil)
    }

    @Test func r20MuteOneGroup() {
        let store = makeStore()
        let group = flat(store)
        store.settings.mutedGroups = []
        #expect(!store.isMuted(group))
        store.setMuted(group, true)
        #expect(store.isMuted(group))
        // The settings record the server's push worker reads carries the list.
        let settings = Wire.object(store.settings) as? [String: Any]
        #expect((settings?["mutedGroups"] as? [String]) == [group])
        store.setMuted(group, false)
        #expect(!store.isMuted(group))
    }

    @Test func r21SplittingAnSMSChecksForTheSameBill() {
        let store = makeStore()
        let group = flat(store)
        let theirs = store.addGroupExpense(groupID: group, title: "Pizza", amount: 900, paidBy: "a",
                                           splits: ["me": 300, "a": 300, "b": 300], category: .food, source: "UPI")
        let sms = Txn(id: "sms", title: "DOMINOS", total: 900, share: 900, category: .food, source: "HDFC SMS",
                      day: store.today, minute: 600, status: .review, rawHash: "h1")
        store.txns.insert(sms, at: 0)
        let expenses = store.groupExpenses.count
        store.askSplit("sms", with: group)
        #expect(store.groupExpenses.count == expenses)  // asked, not added
        #expect(store.confirm?.otherLabel == "Add it anyway")
        store.confirm?.action()
        let linked = store.txn("sms")
        #expect(linked?.groupExpenseID == theirs && linked?.share == 300 && linked?.status == .logged)
        #expect(store.groupExpenses.count == expenses)
        // One row for your share, the bank's, not the share row the expense made too.
        #expect(store.txns.filter { $0.groupExpenseID == theirs }.count == 1)

        // "Add it anyway" adds a second expense.
        let fresh = makeStore()
        let flat2 = flat(fresh)
        fresh.addGroupExpense(groupID: flat2, title: "Pizza", amount: 900, paidBy: "a",
                              splits: ["me": 300, "a": 300, "b": 300], category: .food, source: "UPI")
        fresh.txns.insert(Txn(id: "sms2", title: "DOMINOS", total: 900, share: 900, category: .food, source: "HDFC SMS",
                              day: fresh.today, minute: 700, status: .review, rawHash: "h2"), at: 0)
        fresh.askSplit("sms2", with: flat2)
        fresh.confirm?.other?()
        #expect(fresh.groupExpenses.count == 2)
        #expect(fresh.txn("sms2")?.groupExpenseID != nil)
    }
}
