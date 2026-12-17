import SwiftUI

/// Last month's unspent money, once at the start of a month: roll it into this month, send it to a goal, or leave it.
struct MonthEndCard: View {
    @Environment(AppStore.self) private var store
    let left: Int

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let goals = store.rankedGoals.filter { $0.progress < 1 }
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "arrow.uturn.forward.circle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(Color.white.opacity(0.08)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(store.inr(left)) left from \(store.monthFullName(ago: 1))")
                        .font(Knead.font(16, .bold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Unspent in your spending buckets. Add it to \(store.monthName)'s spending, or put it towards a goal.")
                        .font(Knead.font(12)).foregroundStyle(Theme.ink.opacity(0.7))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            FlowLayout {
                SmallButton(title: "Roll over", style: .dark, height: 34) { withAnimation(.snappy) { store.rollOverLeftover() } }
                if !goals.isEmpty {
                    Menu {
                        ForEach(goals) { goal in
                            Button(goal.name) { withAnimation(.snappy) { store.sendLeftover(toGoal: goal.id) } }
                        }
                    } label: {
                        Text("Send to a goal")
                            .font(Knead.font(13, .semibold))
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(Capsule().strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
                    }
                }
                SmallButton(title: "Leave it", style: .outline, height: 34) { withAnimation(.snappy) { store.leaveLeftover() } }
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Color.white.opacity(0.08)))
        .sticker(shape)
    }
}
