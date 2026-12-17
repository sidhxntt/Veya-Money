import Foundation

/// Goals over time: dated amounts, a date that passes, a target that's years away, the emergency fund
/// switch, the two ways a goal ends, and the order goals are funded in.
enum GoalMath {
    /// Goals in the order money goes to them: dated ones by date and then the rest, until you rank them yourself.
    static func ranked(_ goals: [Goal], dates: [String: Date], byHand: Bool) -> [Goal] {
        guard !byHand else { return goals }
        let indexed = Array(goals.enumerated())
        return indexed.sorted { a, b in
            switch (dates[a.element.id], dates[b.element.id]) {
            case let (x?, y?): return x != y ? x < y : a.offset < b.offset
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return a.offset < b.offset
            }
        }.map(\.element)
    }
}

extension AppStore {
    // MARK: Order

    /// Goals still being saved for, in the order money goes to them (`GoalMath.ranked`).
    var rankedGoals: [Goal] {
        GoalMath.ranked(goals.filter { !$0.isArchived }, dates: planner.goalDates, byHand: planner.goalsRanked == true)
    }

    /// Goals finished with "I spent it", newest first.
    var finishedGoals: [Goal] { goals.filter(\.isArchived).reversed() }

    /// Your own order for the goals, from the rank sheet. Finished goals keep their places after them.
    func rankGoals(_ ids: [String]) {
        let byID = Dictionary(goals.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let ordered = ids.compactMap { byID[$0] }
        goals = ordered + goals.filter { !ids.contains($0.id) }
        planner.goalsRanked = true
    }

    /// Back to soonest date first.
    func rankGoalsByDate() {
        let ordered = GoalMath.ranked(goals.filter { !$0.isArchived }, dates: planner.goalDates, byHand: false)
        goals = ordered + goals.filter(\.isArchived)
        planner.goalsRanked = false
    }

    // MARK: Emergency fund

    /// The emergency fund: the goal with the switch on (or, for older goals, "emergency" in its name).
    var emergencyFund: Goal? { goals.first { $0.groupID == nil && !$0.isArchived && $0.isEmergencyFund } }

    /// Makes a goal the emergency fund, or not. Only one goal is the emergency fund at a time.
    func setEmergencyFund(_ goalID: String, _ on: Bool) {
        for index in goals.indices {
            if goals[index].id == goalID {
                goals[index].isEmergency = on
            } else if on, goals[index].isEmergencyFund {
                goals[index].isEmergency = false
            }
        }
        let name = goals.first { $0.id == goalID }?.name ?? "Goal"
        showToast(on ? "\(name) is your emergency fund" : "\(name) is no longer your emergency fund")
    }

    // MARK: Dates

    /// The goal's date is in a month that's over and it isn't reached yet.
    func isOverdue(_ goal: Goal) -> Bool {
        guard let date = planner.goalDates[goal.id], goal.saved < goal.target, !goal.isArchived else { return false }
        return date < AppCalendar.startOfMonth(todayDate)
    }

    /// A new date for an overdue goal, `months` from this month.
    func moveGoalDate(_ goalID: String, monthsFromNow months: Int) {
        let start = AppCalendar.startOfMonth(todayDate)
        let date = Calendar(identifier: .gregorian).date(byAdding: .month, value: max(0, months), to: start) ?? start
        planner.goalDates[goalID] = date
        showToast("New date: \(Planner.monthYear(date))")
    }

    /// A dated goal three years or more away with money still to save: its target is worth a yearly look, since
    /// prices rise. Nothing is projected: no growth rate, no future cost. The same line as Grow's bands.
    func isLongGoal(_ goal: Goal) -> Bool {
        guard let schedule = goalSchedule(goal), goal.saved < goal.target else { return false }
        return schedule.months - 1 >= GrowBand.mixedFromMonths
    }

    // MARK: Endings

    /// "I spent it": the goal is archived, out of the list, the plan and Grow. What was saved stays on it.
    func spentGoal(_ goalID: String) {
        guard let index = goals.firstIndex(where: { $0.id == goalID }) else { return }
        goals[index].archived = true
        if goals[index].isEmergency == true { goals[index].isEmergency = false }
        showToast("\(goals[index].name) finished. It's kept under Finished.")
    }

    /// "Keep saving": the target goes up and the goal carries on.
    func keepSaving(_ goalID: String, newTarget: Int) {
        guard let index = goals.firstIndex(where: { $0.id == goalID }), newTarget > goals[index].saved else { return }
        goals[index].target = newTarget
        goals[index].archived = nil
        showToast("\(goals[index].name): new target \(inr(newTarget))")
    }

    /// Brings a finished goal back to the list.
    func reopenGoal(_ goalID: String) {
        guard let index = goals.firstIndex(where: { $0.id == goalID }) else { return }
        goals[index].archived = nil
        showToast("\(goals[index].name) is back in your goals")
    }

    // MARK: Entries

    /// Whether an amount went in this month: by its date when it has one, else by how many went in this month.
    func addedThisMonth(_ goal: Goal, at index: Int) -> Bool {
        guard goal.contributions.indices.contains(index) else { return false }
        if let date = goal.contributions[index].date {
            return Calendar(identifier: .gregorian).isDate(date, equalTo: Date(), toGranularity: .month)
        }
        let thisMonth = planner.savings.filter { $0.goalID == goal.id }.count
        return index >= goal.contributions.count - thisMonth
    }

    /// "12 Dec", "Mar 2026", or nil for an undated amount.
    func addedOn(_ contribution: Contribution) -> String? {
        guard let date = contribution.date else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_IN")
        let calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = calendar.isDate(date, equalTo: Date(), toGranularity: .year) ? "d MMM" : "d MMM yyyy"
        return formatter.string(from: date)
    }
}
