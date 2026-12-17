import SwiftUI

// MARK: - Maths for the month's insights

private extension AppStore {
    /// Up to three logged months before `month`, to compare against.
    func usualMonths(before month: Int) -> [Int] { Array(pastLoggedMonths.filter { $0 > month }.prefix(3)) }

    /// Running total of counted spending, one value per day, for a month.
    func cumulative(monthsAgo: Int, through lastDay: Int) -> [Int] {
        let byDay = spendByDay(monthsAgo: monthsAgo)
        var total = 0
        return (1...max(1, lastDay)).map { day in
            total += byDay[day] ?? 0
            return total
        }
    }

    /// A typical month's running total, averaged over the months before `month`, stretched to its length.
    func usualCumulative(for month: Int) -> [Int]? {
        let months = usualMonths(before: month)
        guard !months.isEmpty else { return nil }
        let days = daysInMonth(ago: month)
        let curves = months.map { cumulative(monthsAgo: $0, through: daysInMonth(ago: $0)) }
        return (0..<days).map { index in
            let sum = curves.reduce(0) { sum, curve in sum + curve[min(index, curve.count - 1)] }
            return sum / curves.count
        }
    }

    /// Average spending per category in a usual month before `month`.
    func usualByCategory(for month: Int) -> [Category: Int] {
        let months = usualMonths(before: month)
        guard !months.isEmpty else { return [:] }
        var out: [Category: Int] = [:]
        for past in months {
            for (category, amount) in spendByCategory(monthsAgo: past) { out[category, default: 0] += amount }
        }
        return out.mapValues { $0 / months.count }
    }
}

/// How a payment was made, for "How you paid".
private enum PaidWith: String, CaseIterable {
    case upi = "UPI & bank"
    case card = "Card"
    case cash = "Cash"
    case group = "Others paid first"

    static func of(_ source: String) -> PaidWith {
        switch source {
        // "Apple Pay": a card tap an older version logged.
        case "Card", "Apple Pay": return .card
        case "Cash": return .cash
        case "Group": return .group
        default: return .upi
        }
    }

    var color: Color {
        switch self {
        case .upi: return ChartTone.blue
        case .card: return ChartTone.plum
        case .cash: return ChartTone.teal
        case .group: return ChartTone.orange
        }
    }

    var symbol: String {
        switch self {
        case .upi: return "qrcode"
        case .card: return "creditcard.fill"
        case .cash: return "banknote.fill"
        case .group: return "person.2.fill"
        }
    }
}

// MARK: - This month in detail

/// Everything worth knowing about this month so far: pace against a usual month, where it's heading,
/// which categories are running hot, budgets, habits, how you paid, money in and what's still to come.
struct MonthInsightsView: View {
    @Environment(AppStore.self) private var store
    @State private var page: MonthInsightsPage = .overview
    /// 0 for this month (so far); earlier months show the whole month.
    @State private var monthsAgo: Int

    init(monthsAgo: Int = 0) {
        _monthsAgo = State(initialValue: monthsAgo)
    }

    private var isCurrent: Bool { monthsAgo == 0 }
    /// Days counted so far: today in this month, every day in an earlier one.
    private var lastDay: Int { isCurrent ? store.today : store.daysInMonth(ago: monthsAgo) }
    private var fraction: Double { Double(lastDay) / Double(store.daysInMonth(ago: monthsAgo)) }
    private var spent: Int { store.monthTotal(ago: monthsAgo) }
    private var monthName: String { store.monthFullName(ago: monthsAgo) }
    private var usualCumulative: [Int]? { store.usualCumulative(for: monthsAgo) }
    private var usualByCategory: [Category: Int] { store.usualByCategory(for: monthsAgo) }
    /// Where the month ends at today's pace; an earlier month has already ended.
    /// Fixed costs once, plus day-to-day spending at today's pace; an earlier month has already ended.
    private var projected: Int { isCurrent ? store.projectedMonthSpend : spent }
    private var counted: [Txn] { store.txns.filter { $0.monthsAgo == monthsAgo && store.isCounted($0) } }

    private func weekdayNumber(_ day: Int) -> Int {
        Calendar(identifier: .gregorian).component(.weekday, from: store.date(day: day, monthsAgo: monthsAgo))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 18) {
                    Color.clear.frame(height: 0).id("top")
                    if !isCurrent { monthSwitcher }
                    switch page {
                    case .overview:
                        hero
                        if isCurrent { WeekLink() }
                        takeaways
                        paceCard
                    case .spending:
                        fixedCard
                        categoriesCard
                        budgetsCard
                        // The two donuts side by side.
                        HStack(alignment: .top, spacing: 12) {
                            paidWithCard
                            sharedCard
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        if let topic = paidWithTopic { AskWrenCard(topic: topic) }
                        friendsCard
                    case .habits:
                        habitsLine
                        habitsGrid
                        if let topic = habitsTopic { AskWrenCard(topic: topic) }
                        MonthCalendar(monthsAgo: monthsAgo)
                    case .cashFlow:
                        cashFlowHero
                        moneyInCard
                        if isCurrent { comingUpCard }
                    }
                    StatementLink(monthsAgo: monthsAgo)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 120)
                .animation(.snappy, value: page)
                .animation(.snappy, value: monthsAgo)
            }
            .onChange(of: page) { _, _ in
                withAnimation(.snappy) { proxy.scrollTo("top", anchor: .top) }
            }
        }
        .overlay(alignment: .bottom) {
            ZStack(alignment: .bottom) {
                LinearGradient(colors: [Till.ground.opacity(0), Till.ground], startPoint: .top, endPoint: .center)
                    .frame(height: 110)
                    .frame(maxWidth: .infinity)
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(false)
                MonthInsightsBar(page: $page)
                    .padding(.bottom, 8)
            }
        }
        .tillScreen(isCurrent ? "\(monthName) so far" : store.monthTitle(ago: monthsAgo))
    }

    // MARK: Month switcher

    /// Earlier months step between each other; it never goes into the current month.
    private var monthSwitcher: some View {
        let months = store.pastLoggedMonths
        let older = months.first { $0 > monthsAgo }
        let newer = months.last { $0 < monthsAgo }
        return HStack(spacing: 10) {
            stepButton("chevron.left", label: "Previous month", target: older)
            Spacer()
            Text(store.monthTitle(ago: monthsAgo))
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Till.ink)
            Spacer()
            stepButton("chevron.right", label: "Next month", target: newer)
        }
        .padding(6)
        .background(Capsule().fill(Till.tile))
        .sticker(Capsule())
    }

    private func stepButton(_ symbol: String, label: String, target: Int?) -> some View {
        Button {
            guard let target else { return }
            withAnimation(.snappy) { monthsAgo = target }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Till.ink)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.white.opacity(0.08)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .opacity(target == nil ? 0.3 : 1)
        .disabled(target == nil)
        .accessibilityLabel(label)
    }

    // MARK: Cash flow summary

    /// Money in against money out, and what's still due, as one panel.
    private var cashFlowHero: some View {
        let moneyIn = store.moneyIn(monthsAgo: monthsAgo)
        let due = isCurrent ? store.fixedStillDue : 0
        let left = moneyIn - spent - due
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        var bars = [ValueBars.Item(id: "in", label: "Money in", value: moneyIn, color: ChartTone.up, detail: store.inr(moneyIn)),
                    ValueBars.Item(id: "out", label: "Spent", value: spent, color: ChartTone.orange, detail: store.inr(spent))]
        if due > 0 { bars.append(ValueBars.Item(id: "due", label: "Still due", value: due, color: ChartTone.plum, detail: store.inr(due))) }
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(isCurrent ? (left >= 0 ? "Left after what's due" : "Short after what's due") : (left >= 0 ? "Kept in \(monthName)" : "Overspent in \(monthName)"))
                    .font(.system(size: 15))
                    .foregroundStyle(Till.ink2)
                Text(store.inr(abs(left)))
                    .font(.system(size: 40, weight: .semibold))
                    .tracking(-1.2)
                    .foregroundStyle(left >= 0 ? Till.ink : ChartTone.overText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            ValueBars(items: bars, height: 130, short: { store.inr($0) })
                .accessibilityLabel("Money in and out")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Till.tile))
        .sticker(shape)
    }

    // MARK: Hero

    private var hero: some View {
        let usualTotal = usualCumulative?.last
        let usualByNow = usualCumulative.map { $0[min(lastDay, $0.count) - 1] }
        let moneyIn = store.moneyIn(monthsAgo: monthsAgo)
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(isCurrent ? "Spent in \(monthName), day \(lastDay) of \(store.daysInMonth(ago: monthsAgo))" : "Spent in \(monthName)")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Till.ink2)
                Text(store.inr(spent))
                    .font(.system(size: 50, weight: .semibold))
                    .tracking(-2.25)
                    .monospacedDigit()
                    .foregroundStyle(Till.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let usualByNow, usualByNow > 0 {
                    let change = Int((Double(spent - usualByNow) / Double(usualByNow) * 100).rounded())
                    Text(change == 0 ? "Right on your usual pace"
                         : "\(change > 0 ? "↑" : "↓") \(abs(change))% vs a usual month" + (isCurrent ? " by day \(lastDay)" : ""))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Till.ink)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(Capsule().fill(Till.tile))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                }
            }
            HStack(spacing: 8) {
                if isCurrent {
                    tile("Heading for", store.inr(projected),
                         detail: usualTotal.map { "usual \(store.inr($0))" } ?? "at this pace")
                } else {
                    tile("Usual month", usualTotal.map { store.inr($0) } ?? "—",
                         detail: usualTotal == nil ? "not enough history" : "the months before")
                }
                tile("Money in", "+" + store.inr(moneyIn), detail: isCurrent ? "this month" : "that month", color: Till.good)
                tile(moneyIn >= spent ? "Left" : "Over", store.inr(abs(moneyIn - spent)),
                     detail: moneyIn > 0 ? "\(max(0, Int((Double(moneyIn - spent) / Double(moneyIn) * 100).rounded())))% kept" : "no money in yet",
                     color: moneyIn >= spent ? Till.ink : Till.bad)
            }
        }
        // Ledger's head on the bare ground, the three numbers on tiles under it
        .padding(.horizontal, 4)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tile(_ label: String, _ value: String, detail: String, color: Color = Till.ink) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(Till.ink2).lineLimit(1)
            Text(value)
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(detail).font(.system(size: 11)).foregroundStyle(Till.ink2).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background(shape.fill(Till.tile))
        .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
    }

    // MARK: Takeaways

    private var takeawayItems: [(symbol: String, text: String)] {
        var out: [(String, String)] = []
        if let curve = usualCumulative {
            let usualByNow = curve[min(lastDay, curve.count) - 1]
            if usualByNow > 0 {
                let change = Int((Double(spent - usualByNow) / Double(usualByNow) * 100).rounded())
                if change >= 10 {
                    out.append(("speedometer", isCurrent
                        ? "You're spending \(change)% faster than usual. At this pace the month ends near \(store.inr(projected))."
                        : "You spent \(change)% more than a usual month."))
                } else if change <= -10 {
                    out.append(("leaf.fill", isCurrent
                        ? "You're \(abs(change))% under your usual pace — about \(store.inr(usualByNow - spent)) less than normal by now."
                        : "You spent \(abs(change))% less than a usual month — about \(store.inr(usualByNow - spent)) saved."))
                } else {
                    out.append(("checkmark.circle.fill", isCurrent ? "Spending is on your usual pace for day \(lastDay)." : "Spending was about the same as a usual month."))
                }
            }
        }
        let usual = usualByCategory
        let hottest = store.spendByCategory(monthsAgo: monthsAgo)
            .map { (category: $0.key, over: $0.value - Int(Double(usual[$0.key] ?? 0) * fraction)) }
            .filter { $0.over > 500 }
            .max { $0.over < $1.over }
        if let hottest {
            out.append(("flame.fill", isCurrent
                ? "\(hottest.category.label) is running \(store.inr(hottest.over)) above where it usually is by now."
                : "\(hottest.category.label) came in \(store.inr(hottest.over)) above a usual month."))
        }
        let rows = counted
        let weekendDays = (1...lastDay).filter { [1, 7].contains(weekdayNumber($0)) }
        let weekdayDays = (1...lastDay).filter { ![1, 7].contains(weekdayNumber($0)) }
        let byDay = store.spendByDay(monthsAgo: monthsAgo)
        if !weekendDays.isEmpty, !weekdayDays.isEmpty {
            let weekend = weekendDays.reduce(0) { $0 + (byDay[$1] ?? 0) } / weekendDays.count
            let weekday = weekdayDays.reduce(0) { $0 + (byDay[$1] ?? 0) } / weekdayDays.count
            if weekday > 0, Double(weekend) > Double(weekday) * 1.3 {
                out.append(("calendar", "Weekends cost \(String(format: "%.1f", Double(weekend) / Double(weekday)))× a weekday: \(store.inr(weekend)) a day against \(store.inr(weekday))."))
            }
        }
        let small = rows.filter { $0.share > 0 && $0.share < 300 }
        if small.count >= 5 {
            out.append(("circle.grid.3x3.fill", "\(small.count) small spends under ₹300 add up to \(store.inr(small.reduce(0) { $0 + $1.share }))."))
        }
        let shared = rows.filter { $0.groupID != nil }.reduce(0) { $0 + $1.share }
        if spent > 0, shared * 100 / spent >= 30 {
            out.append(("person.2.fill", "\(shared * 100 / spent)% of your spending is your share of group bills."))
        }
        // How much of the month is fixed.
        let fixed = store.fixedSpend(monthsAgo: monthsAgo)
        if spent > 0, fixed > 0 {
            let share = fixed * 100 / spent
            out.append(("lock.fill", "\(share)% of \(isCurrent ? "this month's" : "the month's") spending is fixed costs like rent, bills and EMIs (\(store.inr(fixed)))."))
        }
        return out.prefix(4).map { (symbol: $0.0, text: $0.1) }
    }

    @ViewBuilder
    private var takeaways: some View {
        let items = takeawayItems
        if !items.isEmpty {
            FormCard(title: "What stands out", wren: takeawaysTopic) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: LineIcon.line(item.symbol))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Till.ink)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                        Text(item.text)
                            .font(.system(size: 14))
                            .foregroundStyle(Till.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 12)
                    if index < items.count - 1 { RowDivider() }
                }
            }
        }
    }

    // MARK: Pace

    private var paceCard: some View {
        let actual = store.cumulative(monthsAgo: monthsAgo, through: lastDay)
        let usual = usualCumulative
        let start = LedgerChart.Point(label: store.dayLabel(1, monthsAgo: monthsAgo), value: 0)
        let points: [LedgerChart.Point] = [start] + actual.enumerated().map { LedgerChart.Point(label: store.dayLabel($0.offset + 1, monthsAgo: monthsAgo), value: $0.element) }
        let ghost: [Int]? = usual.map { [0] + Array($0.prefix(actual.count)) }
        return FormCard(title: "Pace", wren: paceTopic) {
            VStack(alignment: .leading, spacing: 12) {
                // The Logger's line: this month so far, a usual month by the same day dashed under it,
                // and where it's heading at this pace as the dashed level.
                LedgerChart(points: points,
                            reference: isCurrent ? (value: projected, label: "At this pace \(store.inr(projected))") : nil,
                            ghost: ghost,
                            live: isCurrent,
                            inScroll: true,
                            accessibilityName: "Pace. \(store.inr(actual.last ?? 0)) spent by day \(lastDay). Heading for \(store.inr(projected)).") {
                    store.inr($0)
                }
                .frame(height: 190)
                HStack(spacing: 14) {
                    legend(Till.ink, "This month", dashed: false)
                    if isCurrent { legend(Till.ink3, "At this pace", dashed: true) }
                    if usual != nil { legend(Till.ink.opacity(0.3), "Usual month", dashed: true) }
                }
            }
            .padding(.vertical, 12)
        }
    }

    private func legend(_ color: Color, _ text: String, dashed: Bool) -> some View {
        HStack(spacing: 6) {
            Path { path in
                path.move(to: CGPoint(x: 0, y: 1.5))
                path.addLine(to: CGPoint(x: 16, y: 1.5))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: dashed ? [2, 4] : []))
            .frame(width: 16, height: 3)
            Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(Till.ink).fixedSize()
        }
    }

    // MARK: Categories against usual

    private typealias CategoryRow = (category: Category, spent: Int, expected: Int)

    /// Up to six categories, furthest from a usual month first.
    private var categoryRows: [CategoryRow] {
        let spend = store.spendByCategory(monthsAgo: monthsAgo)
        let usual = usualByCategory
        var rows: [CategoryRow] = []
        for category in Set(spend.keys).union(usual.keys) {
            let spent = spend[category] ?? 0
            let expected = Int(Double(usual[category] ?? 0) * fraction)
            if spent > 0 || expected > 0 { rows.append((category, spent, expected)) }
        }
        rows.sort { abs($0.spent - $0.expected) > abs($1.spent - $1.expected) }
        return Array(rows.prefix(6))
    }

    /// Each category's bar for this month, with a usual month faint behind it.
    @ViewBuilder
    private var categoriesCard: some View {
        let usual = usualByCategory
        let rows = categoryRows
        if !rows.isEmpty {
            FormCard(title: usual.isEmpty ? "Where it's going" : "Categories against a usual month", wren: categoriesTopic) {
                VStack(alignment: .leading, spacing: 12) {
                    ValueBars(items: rows.map { row in
                                  let diff = row.spent - row.expected
                                  return ValueBars.Item(id: row.category.rawValue, label: row.category.label, value: row.spent,
                                                        ghost: usual.isEmpty ? nil : row.expected, color: ChartTone.of(row.category),
                                                        detail: usual.isEmpty ? store.inr(row.spent)
                                                            : "\(store.inr(row.spent)) · \(diff == 0 ? "on par" : "\(diff > 0 ? "+" : "−")\(store.inr(abs(diff)))")")
                              },
                              short: { store.inr($0) })
                        .accessibilityLabel("Categories")
                    Text(usual.isEmpty ? "Touch a bar to read it."
                         : "Faint bars are a usual month\(isCurrent ? " by this day" : ""). Touch a bar to compare.")
                        .font(.system(size: 11)).foregroundStyle(Till.ink2)
                }
                .padding(.vertical, 12)
            }
        }
    }

    // MARK: Budgets

    @ViewBuilder
    private var budgetsCard: some View {
        let spend = store.spendByCategory(monthsAgo: monthsAgo)
        let budgets = store.budgets.filter { $0.value > 0 }.sorted { (spend[$0.key] ?? 0) * 100 / $0.value > (spend[$1.key] ?? 0) * 100 / $1.value }
        if !budgets.isEmpty {
            FormCard(title: "Budgets", wren: budgetsTopic) {
                ForEach(Array(budgets.enumerated()), id: \.offset) { index, item in
                    let spent = spend[item.key] ?? 0
                    let projected = isCurrent ? store.projectedSpend(item.key) : spent
                    let status: (String, Color) = spent > item.value
                        ? ("Over by \(store.inr(spent - item.value))", ChartTone.overText)
                        : projected > item.value
                            ? ("Heading \(store.inr(projected - item.value)) over", Color(hex: 0xFFB547))
                            : ("On track · \(store.inr(item.value - spent)) left", Till.good)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(item.key.label).font(.system(size: 15, weight: .semibold)).foregroundStyle(Till.ink)
                            Spacer()
                            Text("\(store.inr(spent)) of \(store.inr(item.value))").font(.system(size: 13, weight: .semibold)).foregroundStyle(Till.ink)
                        }
                        BudgetMeter(used: Double(spent) / Double(item.value), fairShare: fraction, color: ChartTone.of(item.key))
                            .frame(height: 14)
                        Text(status.0).font(.system(size: 12, weight: .bold)).foregroundStyle(status.1)
                    }
                    .padding(.vertical, 12)
                    .accessibilityElement(children: .combine)
                    if index < budgets.count - 1 { RowDivider() }
                }
                NoteRow(text: "The tick marks where you'd be if spending were spread evenly through the month.")
            }
        }
    }

    // MARK: Habits line

    /// Day-to-day spending each day (rent, bills and EMIs left out, so they don't drown everything else).
    private var dailyFlexible: [Int] {
        var byDay: [Int: Int] = [:]
        for t in counted {
            let fixed = store.fixedParts(t).values.reduce(0, +)
            byDay[t.day, default: 0] += max(0, t.share - fixed)
        }
        return (1...max(1, lastDay)).map { byDay[$0] ?? 0 }
    }

    private var habitsLine: some View {
        let values = dailyFlexible
        let average = values.isEmpty ? 0 : values.reduce(0, +) / values.count
        let points: [LedgerChart.Point] = values.enumerated().map { LedgerChart.Point(label: store.dayLabel($0.offset + 1, monthsAgo: monthsAgo), value: $0.element) }
        return FormCard(title: "Day-to-day, each day", wren: dailyTopic) {
            VStack(alignment: .leading, spacing: 12) {
                // The Logger's line, a day at a time, with the average as the dashed level.
                LedgerChart(points: points,
                            reference: average > 0 ? (value: average, label: "Average \(store.inr(average))") : nil,
                            live: isCurrent,
                            inScroll: true,
                            accessibilityName: "Day-to-day spending each day. Average \(store.inr(average)).") {
                    store.inr($0)
                }
                .frame(height: 190)
                HStack(spacing: 14) {
                    legend(Till.ink, "Each day", dashed: false)
                    legend(Till.ink3, "Average \(store.inr(average))", dashed: true)
                }
                Text("Drag across the chart to see each day. Rent, bills and EMIs are left out.")
                    .font(.system(size: 11)).foregroundStyle(Till.ink2)
            }
            .padding(.vertical, 12)
        }
    }

    // MARK: Habits

    private var habitsGrid: some View {
        let byDay = store.spendByDay(monthsAgo: monthsAgo)
        let days = Array(1...lastDay)
        let weekendDays = days.filter { [1, 7].contains(weekdayNumber($0)) }
        let weekdayDays = days.filter { ![1, 7].contains(weekdayNumber($0)) }
        let weekend = weekendDays.isEmpty ? 0 : weekendDays.reduce(0) { $0 + (byDay[$1] ?? 0) } / weekendDays.count
        let weekday = weekdayDays.isEmpty ? 0 : weekdayDays.reduce(0) { $0 + (byDay[$1] ?? 0) } / weekdayDays.count
        let noSpend = days.filter { (byDay[$0] ?? 0) == 0 }.count
        let rows = counted
        let small = rows.filter { $0.share > 0 && $0.share < 300 }
        let biggestDay = byDay.max { $0.value < $1.value }
        let top = store.topMerchants(monthsAgo: monthsAgo, limit: 1).first
        let frequent = Dictionary(grouping: rows, by: { MerchantNames.key($0.title) }).values.max { $0.count < $1.count }
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Habits")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                stat("Weekday", store.inr(weekday), detail: "a day on average")
                stat("Weekend", store.inr(weekend), detail: "a day on average")
                stat("No-spend days", "\(noSpend)", detail: isCurrent ? "of \(lastDay) so far" : "of \(lastDay) days")
                stat("Small spends", "\(small.count)", detail: "under ₹300 · \(store.inr(small.reduce(0) { $0 + $1.share }))")
                stat("Biggest day", biggestDay.map { store.inr($0.value) } ?? "—",
                     detail: biggestDay.map { store.dayLabel($0.key, monthsAgo: monthsAgo) } ?? "nothing yet")
                stat("Most often", frequent?.first?.title ?? "—",
                     detail: frequent.map { "\($0.count) times · \(store.inr($0.reduce(0) { $0 + $1.share }))" } ?? "nothing yet")
            }
            if let top {
                Text("Most money went to \(top.name): \(store.inr(top.amount)) across \(top.count) payment\(top.count == 1 ? "" : "s").")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Till.ink2)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func stat(_ label: String, _ value: String, detail: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(Till.ink2)
            Text(value)
                .font(.system(size: 19, weight: .bold))
                .tracking(-0.4)
                .foregroundStyle(Till.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(detail)
                .font(.system(size: 12))
                .foregroundStyle(Till.ink2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(shape.fill(Till.tile))
        .sticker(shape)
    }

    // MARK: How you paid

    /// This month's counted spending per payment method, skipping empty ones.
    private var paidParts: [(kind: PaidWith, amount: Int)] {
        var totals: [PaidWith: Int] = [:]
        for entry in store.spendEntries(monthsAgo: monthsAgo) { totals[PaidWith.of(entry.txn.source), default: 0] += entry.amount }
        return PaidWith.allCases.compactMap { kind in
            guard let amount = totals[kind], amount > 0 else { return nil }
            return (kind, amount)
        }
    }

    @ViewBuilder
    private var paidWithCard: some View {
        let parts = paidParts
        if !parts.isEmpty {
            FormCard(title: "How you paid") {
                VStack(alignment: .leading, spacing: 10) {
                    DialDonut(title: "How you paid",
                              slices: parts.map { DialDonut.Slice(label: $0.kind.rawValue, value: $0.amount, color: $0.kind.color) },
                              money: { store.inr($0) })
                    let atm = store.txns.filter { $0.monthsAgo == monthsAgo && $0.kind == .atm && $0.status == .logged }.reduce(0) { $0 + $1.total }
                    if atm > 0 || parts.contains(where: { $0.kind == .cash }) {
                        Text((isCurrent ? "Cash in hand about \(store.inr(store.cashInHand))" : "Cash spent \(store.inr(parts.first(where: { $0.kind == .cash })?.amount ?? 0))")
                             + (atm > 0 ? " · \(store.inr(atm)) taken out at ATMs" : ""))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Till.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.vertical, 14)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    // MARK: Personal and shared

    private var sharedCard: some View {
        let entries = store.spendEntries(monthsAgo: monthsAgo)
        let personal = max(0, entries.filter { $0.txn.groupID == nil }.reduce(0) { $0 + $1.amount })
        let shared = max(0, entries.filter { $0.txn.groupID != nil }.reduce(0) { $0 + $1.amount })
        let slices = [DialDonut.Slice(label: "Just you", value: personal, color: ChartTone.blue),
                      DialDonut.Slice(label: "Group shares", value: shared, color: ChartTone.orange)].filter { $0.value > 0 }
        return FormCard(title: "Just you, and with groups") {
            DialDonut(title: "Just you, and with groups",
                      slices: slices.isEmpty ? [DialDonut.Slice(label: "Nothing yet", value: 1, color: ChartTone.blue)] : slices,
                      money: { store.inr($0) })
                .frame(maxHeight: .infinity, alignment: .center)
                .padding(.vertical, 14)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// What friends owe you and you owe them, across every group.
    @ViewBuilder
    private var friendsCard: some View {
        if isCurrent {
            FormCard(title: "Between friends", wren: friendsTopic) {
                InfoRow(label: "Friends owe you", value: store.inr(store.totalOwedToMe), valueColor: Till.good)
                InfoRow(label: "You owe friends", value: store.inr(store.totalIOwe), valueColor: Till.ink)
            }
        }
    }

    // MARK: Money in

    @ViewBuilder
    private var moneyInCard: some View {
        let byType = store.incomeByType(monthsAgo: monthsAgo).sorted { $0.value > $1.value }
        let moneyIn = byType.reduce(0) { $0 + $1.value }
        let refunds = store.txns.filter { $0.monthsAgo == monthsAgo && $0.kind == .refund && $0.status == .logged }.reduce(0) { $0 + $1.total }
        let paidBack = store.txns.filter { $0.monthsAgo == monthsAgo && $0.kind == .received }.reduce(0) { $0 + $1.total }
        if moneyIn > 0 || refunds > 0 || paidBack > 0 {
            FormCard(title: "Money in", wren: moneyInTopic) {
                ForEach(byType, id: \.key) { type, amount in
                    HStack(spacing: 10) {
                        IncomeIcon(type: type, size: 30)
                        Text(type.label).font(.system(size: 15, weight: .medium)).foregroundStyle(Till.ink)
                        Spacer()
                        Text("+" + store.inr(amount)).font(.system(size: 15, weight: .semibold)).foregroundStyle(Till.good)
                    }
                    .padding(.vertical, 8)
                }
                if refunds > 0 {
                    InfoRow(label: "Refunds (taken off spending)", value: "+" + store.inr(refunds), valueColor: Till.good)
                }
                if paidBack > 0 {
                    InfoRow(label: "Friends paid you back", value: "+" + store.inr(paidBack), valueColor: Till.good)
                }
                if moneyIn > 0 {
                    RowDivider()
                    let kept = max(0, moneyIn - spent)
                    NoteRow(text: "You've kept \(store.inr(kept)) of \(store.inr(moneyIn))\(isCurrent ? " so far" : "") — \(kept * 100 / moneyIn)% of what came in.")
                }
            }
        }
    }

    // MARK: Still to come

    @ViewBuilder
    private var comingUpCard: some View {
        let upcoming = store.upcomingFixed
        if !upcoming.isEmpty {
            FormCard(title: "Still to come this month", wren: comingUpTopic) {
                ForEach(upcoming.prefix(6)) { item in
                    HStack(spacing: 10) {
                        CategoryIcon(category: item.category, size: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title).font(.system(size: 15, weight: .medium)).foregroundStyle(Till.ink).lineLimit(1)
                            Text("\(item.kind) · \(item.day == store.today ? "today" : "\(item.day) \(store.monthShort)")")
                                .font(.system(size: 12)).foregroundStyle(Till.ink2)
                        }
                        Spacer(minLength: 8)
                        Text(store.inr(item.amount)).font(.system(size: 15, weight: .semibold)).foregroundStyle(Till.ink)
                    }
                    .padding(.vertical, 8)
                }
                if upcoming.count > 6 {
                    Text("+ \(upcoming.count - 6) more").font(.system(size: 12)).foregroundStyle(Till.ink2).padding(.vertical, 6)
                }
                RowDivider()
                InfoRow(label: "Bills, EMIs, subscriptions and repeats", value: store.inr(store.fixedStillDue))
                if store.plan != nil {
                    RowDivider()
                    InfoRow(label: "Safe to spend a day", value: store.inr(store.safePerDay), valueColor: Till.good)
                    if store.overspent > 0 {
                        RowDivider()
                        InfoRow(label: "Over the plan this month", value: store.inr(store.overspent), valueColor: Till.bad)
                    }
                    if store.owedToYou > 0 {
                        RowDivider()
                        InfoRow(label: "You're owed (not counted until it's back)", value: store.inr(store.owedToYou))
                    }
                }
                RowDivider()
                NoteRow(text: "\(monthName) should end near \(store.inr(projected)): fixed costs counted once, and day-to-day spending at its current pace.")
            }
        }
    }

    // MARK: Fixed and day-to-day

    private var fixedCard: some View {
        let fixed = store.fixedSpend(monthsAgo: monthsAgo)
        let flexible = store.flexibleSpend(monthsAgo: monthsAgo)
        let due = isCurrent ? store.fixedStillDue : 0
        let perDay = flexible / max(1, lastDay)
        let usualMonths = store.pastLoggedMonths.filter { $0 > monthsAgo }.prefix(3)
        let usualPerDay = usualMonths.isEmpty ? nil
            : usualMonths.reduce(0) { $0 + store.flexibleSpend(monthsAgo: $1) / store.daysInMonth(ago: $1) } / usualMonths.count
        let usualFixed = usualMonths.isEmpty ? nil : usualMonths.reduce(0) { $0 + store.fixedSpend(monthsAgo: $1) } / usualMonths.count
        let topFixed = store.txns
            .filter { $0.monthsAgo == monthsAgo && store.isFixed($0) }
            .sorted { $0.share > $1.share }
            .prefix(4)
        let slices = [DialDonut.Slice(label: "Fixed", value: fixed, color: ChartTone.orange),
                      DialDonut.Slice(label: "Still due", value: due, color: ChartTone.plum),
                      DialDonut.Slice(label: "Day-to-day", value: flexible, color: ChartTone.blue)].filter { $0.value > 0 }
        return FormCard(title: "Fixed and day-to-day", wren: fixedTopic) {
            VStack(alignment: .leading, spacing: 12) {
                DialDonut(title: "Fixed and day-to-day",
                          slices: slices.isEmpty ? [DialDonut.Slice(label: "Nothing yet", value: 1, color: ChartTone.blue)] : slices,
                          money: { store.inr($0) })
                Text("Day-to-day \(store.inr(perDay)) a day" + (usualPerDay.map { ", usually \(store.inr($0))" } ?? "")
                     + (usualFixed.map { " · fixed usually \(store.inr($0))" } ?? ""))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Till.ink2)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                if !topFixed.isEmpty {
                    RowDivider()
                    ForEach(Array(topFixed)) { t in
                        HStack(spacing: 10) {
                            TxnIcon(txn: t, size: 30)
                            Text(t.title).font(.system(size: 14, weight: .medium)).foregroundStyle(Till.ink).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(store.inr(t.share)).font(.system(size: 14, weight: .semibold)).foregroundStyle(Till.ink)
                        }
                    }
                }
                NoteRow(text: "Fixed costs are bills, rent, EMIs, subscriptions and anything set to repeat. Day-to-day is everything else, and it's where cutting back is easiest.")
            }
            .padding(.vertical, 12)
        }
    }

    // MARK: Wren on each card

    /// Days still to come this month, after today.
    private var daysAhead: Int { max(0, store.daysInMonth(ago: monthsAgo) - lastDay) }

    /// Where the month stands, for Wren: goes with every card's own figures. Real amounts, never on the screen.
    private var monthFacts: String {
        var out = "\(monthName): \(store.inrShown(spent)) spent by day \(lastDay) of \(store.daysInMonth(ago: monthsAgo))."
        if let curve = usualCumulative, let total = curve.last {
            let byNow = curve[min(lastDay, curve.count) - 1]
            out += " A usual month is at \(store.inrShown(byNow)) by that day and ends at \(store.inrShown(total))."
        }
        if isCurrent { out += " Heading for \(store.inrShown(projected)) by the end." }
        return out
    }

    /// The month's biggest payees in a category (or in all of it): "Swiggy ₹4,200 (9 payments), …".
    private func payees(_ category: Category?, limit: Int = 4) -> [(name: String, amount: Int, count: Int)] {
        let rows = counted.filter { category == nil || $0.category == category }
        let byName = Dictionary(grouping: rows, by: { MerchantNames.key($0.title) })
        let totals: [(name: String, amount: Int, count: Int)] = byName.values.map { group in
            (name: group[0].title, amount: group.reduce(0) { $0 + $1.share }, count: group.count)
        }
        return Array(totals.filter { $0.amount > 0 }.sorted { $0.amount > $1.amount }.prefix(limit))
    }

    private func payeesLine(_ list: [(name: String, amount: Int, count: Int)]) -> String {
        list.map { "\($0.name) \(store.inrShown($0.amount)) (\($0.count) payment\($0.count == 1 ? "" : "s"))" }.joined(separator: ", ")
    }

    private var takeawaysTopic: WrenTopic {
        let up: [CategoryRow] = categoryRows.filter { $0.expected > 0 && $0.spent > $0.expected }
        let hot: CategoryRow? = up.max { $0.spent - $0.expected < $1.spent - $1.expected }
        let take: String
        if let hot {
            take = "\(hot.category.label) is the one to look at first. It\u{2019}s the furthest over usual."
        } else if usualByCategory.isEmpty {
            take = "Once a full month is logged I can tell you what\u{2019}s unusual here."
        } else {
            take = isCurrent ? "No category is above its usual. Ask me what to keep an eye on." : "Ask me what \(monthName) says about the months after it."
        }
        return WrenTopic(title: "what stands out in \(monthName)", take: take,
                         question: isCurrent ? "What should I look at first this month?" : "What can I learn from \(monthName)?",
                         facts: monthFacts + "\n" + takeawayItems.map { $0.text }.joined(separator: "\n"))
    }

    private var paceTopic: WrenTopic {
        let usualTotal = usualCumulative?.last ?? 0
        let take: String
        if isCurrent, usualTotal > 0, daysAhead > 0 {
            let room = (usualTotal - spent) / daysAhead
            take = room > 0 ? "About \(store.inr(room)) a day from here, bills included, lands you on a usual month."
                : "You\u{2019}ve already spent what a usual month costs, with \(daysAhead) day\(daysAhead == 1 ? "" : "s") to go."
        } else if usualTotal > 0 {
            let gap = spent - usualTotal
            take = gap == 0 ? "\(monthName) ended right on a usual month."
                : "\(monthName) ended \(store.inr(abs(gap))) \(gap > 0 ? "above" : "below") a usual month."
        } else {
            take = isCurrent ? "Once a full month is logged I can tell you if this pace is normal for you." : "This is the month the next ones are measured against."
        }
        return WrenTopic(title: "the pace in \(monthName)", take: take,
                         question: isCurrent ? "Is my pace this month okay, and what is driving it?" : "Why did \(monthName) cost what it did?",
                         facts: monthFacts + "\nMost went to: " + payeesLine(payees(nil)))
    }

    private var categoriesTopic: WrenTopic? {
        let rows = categoryRows
        guard let top = rows.first else { return nil }
        let label = top.category.label
        let places = payees(top.category)
        let gap = top.spent - top.expected
        let take: String
        if gap < 0 {
            take = "\(label) has come down the most, \(store.inr(-gap)) under a usual month."
        } else if let place = places.first {
            take = "In \(label), most went to \(place.name): \(store.inr(place.amount))\(place.count > 1 ? " over \(place.count) payments" : "")."
        } else {
            take = "\(label) has moved the most."
        }
        let list: [String] = rows.map { row -> String in
            let usual: String = row.expected > 0 ? " (usually \(store.inrShown(row.expected)))" : ""
            return "\(row.category.label) \(store.inrShown(row.spent))\(usual)"
        }
        let facts = "\(monthFacts)\nBy category: \(list.joined(separator: ", ")).\nIn \(label): \(payeesLine(places))"
        return WrenTopic(title: "categories in \(monthName)", take: take, question: "What is behind my \(label) spending?", facts: facts)
    }

    private var budgetsTopic: WrenTopic {
        let spend = store.spendByCategory(monthsAgo: monthsAgo)
        var list: [(category: Category, spent: Int, limit: Int)] = []
        for (category, limit) in store.budgets where limit > 0 { list.append((category, spend[category] ?? 0, limit)) }
        list.sort { Double($0.spent) / Double($0.limit) > Double($1.spent) / Double($1.limit) }
        let over = list.filter { $0.spent > $0.limit }
        let tightest = list.first { $0.spent <= $0.limit }
        let take: String
        if !isCurrent {
            take = "\(list.count - over.count) of \(list.count) budget\(list.count == 1 ? "" : "s") held in \(monthName)."
        } else if let tightest {
            let perDay = (tightest.limit - tightest.spent) / max(1, daysAhead + 1)
            take = "\(tightest.category.label) stays inside its budget at \(store.inr(perDay)) a day from today."
        } else {
            take = "Every budget is used up. Ask me which limit was set too low."
        }
        let lines: [String] = list.map { "\($0.category.label) \(store.inrShown($0.spent)) of \(store.inrShown($0.limit))" }
        return WrenTopic(title: "budgets in \(monthName)", take: take,
                         question: isCurrent ? "How do I stay inside my budgets?" : "Are my budgets set right?",
                         facts: "\(monthFacts)\nBudgets: \(lines.joined(separator: ", "))")
    }

    private var fixedTopic: WrenTopic {
        let fixed = store.fixedSpend(monthsAgo: monthsAgo)
        let flexible = store.flexibleSpend(monthsAgo: monthsAgo)
        let tenth = flexible / max(1, lastDay) * 30 / 10
        let biggest = store.txns.filter { $0.monthsAgo == monthsAgo && store.isFixed($0) }.sorted { $0.share > $1.share }.prefix(6)
        let names: [String] = biggest.map { "\($0.title) \(store.inrShown($0.share))" }
        var facts: String = "\(monthFacts)\nFixed \(store.inrShown(fixed)), day-to-day \(store.inrShown(flexible))."
        if isCurrent { facts += " Still due: \(store.inrShown(store.fixedStillDue))." }
        facts += "\nBiggest fixed costs: \(names.joined(separator: ", "))"
        let take: String = tenth > 0 ? "A tenth less on day-to-day frees about \(store.inr(tenth)) a month." : "Ask me what counts as a fixed cost here."
        return WrenTopic(title: "fixed and day-to-day costs", take: take, question: "Which of my costs could I bring down?", facts: facts)
    }

    /// Under the two donuts: how you paid, and how much of it was with groups.
    private var paidWithTopic: WrenTopic? {
        let parts = paidParts
        let total = parts.reduce(0) { $0 + $1.amount }
        guard total > 0, let top = parts.max(by: { $0.amount < $1.amount }) else { return nil }
        let shared = max(0, store.spendEntries(monthsAgo: monthsAgo).filter { $0.txn.groupID != nil }.reduce(0) { $0 + $1.amount })
        var take: String = "\(top.kind.rawValue) carries \(top.amount * 100 / total)% of it"
        take += shared > 0 ? ", and \(min(100, shared * 100 / total))% is your part of group bills." : "."
        let ways: [String] = parts.map { "\($0.kind.rawValue) \(store.inrShown($0.amount))" }
        return WrenTopic(title: "how you paid in \(monthName)", take: take, question: "What does the way I pay say about my spending?",
                         facts: "\(monthFacts)\nPaid with: \(ways.joined(separator: ", ")). Your share of group bills: \(store.inrShown(shared)).")
    }

    private var friendsTopic: WrenTopic? {
        let owed = store.totalOwedToMe, owe = store.totalIOwe
        guard owed > 0 || owe > 0 else { return nil }
        let perDay = store.flexibleSpend(monthsAgo: monthsAgo) / max(1, lastDay)
        let days = perDay > 0 ? owed / perDay : 0
        let take: String
        if owed >= owe, days >= 1 {
            take = "What friends owe you covers about \(days) day\(days == 1 ? "" : "s") of your day-to-day spending."
        } else if owed == owe {
            take = "It evens out: you owe as much as you\u{2019}re owed."
        } else if owed > owe {
            take = "Friends owe you \(store.inr(owed - owe)) more than you owe them."
        } else {
            take = "Once everyone settles, you pay out \(store.inr(owe - owed)) more than you get back."
        }
        let people: [String] = store.balancesAcrossGroups().filter { $0.net != 0 }.map { balance -> String in
            let who = store.name(balance.person)
            return balance.net > 0 ? "\(who) owes you \(store.inrShown(balance.net))" : "you owe \(who) \(store.inrShown(-balance.net))"
        }
        return WrenTopic(title: "money between friends", take: take, question: "Who should I settle up with first?",
                         facts: "Friends owe you \(store.inrShown(owed)); you owe friends \(store.inrShown(owe)). \(people.joined(separator: ", "))")
    }

    private var dailyTopic: WrenTopic? {
        let values = dailyFlexible
        let total = values.reduce(0, +)
        guard total > 0 else { return nil }
        let top = values.enumerated().sorted { $0.element > $1.element }.prefix(3).filter { $0.element > 0 }
        let share = top.reduce(0) { $0 + $1.element } * 100 / total
        let days: [String] = top.map { day -> String in
            let date = day.offset + 1
            var line = "\(store.dayLabel(date, monthsAgo: monthsAgo)) \(store.inrShown(day.element))"
            if let biggest = counted.filter({ $0.day == date }).max(by: { $0.share < $1.share }) {
                line += " (biggest: \(biggest.title) \(store.inrShown(biggest.share)))"
            }
            return line
        }
        let take = top.count == 1 ? "All of it was on one day." : "Your \(top.count) biggest days make up \(share)% of this."
        return WrenTopic(title: "day-to-day spending in \(monthName)", take: take, question: "What drove my biggest spending days?",
                         facts: monthFacts + "\nBiggest day-to-day days: " + days.joined(separator: ", "))
    }

    /// Under the habits tiles.
    private var habitsTopic: WrenTopic? {
        let rows = counted
        guard !rows.isEmpty else { return nil }
        let small = rows.filter { $0.share > 0 && $0.share < 300 }
        let sum = small.reduce(0) { $0 + $1.share }
        let aMonth = sum * 30 / max(1, lastDay)
        let often = payees(nil, limit: 50).max { $0.count < $1.count }
        let take: String
        if small.count >= 3 {
            take = "Spends under ₹300 come to about \(store.inr(aMonth * 12)) a year at this rate."
        } else if let often, often.count > 1 {
            take = "\(often.name) is your most regular stop: \(often.count) times, \(store.inr(often.amount))."
        } else {
            take = "Not much of a pattern yet. It shows after a few more days."
        }
        return WrenTopic(title: "your habits in \(monthName)", take: take, question: "Which of my habits costs me the most?",
                         facts: "\(monthFacts)\n\(small.count) spends under ₹300, \(store.inrShown(sum)) in all.\nMost went to: \(payeesLine(payees(nil, limit: 6)))")
    }

    private var moneyInTopic: WrenTopic? {
        let byType = store.incomeByType(monthsAgo: monthsAgo)
        let moneyIn = byType.values.reduce(0, +)
        guard moneyIn > 0 else { return nil }
        let kept = moneyIn - spent
        let fifth = moneyIn / 5
        let due = isCurrent ? store.fixedStillDue : 0
        let take: String
        if kept - due >= fifth {
            take = isCurrent ? "That leaves more than a fifth even after what\u{2019}s still due. Give it a job before it gets spent." : "That was more than a fifth kept."
        } else {
            take = "Keeping a fifth would be \(store.inr(fifth)). You\(isCurrent ? "\u{2019}re" : " were") \(store.inr(fifth - (kept - due))) away from that\(due > 0 ? " after what\u{2019}s still due" : "")."
        }
        let kinds: [String] = byType.sorted { $0.value > $1.value }.map { "\($0.key.label) \(store.inrShown($0.value))" }
        var facts: String = "\(monthFacts)\nMoney in \(store.inrShown(moneyIn)): \(kinds.joined(separator: ", "))."
        if due > 0 { facts += " Bills and other fixed costs still due: \(store.inrShown(due))." }
        return WrenTopic(title: "money in and kept in \(monthName)", take: take, question: "How am I doing at keeping what comes in?", facts: facts)
    }

    private var comingUpTopic: WrenTopic? {
        let upcoming = store.upcomingFixed
        guard let biggest = upcoming.max(by: { $0.amount < $1.amount }) else { return nil }
        let due = store.fixedStillDue
        let left = store.moneyIn(monthsAgo: 0) - spent - due
        let items: [String] = upcoming.prefix(10).map { "\($0.title) \(store.inrShown($0.amount)) on \($0.day) \(store.monthShort)" }
        let take = left >= 0 ? "What\u{2019}s come in this month covers all of it, with \(store.inr(left)) over."
            : "\(biggest.title) is the big one, \(store.inr(biggest.amount)) on \(biggest.day) \(store.monthShort)."
        return WrenTopic(title: "what\u{2019}s still to come", take: take, question: "Can I cover everything that\u{2019}s still to come this month?",
                         facts: "\(monthFacts)\nMoney in so far: \(store.inrShown(store.moneyIn(monthsAgo: 0))). Still due \(store.inrShown(due)): \(items.joined(separator: ", "))")
    }
}

// MARK: - Pages

enum MonthInsightsPage: String, CaseIterable, Hashable {
    case overview = "Overview"
    case spending = "Spending"
    case habits = "Habits"
    case cashFlow = "Cash flow"

    var symbol: String {
        switch self {
        case .overview: return "chart.pie.fill"
        case .spending: return "square.grid.2x2.fill"
        case .habits: return "calendar"
        case .cashFlow: return "arrow.left.arrow.right"
        }
    }
}

/// Floating bar for the pages, like the Groups Insights bar: the picked page grows into a lime pill.
private struct MonthInsightsBar: View {
    @Binding var page: MonthInsightsPage
    /// One thumb shared by every option, so a switch slides it across instead of fading.
    @Namespace private var thumb

    var body: some View {
        HStack(spacing: 4) {
            ForEach(MonthInsightsPage.allCases, id: \.self) { item($0) }
        }
        .padding(6)
        .background(Capsule().fill(Color(hex: 0x1C1C21).opacity(0.94)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
    }

    private func item(_ option: MonthInsightsPage) -> some View {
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

// MARK: - Pieces

/// Budget used, with a tick at the even-spread mark for today.
private struct BudgetMeter: View {
    let used: Double
    let fairShare: Double
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Till.tile)
                Rectangle()
                    .fill(used > 1 ? ChartTone.over : color)
                    .frame(width: width * CGFloat(min(1, used)))
                Rectangle()
                    .fill(Till.ink)
                    .frame(width: 2, height: proxy.size.height + 6)
                    .offset(x: width * CGFloat(min(1, fairShare)) - 1)
            }
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
        }
    }
}
