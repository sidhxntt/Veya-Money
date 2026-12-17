import SwiftUI

// MARK: - The money plan catalogue

/// The kinds of money plan you can pick. Each ends up as a `MoneyPlan` (buckets the rest of the app
/// already understands) plus a few settings of its own in `PlanStyleSettings`.
enum PlanStyle: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case percent, zeroBased, envelopes, saveFirst, noBudget, kakeibo, sinkingFunds, debtPayoff, unevenIncome, shared

    var id: String { rawValue }

    var name: String {
        switch self {
        case .percent: return "Split by percent"
        case .zeroBased: return "Every rupee a job"
        case .envelopes: return "Envelopes"
        case .saveFirst: return "Save first"
        case .noBudget: return "No-budget budget"
        case .kakeibo: return "Kakeibo"
        case .sinkingFunds: return "Sinking funds"
        case .debtPayoff: return "Debt payoff"
        case .unevenIncome: return "Uneven income"
        case .shared: return "Yours, mine, ours"
        }
    }

    var tagline: String {
        switch self {
        case .percent: return "50/30/20 and 10 more ready-made splits"
        case .zeroBased: return "Give all your income a job until ₹0 is left"
        case .envelopes: return "A fixed amount per category. Empty means stop"
        case .saveFirst: return "Savings go out on payday. Live on the rest"
        case .noBudget: return "Save one amount, spend the rest freely"
        case .kakeibo: return "Four pillars and a monthly reflection"
        case .sinkingFunds: return "Put a little aside for yearly costs"
        case .debtPayoff: return "Clear your loans, snowball or avalanche"
        case .unevenIncome: return "Plan on your leanest month, keep a buffer"
        case .shared: return "A shared pot for joint costs, plus your own"
        }
    }

    /// Who it suits, in a few words.
    var suits: String {
        switch self {
        case .percent: return "Most people"
        case .zeroBased: return "Detail lovers"
        case .envelopes: return "Overspenders"
        case .saveFirst: return "Salaried savers"
        case .noBudget: return "Busy people"
        case .kakeibo: return "Mindful spenders"
        case .sinkingFunds: return "Surprise-bill haters"
        case .debtPayoff: return "Anyone with EMIs"
        case .unevenIncome: return "Freelancers"
        case .shared: return "Couples & flatmates"
        }
    }

    var symbol: String {
        switch self {
        case .percent: return "chart.pie.fill"
        case .zeroBased: return "equal.circle.fill"
        case .envelopes: return "envelope.fill"
        case .saveFirst: return "arrow.down.to.line"
        case .noBudget: return "leaf.fill"
        case .kakeibo: return "book.closed.fill"
        case .sinkingFunds: return "drop.fill"
        case .debtPayoff: return "flag.checkered"
        case .unevenIncome: return "waveform.path.ecg"
        case .shared: return "person.2.fill"
        }
    }

    var color: Color {
        switch self {
        case .percent: return Color(hex: 0xC8F169)
        case .zeroBased: return Color(hex: 0x6FA3FF)
        case .envelopes: return Color(hex: 0xFFB547)
        case .saveFirst: return Color(hex: 0x3DDC97)
        case .noBudget: return Color(hex: 0xA7F3D0)
        case .kakeibo: return Color(hex: 0xFF8A8A)
        case .sinkingFunds: return Color(hex: 0x38BDF8)
        case .debtPayoff: return Color(hex: 0xB9A1FF)
        case .unevenIncome: return Color(hex: 0xFB923C)
        case .shared: return Color(hex: 0xF9A8D4)
        }
    }
}

enum DebtMethod: String, Codable, CaseIterable, Hashable, Sendable {
    case snowball = "Snowball"
    case avalanche = "Avalanche"
}

enum KakeiboPillar: String, Codable, CaseIterable, Hashable, Sendable {
    case survival = "Survival"
    case optional = "Optional"
    case culture = "Culture"
    case extra = "Extra"

    var note: String {
        switch self {
        case .survival: return "Food at home, bills, getting around, health"
        case .optional: return "Eating out, shopping, treats"
        case .culture: return "Books, films, courses, gigs"
        case .extra: return "Gifts, repairs, one-offs"
        }
    }

    var color: Color {
        switch self {
        case .survival: return Knead.kind(0)
        case .optional: return Knead.kind(1)
        case .culture: return Knead.kind(1).opacity(0.7)
        case .extra: return Knead.kind(1).opacity(0.45)
        }
    }
}

enum EnvelopeEmpty: String, Codable, CaseIterable, Hashable, Sendable {
    case stop = "Stop me"
    case borrow = "Borrow from another"
}

enum EnvelopeLeftover: String, Codable, CaseIterable, Hashable, Sendable {
    case rollOver = "Roll it over"
    case toSavings = "Move it to savings"
}

/// A yearly cost saved for a little each month.
struct SinkingFund: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var symbol: String
    var amount: Int
    /// Month it's due, 1–12.
    var month: Int
    var on = false
    /// What's been put aside so far. Paying the bill it's tied to draws on it (PlanFollowThrough.swift).
    var saved: Int? = nil
    /// The bill it saves for (`Bill.id`), or "sub:<id>" for a yearly subscription.
    var billID: String? = nil
    /// The month this month's amount was put aside, "2026-12", so it goes in once.
    var setAsideIn: String? = nil
}

/// What each kind of plan remembers. Kept per kind, so switching plans and back keeps your answers.
struct PlanStyleSettings: Codable, Hashable, Sendable {
    // Every rupee a job
    var assigned: [Category: Int] = [:]
    var assignedSavings = 0
    // Envelopes
    var envelopes: [Category: Int] = [:]
    var whenEmpty: EnvelopeEmpty = .stop
    var leftover: EnvelopeLeftover = .rollOver
    // Save first
    var saveFirstPercent = 20
    var saveFirstGoals: [String] = []
    // No-budget budget
    var freeSave = 0
    var clearBudgets = false
    // Kakeibo
    var kakeiboSave = 0
    var pillars: [Category: KakeiboPillar] = [:]
    var reflectionDay = 30
    // Sinking funds
    var funds: [SinkingFund] = []
    // Debt payoff
    var debtMethod: DebtMethod = .snowball
    var debtExtra = 2_000
    /// Yearly interest per EMI, by EMI id.
    var rates: [String: Double] = [:]
    // Uneven income
    var baseIncome = 0
    var bufferMonths = 2
    var makeBufferGoal = true
    // Yours, mine, ours
    /// Sharing with a whole group (and some of its members), or with people picked one by one.
    var shareWithGroup = true
    var sharedGroupID: String? = nil
    /// Everyone in on the pot, you ("me") included.
    var sharedPeople: Set<String> = []
    var sharedCategories: Set<Category> = [.bills, .groceries]
    var potTotal = 0
    var myPotPercent = 50
    var personalSave = 20
}

extension Planner {
    /// Kakeibo's usual home for each category.
    static func defaultPillar(_ category: Category) -> KakeiboPillar {
        switch category {
        case .groceries, .bills, .health, .fuel, .travel: return .survival
        case .food, .drinks, .shopping: return .optional
        case .fun: return .culture
        case .gifts, .stay, .other: return .extra
        }
    }

    /// Yearly costs people in India often get caught out by.
    static let fundIdeas: [SinkingFund] = [
        SinkingFund(id: "sf-festive", name: "Diwali & festivals", symbol: "sparkles", amount: 20_000, month: 10),
        SinkingFund(id: "sf-health", name: "Health insurance", symbol: "cross.case.fill", amount: 18_000, month: 3),
        SinkingFund(id: "sf-vehicle", name: "Vehicle insurance & service", symbol: "car.fill", amount: 12_000, month: 6),
        SinkingFund(id: "sf-gifts", name: "Birthdays & weddings", symbol: "gift.fill", amount: 15_000, month: 12),
        SinkingFund(id: "sf-trip", name: "Yearly trip", symbol: "airplane", amount: 40_000, month: 5),
        SinkingFund(id: "sf-subs", name: "Yearly subscriptions", symbol: "play.rectangle.fill", amount: 6_000, month: 1),
        SinkingFund(id: "sf-gadgets", name: "Phone & gadget repairs", symbol: "iphone", amount: 10_000, month: 8),
        SinkingFund(id: "sf-tax", name: "Advance tax", symbol: "building.columns.fill", amount: 25_000, month: 3),
    ]

    static let monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
}

// MARK: - Plan maths for each kind

extension AppStore {
    var planStyle: PlanStyle? { plan == nil ? nil : planner.style }

    /// Months from now until a month comes round again (this month counts as 12 away once it's passed today).
    var currentMonthNumber: Int { Calendar(identifier: .gregorian).component(.month, from: todayDate) }

    func monthsUntil(_ month: Int) -> Int {
        let gap = (month - currentMonthNumber + 12) % 12
        return gap == 0 ? 12 : gap
    }

    /// What's still needed (the amount less what's put aside), over the months left.
    func fundPerMonth(_ fund: SinkingFund) -> Int {
        Int((Double(fundStillNeeded(fund)) / Double(monthsUntil(fund.month))).rounded(.up))
    }

    /// Turns rupee amounts into whole percents of income that add up to exactly 100.
    func buckets(fromAmounts parts: [(id: String, name: String, amount: Int, savings: Bool)]) -> [PlanBucket] {
        let base = max(1, parts.reduce(0) { $0 + max(0, $1.amount) })
        let exact = parts.map { Double(max(0, $0.amount)) * 100 / Double(base) }
        var percents = exact.map { Int($0) }
        var left = 100 - percents.reduce(0, +)
        let order = exact.indices.sorted { (exact[$0] - Double(percents[$0])) > (exact[$1] - Double(percents[$1])) }
        var index = 0
        while left > 0 && !order.isEmpty {
            percents[order[index % order.count]] += 1
            left -= 1
            index += 1
        }
        return parts.enumerated().map { offset, part in
            PlanBucket(id: part.id, name: part.name, percent: percents[offset], isSavings: part.savings)
        }
    }

    /// Money in for each earlier logged month and this one, newest first, skipping empty months.
    var incomeHistory: [(monthsAgo: Int, amount: Int)] {
        let months = ([0] + pastLoggedMonths.filter { $0 > 0 && $0 <= 6 }).sorted()
        return months.map { (monthsAgo: $0, amount: moneyIn(monthsAgo: $0)) }.filter { $0.amount > 0 }
    }

    /// The leanest month of money in, or your planned income if nothing's logged yet.
    var leanIncome: Int { incomeHistory.map { $0.amount }.min() ?? monthlyIncome }

    /// EMIs in the order a payoff method would clear them.
    func debtOrder(_ method: DebtMethod, rates: [String: Double]) -> [EMI] {
        let open = planner.emis.filter { $0.monthsLeft > 0 }
        switch method {
        case .snowball: return open.sorted { $0.leftToPay < $1.leftToPay }
        case .avalanche: return open.sorted { (rates[$0.id] ?? 0) > (rates[$1.id] ?? 0) }
        }
    }

    /// Months until every EMI is paid off, with an extra amount each month going to the first in line
    /// and each cleared EMI's payment rolling on to the next. Interest isn't modelled.
    func monthsToDebtFree(extra: Int, method: DebtMethod, rates: [String: Double]) -> Int {
        var balances = debtOrder(method, rates: rates).map { (amount: $0.amount, left: $0.leftToPay) }
        guard !balances.isEmpty else { return 0 }
        var months = 0
        while balances.contains(where: { $0.left > 0 }) && months < 600 {
            months += 1
            var spare = extra
            for index in balances.indices where balances[index].left > 0 {
                let pay = min(balances[index].amount, balances[index].left)
                balances[index].left -= pay
                spare += balances[index].amount - pay
            }
            for index in balances.indices where balances[index].left > 0 && spare > 0 {
                let pay = min(spare, balances[index].left)
                balances[index].left -= pay
                spare -= pay
            }
            // Cleared EMIs free up their payment from next month.
            for index in balances.indices where balances[index].left == 0 && balances[index].amount > 0 {
                balances[index].amount = 0
            }
        }
        return months
    }

    func monthYear(monthsFromNow months: Int) -> String {
        let date = Calendar(identifier: .gregorian).date(byAdding: .month, value: months, to: todayDate) ?? todayDate
        return Planner.monthYear(date)
    }

    /// Average your share of a group's spending in a category set comes to, in a month.
    func groupMonthlySpend(_ groupID: String, in categories: Set<Category>) -> Int {
        let rows = groupExpenses.filter { $0.groupID == groupID && categories.contains($0.category) && $0.monthsAgo <= 3 }
        let months = max(1, Set(rows.map(\.monthsAgo)).count)
        return rows.reduce(0) { $0 + $1.amount } / months
    }

    /// One line for the plan you're on: what it says right now.
    var planStyleSummary: (headline: String, detail: String)? {
        guard let plan else { return nil }
        let s = planner.styleSettings
        let income = monthlyIncome
        switch planner.style {
        case .percent:
            return ("\(plan.name) of \(inr(income))", plan.buckets.map { "\($0.name) \($0.percent)%" }.joined(separator: " · "))
        case .zeroBased:
            let given = s.assigned.values.reduce(0, +) + s.assignedSavings
            let left = income - given
            return (left == 0 ? "Every rupee has a job" : left > 0 ? "\(inr(left)) still to give a job" : "\(inr(-left)) over your income",
                    "\(s.assigned.filter { $0.value > 0 }.count) categories · \(inr(s.assignedSavings)) to savings")
        case .envelopes:
            let spend = categorySpend
            let low = s.envelopes.filter { $0.value > 0 && (spend[$0.key] ?? 0) * 100 >= $0.value * 80 }.count
            let empty = s.envelopes.filter { $0.value > 0 && (spend[$0.key] ?? 0) >= $0.value }.count
            return ("\(s.envelopes.count) envelopes · \(inr(s.envelopes.values.reduce(0, +)))",
                    empty > 0 ? "\(empty) empty, \(low - empty) running low" : low > 0 ? "\(low) running low" : "All envelopes have money left")
        case .saveFirst:
            let amount = income * s.saveFirstPercent / 100
            let payday = planner.incomes.first { $0.frequency == .monthly }.map { "the \(Planner.ordinalDay($0.day))" } ?? "payday"
            return ("\(inr(amount)) saved first on \(payday)", "Live on \(inr(income - amount)) · \(s.saveFirstPercent)% of income")
        case .noBudget:
            return ("Save \(inr(s.freeSave)), spend the rest", "\(inr(max(0, income - s.freeSave))) free to spend, no categories")
        case .kakeibo:
            return ("Saving \(inr(s.kakeiboSave)) this month", "Reflection on \(min(s.reflectionDay, daysInMonth(ago: 0))) \(monthShort) · 4 pillars")
        case .sinkingFunds:
            let on = s.funds.filter(\.on)
            return ("\(inr(on.reduce(0) { $0 + fundPerMonth($1) })) a month into \(on.count) fund\(on.count == 1 ? "" : "s")",
                    on.prefix(2).map(\.name).joined(separator: ", ") + (on.count > 2 ? " and more" : ""))
        case .debtPayoff:
            let months = monthsToDebtFree(extra: s.debtExtra, method: s.debtMethod, rates: s.rates)
            return (months == 0 ? "No EMIs left" : "Debt-free by \(monthYear(monthsFromNow: months))",
                    "\(s.debtMethod.rawValue) · \(inr(s.debtExtra)) extra a month")
        case .unevenIncome:
            return ("Planning on \(inr(s.baseIncome)) a month", "Buffer of \(s.bufferMonths) month\(s.bufferMonths == 1 ? "" : "s") · \(inr(s.baseIncome * s.bufferMonths))")
        case .shared:
            return ("\(inr(s.potTotal * s.myPotPercent / 100)) into \(potName(s))", "Then \(s.personalSave)% of your own money saved")
        }
    }

    /// "Flat 302's pot", or "the pot with Rahul and Priya".
    func potName(_ s: PlanStyleSettings) -> String {
        if s.shareWithGroup, let group = s.sharedGroupID.flatMap({ groups[$0] }) { return "\(group.name)'s pot" }
        let others = s.sharedPeople.filter { $0 != "me" }.map { name($0) }.sorted()
        switch others.count {
        case 0: return "the shared pot"
        case 1: return "the pot with \(others[0])"
        case 2: return "the pot with \(others[0]) and \(others[1])"
        default: return "the pot with \(others[0]) and \(others.count - 1) others"
        }
    }

    /// Saves a plan of any kind.
    func savePlan(_ plan: MoneyPlan, style: PlanStyle, settings: PlanStyleSettings) {
        planner.style = style
        planner.styleSettings = settings
        savePlan(plan)
    }
}
