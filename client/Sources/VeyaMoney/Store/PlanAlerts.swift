import SwiftUI
import UserNotifications

/// Plan and goal alerts (edge case S27), each behind its switch in Settings › Notifications:
/// - Money plan: "payday: move your savings" on each payday, and a bucket running ahead of its pace.
/// - Goals: a nudge on the 20th when a dated goal's month isn't covered yet.
/// And Save first's payday step (S19): one tap adds the month's amount to the goals you picked.
extension AppStore {
    // MARK: - Save first on payday

    /// The goals Save first tops up on payday, and what each gets: the plan's amount shared out evenly between
    /// everything picked (a SIP's share goes out with its own bill).
    var saveFirstShares: [(goalID: String, amount: Int)] {
        guard plan != nil, planner.style == .saveFirst else { return [] }
        let s = planner.styleSettings
        let picked = s.saveFirstGoals
        guard !picked.isEmpty else { return [] }
        let share = monthlyIncome * s.saveFirstPercent / 100 / picked.count
        return picked.compactMap { key in
            guard key.hasPrefix("goal:") else { return nil }
            let id = String(key.dropFirst(5))
            return goals.contains { $0.id == id } && share > 0 ? (id, share) : nil
        }
    }

    /// Save first's amounts already went into the goals this month.
    var saveFirstDone: Bool { planner.savings.contains { $0.id.hasPrefix("savefirst-") } }

    /// Payday has come this month (a monthly income's day has passed, or one is marked received).
    var paydayPassed: Bool {
        planner.incomes.contains { $0.frequency == .monthly && ($0.day <= today || $0.receivedThisMonth) }
    }

    /// Adds this month's Save first amounts to the picked goals, once a month.
    func saveFirstNow() {
        let shares = saveFirstShares
        guard !shares.isEmpty, !saveFirstDone else { return }
        for share in shares {
            guard let index = goals.firstIndex(where: { $0.id == share.goalID }) else { continue }
            goals[index].saved += share.amount
            goals[index].contributions.append(Contribution(who: "You", amount: share.amount, id: nextID("c"), day: today,
                                                           month: DayCalendar.monthText(monthIndex)))
            planner.savings.append(SavingsEntry(id: "savefirst-\(share.goalID)", title: goals[index].name, amount: share.amount, day: today,
                                                goalID: share.goalID))
        }
        let total = shares.reduce(0) { $0 + $1.amount }
        showToast("\(inr(total)) saved first · into \(shares.count) goal\(shares.count == 1 ? "" : "s")")
    }

    /// What the payday reminder says: Save first's goals, or the plan's savings buckets.
    var paydayMessage: (body: String, canAdd: Bool)? {
        guard let plan else { return nil }
        let shares = saveFirstShares
        if !shares.isEmpty {
            let names = shares.compactMap { share in goals.first { $0.id == share.goalID }?.name }
            let total = shares.reduce(0) { $0 + $1.amount }
            return ("Add \(inr(total)) to \(Self.list(names)) before you spend. Tap to add it.", true)
        }
        let savings = plan.buckets.filter(\.isSavings)
        let amount = savings.reduce(0) { $0 + target($1) }
        guard amount > 0 else { return nil }
        return ("Move \(inr(amount)) to \(Self.list(savings.map(\.name))) before you spend.", false)
    }

    /// "A", "A and B", "A, B and C".
    static func list(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
    }

    // MARK: - Ahead of pace

    /// Says so, once a month per bucket, when a spending bucket is well ahead of where an even month would have it
    /// by today (a fifth over, and at least ₹500), from the 7th on (fixed costs early on make the first days jumpy).
    func checkPlanPace() {
        guard settings.notifyPlan, let plan, today >= 7 else { return }
        for bucket in plan.buckets where !bucket.isSavings && target(bucket) > 0 {
            let spent = spent(in: bucket.id)
            let expected = expectedByToday(bucket)
            guard spent * 5 > expected * 6, spent - expected >= 500, spent < target(bucket) else { continue }
            let key = "plan-pace-\(DayCalendar.monthText(monthIndex))-\(bucket.id)"
            guard !UserDefaults.standard.bool(forKey: key) else { continue }
            UserDefaults.standard.set(true, forKey: key)
            let message = "\(bucket.name) is ahead of pace: \(inr(spent)) spent, about \(inr(expected)) by today. \(inr(target(bucket) - spent)) left for \(daysLeft) days."
            showToast(message)
            Notifications.shared.post(key, title: "Money plan", body: message, link: "veyamoney://plan")
        }
    }

    // MARK: - Goals behind

    /// Dated goals that aren't reached: what's missing this month, and what next month will ask.
    var goalNudges: [Notifications.GoalNudge] {
        goals.compactMap { goal in
            guard goal.saved < goal.target, let schedule = goalSchedule(goal) else { return nil }
            let gap = max(0, schedule.perMonth - schedule.thisMonth)
            let left = max(0, goal.target - goal.saved)
            let next = schedule.months > 1 ? Int((Double(left) / Double(schedule.months - 1)).rounded(.up)) : 0
            return Notifications.GoalNudge(id: goal.id, name: goal.name, thisMonth: gap, nextMonth: next,
                                           by: Planner.monthYear(schedule.date))
        }
    }
}

// MARK: - Scheduled on the phone

extension Notifications {
    struct GoalNudge: Equatable, Sendable {
        let id: String
        let name: String
        /// Still to add this month to stay on track (0: covered).
        let thisMonth: Int
        /// What next month asks for (0: the date is this month).
        let nextMonth: Int
        let by: String
    }

    struct PlanReminder: Equatable {
        let id: String
        let title: String
        let body: String
        let fire: Date
        let link: String
        /// Has the "Add to goals" button.
        var canAdd = false
    }

    nonisolated static let paydayCategory = "payday"
    nonisolated static let saveFirstAction = "save-first"

    /// Payday reminders at 9:30 am on each monthly payday, this month (unless Save first is already done or the day
    /// has gone) and next; goal nudges at 7 pm on the 20th, this month for a goal whose month isn't covered, and next
    /// month for every dated goal still open. Soonest first.
    nonisolated static func planReminders(paydays: [Int], payday: (body: String, canAdd: Bool)?, paydayDone: Bool,
                                          goals: [GoalNudge], now: Date, calendar: Calendar = .current,
                                          amount: (Int) -> String) -> [PlanReminder] {
        guard let monthStart = calendar.dateInterval(of: .month, for: now)?.start else { return [] }
        var out: [PlanReminder] = []
        for offset in 0...1 {
            guard let month = calendar.date(byAdding: .month, value: offset, to: monthStart),
                  let days = calendar.range(of: .day, in: .month, for: month)?.count else { continue }
            let stamp = calendar.dateComponents([.year, .month], from: month)
            let tag = "\(stamp.year ?? 0)-\(stamp.month ?? 0)"
            func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date? {
                calendar.date(byAdding: .day, value: min(day, days) - 1, to: month)
                    .flatMap { calendar.date(bySettingHour: hour, minute: minute, second: 0, of: $0) }
            }
            if let payday, !(offset == 0 && paydayDone) {
                for day in Set(paydays).sorted() {
                    guard let fire = at(day, 9, 30), fire > now else { continue }
                    out.append(PlanReminder(id: "plan-payday-\(tag)-\(day)", title: "Payday: move your savings", body: payday.body,
                                            fire: fire, link: payday.canAdd ? "veyamoney://payday" : "veyamoney://plan", canAdd: payday.canAdd))
                }
            }
            guard let fire = at(20, 19, 0), fire > now else { continue }
            for goal in goals {
                let gap = offset == 0 ? goal.thisMonth : goal.nextMonth
                guard gap > 0 else { continue }
                out.append(PlanReminder(id: "goal-behind-\(tag)-\(goal.id)", title: "\(goal.name) is behind",
                                        body: "Add \(amount(gap)) this month to reach it by \(goal.by).", fire: fire, link: "veyamoney://goals"))
            }
        }
        return out.sorted { $0.fire < $1.fire }
    }

    /// Redone whenever the plan, incomes, goals or savings change, on each launch and back from the background.
    func schedulePlanReminders() async {
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("plan-") || $0.hasPrefix("goal-") }
        center.removePendingNotificationRequests(withIdentifiers: old)
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }
        let add = UNNotificationAction(identifier: Self.saveFirstAction, title: "Add to goals", options: [.foreground])
        center.setNotificationCategories([UNNotificationCategory(identifier: Self.paydayCategory, actions: [add], intentIdentifiers: [])])
        let store = AppStore.shared
        let paydays = store.planner.incomes.filter { $0.frequency == .monthly }.map(\.day)
        let reminders = Self.planReminders(paydays: store.settings.notifyPlan ? paydays : [], payday: store.paydayMessage,
                                           paydayDone: store.saveFirstDone,
                                           goals: store.settings.notifyGoals ? store.goalNudges : [], now: Date(), amount: store.inr)
        for reminder in reminders {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            content.threadIdentifier = "plan"
            content.userInfo = ["link": reminder.link]
            if reminder.canAdd { content.categoryIdentifier = Self.paydayCategory }
            let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.fire)
            try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }
}

/// What the payday and goal reminders are worked out from, so they're redone when any of it changes.
struct PlanReminderInputs: Equatable {
    let plan: MoneyPlan?
    let style: PlanStyle
    let settings: PlanStyleSettings
    let incomes: [Income]
    let goals: [Goal]
    let dates: [String: Date]
    let savings: [SavingsEntry]
    let switches: [Bool]

    @MainActor init(_ store: AppStore) {
        plan = store.planner.plan
        style = store.planner.style
        settings = store.planner.styleSettings
        incomes = store.planner.incomes
        goals = store.goals
        dates = store.planner.goalDates
        savings = store.planner.savings
        switches = [store.settings.notifyPlan, store.settings.notifyGoals]
    }
}
