import SwiftUI

// MARK: - Asset classes

/// Where invested money goes, by kind of asset only (never a named fund or stock).
enum AssetClass: String, CaseIterable, Identifiable, Hashable, Sendable {
    case equity, debt, gold, cash, loans

    var id: String { rawValue }

    var name: String {
        switch self {
        case .equity: return "Equity"
        case .debt: return "Debt"
        case .gold: return "Gold"
        case .cash: return "Cash"
        case .loans: return "Paying off loans"
        }
    }

    var note: String {
        switch self {
        case .equity: return "Shares, for growth over 5+ years. Expect ups and downs on the way."
        case .debt: return "Fixed income. Steadier, with lower returns than equity."
        case .gold: return "A small hedge that often holds up when markets fall."
        case .cash: return "Kept safe and ready, for money you may need within a year."
        case .loans: return "Clearing costly debt. A sure return no investment can promise."
        }
    }

    var symbol: String {
        switch self {
        case .equity: return "chart.line.uptrend.xyaxis"
        case .debt: return "building.columns.fill"
        case .gold: return "rhombus.fill"
        case .cash: return "banknote.fill"
        case .loans: return "flag.checkered"
        }
    }

    var color: Color {
        switch self {
        case .equity: return ChartTone.blue
        case .debt: return ChartTone.teal
        case .gold: return ChartTone.orange
        case .cash: return ChartTone.plum
        case .loans: return ChartTone.pink
        }
    }
}

// MARK: - Risk profile

/// How much ups and downs your long-term money should take: what you can afford (age, income,
/// dependents, EMIs, time) blended with what you're comfortable with (your answers).
enum RiskProfile: Int, CaseIterable, Comparable, Hashable, Sendable {
    case conservative, cautious, balanced, growth, aggressive

    static func < (a: RiskProfile, b: RiskProfile) -> Bool { a.rawValue < b.rawValue }

    var name: String {
        switch self {
        case .conservative: return "Conservative"
        case .cautious: return "Cautious"
        case .balanced: return "Balanced"
        case .growth: return "Growth"
        case .aggressive: return "Aggressive"
        }
    }

    var blurb: String {
        switch self {
        case .conservative: return "Keeping what you have matters most. Slow, steady growth."
        case .cautious: return "Mostly steady, with some room to grow."
        case .balanced: return "Growth and safety in roughly equal measure."
        case .growth: return "Mostly growth. You can sit through a bad year."
        case .aggressive: return "As much growth as possible, for the long haul."
        }
    }

    /// The long-term mix, in percent: equity, debt, gold.
    var mix: [AssetClass: Int] {
        switch self {
        case .conservative: return [.equity: 30, .debt: 60, .gold: 10]
        case .cautious: return [.equity: 45, .debt: 45, .gold: 10]
        case .balanced: return [.equity: 60, .debt: 30, .gold: 10]
        case .growth: return [.equity: 75, .debt: 15, .gold: 10]
        case .aggressive: return [.equity: 85, .debt: 10, .gold: 5]
        }
    }

    /// Most equity in money for goals 3 to 5 years away.
    var midTermEquity: Int { [20, 30, 35, 40, 45][rawValue] }
}

// MARK: - Questions

/// One option of a question, with what it feeds into the plan.
struct InvestOption: Hashable, Sendable {
    var label: String
    var detail: String? = nil
}

/// What the Invest tab asks, once. Age and income come from your profile and money plan.
enum InvestQuestion: String, Codable, CodingKeyRepresentable, CaseIterable, Identifiable, Hashable, Sendable {
    case income, dependents, cushion, costlyDebt, health, experience, drop, priority, horizon

    var id: String { rawValue }

    var title: String {
        switch self {
        case .income: return "How steady is your income?"
        case .dependents: return "Who depends on your income?"
        case .cushion: return "If your income stopped today, how long could your savings cover your costs?"
        case .costlyDebt: return "Do you carry any costly debt?"
        case .health: return "Do you have health insurance?"
        case .experience: return "Have you invested before?"
        case .drop: return "Your investments fall 20% in a month. What do you do?"
        case .priority: return "What matters more to you?"
        case .horizon: return "When might you need your long-term money?"
        }
    }

    var hint: String {
        switch self {
        case .income: return "Steadier income means you can take more ups and downs."
        case .dependents: return "Partner, kids or parents you support."
        case .cushion: return "Count savings you can get to within a few days, not investments."
        case .costlyDebt: return "Credit card bills you don't clear in full, personal loans, buy now pay later."
        case .health: return "One hospital stay without cover can undo years of saving."
        case .experience: return "No wrong answers. This sets how gently we start."
        case .drop: return "Markets do this every few years. Be honest, not brave."
        case .priority: return "Growth and safety pull in opposite directions."
        case .horizon: return "Only for money with no goal: goals carry their own dates."
        }
    }

    var symbol: String {
        switch self {
        case .income: return "briefcase.fill"
        case .dependents: return "person.2.fill"
        case .cushion: return "umbrella.fill"
        case .costlyDebt: return "creditcard.fill"
        case .health: return "cross.case.fill"
        case .experience: return "graduationcap.fill"
        case .drop: return "arrow.down.right"
        case .priority: return "scalemass.fill"
        case .horizon: return "hourglass"
        }
    }

    var options: [InvestOption] {
        switch self {
        case .income: return [
            InvestOption(label: "Fixed salary, very secure", detail: "Government, PSU or similar"),
            InvestOption(label: "Salary from a private job"),
            InvestOption(label: "Business or freelance, it varies"),
            InvestOption(label: "Irregular right now"),
        ]
        case .dependents: return [
            InvestOption(label: "Just me"),
            InvestOption(label: "1 or 2 people"),
            InvestOption(label: "3 or more"),
        ]
        case .cushion: return [
            InvestOption(label: "Less than a month"),
            InvestOption(label: "1 to 3 months"),
            InvestOption(label: "3 to 6 months"),
            InvestOption(label: "More than 6 months"),
        ]
        case .costlyDebt: return [
            InvestOption(label: "No"),
            InvestOption(label: "A little", detail: "I could clear it in a few months"),
            InvestOption(label: "Quite a lot"),
        ]
        case .health: return [
            InvestOption(label: "Yes, through work"),
            InvestOption(label: "Yes, my own policy"),
            InvestOption(label: "Both"),
            InvestOption(label: "No"),
        ]
        case .experience: return [
            InvestOption(label: "Never"),
            InvestOption(label: "Only fixed deposits or PPF"),
            InvestOption(label: "Mutual funds"),
            InvestOption(label: "Mutual funds and shares"),
        ]
        case .drop: return [
            InvestOption(label: "Sell everything", detail: "I can't watch it fall"),
            InvestOption(label: "Sell some"),
            InvestOption(label: "Wait it out"),
            InvestOption(label: "Invest more", detail: "Things are on sale"),
        ]
        case .priority: return [
            InvestOption(label: "Not losing money"),
            InvestOption(label: "A bit of both"),
            InvestOption(label: "Growing it as much as possible"),
        ]
        case .horizon: return [
            InvestOption(label: "Within 3 years"),
            InvestOption(label: "3 to 7 years"),
            InvestOption(label: "7 to 15 years"),
            InvestOption(label: "More than 15 years"),
        ]
        }
    }
}

/// Your answers, as the picked option's index for each question.
struct InvestAnswers: Codable, Hashable, Sendable {
    var picks: [InvestQuestion: Int] = [:]
    /// When the answers were last saved, to ask again after a year. Nil for answers from before it was kept.
    var answeredOn: Date? = nil
    /// The EMIs there were then, to ask again when a new one appears.
    var emisThen: [String]? = nil

    var isComplete: Bool { InvestQuestion.allCases.allSatisfy { picks[$0] != nil } }

    func pick(_ question: InvestQuestion) -> Int { picks[question] ?? 0 }
}

// MARK: - The plan

/// One use of this month's money: a goal, the emergency fund, long-term wealth.
struct InvestSlice: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var detail: String
    var symbol: String
    var amount: Int
    /// Percent of this slice in each asset class.
    var mix: [AssetClass: Int]
}

/// Something to sort out before (or while) investing.
struct InvestCheck: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var detail: String
    var done: Bool
}

/// Something that moved your mix, and which way.
struct InvestFactor: Identifiable, Hashable, Sendable {
    enum Push: Hashable, Sendable { case growth, safety, neutral }
    let id: String
    var label: String
    var push: Push
}

struct InvestPlan: Sendable {
    /// What there is to invest each month: what you really keep, else the plan's savings, else an amount you set.
    var monthly: Int
    var source: String
    var profile: RiskProfile
    var longTermMix: [AssetClass: Int]
    var slices: [InvestSlice]
    /// Rupees per asset class, biggest first; adds up to `monthly`.
    var byClass: [(asset: AssetClass, amount: Int)]
    /// How much more a month your dated goals need than is left for them.
    var shortfall: Int
    /// Goals without a date, so they can't be placed yet.
    var undated: [String]
    var checks: [InvestCheck]
    var factors: [InvestFactor]
    var emergencyTarget: Int
    var emergencyHave: Int
    /// What you already invest each month, as seen in SMS or as you said. Nil when nothing's seen.
    var invested: Int? = nil
    /// What you hold, by asset class (from the financial picture).
    var held: [AssetClass: Int] = [:]
    /// New long-term money is pointed at what your holdings are short of.
    var steered = false

    func percent(_ asset: AssetClass) -> Int {
        guard monthly > 0 else { return 0 }
        return Int((Double(byClass.first { $0.asset == asset }?.amount ?? 0) * 100 / Double(monthly)).rounded())
    }
}

extension AppStore {
    var investAnswers: InvestAnswers? { planner.invest }

    func saveInvestAnswers(_ answers: InvestAnswers) {
        var answers = answers
        answers.answeredOn = Date()
        answers.emisThen = planner.emis.map(\.id)
        planner.invest = answers
    }

    /// Savings buckets of the money plan, split into money free to invest and money the plan already
    /// spoken for (a debt-payoff extra, a freelancer's buffer, sinking funds).
    private var planSavings: (free: Int, reserved: [InvestSlice]) {
        guard let plan else { return (0, []) }
        var free = 0
        var reserved: [InvestSlice] = []
        for bucket in plan.buckets where bucket.isSavings {
            let amount = target(bucket)
            guard amount > 0 else { continue }
            switch (planner.style, bucket.id) {
            case (.debtPayoff, "debt"):
                reserved.append(InvestSlice(id: "plan-debt", title: "Extra loan payoff", detail: "Your plan's \(bucket.name) bucket, on top of your EMIs",
                                            symbol: "flag.checkered", amount: amount, mix: [.loans: 100]))
            case (.unevenIncome, "buffer"):
                reserved.append(InvestSlice(id: "plan-buffer", title: "Income buffer", detail: "Kept ready for a lean month",
                                            symbol: "waveform.path.ecg", amount: amount, mix: [.cash: 100]))
            case (.sinkingFunds, "funds"):
                reserved.append(InvestSlice(id: "plan-funds", title: "Yearly costs", detail: "Your sinking funds, due within a year",
                                            symbol: "drop.fill", amount: amount, mix: [.cash: 100]))
            default:
                free += amount
            }
        }
        return (free, reserved)
    }

    /// The emergency-fund goal, if you have one.
    private var emergencyGoal: Goal? { emergencyFund }

    // MARK: Answers the picture gives

    /// How long savings would last, from balances and real monthly needs. Nil without balances (then it's asked).
    var cushionPick: Int? {
        let p = picture
        guard let cash = p.cash, p.monthlyNeeds > 0 else { return nil }
        let months: Double = Double(max(0, cash.amount)) / Double(p.monthlyNeeds)
        return months < 1 ? 0 : months < 3 ? 1 : months < 6 ? 2 : 3
    }

    /// Costly debt, from carried card dues and loan rates: none, a little (up to three months of income), a lot.
    /// Nil when the data can't tell (then it's asked).
    var costlyDebtPick: Int? {
        let p = picture
        let costlyLoans = p.loans.filter { ($0.rate ?? 0) >= 15 }
        let carried = p.cardCarried ? (p.cardDebt?.amount ?? 0) : 0
        let costly = carried + costlyLoans.reduce(0) { $0 + $1.outstanding.amount }
        if costly > 0 {
            let income = pictureIncome
            return income > 0 && costly <= income * 3 ? 1 : 2
        }
        // Nothing costly seen: sure only when the cards are known and every loan has a rate.
        let cardsKnown = p.cardDebt != nil || !accountDigits.list.contains { $0.kind == .creditCard }
        let ratesKnown = p.loans.allSatisfy { $0.rate != nil }
        return cardsKnown && ratesKnown && !accountDigits.list.isEmpty ? 0 : nil
    }

    /// The Invest answers the picture fills in, for you to confirm.
    var pictureInvestPicks: [InvestQuestion: Int] {
        var out: [InvestQuestion: Int] = [:]
        let p = picture
        if let steadiness = p.steadiness { out[.income] = [1, 2, 3][steadiness.rawValue] }
        if let cushion = cushionPick { out[.cushion] = cushion }
        if let debt = costlyDebtPick { out[.costlyDebt] = debt }
        if p.investingKinds.contains("market") { out[.experience] = 2 } else if p.investingKinds.contains("deposit") { out[.experience] = 1 }
        return out
    }

    /// The horizon for long-term money: from when you'd like to stop working, else your answer.
    func investHorizon(_ answers: InvestAnswers) -> Int {
        guard let retire = planner.picture.retireAge, let age else { return answers.pick(.horizon) }
        let years = retire - age
        return years < 3 ? 0 : years < 7 ? 1 : years < 15 ? 2 : 3
    }

    /// What this month's money is: what's really kept after spending (U3), else the plan's savings, else an
    /// amount you typed (U2). Nil when there's nothing to go on.
    var investAmount: (monthly: Int, source: String)? {
        let p = picture
        if let kept = p.saving {
            let months = p.spendMonths
            return (max(0, kept.amount), kept.corrected ? "What you said you keep each month"
                        : "What you really kept each month, on average over the last \(months) month\(months == 1 ? "" : "s")")
        }
        if let plan {
            let savingBuckets = plan.buckets.filter(\.isSavings)
            let amount = savingBuckets.reduce(0) { $0 + target($1) }
            if amount > 0 {
                return (amount, savingBuckets.count == 1 ? "Your \(plan.name) plan's \(savingBuckets[0].name) bucket"
                            : "Your \(plan.name) plan's \(savingBuckets.map(\.name).joined(separator: " and ")) buckets")
            }
        }
        if let typed = planner.picture.investTyped { return (typed.amount, "The amount you set") }
        return nil
    }

    /// A long-term mix for new money that moves what you already hold towards `target`: new money goes to
    /// whatever is short. Nil when nothing is held.
    func steeredMix(_ target: [AssetClass: Int], adding amount: Int) -> [AssetClass: Int]? {
        let held = picture.heldByClass.filter { [.equity, .debt, .gold].contains($0.key) }
        let heldTotal = held.values.reduce(0, +)
        guard heldTotal > 0, amount > 0 else { return nil }
        let whole = Double(heldTotal + amount)
        var short: [AssetClass: Double] = [:]
        for (asset, percent) in target {
            let gap: Double = whole * Double(percent) / 100 - Double(held[asset] ?? 0)
            if gap > 0 { short[asset] = gap }
        }
        let totalShort = short.values.reduce(0, +)
        guard totalShort > 0 else { return target }
        // Whole percents that add up to 100, biggest gap first.
        var mix: [AssetClass: Int] = short.mapValues { Int($0 * 100 / totalShort) }
        let biggest = short.max { $0.value < $1.value }!.key
        mix[biggest, default: 0] += 100 - mix.values.reduce(0, +)
        return mix.filter { $0.value > 0 }
    }

    /// The monthly split of what you keep into asset classes, tailored to you. Nil until the questions are answered
    /// and there's an amount to split.
    var investPlan: InvestPlan? {
        // Age is asked, never assumed (`InvestView` asks for it when it's been cleared, U8).
        guard let answers = planner.invest, answers.isComplete, let amount = investAmount, let years = age else { return nil }
        let p = picture
        let monthly = amount.monthly
        let source = amount.source

        // Reserved slices of a plan (a debt-payoff extra, a buffer, sinking funds), shrunk to fit what's really kept.
        var reserved: [InvestSlice] = plan == nil ? [] : planSavings.reserved
        let reservedTotal = reserved.reduce(0) { $0 + $1.amount }
        if reservedTotal > monthly {
            for index in reserved.indices { reserved[index].amount = reserved[index].amount * monthly / max(1, reservedTotal) }
        }
        let free = monthly - reserved.reduce(0) { $0 + $1.amount }

        // --- Risk profile: what you can afford, blended with what you're comfortable with.
        let stability = answers.pick(.income)        // 0 steadiest … 3 irregular
        let dependents = answers.pick(.dependents)   // 0 none … 2 many
        let horizon = investHorizon(answers)         // 0 short … 3 long
        let drop = answers.pick(.drop)               // 0 sell all … 3 buy more
        let experience = answers.pick(.experience)   // 0 never … 3 shares
        let priority = answers.pick(.priority)       // 0 safety … 2 growth
        let income = pictureIncome
        let emiTotal = planner.emis.filter { $0.monthsLeft > 0 }.reduce(0) { $0 + $1.amount }
        let emiShare = income > 0 ? emiTotal * 100 / income : 0

        let ageScore = years <= 30 ? 3 : years <= 40 ? 2 : years <= 50 ? 1 : 0
        let capacity = Double((3 - stability) + (2 - dependents) + horizon + ageScore + (emiShare < 20 ? 1 : 0)) / 12
        let tolerance = Double(experience + drop * 2 + priority) / 11
        let score = (2 * min(capacity, tolerance) + max(capacity, tolerance)) / 3
        var profile: RiskProfile = score < 0.3 ? .conservative : score < 0.45 ? .cautious : score < 0.62 ? .balanced : score < 0.8 ? .growth : .aggressive
        if horizon == 0 || drop == 0 { profile = min(profile, .cautious) }
        if horizon == 1 { profile = min(profile, .balanced) }

        // Equity no higher than about 110 minus your age.
        var longTerm = profile.mix
        let equityCap = min(85, max(25, 110 - years))
        if let equity = longTerm[.equity], equity > equityCap {
            longTerm[.equity] = equityCap
            longTerm[.debt, default: 0] += equity - equityCap
        }

        // --- Where this month's money goes, in order.
        var slices = reserved.filter { $0.amount > 0 }
        var left = free

        // 1. Costly debt first: nothing beats a guaranteed 30%+ saved. Known from card dues and loan rates (U10).
        let debtShare = [0, 25, 50][min(2, costlyDebtPick ?? answers.pick(.costlyDebt))]
        if debtShare > 0 && left > 0 {
            let amount = left * debtShare / 100
            slices.append(InvestSlice(id: "costly-debt", title: "Clear costly loans",
                                      detail: "Card dues and personal loans often cost 30%+ a year. Paying them off beats any investment.",
                                      symbol: "creditcard.fill", amount: amount, mix: [.loans: 100]))
            left -= amount
        }

        // 2. Emergency fund: months of real needs, more if income is shaky or people rely on you. What you have is
        // the emergency goal, or your balances when they're known (U9), else your answer.
        let needs = p.monthlyNeeds > 0 ? p.monthlyNeeds : max(monthlyNeeds, income / 2)
        let months = [6, 6, 9, 12][min(3, stability)] + [0, 2, 3][min(2, dependents)]
        let target = needs * months
        let cushion = [0.5, 2, 4.5, 8][min(3, answers.pick(.cushion))]
        let cash = p.cash.map { max(0, $0.amount) } ?? Int(Double(needs) * cushion)
        let have = max(emergencyGoal?.saved ?? 0, cash)
        let gap = max(0, target - have)
        if gap > 0 && left > 0 {
            // The thinner the cushion, the bigger its share, but investing still starts alongside it.
            let coveredMonths = needs > 0 ? Double(have) / Double(needs) : 0
            let share = coveredMonths < 1 ? 60 : coveredMonths < 3 ? 40 : 20
            let amount = min(left * share / 100, gap)
            let full = amount > 0 ? Int((Double(gap) / Double(amount)).rounded(.up)) : 0
            slices.append(InvestSlice(id: "emergency", title: "Emergency fund",
                                      detail: "\(inr(have)) of \(inr(target)) (\(months) months of needs) · full in " + (full > 24 ? "about \(full / 12) years" : "about \(full) month\(full == 1 ? "" : "s")"),
                                      symbol: "umbrella.fill", amount: amount, mix: [.cash: 100]))
            left -= amount
        }

        // 3. Goals with a date, by how soon they're due or in your own order (`rankedGoals`).
        var shortfall = 0
        var undated: [String] = []
        let emergencyID = emergencyGoal?.id
        for goal in rankedGoals where goal.progress < 1 && goal.id != emergencyID {
            guard let schedule = goalSchedule(goal) else { undated.append(goal.name); continue }
            var people = 1
            if let groupID = goal.groupID {
                people = goal.members.isEmpty ? (groups[groupID]?.members.count ?? 1) : goal.members.count
            }
            let need = schedule.perMonth / max(1, people)
            let amount = min(need, left)
            shortfall += need - amount
            guard amount > 0 else { continue }
            let mix: [AssetClass: Int]
            let when: String
            switch schedule.months {
            case ...12:
                mix = [.cash: 100]
                when = "Due within a year, so kept safe"
            case 13...36:
                mix = [.debt: 100]
                when = "1 to 3 years away: steady fixed income"
            case 37...60:
                let equity = min(longTerm[.equity] ?? 0, profile.midTermEquity)
                mix = [.equity: equity, .debt: 100 - equity]
                when = "3 to 5 years away: mostly steady, some growth"
            default:
                mix = longTerm
                when = "5+ years away: your long-term mix"
            }
            slices.append(InvestSlice(id: "goal-\(goal.id)", title: goal.name,
                                      detail: "By \(Planner.monthYear(schedule.date)) · \(when)" + (people > 1 ? " · your share" : ""),
                                      symbol: "target", amount: amount, mix: mix))
            left -= amount
        }

        // 4. Everything else grows for the long term, pointed at whatever your holdings are short of.
        let steered = steeredMix(longTerm, adding: left)
        if left > 0 {
            slices.append(InvestSlice(id: "long-term", title: "Long-term wealth",
                                      detail: steered == nil ? "Retirement and goals 5+ years out · your \(profile.name.lowercased()) mix"
                                          : "Retirement and goals 5+ years out · towards what your holdings are short of",
                                      symbol: "leaf.fill", amount: left, mix: steered ?? longTerm))
        }

        // --- Add it up by asset class, so the rupees match the total exactly.
        var totals: [AssetClass: Double] = [:]
        for slice in slices {
            for (asset, percent) in slice.mix { totals[asset, default: 0] += Double(slice.amount * percent) / 100 }
        }
        var byClass: [(asset: AssetClass, amount: Int)] = AssetClass.allCases.compactMap { asset in
            totals[asset].map { (asset: asset, amount: Int($0.rounded())) }
        }.filter { $0.amount > 0 }.sorted { $0.amount > $1.amount }
        let drift = monthly - byClass.reduce(0) { $0 + $1.amount }
        if drift != 0, !byClass.isEmpty { byClass[0].amount += drift }

        // --- Foundations.
        let health = answers.pick(.health)
        var checks = [
            InvestCheck(id: "emergency", title: gap == 0 ? "Emergency fund is full" : "Build your emergency fund",
                        detail: gap == 0 ? "\(inr(have)) covers \(months) months of needs."
                            : "\(inr(gap)) to go for \(months) months of needs. It's kept in cash, not invested.",
                        done: gap == 0),
            InvestCheck(id: "health", title: health == 3 ? "Get health insurance" : "Health cover in place",
                        detail: health == 3 ? "Before investing much, so a hospital bill doesn't force you to sell."
                            : health == 0 ? "Work cover ends when the job does. A small policy of your own helps." : "Keep it renewed every year.",
                        done: health != 3),
            InvestCheck(id: "debt", title: debtShare == 0 ? "No costly debt" : "Clear costly debt",
                        detail: debtShare == 0 ? "Nothing expensive holding you back." : "\(debtShare)% of what you save goes here until it's gone.",
                        done: debtShare == 0),
        ]
        if dependents > 0 {
            checks.append(InvestCheck(id: "life", title: "Life cover for your family",
                                      detail: "People rely on your income. Term cover of about 10 times your yearly income protects them.",
                                      done: false))
        }

        // --- What moved the mix.
        var factors: [InvestFactor] = []
        if let age {
            factors.append(InvestFactor(id: "age", label: "Age \(age)", push: age <= 35 ? .growth : age >= 50 ? .safety : .neutral))
        }
        factors.append(InvestFactor(id: "income", label: ["Very steady income", "Salaried", "Income varies", "Irregular income"][min(3, stability)],
                                    push: stability <= 1 ? .growth : .safety))
        if dependents > 0 { factors.append(InvestFactor(id: "deps", label: dependents == 1 ? "1–2 depend on you" : "3+ depend on you", push: .safety)) }
        if emiShare >= 20 { factors.append(InvestFactor(id: "emi", label: "EMIs \(emiShare)% of income", push: .safety)) }
        factors.append(InvestFactor(id: "drop", label: ["Sells in a fall", "Sells some in a fall", "Waits out a fall", "Buys in a fall"][min(3, drop)],
                                    push: drop >= 2 ? .growth : .safety))
        if let retire = planner.picture.retireAge, age != nil {
            factors.append(InvestFactor(id: "horizon", label: "Stopping work at \(retire)", push: horizon >= 2 ? .growth : .safety))
        } else {
            factors.append(InvestFactor(id: "horizon", label: ["Needs it within 3 yrs", "3–7 year horizon", "7–15 year horizon", "15+ year horizon"][min(3, horizon)],
                                        push: horizon >= 2 ? .growth : .safety))
        }
        factors.append(InvestFactor(id: "exp", label: ["New to investing", "FDs and PPF so far", "Knows mutual funds", "Knows shares"][min(3, experience)],
                                    push: experience >= 2 ? .growth : .neutral))

        return InvestPlan(monthly: monthly, source: source, profile: profile, longTermMix: longTerm, slices: slices,
                          byClass: byClass, shortfall: shortfall, undated: undated, checks: checks, factors: factors,
                          emergencyTarget: target, emergencyHave: have, invested: p.investing?.amount,
                          held: p.heldByClass, steered: steered != nil)
    }
}
