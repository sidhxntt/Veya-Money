import SwiftUI

/// Make or edit the money plan in four steps: income, the split, which category goes where, then a check.
struct MoneyPlanSetupView: View {
    private enum Step: Int, CaseIterable {
        case income, split, categories, review

        var title: String {
            switch self {
            case .income: return "Income"
            case .split: return "Split"
            case .categories: return "Categories"
            case .review: return "Check"
            }
        }
    }

    @Environment(AppStore.self) private var store
    @State private var step: Step = .income
    @State private var buckets: [PlanBucket] = []
    @State private var mapping: [Category: String] = [:]
    @State private var custom = false
    @State private var loaded = false

    private var total: Int { buckets.reduce(0) { $0 + $1.percent } }
    private var planName: String { buckets.map { "\($0.percent)" }.joined(separator: "/") }
    private var splitOK: Bool {
        total == 100 && buckets.count >= 2 && buckets.allSatisfy { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty && $0.percent > 0 }
    }

    /// What's stopping the next step, in plain words.
    private var missing: String? {
        switch step {
        case .income: return store.monthlyIncome > 0 ? nil : "Add at least one income"
        case .split: return total != 100 ? "Make it add up to 100% (now \(total)%)" : splitOK ? nil : "Name every bucket"
        case .categories, .review: return nil
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                stepper
                switch step {
                case .income: incomeStep
                case .split: splitStep
                case .categories: categoriesStep
                case .review: reviewStep
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 24)
            .animation(.snappy, value: step)
            .animation(.snappy, value: custom)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .kneadScreen(PlanStyle.percent.name, chrome: true)
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let plan = store.plan, store.planner.style == .percent {
            buckets = plan.buckets
            mapping = plan.mapping
            custom = !Planner.presets.contains { $0.parts == plan.buckets.map(\.percent) }
        } else {
            pick(store.suggestedPreset ?? Planner.presets[1])
        }
    }

    // MARK: Step bar

    private var stepper: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { item in
                    Capsule()
                        .fill(item.rawValue <= step.rawValue ? Theme.ink : Theme.card)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                        .frame(height: 10)
                }
            }
            Text("Step \(step.rawValue + 1) of 4 · \(step.title)")
                .font(Knead.font(12, .semibold)).foregroundStyle(Theme.subtle)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(step.rawValue + 1) of 4, \(step.title)")
    }

    // MARK: 1 · Income

    private var incomeStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            intro("What comes in each month?", "Take-home pay after tax. Salary found in your bank SMS is already here.")
            FormCard(title: "Income") {
                ForEach(store.planner.incomes) { income in
                    NavRow(label: income.name, value: store.inr(income.monthlyAmount),
                           subtitle: income.frequency == .monthly ? "Monthly, on the \(Planner.ordinalDay(income.day))" : income.frequency.rawValue) {
                        store.sheet = .income(income.id)
                    }
                    RowDivider()
                }
                ActionRow(label: "+ Add income", color: Theme.ink) { store.sheet = .income(nil) }
            }
            HStack {
                Text("Each month").font(Knead.font(15, .semibold))
                Spacer()
                Text(store.inr(store.monthlyIncome)).font(Knead.font(22, .bold)).monospacedDigit()
            }
            .padding(.horizontal, 4)
            incomeFromPicture
        }
    }

    /// From the financial picture: each source at its average over the last months, and how steady it is.
    @ViewBuilder
    private var incomeFromPicture: some View {
        let p = store.picture
        if let income = p.income, income.basis == .estimated, !p.sources.isEmpty {
            let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
            let differs = abs(income.amount - store.monthlyIncome) * 10 > max(1, income.amount)
            VStack(alignment: .leading, spacing: 8) {
                Text("Your credits, last \(p.incomeMonths) month\(p.incomeMonths == 1 ? "" : "s")")
                    .font(Knead.font(12, .semibold)).foregroundStyle(Theme.subtle)
                Text(p.sources.map { "\($0.type.label) \(store.inr($0.monthly))" }.joined(separator: " · ") + " a month on average")
                    .font(Knead.font(15, .semibold)).fixedSize(horizontal: false, vertical: true)
                if p.steadiness == .irregular {
                    Text("It varies a lot from month to month. The uneven-income plan plans on your leanest month.")
                        .font(Knead.font(13)).foregroundStyle(Theme.body).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    if differs {
                        SmallButton(title: "Use the averages", style: .dark, height: 34) { store.useIncomeAverages() }
                    }
                    if p.steadiness == .irregular {
                        SmallButton(title: "Uneven income", style: .outline, height: 34) { store.push(.planStyle(.unevenIncome)) }
                    }
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(Color.white.opacity(0.08)))
            .sticker(shape)
        }
    }

    // MARK: 2 · Split

    private var splitStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            intro("How should it be split?", "Pick a ready-made split or make your own. You can change it any time.")
            if let now = store.currentSplit {
                let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
                VStack(alignment: .leading, spacing: 4) {
                    Text(now.months > 0 ? "Your last \(now.months) month\(now.months == 1 ? "" : "s")" : "This month so far")
                        .font(Knead.font(12, .semibold)).foregroundStyle(Theme.subtle)
                    Text("About \(now.needs)% on needs, \(now.wants)% on wants, \(now.rest)% left over")
                        .font(Knead.font(15, .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if let preset = store.suggestedPreset {
                        Text("Closest ready-made split: \(preset.name)").font(Knead.font(13)).foregroundStyle(Theme.body)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(shape.fill(Color.white.opacity(0.08)))
                .sticker(shape)
            }
            FormCard {
                ForEach(Planner.presets) { preset in
                    presetRow(preset)
                    RowDivider()
                }
                Button {
                    withAnimation(.snappy) { custom = true }
                } label: {
                    HStack(spacing: 12) {
                        radio(custom)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Make your own").font(Knead.font(15, .semibold)).foregroundStyle(Theme.ink)
                            Text("2 to 5 buckets, like adding Debt or Giving").font(Knead.font(12)).foregroundStyle(Theme.subtle)
                        }
                        Spacer()
                    }
                    .frame(minHeight: 60)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if custom { customEditor }
        }
    }

    private func presetRow(_ preset: SplitPreset) -> some View {
        let selected = !custom && buckets.map(\.percent) == preset.parts
        let names = Planner.buckets(for: preset).map(\.name)
        let amounts = preset.parts.map { shortINR(store.monthlyIncome * $0 / 100) }
        return Button {
            withAnimation(.snappy) { custom = false; pick(preset) }
        } label: {
            HStack(spacing: 12) {
                radio(selected)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(preset.name).font(Knead.font(15, .bold)).foregroundStyle(Theme.ink)
                        if preset.id == store.suggestedPreset?.id {
                            Text("Closest to you")
                                .font(Knead.font(10, .bold)).foregroundStyle(Theme.limeInk)
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(Capsule().fill(Color.white))
                                .environment(\.colorScheme, .light)
                        }
                    }
                    Text(preset.note).font(Knead.font(12)).foregroundStyle(Theme.subtle)
                    Text(zip(names, amounts).map { "\($0) \($1)" }.joined(separator: " · "))
                        .font(Knead.font(12, .medium)).foregroundStyle(Theme.body)
                        .fixedSize(horizontal: false, vertical: true)
                    // From the financial picture: a split that can't hold your fixed costs and essentials.
                    if let warning = store.presetWarning(preset) {
                        Label(warning, systemImage: "exclamationmark.triangle.fill")
                            .font(Knead.font(12, .medium)).foregroundStyle(Theme.amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func radio(_ on: Bool) -> some View {
        Circle()
            .fill(Theme.card)
            .frame(width: 24, height: 24)
            .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            .overlay(Circle().fill(on ? Theme.ink : Color.clear).frame(width: 12, height: 12))
    }

    /// Name, size and type of each bucket, in steps of 5%.
    private var customEditor: some View {
        FormCard(title: "Your buckets") {
            ForEach(buckets) { bucket in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Circle().fill(color(bucket)).frame(width: 12, height: 12)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                        TextField("Bucket name", text: nameBinding(bucket.id))
                            .font(Knead.font(15, .semibold))
                        RoundStepButton(symbol: "minus", label: "Less for \(bucket.name)") {
                            change(bucket.id) { $0.percent = max(5, $0.percent - 5) }
                        }
                        Text("\(bucket.percent)%").font(Knead.font(15, .bold)).monospacedDigit().frame(width: 48)
                        RoundStepButton(symbol: "plus", label: "More for \(bucket.name)") {
                            change(bucket.id) { $0.percent = min(95, $0.percent + 5) }
                        }
                    }
                    HStack(spacing: 8) {
                        ChipButton(label: "Spending", selected: !bucket.isSavings) { change(bucket.id) { $0.isSavings = false } }
                        ChipButton(label: "Savings", selected: bucket.isSavings) { change(bucket.id) { $0.isSavings = true } }
                        Spacer()
                        if buckets.count > 2 {
                            Button("Remove") { remove(bucket.id) }
                                .font(Knead.font(13, .semibold))
                                .foregroundStyle(Theme.red)
                                .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.vertical, 14)
                RowDivider()
            }
            if buckets.count < 5 {
                ActionRow(label: "+ Add a bucket", color: Theme.ink) {
                    withAnimation(.snappy) {
                        buckets.append(PlanBucket(id: "b" + String(UUID().uuidString.prefix(6)), name: "", percent: 5))
                        fixMapping()
                    }
                }
                RowDivider()
            }
            HStack(spacing: 8) {
                Image(systemName: total == 100 ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                Text(total == 100 ? "Adds up to 100%" : total < 100 ? "\(100 - total)% left to give out" : "\(total - 100)% too much")
                    .font(Knead.font(13, .semibold))
                Spacer()
            }
            .foregroundStyle(total == 100 ? Theme.green : Theme.red)
            .padding(.vertical, 14)
        }
    }

    // MARK: 3 · Categories

    private var categoriesStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            intro("Where does each category go?",
                  "Your share of group expenses lands in its category's bucket. You can also move a single payment from Home.")
            FormCard {
                ForEach(Category.allCases) { category in
                    HStack(spacing: 12) {
                        CategoryIcon(category: category, size: 34)
                        Text(category.label).font(Knead.font(15, .medium))
                        Spacer()
                        Menu {
                            ForEach(buckets) { bucket in
                                Button(bucket.name.isEmpty ? "Unnamed" : bucket.name) { mapping[category] = bucket.id }
                            }
                        } label: {
                            BucketChip(name: bucketName(mapping[category]), color: bucketColor(mapping[category]))
                        }
                        .accessibilityLabel("\(category.label) goes in \(bucketName(mapping[category]))")
                    }
                    .frame(minHeight: 54)
                    if category != Category.allCases.last { RowDivider() }
                }
            }
        }
    }

    // MARK: 4 · Check

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            intro("Your \(planName) plan", "Here's how \(store.inr(store.monthlyIncome)) a month is shared out.")
            FormCard {
                ForEach(buckets) { bucket in
                    let categories = Category.allCases.filter { mapping[$0] == bucket.id }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Circle().fill(color(bucket)).frame(width: 12, height: 12)
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                            Text(bucket.name).font(Knead.font(16, .bold))
                            Text("\(bucket.percent)%").font(Knead.font(13, .semibold)).foregroundStyle(Theme.subtle)
                            Spacer()
                            Text(store.inr(store.monthlyIncome * bucket.percent / 100)).font(Knead.font(16, .bold)).monospacedDigit()
                        }
                        Text(bucket.isSavings && categories.isEmpty ? "Goal top-ups and SIPs"
                             : categories.isEmpty ? "No categories yet" : categories.map(\.label).joined(separator: ", "))
                            .font(Knead.font(12)).foregroundStyle(Theme.subtle)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 14)
                    if bucket.id != buckets.last?.id { RowDivider() }
                }
            }
            Text("Safe to spend at the top of Goals & plans is what's left in your spending buckets after bills, EMIs and subscriptions still due.")
                .font(Knead.font(12)).foregroundStyle(Theme.subtle)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
            if let current = store.planStyle, current != .percent {
                Text("This replaces your \(current.name) plan.")
                    .font(Knead.font(13, .semibold)).foregroundStyle(Theme.warn)
                    .padding(.horizontal, 4)
            }
            if store.planStyle == .percent {
                FormCard {
                    ActionRow(label: "Turn off money plan", color: Theme.red) {
                        store.ask("Turn off your money plan?", "Budgets, goals and bills stay. Safe to spend and the buckets go away.",
                                  action: "Turn off") {
                            store.removePlan()
                            store.pop()
                        }
                    }
                }
            }
        }
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        let panel = UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26, style: .continuous)
        let last = step == .review
        return VStack(alignment: .leading, spacing: 8) {
            if let missing {
                Text(missing).font(Knead.font(12, .medium)).foregroundStyle(Theme.red)
            }
            HStack(spacing: 10) {
                if step != .income {
                    Button {
                        withAnimation(.snappy) { step = Step(rawValue: step.rawValue - 1) ?? .income }
                    } label: {
                        Text("Back")
                            .font(Knead.font(16, .semibold))
                            .foregroundStyle(Theme.ink)
                            .frame(width: 96, height: 54)
                            .background(Capsule().fill(Theme.card))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                }
                PrimaryButton(title: last ? (store.planStyle == .percent ? "Save plan" : "Start this plan") : "Next", enabled: missing == nil) {
                    if last {
                        let name = Planner.presets.first { !custom && $0.parts == buckets.map(\.percent) }?.name ?? planName
                        store.savePlan(MoneyPlan(name: name, buckets: buckets.map(trimmed), mapping: mapping),
                                       style: .percent, settings: store.planner.styleSettings)
                        store.pop()
                    } else {
                        withAnimation(.snappy) { step = Step(rawValue: step.rawValue + 1) ?? .review }
                    }
                }
            }
            if missing != nil { FormHint() }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .background(
            panel.fill(Theme.card)
                .overlay(panel.stroke(Color.white.opacity(0.1), lineWidth: 0.5))
                .padding(.horizontal, -Theme.outline)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    // MARK: Pieces

    private func intro(_ title: String, _ message: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Knead.font(22, .bold)).tracking(-0.5)
            Text(message).font(Knead.font(14)).foregroundStyle(Theme.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }

    private func pick(_ preset: SplitPreset) {
        buckets = Planner.buckets(for: preset)
        mapping = Planner.defaultMapping(buckets)
    }

    /// Edits one bucket by ID, so removing a bucket mid-edit can't point at a stale row.
    private func change(_ id: String, _ edit: (inout PlanBucket) -> Void) {
        guard let index = buckets.firstIndex(where: { $0.id == id }) else { return }
        edit(&buckets[index])
    }

    private func nameBinding(_ id: String) -> Binding<String> {
        Binding(get: { buckets.first { $0.id == id }?.name ?? "" },
                set: { value in change(id) { $0.name = value } })
    }

    private func remove(_ id: String) {
        withAnimation(.snappy) {
            buckets.removeAll { $0.id == id }
            fixMapping()
        }
    }

    /// Categories pointing at a bucket that's gone move back to their default bucket.
    private func fixMapping() {
        let defaults = Planner.defaultMapping(buckets)
        for category in Category.allCases where !buckets.contains(where: { $0.id == mapping[category] }) {
            mapping[category] = defaults[category]
        }
    }

    private func trimmed(_ bucket: PlanBucket) -> PlanBucket {
        var copy = bucket
        copy.name = bucket.name.trimmingCharacters(in: .whitespaces)
        return copy
    }

    private func color(_ bucket: PlanBucket) -> Color {
        Planner.color(for: bucket, in: MoneyPlan(name: planName, buckets: buckets, mapping: mapping))
    }

    private func bucketName(_ id: String?) -> String {
        buckets.first { $0.id == id }.map { $0.name.isEmpty ? "Unnamed" : $0.name } ?? "Pick"
    }

    private func bucketColor(_ id: String?) -> Color {
        buckets.first { $0.id == id }.map(color) ?? Theme.chip
    }

    private func shortINR(_ value: Int) -> String {
        value >= 1000 ? "₹\((Double(value) / 1000).formatted(.number.precision(.fractionLength(0...1))))k" : "₹\(value)"
    }
}

/// The bucket a category is in, as an outlined chip. A plain view so it can be a Menu label.
private struct BucketChip: View {
    let name: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 10, height: 10)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            Text(name).font(Knead.font(13, .semibold))
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(Capsule().fill(Theme.card))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
    }
}
