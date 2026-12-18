import SwiftUI

// MARK: - Weekly summary

/// The last seven days: what went out, how it compares with the week before, and where it went.
struct WeeklySummaryView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let days = store.weekOrdinals
        let week = store.spend(inOrdinals: days)
        let before = store.spend(inOrdinals: days.map { $0 - 7 })
        let spent = store.weekTxns
        // A refund in these days is listed too: it comes off the total above, so without its row the list added up
        // to more than the figure.
        let range = (store.todayOrdinal - 6)...store.todayOrdinal
        let refunds = store.txns.filter {
            $0.kind == .refund && $0.status == .logged && store.accountCounts($0)
                && range.contains(store.ordinal(day: $0.day, monthsAgo: $0.monthsAgo))
        }
        let rows = (spent + refunds).sorted { store.ordinal(day: $0.day, monthsAgo: $0.monthsAgo) * 10_000 + $0.minute
            > store.ordinal(day: $1.day, monthsAgo: $1.monthsAgo) * 10_000 + $1.minute }
        // A day with only a refund draws as an empty bar, not a negative one.
        let byDay = days.map { max(0, store.spend(onOrdinal: $0)) }
        let noSpend = byDay.filter { $0 == 0 }.count
        let biggest = spent.max { $0.share < $1.share }
        var byCategory: [Category: Int] = [:]
        for t in spent { byCategory[t.category, default: 0] += t.share }
        let topCategory = byCategory.max { $0.value < $1.value }

        return ScrollView {
            VStack(spacing: 18) {
                hero(week: week, before: before)

                FormCard(title: "Each day") {
                    ValueBars(items: days.enumerated().map { index, ordinal in
                                  ValueBars.Item(id: "\(ordinal)", label: weekday(ordinal), value: byDay[index], color: ChartTone.blue,
                                                 detail: "\(store.dateLabel(ordinal)) · \(store.inr(byDay[index]))")
                              },
                              height: 150,
                              reference: (value: week / 7, label: "avg \(shortAmount(week / 7))"),
                              short: shortAmount)
                    .accessibilityLabel("Each of the last 7 days")
                    .padding(.vertical, 12)
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    stat("Per day", store.inr(week / 7), detail: "on average")
                    stat("No-spend days", "\(noSpend)", detail: noSpend == 1 ? "day of the 7" : "days of the 7")
                    stat("Biggest", biggest.map { store.inr($0.share) } ?? "—", detail: biggest?.title ?? "Nothing yet")
                    stat("Most on", topCategory?.key.label ?? "—", detail: topCategory.map { store.inr($0.value) } ?? "Nothing yet")
                }

                if let topic = wrenTopic(week: week, before: before, byCategory: byCategory, biggest: biggest, byDay: byDay) {
                    AskWrenCard(topic: topic)
                }

                if !rows.isEmpty {
                    FormCard(title: "Payments") {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, txn in
                            let label: String = store.dayLabel(txn.day, monthsAgo: txn.monthsAgo)
                            // A heading where the day changes: a row only says its time, and seven days of rows
                            // looked like one.
                            if index == 0 || store.dayLabel(rows[index - 1].day, monthsAgo: rows[index - 1].monthsAgo) != label {
                                Text(label.uppercased())
                                    .font(.system(size: 12, weight: .semibold))
                                    .tracking(0.5)
                                    .foregroundStyle(Till.ink3)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, index == 0 ? 6 : 14)
                                    .padding(.bottom, 2)
                            }
                            TxnRow(txn: txn)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        // Its own name: the seven days up to today, not the calendar week.
        .tillScreen("Last 7 days")
    }

    /// Wren's line about the week: which category moved it most against the week before.
    private func wrenTopic(week: Int, before: Int, byCategory: [Category: Int], biggest: Txn?, byDay: [Int]) -> WrenTopic? {
        guard week > 0, let top = byCategory.max(by: { $0.value < $1.value }) else { return nil }
        let past = Set(store.weekOrdinals.map { $0 - 7 })
        var earlier: [Category: Int] = [:]
        for t in store.txns where store.isCounted(t) && past.contains(store.ordinal(day: t.day, monthsAgo: t.monthsAgo)) {
            earlier[t.category, default: 0] += t.share
        }
        func change(_ category: Category) -> Int { (byCategory[category] ?? 0) - (earlier[category] ?? 0) }
        let moved: Category? = Set(byCategory.keys).union(earlier.keys).max { abs(change($0)) < abs(change($1)) }
        func line(_ totals: [Category: Int]) -> String {
            totals.sorted { $0.value > $1.value }.map { "\($0.key.label) \(store.inrShown($0.value))" }.joined(separator: ", ")
        }
        let take: String
        if before > 0, let moved, change(moved) != 0 {
            let by = change(moved)
            take = "\(moved.label) changed the most: \(store.inr(abs(by))) \(by > 0 ? "more" : "less") than the week before."
        } else {
            take = "\(top.key.label) took \(min(100, wholePercent(top.value, of: week)))% of the week."
        }
        var facts = "Last 7 days: \(store.inrShown(week)); the 7 days before: \(store.inrShown(before))."
        facts += "\nThis week by category: \(line(byCategory))\nThe week before: \(line(earlier))"
        facts += "\nEach day, oldest first: " + byDay.map { store.inrShown($0) }.joined(separator: ", ")
        if let biggest { facts += "\nBiggest payment: \(biggest.title) \(store.inrShown(biggest.share))." }
        return WrenTopic(title: "the last 7 days", take: take, question: "What made this week different?", facts: facts)
    }

    private func hero(week: Int, before: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let change = before > 0 ? Int((Double(week - before) / Double(before) * 100).rounded()) : 0
        return VStack(alignment: .leading, spacing: 8) {
            // On the blue card the quiet lines are soft white, not grey, so they read.
            Text("Last 7 days").font(.system(size: 15)).foregroundStyle(.white.opacity(0.75))
            Text(store.inr(week))
                .font(.system(size: 40, weight: .semibold))
                .tracking(-1.2)
                .foregroundStyle(Till.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text("\(store.shortDate(store.weekOrdinals.first ?? 0)) – \(store.shortDate(store.todayOrdinal)) · your share only")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.75))
            if before > 0 {
                Text(change == 0 ? "Same as the week before"
                                 : "\(change > 0 ? "↑" : "↓") \(abs(change))% on the week before (\(store.inr(before)))")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Till.ink)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(Capsule().fill(Color.white.opacity(0.18)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.5))
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background(shape.fill(Till.toneColor))
        .sticker(shape)
    }

    private func stat(_ label: String, _ value: String, detail: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(Till.ink2)
            Text(value)
                .font(.system(size: 20, weight: .bold))
                .tracking(-0.4)
                .foregroundStyle(Till.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(detail)
                .font(.system(size: 12))
                .foregroundStyle(Till.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(shape.fill(Till.tile))
        .sticker(shape)
    }

    private func weekday(_ ordinal: Int) -> String {
        Formatters.date("EEE").string(from: store.date(ordinal: ordinal))
    }

    private func shortAmount(_ value: Int) -> String {
        if store.settings.hideAmounts { return "₹••" }
        return value >= 1000 ? "₹\((Double(value) / 1000).formatted(.number.precision(.fractionLength(0...1))))k" : "₹\(value)"
    }
}

// MARK: - Recurring entries

/// Nothing repeats yet: five floating tiles of what usually comes round each month, then how to start.
private struct RecurringEmptyState: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(spacing: 22) {
            FloatTiles()
                .padding(.top, 8)

            VStack(spacing: 8) {
                Text("Nothing repeats yet")
                    .font(Almanac.font(22, .bold))
                    .foregroundStyle(Till.ink)
                Text("Turn on \"Repeat every month\" when you add something, and it logs itself on that day.")
                    .font(Almanac.font(15, .medium))
                    .foregroundStyle(Till.ink2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)

            Button { store.push(.addExpense) } label: {
                Text("Add an entry")
                    .font(Almanac.font(16, .semibold))
                    .foregroundStyle(Till.ground)
                    .padding(.horizontal, 26)
                    .frame(height: 48)
                    .background(Capsule().fill(.white))
            }
            .buttonStyle(TillPress())
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 24)
    }
}

/// Everything that logs itself each month: salary, rent you collect, a gym fee, milk.
struct RecurringView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let items = store.recurring.sorted { $0.day < $1.day }
        let monthlyIn = items.filter { $0.enabled && $0.kind == .income }.reduce(0) { $0 + $1.amount }
        let monthlyOut = items.filter { $0.enabled && $0.kind == .expense }.reduce(0) { $0 + $1.amount }
        ScrollView {
            VStack(spacing: 18) {
                if items.isEmpty {
                    // In the middle of the screen (less the list's own top and bottom padding).
                    RecurringEmptyState()
                        .containerRelativeFrame(.vertical, alignment: .center) { height, _ in height - 46 }
                } else {
                    FormCard(title: "Every month") {
                        ForEach(items) { item in
                            RecurringRow(item: item)
                            if item.id != items.last?.id { RowDivider().padding(.leading, 56) }
                        }
                    }
                    FormCard {
                        InfoRow(label: "Money in each month", value: "+" + store.inr(monthlyIn), valueColor: Till.good)
                        RowDivider()
                        InfoRow(label: "Spending each month", value: store.inr(monthlyOut))
                        RowDivider()
                        ActionRow(label: "Add a repeating entry") { store.push(.addExpense) }
                    }
                    FormCard {
                        NoteRow(text: "Each one is logged on its day. If your bank's SMS for it arrives later, it's matched to the entry instead of being logged twice. Salary and other planned income live in your money plan in Goals & plans.")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        .tillScreen("Repeats every month")
    }
}

private struct RecurringRow: View {
    @Environment(AppStore.self) private var store
    let item: Recurring

    var body: some View {
        HStack(spacing: 12) {
            if item.kind == .income {
                IncomeIcon(type: item.incomeType ?? .other, size: 40)
            } else {
                CategoryIcon(category: item.category, size: 40)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Till.ink).fixedSize(horizontal: false, vertical: true)
                Text("\(item.kind == .income ? "+" : "")\(store.inr(item.amount)) · on the \(item.day) · \(item.source)")
                    .font(.system(size: 12)).foregroundStyle(Till.ink2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(get: { item.enabled }, set: { store.setRecurringEnabled(item.id, $0) }))
                .labelsHidden()
                .tint(Till.ink)
        }
        .padding(.vertical, 12)
        .contextMenu {
            Button("Stop repeating", role: .destructive) { store.deleteRecurring(item.id) }
        }
        .swipeActions {
            Button("Stop", role: .destructive) { store.deleteRecurring(item.id) }
                .tint(Till.bad)
        }
        .accessibilityElement(children: .combine)
    }
}
