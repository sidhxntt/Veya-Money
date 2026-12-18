import SwiftUI

/// "Looks like it repeats": payments seen most months that aren't tracked yet.
struct RepeatSuggestionsCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let suggestions = store.recurringSuggestions
        if !suggestions.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel("Looks like it repeats")
                ForEach(suggestions) { suggestion in
                    SuggestionRow(suggestion: suggestion)
                }
            }
        }
    }
}

/// Your own monthly entries (salary, rent you collect, a gym fee…) with log now, skip and undo.
struct MonthlyEntriesCard: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let items = store.recurringThisMonth.filter { if case .entry = $0.kind { return true } else { return false } }
        FormCard(title: "Monthly entries") {
            if items.isEmpty {
                Text("Nothing repeats yet. Turn on \"Repeat every month\" when you add something, or tap + above.")
                    .font(.system(size: 14)).foregroundStyle(Till.ink2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            }
            ForEach(items) { item in
                RecurringItemRow(item: item)
                if item.id != items.last?.id { RowDivider() }
            }
            if !items.isEmpty {
                RowDivider()
                ActionRow(label: "Manage repeats") { store.push(.recurring) }
            }
        }
    }
}

private struct RecurringItemRow: View {
    @Environment(AppStore.self) private var store
    let item: RecurringItem

    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
                    Image(systemName: LineIcon.line(item.symbol))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Till.ink)
                        .frame(width: 42, height: 42)
                        .background(shape.fill(item.color.opacity(item.done ? 0.35 : 1)))
                        .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                        .overlay(alignment: .bottomTrailing) {
                            if item.done {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .heavy))
                                    .foregroundStyle(.white)
                                    .frame(width: 18, height: 18)
                                    .background(Circle().fill(Till.good))
                                    .overlay(Circle().strokeBorder(Till.tile, lineWidth: 2))
                                    .offset(x: 5, y: 5)
                            }
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(item.done ? Till.ink2 : Till.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("\(dayText) · \(item.detail)")
                            .font(.system(size: 12))
                            .foregroundStyle(!item.done && item.day <= store.today + 2 ? Color(hex: 0xFFB547) : Till.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .trailing, spacing: 4) {
                Text((item.moneyIn ? "+" : "") + store.inr(item.amount))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(item.done ? Till.ink2 : item.moneyIn ? Till.good : Till.ink)
                action
            }
        }
        .frame(minHeight: 62)
        .padding(.vertical, 2)
    }

    private var dayText: String {
        if item.day == store.today { return "Today" }
        if item.day == store.today + 1 { return "Tomorrow" }
        return "\(item.day) \(store.monthShort)"
    }

    @ViewBuilder
    private var action: some View {
        switch item.kind {
        case .bill(let id):
            SmallButton(title: item.done ? "Paid" : "Mark paid", style: item.done ? .done : .dark, height: 28) {
                withAnimation(.snappy) { store.markBillPaid(id) }
            }
        case .emi(let id):
            SmallButton(title: item.done ? "Paid" : "Mark paid", style: item.done ? .done : .dark, height: 28) {
                withAnimation(.snappy) { store.toggleEMIPaid(id) }
            }
        case .subscription:
            Text(item.done ? "Renewed" : "Auto-renews")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Till.ink2)
        case .entry(let id):
            if item.done {
                let skipped = store.recurring.first { $0.id == id }?.skipped ?? false
                SmallButton(title: skipped ? "Undo skip" : "Logged", style: skipped ? .outline : .done, height: 28) {
                    if skipped { withAnimation(.snappy) { store.setRecurringSkipped(id, false) } }
                }
            } else {
                Menu {
                    Button { store.logRecurringNow(id) } label: { Label("Log it now", systemImage: "checkmark") }
                    Button { store.setRecurringSkipped(id, true) } label: { Label("Skip this month", systemImage: "forward") }
                    Button { store.push(.recurring) } label: { Label("Edit repeats", systemImage: "slider.horizontal.3") }
                } label: {
                    Text("Log")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Till.ground)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(Capsule().fill(Till.ink))
                }
            }
        }
    }

    private func open() {
        switch item.kind {
        case .bill(let id): store.push(.bill(id))
        case .emi(let id): store.sheet = .emi(id)
        case .subscription: store.push(.bills)
        case .entry(let id):
            if let txn = store.txns.first(where: { $0.recurringID == id && $0.monthsAgo == 0 }) {
                store.push(.transaction(txn.id))
            } else {
                store.push(.recurring)
            }
        }
    }
}

private struct SuggestionRow: View {
    @Environment(AppStore.self) private var store
    let suggestion: RecurringSuggestion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                CategoryIcon(category: suggestion.category, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(suggestion.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Till.ink).fixedSize(horizontal: false, vertical: true)
                    Text("About \(store.inr(suggestion.amount)) around the \(Planner.ordinalDay(suggestion.day)) · seen in \(suggestion.months) months")
                        .font(.system(size: 12)).foregroundStyle(Till.ink2)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Button {
                    withAnimation(.snappy) { store.dismissRecurring(suggestion) }
                } label: {
                    Text("Not monthly")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Till.ink)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(Capsule().fill(Till.tile))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                Button {
                    withAnimation(.snappy) { store.acceptRecurring(suggestion) }
                } label: {
                    Text("Make it repeat")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Till.ground)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(Capsule().fill(Till.ink))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(shape.fill(Till.tile))
        .overlay(shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
        .padding(.vertical, 4)
        .transition(.opacity)
    }
}
