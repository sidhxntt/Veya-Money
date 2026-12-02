import SwiftUI

// MARK: - Past months

/// Every earlier month that has something logged in it, newest first.
/// Months where nothing was logged (by hand or automatically) are left out.
struct LoggerMonthsView: View {
    @Environment(AppStore.self) private var store
    @State private var page: PastMonthsPage = .overview

    var body: some View {
        let months = store.pastLoggedMonths
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 18) {
                    Color.clear.frame(height: 0).id("top")
                    if months.isEmpty {
                        pastMonthsEmpty
                            .containerRelativeFrame(.vertical, alignment: .center) { length, _ in max(0, length - 60) }
                    } else {
                        switch page {
                        case .overview:
                            MonthsTrendCard(months: months)
                            PastMonthsOverview(months: months)
                            FixedTrendCard(months: months)
                        case .categories:
                            CategoryHeatmap(months: months)
                            CategoryMovers(months: months)
                        case .cashFlow:
                            PastCashFlow(months: months)
                        case .months:
                            FormCard(title: "Months") {
                                ForEach(months, id: \.self) { ago in
                                    MonthRow(monthsAgo: ago, previous: months.first { $0 > ago })
                                    if ago != months.last {
                                        RowDivider().padding(.leading, 60)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, months.isEmpty ? 40 : 120)
                .animation(.snappy, value: page)
            }
            .onChange(of: page) { _, _ in
                withAnimation(.snappy) { proxy.scrollTo("top", anchor: .top) }
            }
        }
        .overlay(alignment: .bottom) {
            if !months.isEmpty {
                ZStack(alignment: .bottom) {
                    LinearGradient(colors: [Till.ground.opacity(0), Till.ground], startPoint: .top, endPoint: .center)
                        .frame(height: 110)
                        .frame(maxWidth: .infinity)
                        .ignoresSafeArea(edges: .bottom)
                        .allowsHitTesting(false)
                    PastMonthsBar(page: $page)
                        .padding(.bottom, 8)
                }
            }
        }
        .tillScreen("Past months")
    }

    /// Nothing from an earlier month yet: months as cards in a hand (Construct's card-fan), fanning
    /// out by themselves, then what will show up here and the way back.
    private var pastMonthsEmpty: some View {
        VStack(spacing: 20) {
            // Made-up months, tagged so nobody mistakes them for real data.
            Text("Example")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Till.ink2)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(Capsule().fill(Till.tile))
            CardFan(cards: [
                .init(id: "oct", name: "October", line: "₹42,300", note: "142 payments · Food the most",
                      tone: 0x2F6BFF, ink: 0xF5F7FF),
                .init(id: "sep", name: "September", line: "₹37,900", note: "128 payments · 12% less than August",
                      tone: 0x141518, ink: 0xF4F4F2),
                .init(id: "aug", name: "August", line: "₹45,100", note: "151 payments · Trip month",
                      tone: 0x0C5B54, ink: 0xECFFFB),
                .init(id: "jul", name: "July", line: "₹39,800", note: "133 payments · Rent and bills",
                      tone: 0xCFE6FF, ink: 0x0A2540),
            ])

            VStack(spacing: 6) {
                Text("No earlier months yet")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Till.ink)
                Text("When \(store.monthName) ends, everything you logged in it moves here as a month of its own, with trends across months.")
                    .font(.system(size: 14))
                    .foregroundStyle(Till.ink2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)

            SmallButton(title: "Back to \(store.monthName)", style: .dark, height: 44) { store.pop() }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Pages

enum PastMonthsPage: String, CaseIterable, Hashable {
    case overview = "Overview"
    case categories = "Categories"
    case cashFlow = "Cash flow"
    case months = "Months"

    var symbol: String {
        switch self {
        case .overview: return "chart.bar.fill"
        case .categories: return "square.grid.2x2.fill"
        case .cashFlow: return "arrow.left.arrow.right"
        case .months: return "list.bullet"
        }
    }
}

/// Floating bar like the Groups Insights one: the picked page grows into a lime pill.
private struct PastMonthsBar: View {
    @Binding var page: PastMonthsPage
    /// One thumb shared by every option, so a switch slides it across instead of fading.
    @Namespace private var thumb

    var body: some View {
        HStack(spacing: 4) {
            ForEach(PastMonthsPage.allCases, id: \.self) { item($0) }
        }
        .padding(6)
        .background(Capsule().fill(Color(hex: 0x1C1C21).opacity(0.94)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
    }

    private func item(_ option: PastMonthsPage) -> some View {
        let selected = page == option
        return Button {
            withAnimation(.snappy) { page = option }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: LineIcon.line(option.symbol)).font(.system(size: 17, weight: .semibold))
                if selected {
                    Text(option.rawValue)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
                }
            }
            .foregroundStyle(selected ? Till.ground : Till.ink2)
            .padding(.horizontal, selected ? 18 : 0)
            .frame(minWidth: 56, minHeight: 52)
            .background { if selected { Capsule().fill(Till.ink).matchedGeometryEffect(id: "thumb", in: thumb) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Up to six latest earlier months, oldest first.
private func recentMonths(_ months: [Int]) -> [Int] { Array(months.prefix(6).reversed()) }

// MARK: Overview: every month side by side

private struct PastMonthsOverview: View {
    @Environment(AppStore.self) private var store
    let months: [Int]

    var body: some View {
        let shown = recentMonths(months)
        let totals = shown.map { (ago: $0, spent: store.monthTotal(ago: $0)) }
        let average = totals.isEmpty ? 0 : totals.reduce(0) { $0 + $1.spent } / totals.count
        let highest = totals.max { $0.spent < $1.spent }
        let lowest = totals.min { $0.spent < $1.spent }
        let moneyIn = shown.reduce(0) { $0 + store.moneyIn(monthsAgo: $1) }
        let spentAll = totals.reduce(0) { $0 + $1.spent }
        let keptPercent = moneyIn > 0 ? max(0, (moneyIn - spentAll) * 100 / moneyIn) : 0
        VStack(spacing: 18) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                stat("Highest", highest.map { store.inr($0.spent) } ?? "—",
                     detail: highest.map { store.monthTitle(ago: $0.ago) } ?? "")
                stat("Lowest", lowest.map { store.inr($0.spent) } ?? "—",
                     detail: lowest.map { store.monthTitle(ago: $0.ago) } ?? "")
                stat("Spent in all", store.inr(spentAll), detail: "\(shown.count) month\(shown.count == 1 ? "" : "s")")
                stat("Kept", moneyIn > 0 ? "\(keptPercent)%" : "—", detail: moneyIn > 0 ? "of \(store.inr(moneyIn)) in" : "no money in logged")
            }
            let notes = takeaways(totals: totals, average: average)
            if !notes.isEmpty {
                FormCard(title: "What stands out") {
                    ForEach(Array(notes.enumerated()), id: \.offset) { index, note in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: LineIcon.line(note.symbol))
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Till.ink)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(Color.white.opacity(0.08)))
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                            Text(note.text)
                                .font(.system(size: 14))
                                .foregroundStyle(Till.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 12)
                        if index < notes.count - 1 { RowDivider() }
                    }
                }
            }
        }
    }

    private func takeaways(totals: [(ago: Int, spent: Int)], average: Int) -> [(symbol: String, text: String)] {
        var out: [(symbol: String, text: String)] = []
        // Rising or falling for the last three months in a row.
        let last3 = totals.suffix(3).map(\.spent)
        if last3.count == 3 {
            if last3[0] < last3[1], last3[1] < last3[2] {
                out.append(("arrow.up.right", "Spending has gone up three months in a row, from \(store.inr(last3[0])) to \(store.inr(last3[2]))."))
            } else if last3[0] > last3[1], last3[1] > last3[2] {
                out.append(("arrow.down.right", "Spending has come down three months in a row, from \(store.inr(last3[0])) to \(store.inr(last3[2]))."))
            }
        }
        if let highest = totals.max(by: { $0.spent < $1.spent }), average > 0 {
            let top = store.spendByCategory(monthsAgo: highest.ago).max { $0.value < $1.value }
            let over = Int((Double(highest.spent - average) / Double(average) * 100).rounded())
            if over >= 15 {
                out.append(("flame.fill", "\(store.monthFullName(ago: highest.ago)) was your biggest month, \(over)% above average" +
                            (top.map { ", mostly \($0.key.label.lowercased()) (\(store.inr($0.value)))" } ?? "") + "."))
            }
        }
        if average > 0 {
            let heading = store.projectedMonthSpend
            let change = Int((Double(heading - average) / Double(average) * 100).rounded())
            if abs(change) >= 10 {
                out.append(("speedometer", "\(store.monthName) is heading for about \(store.inr(heading)), \(abs(change))% \(change > 0 ? "above" : "below") your average month."))
            } else {
                out.append(("checkmark.circle.fill", "\(store.monthName) is on course for an average month, about \(store.inr(heading))."))
            }
        }
        // The month you kept the most of what came in.
        let kept = totals.compactMap { item -> (ago: Int, percent: Int)? in
            let moneyIn = store.moneyIn(monthsAgo: item.ago)
            return moneyIn > 0 ? (item.ago, max(0, (moneyIn - item.spent) * 100 / moneyIn)) : nil
        }
        if let best = kept.max(by: { $0.percent < $1.percent }), kept.count > 1 {
            out.append(("leaf.fill", "You kept the most in \(store.monthFullName(ago: best.ago)): \(best.percent)% of what came in."))
        }
        return out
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
                .minimumScaleFactor(0.6)
            Text(detail).font(.system(size: 12)).foregroundStyle(Till.ink2).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(shape.fill(Till.tile))
        .sticker(shape)
    }
}

// MARK: Fixed and day-to-day, month by month

private struct FixedTrendCard: View {
    @Environment(AppStore.self) private var store
    let months: [Int]

    var body: some View {
        let shown = recentMonths(months) + [0]
        let rows = shown.map { ago in (ago: ago, fixed: store.fixedSpend(monthsAgo: ago), flexible: store.flexibleSpend(monthsAgo: ago)) }
        let firstFixed = rows.first?.fixed ?? 0
        let lastPastFixed = rows.dropLast().last?.fixed ?? 0
        FormCard(title: "Fixed and day-to-day") {
            VStack(alignment: .leading, spacing: 12) {
                // Each month stacked: fixed at the floor, day-to-day on top.
                ValueBars(items: rows.map { row in
                              ValueBars.Item(id: "\(row.ago)", label: store.shortMonthName(ago: row.ago), value: row.fixed + row.flexible,
                                             color: ChartTone.blue,
                                             detail: "fixed \(shortINR(row.fixed)) · day-to-day \(shortINR(row.flexible))",
                                             stack: [RangeBars.Part(value: row.fixed, color: ChartTone.orange),
                                                     RangeBars.Part(value: row.flexible, color: ChartTone.blue)])
                          },
                          height: 160,
                          short: shortINR)
                    .accessibilityLabel("Fixed and day-to-day, month by month")
                HStack(spacing: 14) {
                    legendDot(ChartTone.orange, "Fixed")
                    legendDot(ChartTone.blue, "Day-to-day")
                    Spacer(minLength: 0)
                    Text("\(store.monthShort) is so far").font(.system(size: 11)).foregroundStyle(Till.ink2)
                }
                if rows.count > 2, firstFixed > 0 {
                    let change = lastPastFixed - firstFixed
                    Text(abs(change) * 100 / firstFixed < 5
                         ? "Fixed costs have held steady at about \(store.inr(lastPastFixed)) a month."
                         : "Fixed costs went \(change > 0 ? "up" : "down") \(store.inr(abs(change))) a month since \(store.monthFullName(ago: rows.first?.ago ?? 0)).")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Till.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 12)
        }
    }

    private func legendDot(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 10, height: 10)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(Till.ink).fixedSize()
        }
    }
}

// MARK: Categories: a month-by-category grid

/// One month's categories at a time: pick the month, then spin the ring to read each category,
/// with how it compares to the same category across the other months shown.
private struct CategoryHeatmap: View {
    @Environment(AppStore.self) private var store
    let months: [Int]
    @State private var picked = 0

    var body: some View {
        let shown = recentMonths(months) + [0]
        let byMonth = Dictionary(uniqueKeysWithValues: shown.map { ($0, store.spendByCategory(monthsAgo: $0)) })
        let month = byMonth[picked] ?? [:]
        let rows = month.filter { $0.value > 0 }.sorted { $0.value > $1.value }
        let total = rows.reduce(0) { $0 + $1.value }
        let others = shown.filter { $0 != picked }
        let usual = others.isEmpty ? 0 : others.reduce(0) { $0 + (byMonth[$1]?.values.reduce(0, +) ?? 0) } / others.count
        FormCard(title: "Category by month") {
            VStack(alignment: .leading, spacing: 14) {
                SegmentedPills(options: shown.map { ($0, store.shortMonthName(ago: $0)) }, selection: $picked, height: 32, fontSize: 12)
                if rows.isEmpty {
                    Text("Nothing spent in \(store.monthFullName(ago: picked)).")
                        .font(.system(size: 13)).foregroundStyle(Till.ink2)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    // Colours by rank, so neighbouring slices never share one.
                    DialDonut(title: "\(store.monthFullName(ago: picked)) by category",
                              slices: rows.enumerated().map { index, row in
                                  DialDonut.Slice(label: row.key.label, value: row.value,
                                                  color: ChartTone.seriesAlt[index % ChartTone.seriesAlt.count])
                              },
                              money: { store.inr($0) })
                }
                Text(picked == 0
                     ? "\(store.monthName) so far: \(store.inr(total)) across \(rows.count) categor\(rows.count == 1 ? "y" : "ies")."
                     : "\(store.monthFullName(ago: picked)): \(store.inr(total)) across \(rows.count) categor\(rows.count == 1 ? "y" : "ies")"
                        + (usual > 0 ? ", \(total >= usual ? "above" : "below") the other months' \(store.inr(usual))." : "."))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Till.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 12)
        }
    }
}

/// Which categories moved most in the latest month against their own average.
private struct CategoryMovers: View {
    @Environment(AppStore.self) private var store
    let months: [Int]

    var body: some View {
        let latest = months.first ?? 1
        let before = Array(months.dropFirst().prefix(3))
        let now = store.spendByCategory(monthsAgo: latest)
        let rows = Category.allCases.compactMap { category -> (category: Category, now: Int, usual: Int)? in
            guard !before.isEmpty else { return nil }
            let usual = before.reduce(0) { $0 + (store.spendByCategory(monthsAgo: $1)[category] ?? 0) } / before.count
            let current = now[category] ?? 0
            guard usual > 0 || current > 0 else { return nil }
            return (category, current, usual)
        }
        .sorted { abs($0.now - $0.usual) > abs($1.now - $1.usual) }
        .prefix(5)
        if !rows.isEmpty {
            FormCard(title: "\(store.monthFullName(ago: latest)) against the months before") {
                VStack(alignment: .leading, spacing: 12) {
                    ValueBars(items: rows.map { row in
                                  let diff = row.now - row.usual
                                  return ValueBars.Item(id: row.category.rawValue, label: row.category.label, value: row.now, ghost: row.usual,
                                                        color: ChartTone.of(row.category),
                                                        detail: "\(store.inr(row.now)) · " + (diff == 0 ? "same" : "\(diff > 0 ? "+" : "−")\(store.inr(abs(diff)))"))
                              },
                              short: shortINR)
                        .accessibilityLabel("Categories against the months before")
                    Text("Faint bars are the usual month before it. Touch a bar to compare.")
                        .font(.system(size: 11)).foregroundStyle(Till.ink2)
                }
                .padding(.vertical, 12)
            }
        }
    }
}

// MARK: Cash flow: money in against spending, month by month

private struct PastCashFlow: View {
    @Environment(AppStore.self) private var store
    let months: [Int]

    var body: some View {
        let shown = recentMonths(months) + [0]
        let rows = shown.map { ago in (ago: ago, moneyIn: store.moneyIn(monthsAgo: ago), spent: store.monthTotal(ago: ago)) }
        var income: [IncomeType: Int] = [:]
        for ago in recentMonths(months) {
            for (type, amount) in store.incomeByType(monthsAgo: ago) { income[type, default: 0] += amount }
        }
        let incomeRows = income.sorted { $0.value > $1.value }
        return VStack(spacing: 18) {
            FormCard(title: "Money in and spent") {
                VStack(alignment: .leading, spacing: 12) {
                    // What was spent, with what came in faint behind it.
                    ValueBars(items: rows.map { row in
                                  ValueBars.Item(id: "\(row.ago)", label: store.shortMonthName(ago: row.ago), value: row.spent, ghost: row.moneyIn,
                                                 color: ChartTone.orange,
                                                 detail: "spent \(shortINR(row.spent)) · in \(shortINR(row.moneyIn))")
                              },
                              height: 170,
                              short: shortINR)
                        .accessibilityLabel("Money in and spent")
                    Text("Bars are what you spent; the faint bar behind is what came in. \(store.monthShort) is so far.")
                        .font(.system(size: 11)).foregroundStyle(Till.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 12)
            }

            FormCard(title: "Kept each month") {
                ValueBars(items: rows.map { row in
                              let kept = row.moneyIn - row.spent
                              let percent = row.moneyIn > 0 ? Int((Double(kept) / Double(row.moneyIn) * 100).rounded()) : 0
                              return ValueBars.Item(id: "\(row.ago)", label: store.shortMonthName(ago: row.ago), value: kept,
                                                    color: kept >= 0 ? ChartTone.up : ChartTone.orange,
                                                    detail: row.moneyIn > 0 ? "\(kept >= 0 ? "kept" : "over") \(store.inr(abs(kept))) · \(percent)%" : "no money in")
                          },
                          height: 150,
                          short: { $0 == 0 ? "0" : ($0 > 0 ? "" : "−") + shortINR(abs($0)) })
                    .accessibilityLabel("Kept each month")
                    .padding(.vertical, 12)
            }

            if !incomeRows.isEmpty {
                FormCard(title: "Where money in came from") {
                    DialDonut(title: "Where money in came from",
                              slices: incomeRows.enumerated().map { index, item in
                                  DialDonut.Slice(label: item.key.label, value: item.value, color: ChartTone.seriesAlt[index % ChartTone.seriesAlt.count])
                              },
                              money: { store.inr($0) })
                        .padding(.vertical, 14)
                }
            }
        }
    }
}

/// Monthly totals as bars, oldest on the left and this month (so far) on the right, the average dashed.
private struct MonthsTrendCard: View {
    @Environment(AppStore.self) private var store
    let months: [Int]

    var body: some View {
        // Up to the six latest earlier months, then this month.
        let shown = Array(months.prefix(6).reversed()) + [0]
        let totals = Dictionary(uniqueKeysWithValues: shown.map { ($0, store.monthTotal(ago: $0)) })
        let past = months.prefix(6).map { totals[$0] ?? store.monthTotal(ago: $0) }
        let average = past.isEmpty ? 0 : past.reduce(0, +) / past.count

        FormCard(title: "Month by month") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.inr(average)).font(.system(size: 24, weight: .bold)).tracking(-0.6)
                        Text("average month").font(.system(size: 12)).foregroundStyle(Till.ink2)
                    }
                    Spacer(minLength: 12)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(store.inr(store.totalSpend)).font(.system(size: 15, weight: .semibold))
                        Text("\(store.monthName) so far").font(.system(size: 12)).foregroundStyle(Till.ink2)
                    }
                }
                ValueBars(items: shown.map { ago in
                              ValueBars.Item(id: "\(ago)", label: store.shortMonthName(ago: ago), value: totals[ago] ?? 0,
                                             color: ChartTone.blue,
                                             detail: "\(store.inr(totals[ago] ?? 0))\(ago == 0 ? " so far" : "")")
                          },
                          height: 150,
                          reference: (value: average, label: "avg \(shortINR(average))"),
                          short: shortINR)
                    .accessibilityLabel("Month by month")
                Text("\(store.monthName) is so far. Touch a month to read it.")
                    .font(.system(size: 11)).foregroundStyle(Till.ink2)
            }
            .padding(.vertical, 12)
        }
    }
}

/// One month in the list: a date badge, what it was mostly spent on, and the total.
private struct MonthRow: View {
    @Environment(AppStore.self) private var store
    let monthsAgo: Int
    /// The logged month before this one, for the change arrow.
    let previous: Int?

    var body: some View {
        let total = store.monthTotal(ago: monthsAgo)
        let rows = store.loggedTxns(monthsAgo: monthsAgo)
        let payments = rows.filter { $0.kind == .expense }.count
        let top = store.spendByCategory(monthsAgo: monthsAgo).max { $0.value < $1.value }?.key
        Button {
            store.push(.loggerMonth(monthsAgo))
        } label: {
            HStack(spacing: 14) {
                MonthBadge(month: store.shortMonthName(ago: monthsAgo))
                VStack(alignment: .leading, spacing: 3) {
                    Text(store.monthTitle(ago: monthsAgo))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Till.ink)
                    Text("\(payments) payment\(payments == 1 ? "" : "s")" + (top.map { " · mostly \($0.label.lowercased())" } ?? ""))
                        .font(.system(size: 12))
                        .foregroundStyle(Till.ink2)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(store.inr(total))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Till.ink)
                    if let previous {
                        ChangeLabel(now: total, before: store.monthTotal(ago: previous))
                    }
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(hex: 0x9AA0A9))
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// A small outlined calendar tile with the month's short name.
private struct MonthBadge: View {
    let month: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(spacing: 0) {
            Rectangle().fill(Till.ink).frame(height: 8)
            Text(month.uppercased())
                .font(.system(size: 12, weight: .bold))
                .tracking(0.4)
                .foregroundStyle(Till.ink)
                .frame(maxHeight: .infinity)
        }
        .frame(width: 46, height: 46)
        .background(Till.toneColor)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}

/// "↑ 12%" or "↓ 8%" against the month before. Spending more is the one to notice, so it's red.
private struct ChangeLabel: View {
    let now: Int
    let before: Int

    var body: some View {
        if before > 0 {
            let change = Int((Double(now - before) / Double(before) * 100).rounded())
            Text(change == 0 ? "same" : "\(change > 0 ? "↑" : "↓") \(abs(change))%")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(change > 0 ? Till.bad : Till.good)
        }
    }
}

// MARK: - One month

// MARK: - This week link

struct WeekLink: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let week = store.spend(inOrdinals: store.weekOrdinals)
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Button {
            store.push(.weeklySummary)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Till.ink)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(0.08)))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                VStack(alignment: .leading, spacing: 2) {
                    Text("This week").font(.system(size: 15, weight: .semibold)).foregroundStyle(Till.ink)
                    Text("\(store.inr(week)) in the last 7 days").font(.system(size: 12)).foregroundStyle(Till.ink2)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Till.ink)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(shape.fill(Till.tile))
            .sticker(shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Calendar heat map

/// The month as a grid of days, darker blue where more was spent. Tap a day to see it.
struct MonthCalendar: View {
    @Environment(AppStore.self) private var store
    let monthsAgo: Int
    @State private var selected: Int?

    var body: some View {
        let byDay = store.spendByDay(monthsAgo: monthsAgo)
        let days = store.daysInMonth(ago: monthsAgo)
        let lastDay = monthsAgo == 0 ? store.today : days
        let top = max(1, byDay.values.max() ?? 1)
        // Monday-first offset of the 1st.
        let weekday = Calendar(identifier: .gregorian).component(.weekday, from: store.date(day: 1, monthsAgo: monthsAgo))
        let offset = (weekday + 5) % 7
        let noSpend = (1...lastDay).filter { (byDay[$0] ?? 0) == 0 }.count
        FormCard(title: "Day by day") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 4) {
                    ForEach(["M", "T", "W", "T", "F", "S", "S"].indices, id: \.self) { i in
                        Text(["M", "T", "W", "T", "F", "S", "S"][i])
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Till.ink2)
                            .frame(maxWidth: .infinity)
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                    ForEach(0..<(offset + days), id: \.self) { cell in
                        if cell < offset {
                            Color.clear.frame(height: 34)
                        } else {
                            let day = cell - offset + 1
                            let amount = byDay[day] ?? 0
                            let future = day > lastDay
                            let level = amount == 0 ? 0 : 0.25 + 0.75 * Double(amount) / Double(top)
                            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                            Button {
                                withAnimation(.snappy) { selected = selected == day ? nil : day }
                            } label: {
                                Text("\(day)")
                                    .font(.system(size: 12, weight: selected == day ? .bold : .medium))
                                    .foregroundStyle(future ? Till.ink3 : Till.ink)
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(shape.fill(amount == 0 ? Color.white.opacity(0.08) : ChartTone.blue.opacity(level)))
                                    .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                            }
                            .buttonStyle(.plain)
                            .disabled(future)
                            .accessibilityLabel("\(store.dayLabel(day, monthsAgo: monthsAgo)), \(store.inr(amount))")
                        }
                    }
                }
                Group {
                    if let selected {
                        let count = store.txns.filter { $0.monthsAgo == monthsAgo && $0.day == selected && store.isCounted($0) }.count
                        Text("\(store.dayLabel(selected, monthsAgo: monthsAgo)) · \(store.inr(byDay[selected] ?? 0)) · \(count) payment\(count == 1 ? "" : "s")")
                    } else {
                        Text("\(noSpend) no-spend day\(noSpend == 1 ? "" : "s") · busiest \(busiest(byDay))")
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Till.ink2)
            }
            .padding(.vertical, 12)
        }
    }

    private func busiest(_ byDay: [Int: Int]) -> String {
        guard let best = byDay.max(by: { $0.value < $1.value }), best.value > 0 else { return "none yet" }
        return "\(store.dayLabel(best.key, monthsAgo: monthsAgo)), \(store.inr(best.value))"
    }
}

@MainActor private func shortINR(_ value: Int) -> String {
    if AppStore.shared.settings.hideAmounts { return "₹••" }
    return value >= 1000 ? "₹\((Double(value) / 1000).formatted(.number.precision(.fractionLength(0...1))))k" : "₹\(value)"
}
