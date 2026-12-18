import SwiftUI

// MARK: - Full calendar

/// The whole month as a calendar, in the same style as the date picker: dots under each day for
/// bills and EMIs, subscriptions, your monthly entries and payday. Pick a day to see what's on it.
/// Next month shows what's coming round again.
struct BillsCalendarSheet: View {
    @Environment(AppStore.self) private var store
    @DismissDrawer private var dismiss
    /// The day the Bills screen is showing; set when you pick one this month.
    @Binding var filterDay: Int?
    /// 0 for this month, -1 for next month.
    @State private var monthsAgo = 0
    @State private var picked: Int?

    init(filterDay: Binding<Int?>) {
        _filterDay = filterDay
        _picked = State(initialValue: filterDay.wrappedValue)
    }

    private struct DayItem: Identifiable {
        let id: String
        let title: String
        let detail: String
        let amount: Int
        let color: Color
        let symbol: String
        let done: Bool
        let moneyIn: Bool
        /// Counts as spending. A card bill or a saving goes out too, but isn't spending: Bills' own "still to come"
        /// leaves those out, so the total here says how much of it they are.
        var spending = true
    }

    private var isCurrent: Bool { monthsAgo == 0 }

    /// Everything on each day of the shown month.
    private var itemsByDay: [Int: [DayItem]] {
        var out: [Int: [DayItem]] = [:]
        func add(_ day: Int, _ item: DayItem) { out[day, default: []].append(item) }
        let amber = ChartTone.orange
        let purple = ChartTone.plum
        for bill in store.bills {
            add(bill.due, DayItem(id: "b\(bill.id)", title: bill.name, detail: "Bill · \(bill.repeats)", amount: bill.amount,
                                  color: amber, symbol: bill.category.symbol, done: isCurrent && bill.paid, moneyIn: false,
                                  spending: !bill.notSpending))
        }
        for emi in store.planner.emis where isCurrent || emi.monthsLeft > (emi.paidThisMonth ? 0 : 1) {
            add(emi.day, DayItem(id: "e\(emi.id)", title: "\(emi.name) EMI", detail: "EMI · \(emi.monthsLeft) left", amount: emi.amount,
                                 color: amber, symbol: "calendar.badge.clock", done: isCurrent && emi.paidThisMonth, moneyIn: false))
        }
        for sub in store.subscriptions {
            guard let day = sub.renews.split(separator: " ").first.flatMap({ Int($0) }) else { continue }
            add(day, DayItem(id: "s\(sub.id)", title: sub.name, detail: "Subscription", amount: store.subscriptionShare(sub),
                             color: purple, symbol: "repeat",
                             done: isCurrent && day < store.today && !store.subscriptionAwaited(sub), moneyIn: false))
        }
        for entry in store.recurring where entry.enabled {
            let logged = store.txns.contains { $0.recurringID == entry.id && $0.monthsAgo == 0 }
            add(entry.day, DayItem(id: "r\(entry.id)", title: entry.title, detail: "Repeats monthly · \(entry.source)", amount: entry.amount,
                                   color: entry.kind == .income ? Till.good : Till.ink,
                                   symbol: entry.kind == .income ? (entry.incomeType ?? .other).symbol : entry.category.symbol,
                                   done: isCurrent && (logged || entry.skipped), moneyIn: entry.kind == .income))
        }
        for income in store.planner.incomes where income.frequency == .monthly {
            add(income.day, DayItem(id: "i\(income.id)", title: income.name, detail: "Payday", amount: income.amount,
                                    color: Till.good, symbol: "indianrupeesign", done: isCurrent && income.receivedThisMonth,
                                    moneyIn: true))
        }
        return out
    }

    var body: some View {
        let byDay = itemsByDay
        let days = store.daysInMonth(ago: monthsAgo)
        let weekday = Calendar.india.component(.weekday, from: store.date(day: 1, monthsAgo: monthsAgo))
        let lead = weekday - 1
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SheetHeader(title: "Bills calendar", subtitle: isCurrent ? "What's due each day this month" : "What comes round again next month")

                VStack(spacing: 12) {
                    HStack {
                        Text(store.monthTitle(ago: monthsAgo)).font(.system(size: 18, weight: .bold)).tracking(-0.3)
                        Spacer()
                        arrow("chevron.left", label: "This month", enabled: !isCurrent) { monthsAgo = 0 }
                        arrow("chevron.right", label: "Next month", enabled: isCurrent) { monthsAgo = -1 }
                    }
                    HStack(spacing: 0) {
                        ForEach(["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"], id: \.self) { symbol in
                            Text(symbol)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Till.ink2)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
                        ForEach(0..<(lead + days), id: \.self) { cell in
                            if cell < lead {
                                Color.clear.frame(height: 52)
                            } else {
                                dayCell(cell - lead + 1, items: byDay[cell - lead + 1] ?? [])
                            }
                        }
                    }
                    legend
                }
                .padding(16)
                .background(shape.fill(Till.tile))
                .sticker(shape)

                dayList(byDay)

                PrimaryButton(title: isCurrent && picked != nil ? "Show \(picked ?? 0) \(store.monthShort) in Bills" : "Done") {
                    if isCurrent { filterDay = picked }
                    dismiss()
                }
            }
            .padding(20)
            .animation(.snappy, value: monthsAgo)
            .animation(.snappy, value: picked)
        }
        .drawerHeight(.large)
        // A solid ground: `Till.tile` is white at 5%, so as a sheet's background the Bills screen showed through it.
        .drawerBackground(Till.ground)
        .onChange(of: monthsAgo) { _, _ in picked = nil }
    }

    private func dayCell(_ day: Int, items: [DayItem]) -> some View {
        let selected = picked == day
        let isToday = isCurrent && day == store.today
        let past = isCurrent && day < store.today
        let colors = Array(Set(items.map { "\($0.color)" }).sorted().prefix(3))
        let dotColors = colors.compactMap { key in items.first { "\($0.color)" == key }?.color }
        return Button {
            withAnimation(.snappy) { picked = selected ? nil : day }
        } label: {
            VStack(spacing: 4) {
                Text("\(day)")
                    .font(.system(size: 15, weight: selected || isToday ? .bold : .medium))
                    .foregroundStyle(selected ? Till.ground : past && items.isEmpty ? Till.ink3 : Till.ink)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(selected ? Till.ink : Color.clear))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                HStack(spacing: 2) {
                    ForEach(Array(dotColors.enumerated()), id: \.offset) { _, color in
                        Circle().fill(color).frame(width: 6, height: 6)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                    }
                }
                .frame(height: 6)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(day) \(store.monthTitle(ago: monthsAgo))" + (items.isEmpty ? "" : ", \(items.count) due"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var legend: some View {
        HStack(spacing: 12) {
            legendDot(ChartTone.orange, "Bills & EMIs")
            legendDot(ChartTone.plum, "Subscriptions")
            legendDot(Till.good, "Money in")
            legendDot(Till.ink, "Repeats")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func legendDot(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7).overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            Text(text).font(.system(size: 10, weight: .semibold)).foregroundStyle(Till.ink2).lineLimit(1).fixedSize()
        }
    }

    /// What's on the picked day, or the month's total when nothing is picked.
    @ViewBuilder
    private func dayList(_ byDay: [Int: [DayItem]]) -> some View {
        if let picked {
            let items = byDay[picked] ?? []
            FormCard(title: "\(picked) \(store.monthTitle(ago: monthsAgo))") {
                if items.isEmpty {
                    Text("Nothing due this day.")
                        .font(.system(size: 14)).foregroundStyle(Till.ink2)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                }
                ForEach(items) { item in
                    HStack(spacing: 12) {
                        let tile = RoundedRectangle(cornerRadius: 11, style: .continuous)
                        Image(systemName: LineIcon.line(item.symbol))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(item.color == Till.ink ? Till.ground : Color(hex: 0x111317))
                            .frame(width: 34, height: 34)
                            .background(tile.fill(item.color.opacity(item.done ? 0.4 : 1)))
                            .overlay(tile.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(item.done ? Till.ink2 : Till.ink)
                            Text(item.detail + (item.done ? (item.moneyIn ? " · received" : " · paid") : ""))
                                .font(.system(size: 12)).foregroundStyle(item.done ? Till.good : Till.ink2)
                        }
                        Spacer(minLength: 8)
                        Text((item.moneyIn ? "+" : "") + store.inr(item.amount))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(item.moneyIn ? Till.good : (item.done ? Till.ink2 : Till.ink))
                    }
                    .padding(.vertical, 10)
                    if item.id != items.last?.id { RowDivider() }
                }
            }
        } else {
            let all = byDay.values.flatMap { $0 }
            let out = all.filter { !$0.moneyIn }
            let left = out.filter { !$0.done }.reduce(0) { $0 + $1.amount }
            let notSpending: Int = out.filter { !$0.done && !$0.spending }.reduce(0) { $0 + $1.amount }
            // This month, only what hasn't come yet: pay that already arrived isn't "coming in".
            let coming: Int = all.filter { $0.moneyIn && !$0.done }.reduce(0) { $0 + $1.amount }
            FormCard {
                InfoRow(label: isCurrent ? "Still to go out" : "Going out next month", value: store.inr(left))
                if isCurrent && notSpending > 0 {
                    NoteRow(text: "\(store.inr(notSpending)) of that is a card bill or saving, which isn't counted as spending.")
                }
                RowDivider()
                InfoRow(label: isCurrent ? "Still to come in" : "Coming in next month", value: "+" + store.inr(coming), valueColor: Till.good)
                RowDivider()
                NoteRow(text: "Tap a day to see what's on it.")
            }
        }
    }

    private func arrow(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(enabled ? Till.ink : Till.ink3)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Till.tile))
                .overlay(Circle().strokeBorder(enabled ? Till.ink : Color.white.opacity(0.1), lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}
