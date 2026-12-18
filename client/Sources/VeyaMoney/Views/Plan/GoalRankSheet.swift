import SwiftUI

/// Drag goals into the order money should go to them. Grow lists them in the same order.
struct GoalRankSheet: View {
    @Environment(AppStore.self) private var store
    @DismissDrawer private var dismiss
    @State private var order: [Goal] = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(order) { goal in
                        HStack(spacing: 12) {
                            Text("\((order.firstIndex(of: goal) ?? 0) + 1)")
                                .font(Knead.font(13, .bold))
                                .monospacedDigit()
                                .foregroundStyle(Theme.subtle)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(goal.name).font(Knead.font(15, .semibold))
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(store.planner.goalDates[goal.id].map { "By \(Planner.monthYear($0))" } ?? "No date")
                                    .font(Knead.font(12)).foregroundStyle(Theme.subtle)
                            }
                        }
                        .listRowBackground(Theme.card)
                    }
                    .onMove { from, to in order.move(fromOffsets: from, toOffset: to) }
                } footer: {
                    Text("Drag to rank. The first goal gets this month's money first in the plan. Grow lists your goals in this order too.")
                        .font(Knead.font(12))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Section {
                    Button("Soonest date first") {
                        store.rankGoalsByDate()
                        dismiss()
                    }
                    .font(Knead.font(15, .semibold))
                    .listRowBackground(Theme.card)
                }
            }
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            .background(Knead.ground.ignoresSafeArea())
            .navigationTitle("Rank your goals")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.rankGoals(order.map(\.id))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .drawerHeight(.medium, expandable: true)
        .onAppear { if order.isEmpty { order = store.rankedGoals } }
    }
}
