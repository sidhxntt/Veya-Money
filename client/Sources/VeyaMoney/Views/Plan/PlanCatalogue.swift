import SwiftUI

/// The Plan page of the Add screen: the plan you're on, then a big card that opens every kind of money
/// plan as a deck of aura cards.
struct PlanCatalogue: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let style = store.planStyle, let plan = store.plan {
                CurrentPlanCard(style: style, plan: plan)
            } else {
                noPlanCard
            }
            MoneyPlansEntry()
        }
    }

    private var noPlanCard: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        // Recommended from your financial picture: card debt or heavy EMIs, uneven credits, a household group.
        let recommended = store.recommendedStyle
        return VStack(alignment: .leading, spacing: 6) {
            Text("No money plan yet").font(Knead.font(20, .bold))
            Text("A plan tells every rupee where to go and works out what's safe to spend each day.")
                .font(Knead.font(14)).foregroundStyle(Theme.ink.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .center, spacing: 12) {
                PlanStyleIcon(style: recommended.style, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Recommended: \(recommended.style.name)").font(Knead.font(15, .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(recommended.reason).font(Knead.font(12)).foregroundStyle(Theme.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                SmallButton(title: "Set up", style: .outline, height: 32) { store.push(.planStyle(recommended.style)) }
            }
            .padding(.top, 8)
        }
        .foregroundStyle(Theme.ink)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Color.white.opacity(0.08)))
        .sticker(shape)
    }

}

/// The plan you're on, in the catalogue: the same card as on the Plan tab, with its own buttons.
struct CurrentPlanCard: View {
    @Environment(AppStore.self) private var store
    let style: PlanStyle
    let plan: MoneyPlan

    var body: some View {
        MoneyPlanHero(style: style, plan: plan, kicker: "YOUR PLAN", title: plan.name) {
            Button("Edit \(style == .percent ? "split" : "plan")") { store.push(.planStyle(style)) }
                .font(Knead.font(13, .bold))
                .foregroundStyle(Till.ground)
                .padding(.horizontal, 16)
                .frame(height: 36)
                .background(Capsule().fill(Color.white))
                .buttonStyle(.plain)
            Button("Turn off") {
                store.ask("Turn off your money plan?", "Budgets, goals and bills stay. Safe to spend and the buckets go away.",
                          action: "Turn off") { store.removePlan() }
            }
            .font(Knead.font(13, .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(height: 36)
            .background(Capsule().fill(Color.black.opacity(0.25)))
            .buttonStyle(.plain)
        }
    }
}

/// The money plan as the loudest card around, on wet paint: its icon and name big, what it says right now,
/// a tile per bucket (share and amount), then a line and whatever buttons the screen needs.
struct MoneyPlanHero<Actions: View>: View {
    @Environment(AppStore.self) private var store
    let style: PlanStyle
    let plan: MoneyPlan
    var kicker = "YOUR MONEY PLAN"
    var title: String
    var footnote: String? = nil
    @ViewBuilder var actions: Actions

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        WetPaint(colors: Almanac.paint(group: 0)) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    PlanStyleIcon(style: style, size: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(kicker)
                            .font(Knead.font(11, .bold)).tracking(0.8)
                            .foregroundStyle(.white.opacity(0.75))
                        Text(title)
                            .font(Knead.font(26, .bold)).tracking(-0.6)
                            .lineLimit(2).minimumScaleFactor(0.8)
                        Text(store.planStyleSummary?.headline ?? "")
                            .font(Knead.font(13))
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                if !plan.buckets.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(plan.buckets) { bucket in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 5) {
                                    Circle().fill(store.color(of: bucket)).frame(width: 8, height: 8)
                                    Text(bucket.name).font(Knead.font(12, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                                }
                                Text("\(bucket.percent)%").font(Knead.font(22, .bold)).monospacedDigit()
                                Text(store.inr(store.target(bucket)))
                                    .font(Knead.font(11, .medium)).monospacedDigit()
                                    .foregroundStyle(.white.opacity(0.8))
                                    .lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.22)))
                        }
                    }
                }
                HStack(spacing: 10) {
                    if let footnote {
                        Text(footnote)
                            .font(Knead.font(12, .medium))
                            .foregroundStyle(.white.opacity(0.8))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                    }
                    actions
                    if footnote == nil { Spacer(minLength: 0) }
                }
            }
            .foregroundStyle(.white)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            // A little shade over the paint, deepest at the bottom, so white type always reads.
            .background(LinearGradient(colors: [Color.black.opacity(0.12), Color.black.opacity(0.32)], startPoint: .top, endPoint: .bottom))
        }
        .clipShape(shape)
    }
}

/// The money plans card: a fan of three plans' colours (yours in front). Its button opens every kind
/// of money plan as a deck of aura cards, straight over whatever screen it's on.
struct MoneyPlansEntry: View {
    @Environment(AppStore.self) private var store
    @State private var showDeck = false

    var body: some View {
        let others: [PlanStyle] = [.zeroBased, .envelopes, .percent].filter { $0 != store.planStyle }
        AuraDeckEntry(
            kicker: "Money plans",
            title: store.plan == nil ? "Pick a money plan" : "Switch to another plan",
            detail: "Split by percent, every rupee a job, envelopes and \(PlanStyle.allCases.count - 3) more",
            button: "Browse \(PlanStyle.allCases.count) plans",
            colors: (Array(others.prefix(2)) + [store.planStyle ?? .percent]).map(\.color)) {
            showDeck = true
        }
        .moneyPlansDeck(isPresented: $showDeck)
    }
}

extension View {
    /// Every kind of money plan as a full-screen deck of aura cards; picking one opens its setup.
    func moneyPlansDeck(isPresented: Binding<Bool>) -> some View {
        modifier(MoneyPlansDeck(isPresented: isPresented))
    }
}

struct MoneyPlansDeck: ViewModifier {
    @Environment(AppStore.self) private var store
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $isPresented) {
            AuraDeck(title: "Money plans", kicker: store.plan == nil ? "Pick one to start with" : "Switch to another",
                     pickTitle: "Set up", sets: [("Plans", PlanStyle.allCases.map(card))],
                     startID: store.planStyle?.rawValue ?? store.recommendedStyle.style.rawValue) { id, _ in
                if let style = PlanStyle(rawValue: id) { store.push(.planStyle(style)) }
            }
            .lockCovered()
        }
    }

    /// A kind of plan as a card: who it suits, what it does, and one number that sums it up.
    private func card(_ style: PlanStyle) -> DeckCard {
        let sign = signature(style)
        return DeckCard(id: style.rawValue, name: style.name,
                        state: store.planStyle == style ? "Your plan"
                            : store.recommendedStyle.style == style ? "Recommended for you" : "Suits \(style.suits.lowercased())",
                        note: style.tagline + ".", color: style.color, amount: nil, months: 12,
                        available: true, custom: false, figure: sign.figure, cap: sign.cap, opens: false)
    }

    /// The number on each plan's card, from how the plan starts out.
    private func signature(_ style: PlanStyle) -> (figure: String, cap: String) {
        switch style {
        case .percent: return ("50", "% to needs, in 50/30/20")
        case .zeroBased: return ("0", "₹ left without a job")
        case .envelopes: return ("\(Category.allCases.count)", "envelopes, one a category")
        case .saveFirst: return ("\(PlanStyleSettings().saveFirstPercent)", "% saved on payday")
        case .noBudget: return ("1", "amount to save, then spend freely")
        case .kakeibo: return ("\(KakeiboPillar.allCases.count)", "pillars to sort your spending")
        case .sinkingFunds: return ("\(Planner.fundIdeas.count)", "yearly costs to put aside for")
        case .debtPayoff:
            let open = store.planner.emis.filter { $0.monthsLeft > 0 }.count
            return ("\(open)", open == 1 ? "EMI to clear" : "EMIs to clear")
        case .unevenIncome: return ("\(PlanStyleSettings().bufferMonths)", "months of buffer")
        case .shared: return ("\(PlanStyleSettings().myPotPercent)", "% of the shared pot is yours")
        }
    }
}

/// The goal ideas card, for when there are no goals yet: opens the goal ideas deck straight away (over
/// a new goal, which the pick fills in).
struct GoalIdeasEntry: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        AuraDeckEntry(
            kicker: "Goal ideas",
            title: "Start from an idea",
            detail: "Emergency fund, trips, a new phone and \(GoalComposer.ideaCount - 3) more, with targets worked out for you",
            button: "Browse \(GoalComposer.ideaCount) ideas",
            colors: GoalComposer.ideaColors) {
            store.openGoalIdeas = true
            // the form goes in behind without sliding; the deck rises over it
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { store.push(.planAdd(.goal)) }
        }
    }
}
