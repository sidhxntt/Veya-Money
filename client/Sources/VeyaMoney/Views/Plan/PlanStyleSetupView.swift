import SwiftUI

/// Sets up any money plan from the catalogue except "Split by percent" (that's `MoneyPlanSetupView`).
/// Each kind has its own steps; all of them end in a check and save a `MoneyPlan` the rest of the app uses.
struct PlanStyleSetupView: View {
    let style: PlanStyle
    @Environment(AppStore.self) private var store
    @State private var step = 0
    @State private var s = PlanStyleSettings()
    @State private var loaded = false

    private var income: Int { store.monthlyIncome }

    private var steps: [String] {
        switch style {
        case .percent: return ["Split"]
        case .zeroBased: return ["Start with", "Needs first", "Then the rest", "Check"]
        case .envelopes: return ["Pick envelopes", "Fill them", "Rules", "Check"]
        case .saveFirst: return ["How much", "Where it goes", "Check"]
        case .noBudget: return ["One number", "That's it"]
        case .kakeibo: return ["Savings goal", "Four pillars", "Reflection", "Check"]
        case .sinkingFunds: return ["Yearly costs", "Amounts & months", "Check"]
        case .debtPayoff: return ["Your loans", "Method", "Extra each month", "Check"]
        case .unevenIncome: return ["Your months", "Plan on", "Buffer", "Check"]
        case .shared: return ["Who with", "What's shared", "Your part", "Your own money", "Check"]
        }
    }

    private var isLast: Bool { step == steps.count - 1 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if step == 0 { styleHeader }
                stepBar
                if income == 0 { incomeBanner }
                content
                if isLast { replaceNote }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 24)
            .animation(.snappy, value: step)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .kneadScreen(style.name, chrome: true)
        .onAppear(perform: load)
    }

    @ViewBuilder
    private var content: some View {
        switch style {
        case .percent: EmptyView()
        case .zeroBased: zeroBasedStep
        case .envelopes: envelopesStep
        case .saveFirst: saveFirstStep
        case .noBudget: noBudgetStep
        case .kakeibo: kakeiboStep
        case .sinkingFunds: sinkingStep
        case .debtPayoff: debtStep
        case .unevenIncome: unevenStep
        case .shared: sharedStep
        }
    }

    // MARK: - Shell

    private var styleHeader: some View {
        HStack(spacing: 12) {
            PlanStyleIcon(style: style, size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(style.tagline)
                    .font(Knead.font(14, .semibold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Good for: \(style.suits)")
                    .font(Knead.font(12))
                    .foregroundStyle(Theme.subtle)
            }
        }
        .padding(.horizontal, 4)
    }

    private var stepBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(steps.indices, id: \.self) { index in
                    Capsule()
                        .fill(index <= step ? Theme.ink : Theme.card)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                        .frame(height: 10)
                }
            }
            Text("Step \(step + 1) of \(steps.count) · \(steps[step])")
                .font(Knead.font(12, .semibold)).foregroundStyle(Theme.subtle)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(step + 1) of \(steps.count), \(steps[step])")
    }

    private var incomeBanner: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return HStack(spacing: 12) {
            Text("Add your income first. Every plan is worked out from it.")
                .font(Knead.font(13, .semibold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            SmallButton(title: "Add income", style: .dark, height: 32) { store.sheet = .income(nil) }
        }
        .padding(14)
        .background(shape.fill(Color.white.opacity(0.08)))
        .sticker(shape)
    }

    @ViewBuilder
    private var replaceNote: some View {
        if let current = store.planStyle, current != style {
            Text("Starting this replaces your \(current.name) plan. Your budgets, goals and bills stay.")
                .font(Knead.font(13, .semibold)).foregroundStyle(Theme.warn)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        } else if store.planStyle == style {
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

    private var bottomBar: some View {
        let panel = UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26, style: .continuous)
        let blocked = missing
        return VStack(alignment: .leading, spacing: 8) {
            if let blocked {
                Text(blocked).font(Knead.font(12, .medium)).foregroundStyle(Theme.red)
            }
            HStack(spacing: 10) {
                if step > 0 {
                    Button {
                        withAnimation(.snappy) { step -= 1 }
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
                PrimaryButton(title: isLast ? (store.planStyle == style ? "Save plan" : "Start this plan") : "Next",
                              enabled: blocked == nil) {
                    if isLast {
                        save()
                    } else {
                        withAnimation(.snappy) { step += 1 }
                    }
                }
            }
            if blocked != nil { FormHint() }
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

    // MARK: - Starting answers

    private func load() {
        guard !loaded else { return }
        loaded = true
        s = store.planner.styleSettings
        switch style {
        case .percent:
            break
        case .zeroBased:
            if s.assigned.isEmpty {
                for category in Category.allCases {
                    let value = store.budgets[category] ?? usual(category)
                    if value > 0 { s.assigned[category] = value }
                }
                s.assignedSavings = max(0, income - s.assigned.values.reduce(0, +))
            }
        case .envelopes:
            if s.envelopes.isEmpty {
                let top = Category.allCases.sorted { usual($0) > usual($1) }.prefix(4)
                for category in top { s.envelopes[category] = max(1_000, store.budgets[category] ?? usual(category)) }
            }
        case .saveFirst:
            // The first time: start from what you really keep, nudged up (the financial picture), on the nearest tile.
            if store.planner.style != .saveFirst, let save = store.suggestedSavePercent {
                s.saveFirstPercent = [10, 15, 20, 25, 30, 40].min { abs($0 - save) < abs($1 - save) } ?? 20
            }
            if s.saveFirstGoals.isEmpty {
                s.saveFirstGoals = store.goals.filter { $0.groupID == nil }.prefix(2).map { "goal:" + $0.id }
                    + store.bills.filter { store.planner.investmentBills.contains($0.id) }.map { "bill:" + $0.id }
            }
        case .noBudget:
            if s.freeSave == 0 { s.freeSave = roundTo(income * (store.suggestedSavePercent ?? 20) / 100, 1_000) }
        case .kakeibo:
            if s.pillars.isEmpty {
                for category in Category.allCases { s.pillars[category] = Planner.defaultPillar(category) }
            }
            if s.kakeiboSave == 0 { s.kakeiboSave = roundTo(income * (store.suggestedSavePercent ?? 15) / 100, 1_000) }
        case .sinkingFunds:
            if s.funds.isEmpty {
                s.funds = Planner.fundIdeas.map { idea in
                    var fund = idea
                    fund.on = ["sf-festive", "sf-health", "sf-gifts"].contains(idea.id)
                    return fund
                }
            }
            // Yearly bills and subscriptions you track are funds already tied to them (S11, S20).
            for fund in store.fundsFromYearlyCosts where !s.funds.contains(where: { $0.billID == fund.billID }) {
                var fund = fund
                fund.on = true
                s.funds.insert(fund, at: 0)
            }
        case .debtPayoff:
            // Rates you gave for a loan in the financial picture; the rest stay assumed until set.
            for loan in store.picture.loans where s.rates[loan.id] == nil { s.rates[loan.id] = loan.rate }
        case .unevenIncome:
            if s.baseIncome == 0 { s.baseIncome = roundTo(min(store.leanIncome, income), 1_000, up: false) }
        case .shared:
            if store.orderedGroups.isEmpty { s.shareWithGroup = false }
            if s.shareWithGroup && (s.sharedGroupID == nil || store.groups[s.sharedGroupID ?? ""] == nil) {
                if let first = store.orderedGroups.first(where: { !$0.tripMode }) ?? store.orderedGroups.first { pickGroup(first) }
            }
            s.sharedPeople.insert("me")
            if s.potTotal == 0 {
                let usualSpend = s.shareWithGroup ? s.sharedGroupID.map { store.groupMonthlySpend($0, in: s.sharedCategories) } ?? 0 : 0
                s.potTotal = usualSpend > 0 ? roundTo(usualSpend, 1_000) : 20_000
            }
        }
    }

    // MARK: - What's stopping Next

    private var missing: String? {
        if income == 0 { return "Add your income first" }
        switch style {
        case .percent:
            return nil
        case .zeroBased:
            if isLast && zeroLeft != 0 {
                return zeroLeft > 0 ? "Give the last \(store.inr(zeroLeft)) a job" : "You've given out \(store.inr(-zeroLeft)) more than comes in"
            }
            return nil
        case .envelopes:
            if s.envelopes.isEmpty { return "Pick at least one envelope" }
            if step >= 1 && s.envelopes.values.contains(0) { return "Put some money in every envelope" }
            if step >= 1 && envelopeTotal > income { return "Envelopes add up to more than you earn" }
            return nil
        case .saveFirst:
            return nil
        case .noBudget:
            if s.freeSave <= 0 { return "Pick an amount to save" }
            if s.freeSave >= income { return "Save less than you earn" }
            return nil
        case .kakeibo:
            if s.kakeiboSave >= income { return "Save less than you earn" }
            return nil
        case .sinkingFunds:
            if !s.funds.contains(where: \.on) { return "Pick at least one yearly cost" }
            if step >= 1 && s.funds.contains(where: { $0.on && $0.amount <= 0 }) { return "Give every fund an amount" }
            if step >= 1 && fundsPerMonth >= income { return "That's more than you earn each month" }
            return nil
        case .debtPayoff:
            if store.planner.emis.filter({ $0.monthsLeft > 0 }).isEmpty { return "Add a loan or EMI to pay off" }
            if s.debtExtra >= income { return "Keep the extra below your income" }
            return nil
        case .unevenIncome:
            if s.baseIncome <= 0 { return "Pick an amount to plan on" }
            if s.baseIncome > income { return "Plan on no more than you usually earn" }
            return nil
        case .shared:
            if s.shareWithGroup && s.sharedGroupID == nil { return "Pick a group" }
            if s.sharedPeople.subtracting(["me"]).isEmpty { return "Pick at least one person to share with" }
            if step >= 1 && s.sharedCategories.isEmpty { return "Pick at least one shared cost" }
            if step >= 2 && s.potTotal <= 0 { return "Set how much goes in the pot" }
            if step >= 2 && myPotShare >= income { return "Your part is more than you earn" }
            return nil
        }
    }

    // MARK: - Every rupee a job

    private var zeroGiven: Int { s.assigned.values.reduce(0, +) + s.assignedSavings }
    private var zeroLeft: Int { income - zeroGiven }

    @ViewBuilder
    private var zeroBasedStep: some View {
        switch step {
        case 0:
            intro("Start with what comes in", "Every rupee of this gets a job: a category or savings. When nothing's left to give out, the plan is done.")
            FormCard(title: "Coming in this month") {
                ForEach(store.planner.incomes) { item in
                    NavRow(label: item.name, value: store.inr(item.monthlyAmount),
                           subtitle: item.frequency == .monthly ? "On the \(Planner.ordinalDay(item.day))" : item.cadence) {
                        store.sheet = .income(item.id)
                    }
                    RowDivider()
                }
                ActionRow(label: "+ Add income", color: Theme.ink) { store.sheet = .income(nil) }
            }
            BigFigure(label: "Rupees to give a job", value: store.inr(income))
        case 1:
            intro("Needs first", "The things you can't skip. Start from what you usually spend.")
            LeftToAssign(left: zeroLeft)
            FormCard {
                ForEach(Category.allCases.filter { Planner.needs.contains($0) }) { category in
                    categoryAmountRow(category, value: assignedBinding(category))
                    if category != Category.allCases.last(where: { Planner.needs.contains($0) }) { RowDivider() }
                }
            }
        case 2:
            intro("Then the rest", "Wants, and savings. Keep going until what's left is ₹0.")
            LeftToAssign(left: zeroLeft)
            FormCard {
                ForEach(Category.allCases.filter { !Planner.needs.contains($0) }) { category in
                    categoryAmountRow(category, value: assignedBinding(category))
                    RowDivider()
                }
                AmountRow(symbol: "banknote.fill", tint: Theme.groupsHeaderOwed, title: "Savings", subtitle: "Goals, SIPs, your savings account",
                          value: $s.assignedSavings)
            }
            if zeroLeft > 0 {
                SmallButton(title: "Put the last \(store.inr(zeroLeft)) into savings", style: .lime, height: 40) {
                    withAnimation(.snappy) { s.assignedSavings += zeroLeft }
                }
            }
        default:
            let needs = s.assigned.filter { Planner.needs.contains($0.key) }.values.reduce(0, +)
            let wants = s.assigned.filter { !Planner.needs.contains($0.key) }.values.reduce(0, +)
            intro("Every rupee has a job", "Each category with an amount gets that as its budget.")
            LeftToAssign(left: zeroLeft)
            SplitBar(parts: [("Needs", needs, Knead.kind(0)), ("Wants", wants, Knead.kind(1)),
                             ("Savings", s.assignedSavings, Knead.kind(2))])
            FormCard {
                ForEach(Category.allCases.filter { (s.assigned[$0] ?? 0) > 0 }) { category in
                    InfoLine(title: category.label, value: store.inr(s.assigned[category] ?? 0))
                    RowDivider()
                }
                InfoLine(title: "Savings", value: store.inr(s.assignedSavings), bold: true)
            }
        }
    }

    private func assignedBinding(_ category: Category) -> Binding<Int> {
        Binding(get: { s.assigned[category] ?? 0 }, set: { s.assigned[category] = $0 > 0 ? $0 : nil })
    }

    // MARK: - Envelopes

    private var envelopeTotal: Int { s.envelopes.values.reduce(0, +) }

    @ViewBuilder
    private var envelopesStep: some View {
        switch step {
        case 0:
            intro("Pick your envelopes", "One for each place money tends to leak. Most people do well with 3 to 6.")
            CategoryPicker(selected: Set(s.envelopes.keys), note: { usual($0) > 0 ? "~\(short(usual($0)))" : nil }) { category in
                if s.envelopes[category] != nil {
                    s.envelopes[category] = nil
                } else {
                    s.envelopes[category] = max(500, roundTo(usual(category), 500))
                }
            }
        case 1:
            intro("Fill them", "What goes in each envelope for the month. When it's empty, that category is done.")
            BigFigure(label: "In envelopes", value: "\(store.inr(envelopeTotal)) of \(store.inr(income))")
            FormCard {
                let picked = Category.allCases.filter { s.envelopes[$0] != nil }
                ForEach(picked) { category in
                    categoryAmountRow(category, value: Binding(get: { s.envelopes[category] ?? 0 },
                                                               set: { s.envelopes[category] = max(0, $0) }))
                    if category != picked.last { RowDivider() }
                }
            }
        case 2:
            intro("Set the rules", "Envelopes only work if you know what happens when one runs out.")
            QuestionCard(title: "When an envelope is empty") {
                ChoiceRow(title: EnvelopeEmpty.stop.rawValue, note: "You'll get a warning at 80% and when it hits zero",
                          selected: s.whenEmpty == .stop) { s.whenEmpty = .stop }
                RowDivider()
                ChoiceRow(title: EnvelopeEmpty.borrow.rawValue, note: "Move money in from a fuller envelope, so the total stays the same",
                          selected: s.whenEmpty == .borrow) { s.whenEmpty = .borrow }
            }
            QuestionCard(title: "Money left at the end of the month") {
                ChoiceRow(title: EnvelopeLeftover.rollOver.rawValue, note: "It stays in the same envelope for next month",
                          selected: s.leftover == .rollOver) { s.leftover = .rollOver }
                RowDivider()
                ChoiceRow(title: EnvelopeLeftover.toSavings.rawValue, note: "Every envelope starts fresh, the rest is saved",
                          selected: s.leftover == .toSavings) { s.leftover = .toSavings }
            }
        default:
            intro("Your envelopes", "This month so far, against what's in each one.")
            let spend = store.categorySpend
            FormCard {
                let picked = Category.allCases.filter { s.envelopes[$0] != nil }
                ForEach(picked) { category in
                    EnvelopeLine(category: category, limit: s.envelopes[category] ?? 0, spent: spend[category] ?? 0)
                    if category != picked.last { RowDivider() }
                }
            }
            FormCard {
                InfoLine(title: "When one's empty", value: s.whenEmpty.rawValue)
                RowDivider()
                InfoLine(title: "Left over", value: s.leftover.rawValue)
                RowDivider()
                InfoLine(title: "Not in an envelope", value: store.inr(max(0, income - envelopeTotal)), bold: true)
            }
        }
    }

    // MARK: - Save first

    private var saveFirstAmount: Int { income * s.saveFirstPercent / 100 }

    @ViewBuilder
    private var saveFirstStep: some View {
        switch step {
        case 0:
            intro("How much comes off the top?", "This moves to savings the day your pay lands. What's left is yours to live on.")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach([10, 15, 20, 25, 30, 40], id: \.self) { percent in
                    BigTile(top: "\(percent)%", bottom: short(income * percent / 100), selected: s.saveFirstPercent == percent) {
                        s.saveFirstPercent = percent
                    }
                }
            }
            BigFigure(label: "You live on", value: "\(store.inr(income - saveFirstAmount)) a month",
                      note: "About \(store.inr((income - saveFirstAmount) / 30)) a day")
        case 1:
            intro("Where does it go?", "Pick what gets topped up. It's shared out evenly; anything not picked stays in your savings account.")
            let personal = store.goals.filter { $0.groupID == nil }
            let sips = store.bills.filter { store.planner.investmentBills.contains($0.id) }
            let share = s.saveFirstGoals.isEmpty ? saveFirstAmount : saveFirstAmount / s.saveFirstGoals.count
            FormCard(title: "Goals") {
                if personal.isEmpty { EmptyLine(text: "No personal goals yet") }
                ForEach(personal) { goal in
                    CheckRow(title: goal.name, note: "\(store.inr(goal.saved)) of \(store.inr(goal.target))",
                             trailing: s.saveFirstGoals.contains("goal:" + goal.id) ? "+" + store.inr(share) : nil,
                             on: s.saveFirstGoals.contains("goal:" + goal.id)) { toggleSaveFirst("goal:" + goal.id) }
                    if goal.id != personal.last?.id { RowDivider() }
                }
            }
            FormCard(title: "SIPs & investments") {
                if sips.isEmpty { EmptyLine(text: "Mark a bill as an investment to see it here") }
                ForEach(sips) { bill in
                    CheckRow(title: bill.name, note: "\(store.inr(bill.amount)) on the \(Planner.ordinalDay(bill.due))",
                             trailing: s.saveFirstGoals.contains("bill:" + bill.id) ? "+" + store.inr(share) : nil,
                             on: s.saveFirstGoals.contains("bill:" + bill.id)) { toggleSaveFirst("bill:" + bill.id) }
                    if bill.id != sips.last?.id { RowDivider() }
                }
            }
        default:
            let payday = store.planner.incomes.first { $0.frequency == .monthly }?.day ?? 1
            intro("Pay yourself first", "Here's what happens each month.")
            FormCard {
                TimelineLine(symbol: "indianrupeesign.circle.fill", title: "Pay lands on the \(Planner.ordinalDay(payday))", value: store.inr(income))
                RowDivider()
                TimelineLine(symbol: "arrow.down.to.line", title: "Saved first, the same day", value: "−" + store.inr(saveFirstAmount))
                RowDivider()
                TimelineLine(symbol: "cart.fill", title: "Yours to live on", value: store.inr(income - saveFirstAmount), bold: true)
            }
            Text(s.saveFirstGoals.isEmpty ? "All of it goes to your savings account."
                 : "Shared between \(s.saveFirstGoals.count) goal\(s.saveFirstGoals.count == 1 ? "" : "s") and SIPs. Safe to spend uses only what's left.")
                .font(Knead.font(12)).foregroundStyle(Theme.subtle)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }

    private func toggleSaveFirst(_ key: String) {
        withAnimation(.snappy) {
            if let index = s.saveFirstGoals.firstIndex(of: key) { s.saveFirstGoals.remove(at: index) } else { s.saveFirstGoals.append(key) }
        }
    }

    // MARK: - No-budget budget

    @ViewBuilder
    private var noBudgetStep: some View {
        switch step {
        case 0:
            intro("Just one number", "How much to save each month. Everything else is yours to spend: no categories, no tracking.")
            AmountDial(label: "Save every month", value: $s.freeSave, step: 1_000)
            QuickPicks(options: [10, 20, 30].map { ("\($0)% of income", roundTo(income * $0 / 100, 1_000)) }, value: $s.freeSave)
        default:
            let free = max(0, income - s.freeSave)
            intro("That's it", "The whole plan, on one card.")
            let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label("Saved", systemImage: "checkmark.circle.fill").font(Knead.font(15, .semibold))
                    Spacer()
                    Text(store.inr(s.freeSave)).font(Knead.font(17, .bold)).monospacedDigit()
                }
                RowDivider()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Free to spend").font(Knead.font(13, .medium)).foregroundStyle(Theme.subtle)
                    Text(store.inr(free)).font(Knead.font(34, .bold)).monospacedDigit()
                    Text("About \(store.inr(free / 30)) a day, on anything").font(Knead.font(13)).foregroundStyle(Theme.body)
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(20)
            .background(shape.fill(Color.white.opacity(0.08)))
            .sticker(shape)
            if !store.budgets.isEmpty {
                FormCard {
                    Toggle(isOn: $s.clearBudgets) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Turn off my category budgets").font(Knead.font(15, .semibold))
                            Text("You have \(store.budgets.count). This plan doesn't need them.")
                                .font(Knead.font(12)).foregroundStyle(Theme.subtle)
                        }
                    }
                    .tint(Theme.ink)
                    .padding(.vertical, 12)
                }
            }
        }
    }

    // MARK: - Kakeibo

    private var kakeiboAmounts: [KakeiboPillar: Int] {
        let rest = max(0, income - s.kakeiboSave)
        var weights: [KakeiboPillar: Int] = [:]
        for category in Category.allCases { weights[s.pillars[category] ?? Planner.defaultPillar(category), default: 0] += usual(category) }
        let total = weights.values.reduce(0, +)
        var out: [KakeiboPillar: Int] = [:]
        for pillar in KakeiboPillar.allCases {
            out[pillar] = total > 0 ? rest * (weights[pillar] ?? 0) / total : rest / KakeiboPillar.allCases.count
        }
        return out
    }

    @ViewBuilder
    private var kakeiboStep: some View {
        switch step {
        case 0:
            intro("How much do you want to save?", "Kakeibo starts every month with this question, before anything is spent.")
            AmountDial(label: "Save this month", value: $s.kakeiboSave, step: 1_000)
            QuickPicks(options: [10, 15, 25].map { ("\($0)%", roundTo(income * $0 / 100, 1_000)) }, value: $s.kakeiboSave)
        case 1:
            intro("Sort into four pillars", "Every payment lands in one. You'll see each pillar's total when you reflect.")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(KakeiboPillar.allCases, id: \.self) { pillar in
                    PillarCard(pillar: pillar, count: Category.allCases.filter { s.pillars[$0] == pillar }.count)
                }
            }
            FormCard {
                ForEach(Category.allCases) { category in
                    HStack(spacing: 12) {
                        CategoryIcon(category: category, size: 34)
                        Text(category.label).font(Knead.font(15, .medium))
                        Spacer()
                        Menu {
                            ForEach(KakeiboPillar.allCases, id: \.self) { pillar in
                                Button(pillar.rawValue) { s.pillars[category] = pillar }
                            }
                        } label: {
                            let pillar = s.pillars[category] ?? Planner.defaultPillar(category)
                            DotChip(name: pillar.rawValue, color: pillar.color)
                        }
                    }
                    .frame(minHeight: 52)
                    if category != Category.allCases.last { RowDivider() }
                }
            }
        case 2:
            intro("Your monthly reflection", "On this day you'll get four questions. Answering them is the heart of Kakeibo.")
            FormCard {
                StepperRow(label: "Reflect on the", value: s.reflectionDay >= 28 ? "Last day" : Planner.ordinalDay(s.reflectionDay),
                           minus: { s.reflectionDay = max(1, s.reflectionDay - 1) },
                           plus: { s.reflectionDay = min(31, s.reflectionDay + 1) })
                    .padding(.vertical, 8)
            }
            FormCard(title: "You'll be asked") {
                ForEach(Array(["How much money did I have?", "How much did I want to save?", "How much did I spend?", "How can I do better?"].enumerated()),
                        id: \.offset) { index, question in
                    HStack(spacing: 12) {
                        Text("\(index + 1)")
                            .font(Knead.font(13, .bold))
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                        Text(question).font(Knead.font(15, .medium))
                        Spacer()
                    }
                    .padding(.vertical, 10)
                    if index < 3 { RowDivider() }
                }
            }
        default:
            let amounts = kakeiboAmounts
            let pillarParts: [(String, Int, Color)] = KakeiboPillar.allCases.map { pillar in (pillar.rawValue, amounts[pillar] ?? 0, pillar.color) }
            intro("Your Kakeibo month", "Pillar amounts follow how you usually spend.")
            SplitBar(parts: pillarParts + [("Savings", s.kakeiboSave, Knead.kind(2))])
            FormCard {
                ForEach(KakeiboPillar.allCases, id: \.self) { pillar in
                    InfoLine(title: pillar.rawValue, value: store.inr(amounts[pillar] ?? 0))
                    RowDivider()
                }
                InfoLine(title: "Savings", value: store.inr(s.kakeiboSave), bold: true)
                RowDivider()
                InfoLine(title: "Reflection", value: s.reflectionDay >= 28 ? "Last day of the month" : "On the \(Planner.ordinalDay(s.reflectionDay))")
            }
        }
    }

    // MARK: - Sinking funds

    private var fundsPerMonth: Int { s.funds.filter(\.on).reduce(0) { $0 + store.fundPerMonth($1) } }

    @ViewBuilder
    private var sinkingStep: some View {
        switch step {
        case 0:
            intro("What catches you out each year?", "Pick the costs that come round once a year. A little goes aside each month, so they're never a shock.")
            FormCard {
                ForEach(s.funds) { fund in
                    CheckRow(title: fund.name, note: "Usually \(store.inr(fund.amount)) in \(Planner.monthNames[fund.month - 1])",
                             symbol: fund.symbol, trailing: nil, on: fund.on) {
                        withAnimation(.snappy) { change(fund.id) { $0.on.toggle() } }
                    }
                    if fund.id != s.funds.last?.id { RowDivider() }
                }
            }
        case 1:
            intro("How much, and when?", "The monthly amount is worked out from how many months are left.")
            ForEach(s.funds.filter(\.on)) { fund in
                FundEditor(fund: fund, perMonth: store.fundPerMonth(fund), monthsLeft: store.monthsUntil(fund.month),
                           amount: Binding(get: { fund.amount }, set: { value in change(fund.id) { $0.amount = max(0, value) } }),
                           month: Binding(get: { fund.month }, set: { value in change(fund.id) { $0.month = value } }))
            }
        default:
            intro("\(store.inr(fundsPerMonth)) a month", "Into \(s.funds.filter(\.on).count) sinking funds. The rest of your income is for spending.")
            FormCard {
                let on = s.funds.filter(\.on)
                ForEach(on) { fund in
                    InfoLine(title: fund.name, value: "\(store.inr(store.fundPerMonth(fund)))/mo",
                             note: "\(store.inr(fund.amount)) by \(Planner.monthNames[fund.month - 1])")
                    if fund.id != on.last?.id { RowDivider() }
                }
            }
            BigFigure(label: "Left for spending", value: store.inr(max(0, income - fundsPerMonth)))
        }
    }

    private func change(_ fundID: String, _ edit: (inout SinkingFund) -> Void) {
        guard let index = s.funds.firstIndex(where: { $0.id == fundID }) else { return }
        edit(&s.funds[index])
    }

    // MARK: - Debt payoff

    @ViewBuilder
    private var debtStep: some View {
        let emis = store.planner.emis.filter { $0.monthsLeft > 0 }
        switch step {
        case 0:
            // From the financial picture: each loan's amount outstanding and rate, and card dues you carry.
            let debts = store.payoffDebts(rates: s.rates)
            intro("Your loans", "What's left on each and its interest rate. The rate decides the order if you go for avalanche.")
            FormCard {
                if debts.isEmpty { EmptyLine(text: "No EMIs yet") }
                ForEach(debts) { debt in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(debt.name).font(Knead.font(15, .semibold))
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(debtLine(debt))
                                    .font(Knead.font(12)).foregroundStyle(Theme.subtle)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 8)
                            if !debt.id.hasPrefix("card-") {
                                SmallButton(title: debt.bearsInterest ? "Edit" : "What's left?", style: .outline, height: 30) {
                                    store.sheet = .loanDetail(debt.id)
                                }
                            }
                        }
                        HStack(spacing: 10) {
                            Text(s.rates[debt.id] == nil && debt.rate == nil ? "Interest (assumed)" : "Interest")
                                .font(Knead.font(13)).foregroundStyle(Theme.subtle)
                            Spacer()
                            RoundStepButton(symbol: "minus", label: "Lower rate") { s.rates[debt.id] = max(0, rate(debt) - 0.5) }
                            Text(String(format: "%.1f%%", rate(debt)))
                                .font(Knead.font(15, .bold)).monospacedDigit().frame(width: 62)
                            RoundStepButton(symbol: "plus", label: "Higher rate") { s.rates[debt.id] = min(48, rate(debt) + 0.5) }
                        }
                    }
                    .padding(.vertical, 12)
                    RowDivider()
                }
                ActionRow(label: "+ Add a loan or EMI", color: Theme.ink) { store.sheet = .emi(nil) }
            }
        case 1:
            intro("Which goes first?", "Every EMI keeps getting paid. The extra money goes to one loan at a time.")
            QuestionCard(title: "Method") {
                ChoiceRow(title: "Snowball", note: "Smallest balance first. Quick wins keep you going.",
                          selected: s.debtMethod == .snowball) { s.debtMethod = .snowball }
                RowDivider()
                ChoiceRow(title: "Avalanche", note: "Highest interest first. Costs you the least overall.",
                          selected: s.debtMethod == .avalanche) { s.debtMethod = .avalanche }
            }
            FormCard(title: "Order") {
                let order = store.payoffOrder(s.debtMethod, rates: ratesForOrder)
                ForEach(Array(order.enumerated()), id: \.element.id) { index, emi in
                    HStack(spacing: 12) {
                        Text("\(index + 1)")
                            .font(Knead.font(13, .bold))
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(index == 0 ? Color.white : Theme.chip))
                            .environment(\.colorScheme, index == 0 ? .light : .dark)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                        Text(emi.name).font(Knead.font(15, .medium))
                        Spacer()
                        Text(s.debtMethod == .snowball ? store.inr(emi.balance) : String(format: "%.1f%%", rate(emi)))
                            .font(Knead.font(14, .semibold)).monospacedDigit()
                    }
                    .padding(.vertical, 10)
                    if emi.id != order.last?.id { RowDivider() }
                }
            }
        case 2:
            let without = store.monthsToDebtFree(extra: 0, method: s.debtMethod, rates: ratesForOrder)
            let with = store.monthsToDebtFree(extra: s.debtExtra, method: s.debtMethod, rates: ratesForOrder)
            intro("Extra each month", "On top of your EMIs. Even a little clears loans much sooner.")
            AmountDial(label: "Extra towards loans", value: $s.debtExtra, step: 500)
            QuickPicks(options: [1_000, 2_000, 5_000, 10_000].map { (short($0), $0) }, value: $s.debtExtra)
            BigFigure(label: "Debt-free by", value: store.monthYear(monthsFromNow: with),
                      note: without > with ? "\(without - with) month\(without - with == 1 ? "" : "s") sooner than EMIs alone" : "Same as EMIs alone")
        default:
            let months = store.monthsToDebtFree(extra: s.debtExtra, method: s.debtMethod, rates: ratesForOrder)
            let first = store.payoffOrder(s.debtMethod, rates: ratesForOrder).first
            intro("Your payoff plan", "\(s.debtMethod.rawValue), with \(store.inr(s.debtExtra)) extra a month.")
            FormCard {
                InfoLine(title: "EMIs each month", value: store.inr(emis.reduce(0) { $0 + $1.amount }))
                RowDivider()
                InfoLine(title: "Extra, to \(first?.name ?? "the first loan")", value: store.inr(s.debtExtra))
                RowDivider()
                InfoLine(title: "Debt-free by", value: store.monthYear(monthsFromNow: months), bold: true)
            }
        }
    }

    /// A debt's rate: the plan's, else the one you gave for the loan, else 14% for a loan and 36% for a card (assumed).
    private func rate(_ debt: AppStore.PayoffDebt) -> Double {
        s.rates[debt.id] ?? debt.rate ?? (debt.id.hasPrefix("card-") ? 36 : 14)
    }

    /// Every debt's rate as `rate(_:)` gives it, for the order and the debt-free month.
    private var ratesForOrder: [String: Double] {
        var out = s.rates
        for debt in store.payoffDebts(rates: s.rates) where out[debt.id] == nil { out[debt.id] = rate(debt) }
        return out
    }

    private func debtLine(_ debt: AppStore.PayoffDebt) -> String {
        if debt.id.hasPrefix("card-") { return "Card dues carried · \(store.inr(debt.balance)) · \(store.inr(debt.payment)) minimum" }
        let left = store.planner.emis.first { $0.id == debt.id }?.monthsLeft ?? 0
        return debt.bearsInterest
            ? "\(store.inr(debt.payment)) a month · \(store.inr(debt.balance)) outstanding"
            : "\(store.inr(debt.payment)) a month · \(left) left · about \(store.inr(debt.balance)) to go"
    }

    // MARK: - Uneven income

    @ViewBuilder
    private var unevenStep: some View {
        let history = store.incomeHistory
        let average = history.isEmpty ? income : history.reduce(0) { $0 + $1.amount } / max(1, history.count)
        switch step {
        case 0:
            intro("Your last few months", "What actually came in. The plan is built on a lean month, so good months get you ahead.")
            if history.count < 2 {
                EmptyLine(text: "Log a couple of months of money in to see the pattern. Until then the plan uses your income: \(store.inr(income)).")
            } else {
                IncomeBars(history: history, lean: store.leanIncome)
                FormCard {
                    InfoLine(title: "Leanest month", value: store.inr(store.leanIncome))
                    RowDivider()
                    InfoLine(title: "Average", value: store.inr(average))
                }
            }
        case 1:
            intro("Plan on", "Your budget for every month. Anything above it goes to the buffer.")
            AmountDial(label: "Plan each month on", value: $s.baseIncome, step: 1_000)
            QuickPicks(options: [("Leanest", roundTo(min(store.leanIncome, income), 1_000, up: false)),
                                 ("Average", roundTo(min(average, income), 1_000, up: false)),
                                 ("90% of lean", roundTo(min(store.leanIncome, income) * 9 / 10, 1_000, up: false))],
                       value: $s.baseIncome)
        case 2:
            intro("A buffer for lean months", "Kept apart, so a slow month never touches your plan.")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach([1, 2, 3, 6], id: \.self) { months in
                    BigTile(top: "\(months)", bottom: months == 1 ? "month" : "months", selected: s.bufferMonths == months) {
                        s.bufferMonths = months
                    }
                }
            }
            BigFigure(label: "Buffer to build", value: store.inr(s.baseIncome * s.bufferMonths))
            FormCard {
                Toggle(isOn: $s.makeBufferGoal) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Track it as a goal").font(Knead.font(15, .semibold))
                        Text("Adds an \"Income buffer\" goal you can see filling up").font(Knead.font(12)).foregroundStyle(Theme.subtle)
                    }
                }
                .tint(Theme.ink)
                .padding(.vertical, 12)
            }
        default:
            let save = s.baseIncome / 10
            intro("Your steady month", "Planned on \(store.inr(s.baseIncome)), whatever actually comes in.")
            SplitBar(parts: [("Living", s.baseIncome - save, Knead.kind(0)), ("Savings", save, Knead.kind(2)),
                             ("Buffer", max(0, income - s.baseIncome), Knead.kind(1))])
            FormCard {
                InfoLine(title: "Living", value: store.inr(s.baseIncome - save))
                RowDivider()
                InfoLine(title: "Savings, 10%", value: store.inr(save))
                RowDivider()
                InfoLine(title: "To the buffer, in a usual month", value: store.inr(max(0, income - s.baseIncome)), bold: true)
            }
        }
    }

    // MARK: - Yours, mine, ours

    private var myPotShare: Int { s.potTotal * s.myPotPercent / 100 }

    @ViewBuilder
    private var sharedStep: some View {
        switch step {
        case 0:
            intro("Who do you share costs with?", "A partner, flatmates or family. Start from a group, or pick people one by one.")
            sharedWhoCard
        case 1:
            intro("What's shared?", "These come out of the shared pot. Everything else is yours alone.")
            CategoryPicker(selected: s.sharedCategories, note: { _ in nil }) { category in
                if s.sharedCategories.contains(category) { s.sharedCategories.remove(category) } else { s.sharedCategories.insert(category) }
            }
            if s.shareWithGroup, let id = s.sharedGroupID {
                let usualSpend = store.groupMonthlySpend(id, in: s.sharedCategories)
                if usualSpend > 0 {
                    Text("Your group usually spends about \(store.inr(usualSpend)) a month on these.")
                        .font(Knead.font(13)).foregroundStyle(Theme.body)
                        .padding(.horizontal, 4)
                }
            }
        case 2:
            let members = max(2, s.sharedPeople.count)
            let usualSpend = s.shareWithGroup ? s.sharedGroupID.map { store.groupMonthlySpend($0, in: s.sharedCategories) } ?? 0 : 0
            intro("Your part of the pot", "How big the shared pot is each month, and how much of it you put in.")
            AmountDial(label: "Shared pot each month", value: $s.potTotal, step: 1_000)
            if usualSpend > 0 {
                QuickPicks(options: [("Group's usual", roundTo(usualSpend, 1_000))], value: $s.potTotal)
            }
            let equal = max(1, 100 / max(1, members))
            let shareOptions: [(Int, String)] = [(equal, "Equal share · \(equal)%")] + [25, 50, 75].filter { $0 != equal }.map { ($0, "\($0)%") }
            QuestionCard(title: "You put in") {
                ChipPicker(options: shareOptions, selection: $s.myPotPercent)
                    .padding(.vertical, 10)
            }
            BigFigure(label: "Your part", value: "\(store.inr(myPotShare)) a month")
        case 3:
            let rest = max(0, income - myPotShare)
            intro("Your own money", "After the pot, \(store.inr(rest)) is yours. How much of it do you save?")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach([10, 20, 30, 40], id: \.self) { percent in
                    BigTile(top: "\(percent)%", bottom: short(rest * percent / 100), selected: s.personalSave == percent) {
                        s.personalSave = percent
                    }
                }
            }
        default:
            let rest = max(0, income - myPotShare)
            let save = rest * s.personalSave / 100
            intro("Yours, mine, ours", "Shared costs come out of \(store.potName(s)); the rest is yours.")
            PeopleStrip(people: Array(s.sharedPeople))
            SplitBar(parts: [("Ours", myPotShare, Knead.kind(0)), ("Mine", rest - save, Knead.kind(1)),
                             ("Savings", save, Knead.kind(2))])
            FormCard {
                InfoLine(title: "Into the pot", value: store.inr(myPotShare),
                         note: s.sharedCategories.map(\.label).sorted().joined(separator: ", "))
                RowDivider()
                InfoLine(title: "Mine to spend", value: store.inr(rest - save))
                RowDivider()
                InfoLine(title: "Saved", value: store.inr(save), bold: true)
            }
        }
    }

    /// Group or people, then who's in on the pot.
    private var sharedWhoCard: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let group = s.shareWithGroup ? s.sharedGroupID.flatMap { store.groups[$0] } : nil
        return VStack(alignment: .leading, spacing: 14) {
            SegmentedPills(options: [(true, "From a group"), (false, "Pick people")],
                           selection: Binding(get: { s.shareWithGroup }, set: { fromGroup in
                               withAnimation(.snappy) {
                                   s.shareWithGroup = fromGroup
                                   if fromGroup {
                                       if let first = s.sharedGroupID.flatMap({ store.groups[$0] }) ?? store.orderedGroups.first { pickGroup(first) }
                                   } else {
                                       s.sharedGroupID = nil
                                   }
                               }
                           }),
                           height: 40, fontSize: 14)

            if s.shareWithGroup {
                if store.orderedGroups.isEmpty {
                    Text("You don't have any groups yet. Pick people instead, or make a group in the Groups tab.")
                        .font(Knead.font(13)).foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(store.orderedGroups) { option in
                                GroupPickCard(group: option, selected: s.sharedGroupID == option.id) {
                                    withAnimation(.snappy) { pickGroup(option) }
                                }
                            }
                        }
                        .padding(.horizontal, 2)
                        .padding(.vertical, 4)
                        .padding(.trailing, 4)
                    }
                }
                if let group {
                    peoplePicker(title: "Who's in on it", candidates: group.members)
                }
            } else {
                peoplePicker(title: "Who's in on it", candidates: ["me"] + store.contacts.map(\.id))
            }

            let others = s.sharedPeople.subtracting(["me"]).count
            Text(others == 0 ? "Pick at least one person to share the pot with."
                 : "\(others + 1) of you put money into one pot for shared costs.")
                .font(Knead.font(13))
                .foregroundStyle(others == 0 ? Theme.warn : Theme.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Theme.card))
        .sticker(shape)
    }

    /// People as chips you tick. You're always in.
    private func peoplePicker(title: String, candidates: [String]) -> some View {
        let others = candidates.filter { $0 != "me" }
        let allIn = others.allSatisfy { s.sharedPeople.contains($0) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(Knead.font(14, .semibold)).foregroundStyle(Theme.ink)
                Spacer()
                if !others.isEmpty {
                    Button(allIn ? "Clear" : "Everyone") {
                        withAnimation(.snappy) { setPeople(allIn ? ["me"] : Set(candidates + ["me"])) }
                    }
                    .font(Knead.font(13, .semibold))
                    .foregroundStyle(Theme.ink)
                    .underline()
                    .buttonStyle(.plain)
                }
            }
            if others.isEmpty {
                Text("Nobody here yet. People show up once they join a group with you.")
                    .font(Knead.font(13)).foregroundStyle(Theme.subtle)
            }
            FlowLayout(spacing: 8) {
                ForEach(["me"] + others, id: \.self) { person in
                    let on = s.sharedPeople.contains(person)
                    Button {
                        guard person != "me" else { return }
                        withAnimation(.snappy) {
                            var next = s.sharedPeople
                            if on { next.remove(person) } else { next.insert(person) }
                            setPeople(next)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            PersonAvatar(personID: person, size: 26)
                            Text(person == "me" ? "You" : store.name(person))
                                .font(Knead.font(13, .semibold))
                                .foregroundStyle(Theme.ink)
                                .fixedSize()
                            Image(systemName: on ? "checkmark" : "plus")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Theme.ink)
                        }
                        .padding(.leading, 4)
                        .padding(.trailing, 12)
                        .frame(height: 36)
                        .background(Capsule().fill(on ? Color.white : Theme.chip))
                        .environment(\.colorScheme, on ? .light : .dark)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                        .opacity(on ? 1 : 0.7)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel((person == "me" ? "You" : store.name(person)) + (on ? ", in" : ", out"))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    private func pickGroup(_ group: FinGroup) {
        s.sharedGroupID = group.id
        setPeople(Set(group.members + ["me"]))
    }

    /// Changes who's in on the pot; your part goes back to an equal share.
    private func setPeople(_ people: Set<String>) {
        s.sharedPeople = people.union(["me"])
        s.myPotPercent = max(1, 100 / max(1, s.sharedPeople.count))
    }

    // MARK: - Saving

    private func save() {
        guard let plan = buildPlan() else { return }
        switch style {
        case .zeroBased:
            store.budgets = s.assigned.filter { $0.value > 0 }
        case .envelopes:
            store.budgets = s.envelopes.filter { $0.value > 0 }
        case .noBudget:
            if s.clearBudgets { store.budgets = [:] }
        case .unevenIncome:
            if s.makeBufferGoal && !store.goals.contains(where: { $0.name == "Income buffer" }) {
                store.addGoal(name: "Income buffer", target: s.baseIncome * s.bufferMonths, groupID: nil)
            }
        default:
            break
        }
        store.savePlan(plan, style: style, settings: s)
        store.pop()
    }

    private func buildPlan() -> MoneyPlan? {
        guard income > 0 else { return nil }
        let everything: (String) -> [Category: String] = { id in
            Dictionary(uniqueKeysWithValues: Category.allCases.map { ($0, id) })
        }
        switch style {
        case .percent:
            return nil
        case .zeroBased:
            let needs = s.assigned.filter { Planner.needs.contains($0.key) }.values.reduce(0, +)
            let wants = s.assigned.filter { !Planner.needs.contains($0.key) }.values.reduce(0, +)
            let buckets = store.buckets(fromAmounts: [("needs", "Needs", needs, false), ("wants", "Wants", wants, false),
                                                      ("savings", "Savings", s.assignedSavings, true)])
            return MoneyPlan(name: style.name, buckets: buckets, mapping: Planner.defaultMapping(buckets))
        case .envelopes:
            let buckets = store.buckets(fromAmounts: [("envelopes", "Envelopes", envelopeTotal, false),
                                                      ("left", "Left over", max(0, income - envelopeTotal), true)])
            return MoneyPlan(name: style.name, buckets: buckets, mapping: everything("envelopes"))
        case .saveFirst:
            let buckets = store.buckets(fromAmounts: [("saved", "Saved first", saveFirstAmount, true),
                                                      ("spending", "Spending", income - saveFirstAmount, false)])
            return MoneyPlan(name: "Save first · \(s.saveFirstPercent)%", buckets: buckets, mapping: everything("spending"))
        case .noBudget:
            let buckets = store.buckets(fromAmounts: [("free", "Free to spend", income - s.freeSave, false),
                                                      ("saved", "Saved", s.freeSave, true)])
            return MoneyPlan(name: style.name, buckets: buckets, mapping: everything("free"))
        case .kakeibo:
            let amounts = kakeiboAmounts
            var parts: [(id: String, name: String, amount: Int, savings: Bool)] = []
            for pillar in KakeiboPillar.allCases {
                parts.append((id: pillar.rawValue.lowercased(), name: pillar.rawValue, amount: amounts[pillar] ?? 0, savings: false))
            }
            parts.append((id: "savings", name: "Savings", amount: s.kakeiboSave, savings: true))
            var mapping: [Category: String] = [:]
            for category in Category.allCases { mapping[category] = (s.pillars[category] ?? Planner.defaultPillar(category)).rawValue.lowercased() }
            return MoneyPlan(name: style.name, buckets: store.buckets(fromAmounts: parts), mapping: mapping)
        case .sinkingFunds:
            let buckets = store.buckets(fromAmounts: [("spending", "Spending", max(0, income - fundsPerMonth), false),
                                                      ("funds", "Sinking funds", fundsPerMonth, true)])
            return MoneyPlan(name: style.name, buckets: buckets, mapping: everything("spending"))
        case .debtPayoff:
            // EMIs are paid as bills, so they sit in Living; only the extra is its own bucket.
            let buckets = store.buckets(fromAmounts: [("living", "Living & EMIs", income - s.debtExtra, false),
                                                      ("debt", "Extra payoff", s.debtExtra, true)])
            return MoneyPlan(name: "Debt payoff · \(s.debtMethod.rawValue)", buckets: buckets, mapping: everything("living"))
        case .unevenIncome:
            let save = s.baseIncome / 10
            let buckets = store.buckets(fromAmounts: [("living", "Living", s.baseIncome - save, false), ("savings", "Savings", save, true),
                                                      ("buffer", "Buffer", max(0, income - s.baseIncome), true)])
            return MoneyPlan(name: style.name, buckets: buckets, mapping: everything("living"))
        case .shared:
            let rest = max(0, income - myPotShare)
            let save = rest * s.personalSave / 100
            let buckets = store.buckets(fromAmounts: [("ours", "Ours", myPotShare, false), ("mine", "Mine", rest - save, false),
                                                      ("savings", "Savings", save, true)])
            var mapping: [Category: String] = [:]
            for category in Category.allCases { mapping[category] = s.sharedCategories.contains(category) ? "ours" : "mine" }
            return MoneyPlan(name: style.name, buckets: buckets, mapping: mapping)
        }
    }

    // MARK: - Pieces

    private func intro(_ title: String, _ message: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Knead.font(22, .bold)).tracking(-0.5)
                .fixedSize(horizontal: false, vertical: true)
            Text(message).font(Knead.font(14)).foregroundStyle(Theme.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }

    private func categoryAmountRow(_ category: Category, value: Binding<Int>) -> some View {
        let typical = usual(category)
        return AmountRow(category: category, title: category.label,
                         subtitle: typical > 0 ? "Usually \(store.inr(typical))" : nil, value: value)
    }

    /// What's usually spent in a category, rounded up to the next ₹100.
    private func usual(_ category: Category) -> Int {
        roundTo(store.averageSpend(category) ?? 0, 100)
    }

    private func roundTo(_ value: Int, _ unit: Int, up: Bool = true) -> Int {
        guard value > 0 else { return 0 }
        return up ? (value + unit - 1) / unit * unit : max(unit, value / unit * unit)
    }

    private func short(_ value: Int) -> String {
        if value >= 1_00_000 { return "₹" + (Double(value) / 1_00_000).formatted(.number.precision(.fractionLength(0...1))) + "L" }
        if value >= 1_000 { return "₹" + (Double(value) / 1_000).formatted(.number.precision(.fractionLength(0...1))) + "k" }
        return "₹\(value)"
    }
}

// MARK: - Building blocks

/// A group as a small card on its pattern, with its name and who's in it.
private struct GroupPickCard: View {
    let group: FinGroup
    let selected: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                AlmanacTintFill(group: group.colorIndex)
                    .frame(height: 46)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 18, topTrailingRadius: 18, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(group.name)
                        .font(Knead.font(13, .bold))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: -6) {
                        ForEach(group.members.prefix(4), id: \.self) { member in
                            PersonAvatar(personID: member, size: 20)
                        }
                        if group.members.count > 4 {
                            Text("+\(group.members.count - 4)")
                                .font(Knead.font(10, .bold))
                                .foregroundStyle(Theme.ink)
                                .padding(.leading, 10)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 10)
                .padding(.bottom, 10)
                Spacer(minLength: 0)
            }
            .frame(width: 128, height: 140, alignment: .topLeading)
            .background(shape.fill(Theme.card))
            .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(Theme.onInk)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Theme.ink))
                        .overlay(Circle().strokeBorder(Theme.card, lineWidth: 1.5))
                        .padding(6)
                }
            }
            .padding(.trailing, selected ? 3 : 0)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(group.name), \(group.members.count) people")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Everyone in on the pot, as overlapping avatars with names.
private struct PeopleStrip: View {
    @Environment(AppStore.self) private var store
    let people: [String]

    var body: some View {
        let ordered = people.sorted { a, b in a == "me" || (b != "me" && store.name(a) < store.name(b)) }
        HStack(spacing: 10) {
            HStack(spacing: -8) {
                ForEach(ordered.prefix(5), id: \.self) { person in
                    PersonAvatar(personID: person, size: 32)
                }
            }
            Text(ordered.map { $0 == "me" ? "You" : store.name($0) }.joined(separator: ", "))
                .font(Knead.font(13, .medium))
                .foregroundStyle(Theme.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
    }
}

/// A plan's icon: its symbol on its colour, outlined.
struct PlanStyleIcon: View {
    let style: PlanStyle
    var size: CGFloat = 44
    /// Light only on a picked (white) card: the icon goes dark there so it never vanishes.
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
        let onWhite = scheme == .light
        // The plan's colour on its icon, on the app's dark tile.
        Image(systemName: style.symbol)
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(onWhite ? Till.ground : style.color)
            .frame(width: size, height: size)
            .background(shape.fill(onWhite ? Color.black.opacity(0.07) : Color.white.opacity(0.08)))
            .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

/// A big ₹ amount you can type, with − and + either side.
private struct AmountDial: View {
    @Environment(AppStore.self) private var store
    var label: String
    @Binding var value: Int
    var step: Int = 500
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let box = RoundedRectangle(cornerRadius: 22, style: .continuous)
        VStack(spacing: 6) {
            Text(label).font(Knead.font(13, .medium)).foregroundStyle(Theme.subtle)
            HStack(spacing: 10) {
                RoundStepButton(symbol: "minus", label: "Less") { value = max(0, value - step) }
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("₹").font(Knead.font(24, .bold)).foregroundStyle(value > 0 ? Theme.ink : Theme.muted)
                    TextField("0", text: $text)
                        .keyboardType(.numberPad)
                        .focused($focused)
                        .font(Knead.font(34, .bold))
                        .monospacedDigit()
                        .fixedSize()
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { focused = true }
                RoundStepButton(symbol: "plus", label: "More") { value += step }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(box.fill(Theme.card))
        .sticker(box)
        .onAppear { text = value > 0 ? String(value) : "" }
        .onChange(of: text) { _, typed in
            let digits = typed.filter(\.isNumber)
            if digits != typed { text = digits; return }
            let number = Int(digits) ?? 0
            if number != value { value = number }
        }
        .onChange(of: value) { _, number in
            if (Int(text) ?? 0) != number { text = number > 0 ? String(number) : "" }
        }
    }
}

/// One-tap amounts under a dial.
private struct QuickPicks: View {
    @Environment(AppStore.self) private var store
    var options: [(String, Int)]
    @Binding var value: Int

    var body: some View {
        FlowLayout {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let selected = value == option.1
                Button { withAnimation(.snappy) { value = option.1 } } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(store.inr(option.1)).font(Knead.font(14, .bold)).monospacedDigit()
                        Text(option.0).font(Knead.font(10, .medium)).foregroundStyle(selected ? Theme.ink : Theme.subtle)
                    }
                    .foregroundStyle(Theme.ink)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selected ? Color.white : Theme.chip))
                    .environment(\.colorScheme, selected ? .light : .dark)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// A row with an icon, a title and a stepped amount.
private struct AmountRow: View {
    @Environment(AppStore.self) private var store
    var category: Category? = nil
    var symbol: String = "circle"
    var tint: Color = Theme.chip
    var title: String
    var subtitle: String? = nil
    @Binding var value: Int

    private var step: Int { value < 2_000 ? 100 : value < 10_000 ? 500 : 1_000 }

    var body: some View {
        HStack(spacing: 10) {
            if let category {
                CategoryIcon(category: category, size: 34)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Knead.font(15, .semibold))
                if let subtitle { Text(subtitle).font(Knead.font(11)).foregroundStyle(Theme.subtle).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 4)
            RoundStepButton(symbol: "minus", label: "Less for \(title)") { value = max(0, value - step) }
            Text(value > 0 ? store.inr(value) : "—")
                .font(Knead.font(14, .bold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: 74)
            RoundStepButton(symbol: "plus", label: "More for \(title)") { value += step }
        }
        .foregroundStyle(Theme.ink)
        .padding(.vertical, 10)
    }
}

/// The running "left to give a job" counter for Every rupee a job.
private struct LeftToAssign: View {
    @Environment(AppStore.self) private var store
    let left: Int

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(left == 0 ? "Every rupee has a job" : left > 0 ? "Still to give a job" : "Given out too much")
                    .font(Knead.font(13, .semibold))
                Text(store.inr(abs(left)))
                    .font(Knead.font(26, .bold)).monospacedDigit()
                    .contentTransition(.numericText())
            }
            Spacer()
            Image(systemName: left == 0 ? "checkmark.circle.fill" : left > 0 ? "hourglass" : "exclamationmark.triangle.fill")
                .font(.system(size: 26, weight: .semibold))
        }
        .foregroundStyle(Theme.ink)
        .padding(16)
        .background(shape.fill(left == 0 ? Color.white : left > 0 ? Theme.card : Color(hex: 0xFF8A8A)))
        .environment(\.colorScheme, left > 0 ? .dark : .light)
        .sticker(shape)
        .animation(.snappy, value: left)
    }
}

/// A label and a big number, with an optional line under it.
private struct BigFigure: View {
    var label: String
    var value: String
    var note: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(Knead.font(13, .medium)).foregroundStyle(Theme.subtle)
            Text(value).font(Knead.font(24, .bold)).monospacedDigit().foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let note { Text(note).font(Knead.font(13)).foregroundStyle(Theme.body) }
        }
        .padding(.horizontal, 4)
    }
}

/// A big square choice: a figure on top, a small line under it.
private struct BigTile: View {
    var top: String
    var bottom: String
    var selected: Bool
    var action: () -> Void

    var body: some View {
        let tile = RoundedRectangle(cornerRadius: 16, style: .continuous)
        Button { withAnimation(.snappy) { action() } } label: {
            VStack(spacing: 2) {
                Text(top).font(Knead.font(22, .bold)).monospacedDigit()
                Text(bottom).font(Knead.font(11, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? Theme.card : Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(tile.fill(selected ? Theme.ink : Theme.card))
            .overlay(tile.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A titled white card holding choices.
private struct QuestionCard<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    var body: some View {
        FormCard(title: title) { content }
    }
}

/// A radio row: title, a note, and a filled dot when picked.
private struct ChoiceRow: View {
    var title: String
    var note: String
    var selected: Bool
    var action: () -> Void

    var body: some View {
        Button { withAnimation(.snappy) { action() } } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(Theme.card)
                    .frame(width: 24, height: 24)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                    .overlay(Circle().fill(selected ? Theme.ink : Color.clear).frame(width: 12, height: 12))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Knead.font(15, .semibold)).foregroundStyle(Theme.ink)
                    Text(note).font(Knead.font(12)).foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A tick-box row.
private struct CheckRow: View {
    var title: String
    var note: String
    var symbol: String? = nil
    var trailing: String?
    var on: Bool
    var action: () -> Void

    var body: some View {
        let box = RoundedRectangle(cornerRadius: 7, style: .continuous)
        Button(action: action) {
            HStack(spacing: 12) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(on ? Color.white : Theme.chip))
                        .environment(\.colorScheme, on ? .light : .dark)
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Knead.font(15, .semibold))
                    Text(note).font(Knead.font(12)).foregroundStyle(Theme.subtle)
                }
                Spacer(minLength: 4)
                if let trailing {
                    Text(trailing).font(Knead.font(13, .semibold)).foregroundStyle(Theme.green).monospacedDigit()
                }
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(on ? Theme.ink : Color.clear)
                    .frame(width: 24, height: 24)
                    .background(box.fill(on ? Color.white : Theme.card))
                    .environment(\.colorScheme, on ? .light : .dark)
                    .overlay(box.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            }
            .foregroundStyle(Theme.ink)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A title and a value on one line.
private struct InfoLine: View {
    var title: String
    var value: String
    var note: String? = nil
    var bold = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Knead.font(15, bold ? .bold : .medium))
                if let note {
                    Text(note).font(Knead.font(12)).foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            Text(value).font(Knead.font(15, bold ? .bold : .semibold)).monospacedDigit()
        }
        .foregroundStyle(Theme.ink)
        .padding(.vertical, 12)
    }
}

private struct TimelineLine: View {
    var symbol: String
    var title: String
    var value: String
    var bold = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 34, height: 34)
                .background(Circle().fill(bold ? Color.white : Theme.chip))
                .environment(\.colorScheme, bold ? .light : .dark)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            Text(title).font(Knead.font(15, bold ? .bold : .medium))
            Spacer()
            Text(value).font(Knead.font(15, .bold)).monospacedDigit()
        }
        .foregroundStyle(Theme.ink)
        .padding(.vertical, 10)
    }
}

private struct EmptyLine: View {
    var text: String

    var body: some View {
        Text(text)
            .font(Knead.font(13))
            .foregroundStyle(Theme.subtle)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
    }
}

/// One outlined bar split by amount, with a key under it.
private struct SplitBar: View {
    @Environment(AppStore.self) private var store
    var parts: [(String, Int, Color)]

    var body: some View {
        let total = max(1, parts.reduce(0) { $0 + max(0, $1.1) })
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { geo in
                HStack(spacing: 0) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                        Rectangle()
                            .fill(part.2)
                            .frame(width: geo.size.width * CGFloat(max(0, part.1)) / CGFloat(total))
                            .overlay(alignment: .trailing) {
                                if index < parts.count - 1 && part.1 > 0 { Rectangle().fill(Theme.ink).frame(width: 1.5) }
                            }
                    }
                }
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            }
            .frame(height: 22)
            FlowLayout {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    HStack(spacing: 5) {
                        Circle().fill(part.2).frame(width: 10, height: 10).overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                        Text("\(part.0) \(part.1 * 100 / total)%").font(Knead.font(12, .medium)).foregroundStyle(Theme.body)
                    }
                    .fixedSize()
                }
            }
        }
        .padding(.horizontal, 4)
    }
}

/// Category tiles you can tick, 4 to a row.
private struct CategoryPicker: View {
    var selected: Set<Category>
    var note: (Category) -> String?
    var toggle: (Category) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(Category.allCases) { category in
                let on = selected.contains(category)
                let tile = RoundedRectangle(cornerRadius: 16, style: .continuous)
                Button { withAnimation(.snappy) { toggle(category) } } label: {
                    VStack(spacing: 4) {
                        CategoryIcon(category: category, size: 34)
                        Text(category.label).font(Knead.font(11, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        Text(note(category) ?? " ").font(Knead.font(10, .medium)).foregroundStyle(Theme.subtle).lineLimit(1)
                    }
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(tile.fill(on ? Color.white : Theme.card))
                    .environment(\.colorScheme, on ? .light : .dark)
                    .overlay(tile.strokeBorder(on ? Theme.ink : Color.white.opacity(0.1), lineWidth: 0.5))
                    .overlay(alignment: .topTrailing) {
                        if on {
                            Image(systemName: "checkmark")
                                .font(.system(size: 8, weight: .heavy))
                                .frame(width: 16, height: 16)
                                .background(Circle().fill(Theme.card))
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                                .offset(x: -5, y: 5)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(category.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// An envelope's month so far.
private struct EnvelopeLine: View {
    @Environment(AppStore.self) private var store
    let category: Category
    let limit: Int
    let spent: Int

    var body: some View {
        let over = spent >= limit
        let progress = limit > 0 ? min(1, Double(spent) / Double(limit)) : 0
        HStack(spacing: 12) {
            CategoryIcon(category: category, size: 34)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(category.label).font(Knead.font(15, .semibold))
                    Spacer()
                    Text(over ? "Empty" : "\(store.inr(limit - spent)) left")
                        .font(Knead.font(13, .semibold)).foregroundStyle(over ? Theme.red : Theme.ink)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.chip)
                        Capsule().fill(over ? Knead.over : store.planColor(category)).frame(width: geo.size.width * progress)
                    }
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                }
                .frame(height: 9)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(.vertical, 12)
    }
}

private struct PillarCard: View {
    let pillar: KakeiboPillar
    let count: Int

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(pillar.rawValue).font(Knead.font(15, .bold))
                Spacer()
                Text("\(count)").font(Knead.font(13, .bold)).monospacedDigit()
            }
            Text(pillar.note).font(Knead.font(11)).foregroundStyle(Theme.ink.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.ink)
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
        .background(shape.fill(pillar.color))
        .environment(\.colorScheme, .light)
        .sticker(shape)
    }
}

/// A coloured dot and a name, as an outlined chip (a Menu label).
private struct DotChip: View {
    let name: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 10, height: 10).overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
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

/// One sinking fund: its amount, its month, and what that means each month.
private struct FundEditor: View {
    @Environment(AppStore.self) private var store
    let fund: SinkingFund
    let perMonth: Int
    let monthsLeft: Int
    @Binding var amount: Int
    @Binding var month: Int

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: fund.symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.08))
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                Text(fund.name).font(Knead.font(15, .bold))
                Spacer()
                Menu {
                    ForEach(1...12, id: \.self) { value in
                        Button(Planner.monthNames[value - 1]) { month = value }
                    }
                } label: {
                    DotChip(name: Planner.monthNames[month - 1], color: Color.white)
                }
                .accessibilityLabel("Due in \(Planner.monthNames[month - 1])")
            }
            AmountRow(symbol: "indianrupeesign", title: "Amount", value: $amount)
            Text("\(store.inr(perMonth)) a month for \(monthsLeft) month\(monthsLeft == 1 ? "" : "s")")
                .font(Knead.font(12, .semibold)).foregroundStyle(Theme.green)
        }
        .foregroundStyle(Theme.ink)
        .padding(16)
        .background(shape.fill(Theme.card))
        .sticker(shape)
    }
}

/// Money in for each month as bars, the leanest one picked out.
private struct IncomeBars: View {
    @Environment(AppStore.self) private var store
    let history: [(monthsAgo: Int, amount: Int)]
    let lean: Int

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let top = max(1, history.map { $0.amount }.max() ?? 1)
        HStack(alignment: .bottom, spacing: 10) {
            ForEach(Array(history.reversed().enumerated()), id: \.offset) { _, item in
                VStack(spacing: 6) {
                    Text(short(item.amount)).font(Knead.font(10, .semibold)).monospacedDigit().lineLimit(1).fixedSize()
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(item.amount == lean ? Color(hex: 0xFB923C) : Till.toneColor)
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                        .frame(height: max(12, 120 * CGFloat(item.amount) / CGFloat(top)))
                    Text(item.monthsAgo == 0 ? "Now" : store.shortMonthName(ago: item.monthsAgo))
                        .font(Knead.font(11, .medium)).foregroundStyle(Theme.subtle)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(16)
        .frame(height: 200)
        .background(shape.fill(Theme.card))
        .sticker(shape)
    }

    private func short(_ value: Int) -> String {
        value >= 1_000 ? "₹" + (Double(value) / 1_000).formatted(.number.precision(.fractionLength(0))) + "k" : "₹\(value)"
    }
}
