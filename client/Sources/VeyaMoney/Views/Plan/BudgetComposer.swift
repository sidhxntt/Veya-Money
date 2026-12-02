import SwiftUI

/// The Budget page of "Add to your plan": a quiet strip of where money comes from, how much of it
/// has a budget, a composer to set one, and the budgets you already have.
struct BudgetComposer: View {
    @Environment(AppStore.self) private var store
    @State private var category: Category = .food
    @State private var limitText = ""
    @State private var loaded = false
    @FocusState private var amountFocused: Bool

    private var limit: Int { rupees(limitText) }
    private var budgeted: Int { store.budgets.values.reduce(0, +) }
    private struct Item: Hashable { let category: Category; let limit: Int }
    private struct Pick: Hashable { let label: String; let value: Int }

    private var ordered: [Item] {
        Category.allCases.compactMap { cat in store.budgets[cat].map { Item(category: cat, limit: $0) } }
            .sorted { $0.limit > $1.limit }
    }

    var body: some View {
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 18) {
                incomeStrip
                overviewCard
                composerCard.id("composer")
                if !ordered.isEmpty { budgetList(proxy) }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            pick(Category.allCases.first { store.budgets[$0] == nil } ?? .food)
        }
    }

    // MARK: Income, kept quiet

    /// Where the money comes from: one small line of light chips, tap one to edit it.
    private var incomeStrip: some View {
        let incomes = store.planner.incomes
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Income")
                    .font(Knead.font(12, .semibold))
                    .tracking(0.5)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.subtle)
                if store.monthlyIncome > 0 {
                    Text("· \(store.inr(store.monthlyIncome)) a month")
                        .font(Knead.font(12, .medium))
                        .foregroundStyle(Theme.subtle)
                        .monospacedDigit()
                }
            }
            .padding(.horizontal, 4)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(incomes) { income in
                        Button { store.sheet = .income(income.id) } label: {
                            HStack(spacing: 7) {
                                IncomeIcon(type: income.name.lowercased().contains("salary") ? .salary : .freelance, size: 22)
                                Text(income.name)
                                    .font(Knead.font(13, .medium))
                                    .foregroundStyle(Theme.ink)
                                Text(store.inr(income.monthlyAmount))
                                    .font(Knead.font(13, .semibold))
                                    .foregroundStyle(Theme.green)
                                    .monospacedDigit()
                            }
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.leading, 5)
                            .padding(.trailing, 12)
                            .frame(height: 34)
                            .background(Capsule().fill(Theme.chip))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(income.name), \(store.inr(income.monthlyAmount)) a month. Edit")
                    }
                    Button { store.sheet = .income(nil) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "plus").font(.system(size: 11, weight: .bold))
                            Text(incomes.isEmpty ? "Add your income" : "Add")
                                .font(Knead.font(13, .medium))
                        }
                        .foregroundStyle(Theme.subtle)
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .overlay(Capsule().strokeBorder(Theme.subtle.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add income")
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
            }
            .scrollClipDisabled()
        }
    }

    // MARK: How much has a budget

    private var overviewCard: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let income = store.monthlyIncome
        let spentInBudgets = ordered.reduce(0) { $0 + (store.categorySpend[$1.category] ?? 0) }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Budgeted this month")
                        .font(Knead.font(13, .medium))
                        .foregroundStyle(Theme.subtle)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(store.inr(budgeted))
                            .font(Knead.font(30, .bold))
                            .foregroundStyle(Theme.ink)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        if income > 0 {
                            Text("of \(store.inr(income))")
                                .font(Knead.font(14, .medium))
                                .foregroundStyle(Theme.subtle)
                                .monospacedDigit()
                        }
                    }
                }
                Spacer()
                if !ordered.isEmpty {
                    Text("\(ordered.count) budget\(ordered.count == 1 ? "" : "s")")
                        .font(Knead.font(12, .semibold))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                }
            }

            // The month's income as a donut: a slice per budget, and what has no budget yet.
            if !ordered.isEmpty {
                let free = max(0, income - budgeted)
                DialDonut(title: "Budgeted this month",
                          slices: ordered.enumerated().map { index, item in
                              DialDonut.Slice(label: item.category.label, value: item.limit,
                                              color: ChartTone.seriesAlt[index % ChartTone.seriesAlt.count])
                          } + (free > 0 ? [DialDonut.Slice(label: "No budget yet", value: free, color: Theme.ink.opacity(0.35))] : []),
                          money: { store.inr($0) })
            }

            Text(overviewLine(income: income, spent: spentInBudgets))
                .font(Knead.font(13))
                .foregroundStyle(income > 0 && budgeted > income ? Theme.warn : Theme.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Theme.card))
        .sticker(shape)
    }

    private func overviewLine(income: Int, spent: Int) -> String {
        if income == 0 {
            return ordered.isEmpty
                ? "Add your income above to see how much of it you've given a budget."
                : "\(store.inr(spent)) spent so far across your budgets. Add your income to see what's left to plan."
        }
        if budgeted > income { return "Your budgets add up to \(store.inr(budgeted - income)) more than you earn." }
        if ordered.isEmpty { return "Nothing has a budget yet. Start with where most of your money goes." }
        return "\(store.inr(spent)) spent so far. \(store.inr(income - budgeted)) of your income has no budget yet."
    }

    // MARK: Set a budget

    private var composerCard: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let has = store.budgets[category] != nil
        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(has ? "Change a budget" : "Set a budget")
                    .font(Knead.font(22, .bold))
                    .foregroundStyle(Theme.ink)
                Text("Pick a category and how much it gets each month.")
                    .font(Knead.font(14))
                    .foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            categoryGrid
            amountBox
            suggestions
            spentPreview
            bucketNote
            PrimaryButton(title: has ? "Update \(category.label) budget" : "Save \(category.label) budget",
                          enabled: limit > 0, hint: "Type a monthly limit to continue.") {
                amountFocused = false
                withAnimation(.snappy) { store.setBudget(category, limit: limit) }
            }
            if has {
                Button {
                    withAnimation(.snappy) {
                        store.removeBudget(category)
                        limitText = suggested(category).map(String.init) ?? ""
                    }
                } label: {
                    Text("Remove budget")
                        .font(Knead.font(15, .semibold))
                        .foregroundStyle(Theme.red)
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Theme.card))
        .sticker(shape)
    }

    /// Every category as a tile; ones that already have a budget show it.
    private var categoryGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(Category.allCases, id: \.self) { cat in
                let selected = cat == category
                let tile = RoundedRectangle(cornerRadius: 16, style: .continuous)
                Button { withAnimation(.snappy) { pick(cat) } } label: {
                    VStack(spacing: 5) {
                        CategoryIcon(category: cat, size: 36, selected: false)
                        Text(cat.label)
                            .font(Knead.font(11, .semibold))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text(store.budgets[cat].map { short($0) } ?? " ")
                            .font(Knead.font(10, .semibold))
                            .foregroundStyle(selected ? Theme.ink : Theme.subtle)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(tile.fill(selected ? Color.white : Theme.card))
                    .environment(\.colorScheme, selected ? .light : .dark)
                    .overlay(tile.strokeBorder(selected ? Theme.ink : Color.white.opacity(0.1), lineWidth: 0.5))
                    .overlay(alignment: .topTrailing) {
                        if store.budgets[cat] != nil {
                            Image(systemName: "checkmark")
                                .font(.system(size: 8, weight: .heavy))
                                .foregroundStyle(Theme.ink)
                                .frame(width: 16, height: 16)
                                .background(Circle().fill(selected ? Theme.card : Color.white.opacity(0.08)))
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                                .offset(x: -5, y: 5)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(cat.label + (store.budgets[cat].map { ", budget \(store.inr($0))" } ?? ""))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    /// The limit, big and in the middle, with − and + either side.
    private var amountBox: some View {
        let box = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return VStack(spacing: 6) {
            Text("Monthly limit for \(category.label)")
                .font(Knead.font(13, .medium))
                .foregroundStyle(Theme.subtle)
            HStack(spacing: 10) {
                stepButton("minus") { limitText = String(max(0, limit - step)) }
                    .disabled(limit <= 0)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("₹")
                        .font(Knead.font(24, .bold))
                        .foregroundStyle(limit > 0 ? Theme.ink : Theme.muted)
                    TextField("0", text: $limitText)
                        .keyboardType(.numberPad)
                        .focused($amountFocused)
                        .font(Knead.font(34, .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                        .fixedSize()
                        .onChange(of: limitText) { _, text in
                            let digits = text.filter(\.isNumber)
                            if digits != text { limitText = digits }
                        }
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { amountFocused = true }
                stepButton("plus") { limitText = String(limit + step) }
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .background(box.fill(Theme.bg))
        .overlay(box.strokeBorder(amountFocused ? Theme.ink : Color.white.opacity(0.1), lineWidth: 0.5))
    }

    private var step: Int { limit >= 20_000 ? 1_000 : 500 }

    private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.ink)
                .frame(width: 42, height: 42)
                .background(Circle().fill(Theme.card))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(symbol == "plus" ? "Increase by \(store.inr(step))" : "Decrease by \(store.inr(step))")
    }

    /// One-tap amounts: what you usually spend, last month, and a little room on top.
    @ViewBuilder
    private var suggestions: some View {
        let options = suggestionOptions
        if !options.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Quick picks")
                    .font(Knead.font(13, .medium))
                    .foregroundStyle(Theme.subtle)
                FlowLayout {
                    ForEach(options, id: \.self) { option in
                        let selected = limit == option.value
                        Button { withAnimation(.snappy) { limitText = String(option.value) } } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(store.inr(option.value))
                                    .font(Knead.font(14, .bold))
                                    .monospacedDigit()
                                Text(option.label)
                                    .font(Knead.font(10, .medium))
                                    .foregroundStyle(selected ? Theme.ink : Theme.subtle)
                            }
                            .foregroundStyle(Theme.ink)
                            .fixedSize()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selected ? Color.white : Theme.chip))
                            .environment(\.colorScheme, selected ? .light : .dark)
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var suggestionOptions: [Pick] {
        var result: [Pick] = []
        func add(_ label: String, _ value: Int?) {
            guard let value, value > 0, !result.contains(where: { $0.value == value }) else { return }
            result.append(Pick(label: label, value: value))
        }
        let usual = store.averageSpend(category).map(roundUp)
        add("You usually spend", usual)
        let lastMonth = store.spendByCategory(monthsAgo: 1)[category].map(roundUp)
        add("Last month", lastMonth)
        add("Usual + 10%", usual.map { roundUp($0 * 11 / 10) })
        if let income = store.monthlyIncome > 0 ? store.monthlyIncome : nil {
            add("5% of income", roundUp(income / 20))
            add("10% of income", roundUp(income / 10))
        }
        return Array(result.prefix(4))
    }

    /// What's been spent here this month against the limit being set.
    @ViewBuilder
    private var spentPreview: some View {
        let spent = store.categorySpend[category] ?? 0
        if limit > 0 || spent > 0 {
            let over = limit > 0 && spent > limit
            let progress = limit > 0 ? min(1, Double(spent) / Double(limit)) : 0
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("Spent this month")
                        .font(Knead.font(13, .medium))
                        .foregroundStyle(Theme.subtle)
                    Spacer()
                    Text(limit > 0 ? "\(store.inr(spent)) of \(store.inr(limit))" : store.inr(spent))
                        .font(Knead.font(13, .semibold))
                        .foregroundStyle(over ? ChartTone.overText : Theme.ink)
                        .monospacedDigit()
                }
                ProgressBarLine(progress: progress, color: over ? ChartTone.pink : store.planColor(category))
                if limit > 0 {
                    Text(over
                         ? "Already \(store.inr(spent - limit)) over this limit."
                         : "\(store.inr(limit - spent)) left, about \(store.inr((limit - spent) / max(1, store.daysLeft))) a day.")
                        .font(Knead.font(12))
                        .foregroundStyle(over ? ChartTone.overText : Theme.body)
                }
            }
        }
    }

    /// Which part of the money plan this counts in, and how much room that part has.
    @ViewBuilder
    private var bucketNote: some View {
        if let bucketID = store.plan?.mapping[category], let bucket = store.bucket(bucketID) {
            let others = store.categories(in: bucketID).filter { $0 != category }.reduce(0) { $0 + (store.budgets[$1] ?? 0) }
            let room = store.target(bucket) - others
            let fits = room >= limit
            HStack(alignment: .top, spacing: 10) {
                Circle().fill(store.color(of: bucket)).frame(width: 12, height: 12)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                    .padding(.top, 2)
                Text(fits
                     ? "Counts in \(bucket.name). \(store.inr(room - limit)) of it is still free for other budgets."
                     : "Counts in \(bucket.name), which only has \(store.inr(max(0, room))) left for budgets.")
                    .font(Knead.font(12))
                    .foregroundStyle(fits ? Theme.body : Theme.warn)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(fits ? Theme.bg : Color.white.opacity(0.08)))
        }
    }

    // MARK: Your budgets

    /// Each budget as a bar of what's spent, the budget faint behind it; tap a name below to change one.
    private func budgetList(_ proxy: ScrollViewProxy) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Your budgets")
            VStack(alignment: .leading, spacing: 14) {
                ValueBars(items: ordered.map { item in
                              let spent = store.categorySpend[item.category] ?? 0
                              let over = spent > item.limit
                              return ValueBars.Item(id: item.category.rawValue, label: item.category.label, value: spent, ghost: item.limit,
                                                    color: over ? ChartTone.pink : store.planColor(item.category),
                                                    detail: "\(store.inr(spent)) of \(store.inr(item.limit)) · "
                                                        + (over ? "\(store.inr(spent - item.limit)) over" : "\(store.inr(item.limit - spent)) left"))
                          },
                          height: 160,
                          short: short)
                    .accessibilityLabel("Your budgets, spent against each budget")
                Text("Faint bars are budgets; magenta ones are over. Touch a bar to read it, or pick one to change.")
                    .font(Knead.font(11)).foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
                FlowLayout(spacing: 8) {
                    ForEach(ordered, id: \.self) { item in
                        Button {
                            withAnimation(.snappy) {
                                pick(item.category)
                                proxy.scrollTo("composer", anchor: .top)
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: LineIcon.line(item.category.symbol)).font(.system(size: 11, weight: .semibold))
                                Text(item.category.label).font(Knead.font(13, .semibold))
                            }
                            .foregroundStyle(category == item.category ? Till.ground : Theme.ink)
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(Capsule().fill(category == item.category ? Till.ink : Theme.chip))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Change the \(item.category.label) budget")
                    }
                }
            }
            .padding(16)
            .background(shape.fill(Theme.card))
            .sticker(shape)
        }
    }

    // MARK: Helpers

    private func pick(_ cat: Category) {
        category = cat
        limitText = (store.budgets[cat] ?? suggested(cat)).map(String.init) ?? ""
    }

    /// Start from the budget it has, else what's usually spent, rounded up.
    private func suggested(_ cat: Category) -> Int? {
        store.averageSpend(cat).flatMap { $0 > 0 ? roundUp($0) : nil }
    }

    /// Up to the next ₹100 (or ₹500 above ₹5,000), so picks look like numbers people choose.
    private func roundUp(_ value: Int) -> Int {
        let unit = value > 5_000 ? 500 : 100
        return (value + unit - 1) / unit * unit
    }

    private func short(_ value: Int) -> String {
        if value >= 1_00_000 { return "₹" + String(format: "%.1fL", Double(value) / 1_00_000).replacingOccurrences(of: ".0L", with: "L") }
        if value >= 1_000 { return "₹" + String(format: "%.1fk", Double(value) / 1_000).replacingOccurrences(of: ".0k", with: "k") }
        return "₹\(value)"
    }
}

/// A thin outlined progress bar.
private struct ProgressBarLine: View {
    var progress: Double
    var color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.chip)
                Capsule().fill(color)
                    .frame(width: max(progress > 0 ? 8 : 0, geo.size.width * progress))
            }
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
        }
        .frame(height: 9)
        .animation(.snappy, value: progress)
    }
}
