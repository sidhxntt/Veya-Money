import SwiftUI

// Grow: the next step after saving, built from what you really spend, keep and plan for. General guidance by time
// and by type of money only. Nothing here scores risk, splits money across kinds of asset, projects growth, steers
// new money, names a product or considers tax (`HANDOFF-GROW.md`).

// MARK: - How a goal's money should be kept

/// How a goal's money should be kept, by when it's needed. By time alone: no percentages, no products.
enum GrowBand: Int, CaseIterable, Hashable, Sendable {
    case safe, mixed, growth

    /// Whole months away at which a goal stops being "safe": three years.
    static let mixedFromMonths = 36
    /// Whole months away at which a goal has "room to grow": seven years.
    static let growthFromMonths = 84

    init(monthsAway: Int) {
        self = monthsAway < Self.mixedFromMonths ? .safe : monthsAway < Self.growthFromMonths ? .mixed : .growth
    }

    var label: String {
        switch self {
        case .safe: return "Keep it safe"
        case .mixed: return "Part safe, part growth"
        case .growth: return "Room to grow"
        }
    }

    var note: String {
        switch self {
        case .safe: return "You'll need this within three years, so it should stay safe and easy to reach."
        case .mixed: return "A few years away. A mix works, moving to safe as the date gets close."
        case .growth: return "Long-term money has time to grow. Growth rises and falls along the way."
        }
    }

    var symbol: String {
        switch self {
        case .safe: return "lock.fill"
        case .mixed: return "circle.lefthalf.filled"
        case .growth: return "leaf.fill"
        }
    }
}

/// How even what you keep has been, month to month.
enum GrowSteadiness: Int, Hashable, Sendable {
    case steady, varies, uneven

    var label: String {
        switch self {
        case .steady: return "Steady"
        case .varies: return "Varies"
        case .uneven: return "Uneven"
        }
    }
}

// MARK: - Questions

/// One option of a question.
struct InvestOption: Hashable, Sendable {
    var label: String
    var detail: String? = nil
}

/// The questions kept with your account. Grow asks only `asked`, and only where your data can't tell. The others were
/// asked by the Invest tab it replaced: their cases stay so answers saved then still load, and nothing reads them.
enum InvestQuestion: String, Codable, CodingKeyRepresentable, CaseIterable, Identifiable, Hashable, Sendable {
    case income, dependents, cushion, costlyDebt, health, experience, drop, priority, horizon

    var id: String { rawValue }

    /// The ones Grow may ask. Term cover is asked too, and kept with the picture (`PictureAnswers.termCover`).
    static let asked: [InvestQuestion] = [.cushion, .costlyDebt, .health]

    var title: String {
        switch self {
        case .cushion: return "If your income stopped today, how long could your savings cover your costs?"
        case .costlyDebt: return "Do you carry any costly debt?"
        case .health: return "Do you have health insurance?"
        case .income, .dependents, .experience, .drop, .priority, .horizon: return ""
        }
    }

    var hint: String {
        switch self {
        case .cushion: return "Count savings you can get to within a few days."
        case .costlyDebt: return "Credit card bills you don't clear in full, personal loans, buy now pay later."
        case .health: return "One hospital stay without cover can undo years of saving."
        case .income, .dependents, .experience, .drop, .priority, .horizon: return ""
        }
    }

    var symbol: String {
        switch self {
        case .cushion: return "umbrella.fill"
        case .costlyDebt: return "creditcard.fill"
        case .health: return "cross.case.fill"
        case .income, .dependents, .experience, .drop, .priority, .horizon: return "questionmark"
        }
    }

    /// The choices, in the order their index is saved. Retired questions have none.
    var options: [InvestOption] {
        switch self {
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
        case .income, .dependents, .experience, .drop, .priority, .horizon: return []
        }
    }
}

/// Term life cover, asked alongside. Its pick is kept with the picture (`PictureAnswers.termCover`).
enum TermCover {
    static let title = "Do you have term life cover?"
    static let hint = "It pays the people who depend on your income if you're no longer there."
    static let symbol = "person.2.fill"
    static let options: [InvestOption] = [
        InvestOption(label: "Yes"),
        InvestOption(label: "No"),
        InvestOption(label: "No one depends on my income"),
    ]
}

/// Your answers, as the picked option's index for each question.
struct InvestAnswers: Codable, Hashable, Sendable {
    var picks: [InvestQuestion: Int] = [:]
    /// When the answers were last saved, to ask again after a year. Nil for answers from before it was kept.
    var answeredOn: Date? = nil
    /// The EMIs there were then, to ask again when a new one appears.
    var emisThen: [String]? = nil

    func pick(_ question: InvestQuestion) -> Int { picks[question] ?? 0 }
}

// MARK: - What the Grow screen shows

/// One of the three basics: in place, open, or waiting for an answer.
struct GrowBasic: Identifiable, Hashable, Sendable {
    enum Kind: String, Hashable, Sendable { case cushion, costlyDebt, cover }
    /// What its button does.
    enum Action: Hashable, Sendable { case none, answer, startEmergencyFund, openGoals, openPicture }

    let kind: Kind
    var title: String
    var detail: String
    /// True: in place. False: the next thing to sort out. Nil: needs an answer first.
    var inPlace: Bool?
    var action: Action
    /// It rests on the person's own answer, not on balances or loans the app knows: shown as "You said".
    var said = false

    var id: String { kind.rawValue }
}

/// A dated goal on the Grow screen: how its money should be kept, and whether it's on track.
struct GrowGoal: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var date: Date
    /// Whole months from this month to the goal's month.
    var monthsAway: Int
    var band: GrowBand
    /// What the date asks for each month (the goal screen's figure).
    var perMonth: Int
    /// Still to add this month to stay on track. 0: on track.
    var behindBy: Int
    /// People in on a group goal (1: your own). With more than one, `perMonth` is the whole group's.
    var people: Int = 1
    var shared: Bool { people > 1 }
    /// Your part of `perMonth`.
    var yourShare: Int { perMonth / max(1, people) }
}

/// What was kept in one earlier month: money in minus spending.
struct GrowMonth: Identifiable, Hashable, Sendable {
    let monthsAgo: Int
    var label: String
    var kept: Int

    var id: Int { monthsAgo }
}

struct GrowPlan: Sendable {
    var basics: [GrowBasic]
    /// What's really kept each month, on average. Nil until an earlier month is logged.
    var kept: Int?
    /// Months that average is taken over.
    var keptMonths: Int
    /// Each of the last full months, oldest first.
    var keptByMonth: [GrowMonth]
    /// Nil with fewer than three months.
    var steadiness: GrowSteadiness?
    /// What the money plan's savings buckets aim for. Nil without a plan.
    var planAims: Int?
    var goals: [GrowGoal]
    /// Goals without a date: they can't be placed yet.
    var undated: [String]
    /// What your dated goals ask of you each month, in all (your share of a group goal).
    var goalsNeed: Int
    /// Six months of costs.
    var emergencyTarget: Int
    /// What's set aside: the emergency goal or your balances. Nil when neither is known.
    var emergencyHave: Int?
    /// What you said you hold, by type. Shown as it was given: nothing is worked out from it.
    var holdings: [HoldingType: Holding]

    /// The first basic that isn't in place, if any: the headline of the screen.
    var openBasic: GrowBasic? { basics.first { $0.inPlace != true } }

    /// How much more a month the goals ask for than is kept. 0 when what's kept isn't known.
    var shortfall: Int {
        guard let kept else { return 0 }
        return max(0, goalsNeed - max(0, kept))
    }

    /// Whether any goal is far enough away to have room to grow.
    var hasLongGoal: Bool { goals.contains { $0.band == .growth } }
}

extension AppStore {
    var investAnswers: InvestAnswers? { planner.invest }

    func saveInvestAnswers(_ answers: InvestAnswers) {
        var answers = answers
        answers.answeredOn = Date()
        answers.emisThen = planner.emis.map(\.id)
        planner.invest = answers
    }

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
        let costlyLoans = p.loans.filter { ($0.rate ?? 0) >= GrowMath.costlyRate }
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

    /// The answers the picture fills in, for you to confirm.
    var pictureInvestPicks: [InvestQuestion: Int] {
        var out: [InvestQuestion: Int] = [:]
        if let cushion = cushionPick { out[.cushion] = cushion }
        if let debt = costlyDebtPick { out[.costlyDebt] = debt }
        return out
    }

    // MARK: What you keep

    /// What was kept in each of the last six earlier months that had money come in, oldest first: money in minus
    /// spending, with rows waiting in review counted as spent.
    var keptByMonth: [GrowMonth] {
        let months: [Int] = pastLoggedMonths.filter { $0 <= 6 }.sorted(by: >)
        return months.compactMap { ago -> GrowMonth? in
            let income = moneyIn(monthsAgo: ago)
            guard income > 0 else { return nil }
            let waiting = txns.filter { $0.monthsAgo == ago && isWaitingSpend($0) }.reduce(0) { $0 + $1.total }
            return GrowMonth(monthsAgo: ago, label: shortMonthName(ago: ago), kept: income - monthTotal(ago: ago) - waiting)
        }
    }

    // MARK: The basics

    private func cushionBasic(covered: Double?, have: Int?, said: Int?, cushionTarget: Int) -> GrowBasic {
        guard let covered else {
            // Money is set aside, but a month's costs aren't known yet, so it can't be counted in months.
            if let have, have > 0 {
                return GrowBasic(kind: .cushion, title: "\(inr(have)) set aside",
                                 detail: "Once a month of spending is logged, or you pick a money plan, this shows how many months of costs it covers.",
                                 inPlace: nil, action: .none)
            }
            return GrowBasic(kind: .cushion, title: "How many months of costs do you have set aside?",
                             detail: "About six months of costs, kept safe and easy to reach, is the first basic.",
                             inPlace: nil, action: .answer)
        }
        let saidText = ["less than a month", "one to three months", "three to six months", "more than six months"][min(3, max(0, said ?? 0))]
        let covers: String = have.map { "\(inr($0)) set aside covers \(GrowMath.monthsText(covered)) of your essential costs." }
            ?? "You said your savings cover \(saidText) of your costs."
        if covered >= Double(GrowMath.cushionMonths) {
            return GrowBasic(kind: .cushion, title: "About six months of costs set aside", detail: covers, inPlace: true, action: .none,
                             said: have == nil)
        }
        // "Essential": fixed costs and everyday needs, not everything you spend, so it's less than the two costs in
        // your financial picture added up.
        let goal: String = cushionTarget > 0 ? " Six months of essentials is \(inr(cushionTarget))." : ""
        return GrowBasic(kind: .cushion, title: "Set aside six months of costs first", detail: covers + goal, inPlace: false,
                         action: emergencyFund == nil && cushionTarget > 0 ? .startEmergencyFund : .openGoals, said: have == nil)
    }

    private func costlyBasic(_ p: FinancialPicture, answer: Int?) -> GrowBasic {
        let rate = Int(GrowMath.costlyRate)
        let costlyLoans = p.loans.filter { ($0.rate ?? 0) >= GrowMath.costlyRate }
        if p.cardCarried || !costlyLoans.isEmpty {
            var parts: [String] = []
            if p.cardCarried {
                let carried = p.cardDebt?.amount ?? 0
                parts.append(carried > 0 ? "Card dues of \(inr(carried)) are being carried and charged interest."
                             : "Card dues are being carried and charged interest.")
            }
            if !costlyLoans.isEmpty {
                let left = costlyLoans.reduce(0) { $0 + $1.outstanding.amount }
                parts.append(costlyLoans.count == 1 ? "\(costlyLoans[0].name) charges \(rate)% a year or more, with \(inr(left)) left to pay."
                             : "\(costlyLoans.count) loans charge \(rate)% a year or more, with \(inr(left)) left to pay.")
            }
            parts.append("Clearing costly interest comes before growing money.")
            return GrowBasic(kind: .costlyDebt, title: "Clear costly interest first", detail: parts.joined(separator: " "),
                             inPlace: false, action: .openPicture)
        }
        if costlyDebtPick == 0 {
            return GrowBasic(kind: .costlyDebt, title: "No costly interest",
                             detail: "No card dues are carried, and no loan charges \(rate)% a year or more.", inPlace: true, action: .none)
        }
        guard let answer else {
            return GrowBasic(kind: .costlyDebt, title: "Is a card or loan charging you costly interest?",
                             detail: "Card bills you don't clear in full, personal loans and pay-later dues usually cost the most.",
                             inPlace: nil, action: .answer)
        }
        if answer == 0 {
            return GrowBasic(kind: .costlyDebt, title: "No costly interest", detail: "You said you carry no costly debt.",
                             inPlace: true, action: .none, said: true)
        }
        return GrowBasic(kind: .costlyDebt, title: "Clear costly interest first",
                         detail: "You said you carry costly debt. Clearing it comes before growing money. Add each loan's rate to your financial picture to see it here.",
                         inPlace: false, action: .openPicture, said: true)
    }

    private func coverBasic(health: Int?, term: Int?, premiumsSeen: Bool) -> GrowBasic {
        guard let health, let term else {
            return GrowBasic(kind: .cover, title: "Do you have health and term cover?",
                             detail: premiumsSeen ? "Insurance premiums show up in your SMS. Say what they cover."
                                 : "Two quick questions. Cover keeps one bad month from undoing years of saving.",
                             inPlace: nil, action: .answer)
        }
        let noHealth = health == 3
        let noTerm = term == 1
        if !noHealth && !noTerm {
            var detail: String = term == 0 ? "You have health cover and term cover." : "You have health cover, and no one depends on your income."
            if health == 0 { detail += " Cover through work ends when the job does." }
            return GrowBasic(kind: .cover, title: "Cover in place", detail: detail, inPlace: true, action: .none, said: true)
        }
        var parts: [String] = []
        if noHealth { parts.append("There's no health cover yet. One hospital stay without it can undo years of saving.") }
        if noTerm { parts.append("People depend on your income, and there's no term cover yet.") }
        let title: String = noHealth && noTerm ? "Health and term cover are missing" : noHealth ? "Health cover is missing" : "Term cover is missing"
        return GrowBasic(kind: .cover, title: title, detail: parts.joined(separator: " "), inPlace: false, action: .answer, said: true)
    }

    // MARK: The whole screen

    /// Everything the Grow screen shows. It always has something to show: with no answers, no age, no money plan and
    /// no holdings, the basics ask and the rest says what's missing.
    var growPlan: GrowPlan {
        let p = picture
        let answers = planner.invest

        // --- The basics. Six months of costs: the emergency goal or your balances, else your answer.
        let needs: Int = p.monthlyNeeds > 0 ? p.monthlyNeeds : monthlyNeeds
        let cushionTarget: Int = needs * GrowMath.cushionMonths
        let goalSaved: Int? = emergencyFund?.saved
        let cash: Int? = p.cash.map { max(0, $0.amount) }
        let have: Int? = goalSaved == nil && cash == nil ? nil : max(goalSaved ?? 0, cash ?? 0)
        let said: Int? = answers?.picks[.cushion]
        var fromData: Double? = nil
        if let have, needs > 0 { fromData = Double(have) / Double(needs) }
        // Your own answer counts where balances can't tell: the emergency goal may not hold all of it.
        var fromSaid: Double? = nil
        if let said, cash == nil || fromData == nil { fromSaid = [0.5, 2, 4.5, 8][min(3, max(0, said))] }
        let saidWins: Bool = fromSaid != nil && (fromData == nil || (fromSaid ?? 0) > (fromData ?? 0))
        let covered: Double? = saidWins ? fromSaid : fromData
        let basics: [GrowBasic] = [
            cushionBasic(covered: covered, have: saidWins ? nil : have, said: said, cushionTarget: cushionTarget),
            costlyBasic(p, answer: answers?.picks[.costlyDebt]),
            coverBasic(health: answers?.picks[.health], term: planner.picture.termCover, premiumsSeen: p.premiumsSeen),
        ]

        // --- What you keep.
        let series = keptByMonth
        let aims: Int? = plan.map { plan in plan.buckets.filter(\.isSavings).reduce(0) { $0 + self.target($1) } }

        // --- Goals, by when the money is needed. Nothing is split between them.
        var growGoals: [GrowGoal] = []
        var undated: [String] = []
        var goalsNeed = 0
        let emergencyID = emergencyFund?.id
        for goal in rankedGoals where goal.saved < goal.target && goal.id != emergencyID {
            guard let schedule = goalSchedule(goal) else { undated.append(goal.name); continue }
            var people = 1
            if let groupID = goal.groupID {
                people = goal.members.isEmpty ? (groups[groupID]?.members.count ?? 1) : goal.members.count
            }
            goalsNeed += schedule.perMonth / max(1, people)
            let away = max(0, schedule.months - 1)
            growGoals.append(GrowGoal(id: goal.id, name: goal.name, date: schedule.date, monthsAway: away,
                                      band: GrowBand(monthsAway: away), perMonth: schedule.perMonth,
                                      behindBy: max(0, schedule.perMonth - schedule.thisMonth), people: max(1, people)))
        }

        return GrowPlan(basics: basics, kept: p.saving?.amount, keptMonths: pastLoggedMonths.filter { $0 <= 3 }.count, keptByMonth: series,
                        steadiness: GrowMath.steadiness(series.map(\.kept)), planAims: aims, goals: growGoals, undated: undated,
                        goalsNeed: goalsNeed, emergencyTarget: cushionTarget, emergencyHave: have, holdings: p.holdings)
    }

    /// Starts an emergency fund goal at six months of costs, marked as the emergency fund.
    func startEmergencyFund() {
        let target = growPlan.emergencyTarget
        guard target > 0, emergencyFund == nil else {
            push(.goals)
            return
        }
        let id = nextID("go")
        var goal = Goal(id: id, name: "Emergency fund", target: target, saved: 0, groupID: nil, contributions: [])
        goal.isEmergency = true
        goals.append(goal)
        showToast("Emergency fund goal created")
    }
}
