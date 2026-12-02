import SwiftUI

/// Full goal cards with everyone's contributions.
struct GoalsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if store.goals.isEmpty {
                    GoalIdeasEntry()
                }
                ForEach(store.goals) { goal in
                    GoalCard(goal: goal)
                        .contentShape(Rectangle())
                        .onTapGesture { store.push(.goal(goal.id)) }
                        .contextMenu {
                            Button("Edit goal", systemImage: "pencil") { store.push(.editGoal(goal.id)) }
                            Button("Delete goal", systemImage: "trash", role: .destructive) { store.askDeleteGoal(goal.id) }
                        }
                        .accessibilityAction(named: "Open") { store.push(.goal(goal.id)) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        .kneadScreen("Goals")
    }
}

private struct GoalCard: View {
    @Environment(AppStore.self) private var store
    let goal: Goal

    var body: some View {
        let reached = goal.progress >= 1
        let group = goal.groupID.flatMap { store.groups[$0] }
        WhiteCard {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(group.map { "Group goal · \($0.name)" } ?? "Personal goal").font(Knead.font(12)).foregroundStyle(Theme.subtle)
                    Text(goal.name).font(Knead.font(17, .semibold))
                }
                Spacer()
                Text(reached ? "Reached!" : "\(Int((goal.progress * 100).rounded()))%")
                    .font(Knead.font(13, .bold))
                    .foregroundStyle(reached ? Theme.green : Theme.ink)
            }
            ProgressBar(fraction: goal.progress, color: Knead.kind(2), height: 10, track: Theme.line)
            HStack {
                (Text(store.inr(goal.saved)).bold() + Text(" saved")).font(Knead.font(14))
                Spacer()
                Text(reached ? "Target \(store.inr(goal.target))" : "\(store.inr(goal.target - goal.saved)) to go")
                    .font(Knead.font(14)).foregroundStyle(Theme.subtle)
            }
            targetDateRow(reached: reached)
            if !goal.contributions.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(Array(goal.contributions.enumerated()), id: \.offset) { _, c in
                        Text("\(c.who) · \(store.inr(c.amount))")
                            .font(Knead.font(12))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().fill(Theme.chip)).overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                    }
                }
            }
            PrimaryButton(title: "Add money") { store.sheet = .contribute(goal.id) }
        }
    }

    /// When the goal should be reached, a month at a time, and what that needs each month.
    @ViewBuilder
    private func targetDateRow(reached: Bool) -> some View {
        let schedule = store.goalSchedule(goal)
        let calendar = Calendar(identifier: .gregorian)
        StepperRow(label: "Reach it by", value: schedule.map { Planner.monthYear($0.date) } ?? "No date",
                   minus: {
                       guard let date = schedule?.date else { return }
                       let earlier = calendar.date(byAdding: .month, value: -1, to: date) ?? date
                       // Stepping back past this month clears the date.
                       store.setGoalDate(goal.id, earlier < AppCalendar.startOfMonth(store.todayDate) ? nil : earlier)
                   },
                   plus: {
                       let start = schedule?.date ?? store.todayDate
                       store.setGoalDate(goal.id, calendar.date(byAdding: .month, value: 1, to: start))
                   })
        if let schedule, !reached {
            let onTrack = schedule.thisMonth >= schedule.perMonth
            Text(onTrack
                 ? "\(store.inr(schedule.perMonth)) a month gets you there. This month is done."
                 : "\(store.inr(schedule.perMonth)) a month gets you there. \(store.inr(schedule.perMonth - schedule.thisMonth)) to add this month.")
                .font(Knead.font(13, .medium))
                .foregroundStyle(onTrack ? Theme.green : Theme.warn)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
