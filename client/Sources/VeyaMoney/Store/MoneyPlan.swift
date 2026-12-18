import SwiftUI

// MARK: - Money plan models

/// How often an income arrives.
enum IncomeFrequency: String, Codable, CaseIterable, Hashable, Sendable {
    case monthly = "Monthly"
    case weekly = "Weekly"
    case fortnightly = "Every two weeks"
    case quarterly = "Every quarter"
    case yearly = "Once a year"
    case once = "Just this month"

    /// Quarterly and yearly money lands in some months only (a bonus, a dividend): it's asked which.
    var landsInSomeMonths: Bool { self == .quarterly || self == .yearly }
}

/// Money coming in: salary, freelance, rent received.
struct Income: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var amount: Int
    /// Day of the month it usually lands.
    var day: Int
    var frequency: IncomeFrequency = .monthly
    /// The sender in the bank SMS, once confirmed. Later credits from them log themselves.
    var sender: String? = nil
    var receivedThisMonth = false
    /// For quarterly and yearly income: the month it lands in, 1 to 12 (a quarterly one also lands every third
    /// month after it). Nil for the rest.
    var month: Int? = nil

    /// What it adds up to this month.
    var monthlyAmount: Int { amount(inMonth: Calendar.india.component(.month, from: Date())) }

    /// What it adds up to in a calendar month (1 to 12). Quarterly and yearly money counts only in the months it
    /// lands in, not spread over the year.
    func amount(inMonth calendarMonth: Int) -> Int {
        switch frequency {
        case .monthly, .once: return amount
        case .weekly: return amount * 52 / 12
        case .fortnightly: return amount * 26 / 12
        case .quarterly: return lands(inMonth: calendarMonth) ? amount : 0
        case .yearly: return lands(inMonth: calendarMonth) ? amount : 0
        }
    }

    /// Whether it comes in that calendar month.
    func lands(inMonth calendarMonth: Int) -> Bool {
        switch frequency {
        case .quarterly: return ((calendarMonth - (month ?? calendarMonth)) % 3 + 3) % 3 == 0
        case .yearly: return calendarMonth == (month ?? calendarMonth)
        default: return true
        }
    }

    /// "Every quarter from Mar", "Once a year in Oct", "Monthly".
    var cadence: String {
        guard frequency.landsInSomeMonths, let month, (1...12).contains(month) else { return frequency.rawValue }
        let name = Planner.monthNames[month - 1]
        return frequency == .quarterly ? "Every quarter from \(name)" : "Once a year in \(name)"
    }
}

/// A credit from a bank SMS that might be income, waiting for a yes or no in review.
struct IncomeCredit: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var sender: String
    var amount: Int
    var day: Int
    var source: String
}

/// One part of the money plan, like Needs, Wants or Savings.
struct PlanBucket: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var percent: Int
    /// Savings buckets fill up instead of being spent, and stay out of safe to spend.
    var isSavings = false
}

/// How income is shared out: the buckets and which category goes where.
struct MoneyPlan: Codable, Hashable, Sendable {
    var name: String
    var buckets: [PlanBucket]
    var mapping: [Category: String]
}

/// A loan paid back in fixed monthly amounts.
struct EMI: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var amount: Int
    var day: Int
    var monthsLeft: Int
    var paidThisMonth = false
    /// Skipped for this month only (a payment holiday): it stops counting as due. Cleared when the month changes.
    var skipped: Bool? = nil
    /// The loan account's digits, learnt from the first EMI SMS that paid it: later ones go to it by them, whatever
    /// the amount (a floating rate).
    var loanDigits: String? = nil

    /// Roughly what's still to pay (EMIs left × amount; interest isn't split out).
    var leftToPay: Int { amount * monthsLeft }
}

/// Money put aside this month: a goal top-up or an investment bill.
struct SavingsEntry: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var amount: Int
    var day: Int
    var goalID: String? = nil
}

/// A ready-made split to start from.
struct SplitPreset: Identifiable, Hashable, Sendable {
    let name: String
    let parts: [Int]
    let note: String
    /// Bucket names, for splits that aren't needs / wants / savings. Empty uses the usual names.
    var names: [String] = []
    /// Which of those buckets are savings.
    var savings: [Int] = []
    var id: String { name }
}

/// Everything the Goals & plans tab adds on top of the original store.
struct PlannerState: Sendable {
    var incomes: [Income] = []
    var pendingIncome: [IncomeCredit] = []
    var plan: MoneyPlan? = nil
    var emis: [EMI] = []
    var savings: [SavingsEntry] = []
    /// A payment moved to another bucket by hand: transaction ID → bucket ID.
    var overrides: [String: String] = [:]
    /// When each goal should be reached.
    var goalDates: [String: Date] = [:]
    /// Bills that are investments (a SIP): paying them counts as saving.
    var investmentBills: Set<String> = []
    /// Which kind of money plan you picked from the catalogue, and its answers.
    var style: PlanStyle = .percent
    var styleSettings = PlanStyleSettings()
    /// Answers to Grow's questions about the basics (and older Invest answers). Nil until something's answered.
    var invest: InvestAnswers? = nil
    /// What you told the financial picture (Picture.swift): holdings, loan details, corrections.
    var picture = PictureAnswers()
    /// The day the money plan was first turned on. A plan started after the 1st has a partial first month.
    var planStarted: Date? = nil
    /// Goals are in your own order (dragged on the rank sheet), not soonest date first.
    var goalsRanked: Bool? = nil
    /// The month ("2026-12") the idle-cash note was last put away, so it says it at most once a month.
    var idleCashSeen: String? = nil
    /// What was done with last month's unspent money, this month (`PlanMath` month-end step).
    var monthEnd: MonthEndChoice? = nil
}

/// Last month's unspent money, dealt with once at the start of a month: rolled into this month's spending,
/// sent to a goal, or left.
struct MonthEndChoice: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Hashable, Sendable { case rollOver, goal, leave }
    /// The month it was decided in, "2026-12".
    var month: String
    var kind: Kind
    var amount: Int
}

/// Presets, default category buckets and colours for the money plan.
enum Planner {
    static let presets: [SplitPreset] = [
        SplitPreset(name: "50/30/20", parts: [50, 30, 20], note: "The classic split"),
        SplitPreset(name: "60/30/10", parts: [60, 30, 10], note: "When rent or EMIs are big"),
        SplitPreset(name: "70/20/10", parts: [70, 20, 10], note: "For a tight few months"),
        SplitPreset(name: "40/30/30", parts: [40, 30, 30], note: "Saving hard for something"),
        SplitPreset(name: "80/20", parts: [80, 20], note: "Just spend and save"),
        SplitPreset(name: "75/15/10", parts: [75, 15, 10], note: "First job, starting SIPs",
                    names: ["Living", "Investing", "Savings"], savings: [1, 2]),
        SplitPreset(name: "40/30/20/10", parts: [40, 20, 10, 30], note: "Saving hard and giving back",
                    names: ["Needs", "Wants", "Giving", "Savings"], savings: [3]),
        SplitPreset(name: "60% solution", parts: [60, 10, 10, 10, 10], note: "Committed costs, then four pots",
                    names: ["Committed", "Fun", "Retirement", "Long-term", "Short-term"], savings: [2, 3, 4]),
        SplitPreset(name: "Six jars", parts: [55, 10, 10, 5, 10, 10], note: "Six small pots for everything",
                    names: ["Needs", "Play", "Learning", "Giving", "Freedom", "Long-term"], savings: [4, 5]),
        SplitPreset(name: "Conscious spending", parts: [55, 25, 10, 10], note: "Basics covered, then spend guilt-free",
                    names: ["Fixed costs", "Guilt-free", "Investing", "Savings"], savings: [2, 3]),
        SplitPreset(name: "FIRE", parts: [35, 15, 50], note: "Half your income towards retiring early",
                    names: ["Needs", "Wants", "Savings"], savings: [2]),
    ]

    /// Categories that are usually needs. Everything else starts as a want.
    static let needs: Set<Category> = [.bills, .groceries, .fuel, .health, .travel]

    static func buckets(for preset: SplitPreset) -> [PlanBucket] {
        if !preset.names.isEmpty {
            return preset.parts.enumerated().map { index, percent in
                let name = index < preset.names.count ? preset.names[index] : "Bucket \(index + 1)"
                return PlanBucket(id: name.lowercased().replacingOccurrences(of: " ", with: "-"), name: name, percent: percent,
                                  isSavings: preset.savings.contains(index))
            }
        }
        if preset.parts.count == 2 {
            return [PlanBucket(id: "spending", name: "Spending", percent: preset.parts[0]),
                    PlanBucket(id: "savings", name: "Savings", percent: preset.parts[1], isSavings: true)]
        }
        return [PlanBucket(id: "needs", name: "Needs", percent: preset.parts[0]),
                PlanBucket(id: "wants", name: "Wants", percent: preset.parts[1]),
                PlanBucket(id: "savings", name: "Savings", percent: preset.parts[2], isSavings: true)]
    }

    /// Needs-type categories go to the first spending bucket, the rest to the second (or the first if there's one).
    static func defaultMapping(_ buckets: [PlanBucket]) -> [Category: String] {
        let spending = buckets.filter { !$0.isSavings }
        guard let first = spending.first ?? buckets.first else { return [:] }
        let second = spending.count > 1 ? spending[1] : first
        var out: [Category: String] = [:]
        for category in Category.allCases { out[category] = needs.contains(category) ? first.id : second.id }
        return out
    }

    /// The board's colours: savings is "later" (teal), a bucket that holds needs is plum, any other
    /// spending bucket is "wants" (cobalt). The dough, the buckets and every bar under them agree.
    static func color(for bucket: PlanBucket, in plan: MoneyPlan) -> Color {
        Knead.kind(kind(for: bucket, in: plan))
    }

    /// 0 needs, 1 wants, 2 later, as the board counts them.
    static func kind(for bucket: PlanBucket, in plan: MoneyPlan) -> Int {
        if bucket.isSavings { return 2 }
        if bucket.id == "needs" { return 0 }
        if bucket.id == "wants" { return 1 }
        let held = plan.mapping.filter { $0.value == bucket.id }.map(\.key)
        if held.isEmpty {
            // Nothing in it yet: the first spending bucket is needs, the rest wants.
            return plan.buckets.filter { !$0.isSavings }.first?.id == bucket.id ? 0 : 1
        }
        return held.filter { needs.contains($0) }.count * 2 >= held.count ? 0 : 1
    }

    /// "1st", "2nd", "23rd".
    static func ordinalDay(_ day: Int) -> String {
        let suffix: String
        switch day % 100 {
        case 11, 12, 13: suffix = "th"
        default:
            switch day % 10 {
            case 1: suffix = "st"
            case 2: suffix = "nd"
            case 3: suffix = "rd"
            default: suffix = "th"
            }
        }
        return "\(day)\(suffix)"
    }

    /// "Mar 2027".
    static func monthYear(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_IN")
        formatter.timeZone = IndiaTime.zone
        formatter.dateFormat = "MMM yyyy"
        return formatter.string(from: date)
    }
}

// MARK: - Plan maths

extension AppStore {
    var plan: MoneyPlan? { planner.plan }

    /// Days left in the month, today included.
    var daysLeft: Int { max(1, daysInMonth(ago: 0) - today + 1) }

    var monthlyIncome: Int { planner.incomes.reduce(0) { $0 + $1.monthlyAmount } }

    /// A bucket's target this month. In a plan's first month, when it started after the 1st, spending buckets
    /// are scaled to the days the plan covers: only what was logged since then is counted against them.
    func target(_ bucket: PlanBucket) -> Int {
        let full = monthlyIncome * bucket.percent / 100
        guard !bucket.isSavings else { return full }
        return PlanMath.scaled(full, by: planStartFraction)
    }

    func bucket(_ id: String) -> PlanBucket? { plan?.buckets.first { $0.id == id } }

    /// A category's colour in Goals & plans: its bucket's, the way the board colours its dough.
    func planColor(_ category: Category) -> Color {
        if let id = plan?.mapping[category], let bucket = bucket(id) { return color(of: bucket) }
        return Knead.kind(Planner.needs.contains(category) ? 0 : 1)
    }

    func color(of bucket: PlanBucket) -> Color {
        guard let plan else { return Theme.chartPalette[0] }
        return Planner.color(for: bucket, in: plan)
    }

    /// Which bucket a payment counts towards: a hand-picked one, or its category's.
    /// A part of a split payment goes by its own category, unless the whole payment was moved by hand.
    func bucketID(for txn: Txn, category: Category? = nil) -> String? {
        if let picked = planner.overrides[txn.id], bucket(picked) != nil { return picked }
        return plan?.mapping[category ?? txn.category]
    }

    /// Spending this month that lands in a bucket (your share only), from the same entries as every
    /// other spending total, so the buckets add up to what the Logger shows.
    func spent(in bucketID: String) -> Int {
        max(0, spendEntries(monthsAgo: 0).filter { self.bucketID(for: $0.txn, category: $0.category) == bucketID }.reduce(0) { $0 + $1.amount })
    }

    /// Goal top-ups and investment bills paid this month.
    var savedThisMonth: Int { planner.savings.reduce(0) { $0 + $1.amount } }

    /// How much of a bucket is used: spending in it, plus money saved for the first savings bucket.
    func used(_ bucket: PlanBucket) -> Int {
        let firstSavings = plan?.buckets.first { $0.isSavings }?.id
        return spent(in: bucket.id) + (bucket.id == firstSavings ? savedThisMonth : 0)
    }

    /// Where a bucket should be by today: its fixed costs as they fall due, and everyday spending spread evenly
    /// over the rest of the month, so rent on the 1st doesn't put the bucket far ahead (`PlanMath.expected`).
    func expectedByToday(_ bucket: PlanBucket) -> Int {
        let held = Set(categories(in: bucket.id))
        let paid = fixedByCategory(monthsAgo: 0).filter { held.contains($0.key) }.values.reduce(0, +)
        let due = upcomingFixed.filter { held.contains($0.category) }.reduce(0) { $0 + $1.amount }
        return PlanMath.expected(target: target(bucket), fixedPaid: paid, fixedDue: due, day: today, days: daysInMonth(ago: 0))
    }

    /// Categories a bucket holds, in the app's category order.
    func categories(in bucketID: String) -> [Category] {
        Category.allCases.filter { plan?.mapping[$0] == bucketID }
    }

    /// Day of the month a subscription renews, when it renews this month.
    func renewalDay(_ sub: Subscription) -> Int? {
        let parts = sub.renews.split(separator: " ")
        guard parts.count == 2, String(parts[1]) == monthShort else { return nil }
        return Int(parts[0])
    }

    /// Bills, EMIs and subscriptions still to come out this month, that count as spending. An overdue bill or EMI
    /// still counts until it's paid or skipped (so safe to spend doesn't go up the day after you miss it); a
    /// subscription whose day just passed counts for three more days unless its payment has come.
    var stillDue: Int {
        let bills = self.bills.filter { isOwed($0) && !$0.notSpending }.reduce(0) { $0 + $1.amount }
        let emis = planner.emis.filter(\.isOwed).reduce(0) { $0 + $1.amount }
        let subs = subscriptions.filter { (renewalDay($0) ?? 0) >= today || subscriptionAwaited($0) }.reduce(0) { $0 + subscriptionShare($1) }
        return bills + emis + subs
    }

    /// What's left to spend this month: the spending buckets' targets, minus what's spent, what's still due and
    /// payments still waiting in To review (they're money that's gone, decided or not).
    var safeToSpend: Int { max(0, spendingRoom) }

    /// The same before it stops at zero: below zero is how far over the plan the month is.
    var spendingRoom: Int {
        guard let plan else { return 0 }
        let spending = plan.buckets.filter { !$0.isSavings }
        let room = spending.reduce(0) { $0 + target($1) } - spending.reduce(0) { $0 + spent(in: $1.id) }
        return room - stillDue - waitingSpend + rolledOver
    }

    /// How much this month is over the plan's spending buckets. 0 when it isn't.
    var overspent: Int { max(0, -spendingRoom) }

    var safePerDay: Int { safeToSpend / daysLeft }

    /// Average spend in a category over up to three earlier months that have something logged, from the financial
    /// picture: rows waiting in review count, one-off spikes (a laptop, a wedding gift) are left out.
    func averageSpend(_ category: Category) -> Int? {
        guard let usual = usualSpend(months: 3, fixed: true) else { return nil }
        return usual.byCategory[category] ?? 0
    }

    /// How income is really being used, as needs / wants / left over percentages.
    /// Uses up to three earlier months, or this month so far scaled to a whole month.
    var currentSplit: (needs: Int, wants: Int, rest: Int, months: Int)? {
        let income = monthlyIncome
        guard income > 0 else { return nil }
        let past = pastLoggedMonths.filter { $0 <= 3 }
        var needs = 0, wants = 0
        for ago in past.isEmpty ? [0] : past {
            for (category, value) in spendByCategory(monthsAgo: ago) {
                if Planner.needs.contains(category) { needs += value } else { wants += value }
            }
        }
        if past.isEmpty {
            needs = needs * daysInMonth(ago: 0) / max(1, today)
            wants = wants * daysInMonth(ago: 0) / max(1, today)
        } else {
            needs /= past.count
            wants /= past.count
        }
        let n = min(100, wholePercent(needs, of: income))
        let w = min(100 - n, wholePercent(wants, of: income))
        return (n, w, 100 - n - w, past.count)
    }

    /// The three-part preset closest to how money is used today, from the financial picture: Needs never below
    /// fixed costs plus everyday essentials (when a preset allows it), savings starting at the real saving rate,
    /// nudged up.
    var suggestedPreset: SplitPreset? {
        guard let now = currentSplit else { return nil }
        let plain = Planner.presets.filter { $0.parts.count == 3 && $0.names.isEmpty }
        let floor = needsFloor ?? 0
        let fitting = plain.filter { $0.parts[0] >= floor }
        let save = suggestedSavePercent
        let cost = { (preset: SplitPreset) -> Int in
            abs(preset.parts[0] - now.needs) + abs(preset.parts[1] - now.wants) + (save.map { abs(preset.parts[2] - $0) } ?? 0)
        }
        return (fitting.isEmpty ? plain : fitting).min { cost($0) < cost($1) }
    }

    /// For a goal with a date: months left (this one included), what it needs each month, and what went in this month.
    func goalSchedule(_ goal: Goal) -> (date: Date, months: Int, perMonth: Int, thisMonth: Int)? {
        guard let date = planner.goalDates[goal.id] else { return nil }
        let calendar = Calendar.india
        let gap = calendar.dateComponents([.month], from: AppCalendar.startOfMonth(todayDate), to: AppCalendar.startOfMonth(date)).month ?? 0
        let months = max(1, gap + 1)
        let thisMonth = planner.savings.filter { $0.goalID == goal.id }.reduce(0) { $0 + $1.amount }
        let left = max(0, goal.target - goal.saved)
        let perMonth = Int((Double(left + thisMonth) / Double(months)).rounded(.up))
        return (date, months, perMonth, thisMonth)
    }

    /// The Needs bucket's monthly target, or what needs cost now if there's no plan. Used for the emergency fund.
    var monthlyNeeds: Int {
        if let plan, let needs = plan.buckets.first(where: { !$0.isSavings }) { return target(needs) }
        guard let now = currentSplit else { return 0 }
        return monthlyIncome * now.needs / 100
    }

    /// Days in the next week when income is expected (for the week strip).
    func isPayday(_ day: Int) -> Bool {
        planner.incomes.contains { $0.frequency == .monthly && $0.day == day }
    }

    // MARK: - Plan actions

    private func plannerID(_ prefix: String) -> String {
        UUID().uuidString.lowercased()
    }

    func savePlan(_ plan: MoneyPlan) {
        let fresh = planner.plan == nil
        planner.plan = plan
        if fresh { planner.planStarted = todayDate }
        // Hand-picked buckets that no longer exist go back to their category's bucket.
        planner.overrides = planner.overrides.filter { _, id in plan.buckets.contains { $0.id == id } }
        showToast(fresh ? "Money plan on · \(plan.name)" : "Money plan saved")
    }

    func removePlan() {
        planner.plan = nil
        planner.style = .percent
        planner.overrides = [:]
        planner.planStarted = nil
        showToast("Money plan turned off")
    }

    /// Asks, then turns the money plan off. Budgets, goals and bills stay.
    func askRemovePlan() {
        ask("Turn off your money plan?", "Budgets, goals and bills stay. Safe to spend and the buckets go away.",
            action: "Turn off") { [weak self] in self?.removePlan() }
    }

    /// Deletes a goal, its date and everything added to it, this month's amounts in saved this month included.
    func deleteGoal(_ id: String) {
        guard let goal = goals.first(where: { $0.id == id }) else { return }
        goals.removeAll { $0.id == id }
        planner.goalDates[id] = nil
        planner.savings.removeAll { $0.goalID == id }
        showToast("\(goal.name) deleted")
    }

    /// Asks, then deletes a goal. `leaving`: you're on the goal's own screen, so it closes first.
    func askDeleteGoal(_ id: String, leaving: Bool = false) {
        guard let goal = goals.first(where: { $0.id == id }) else { return }
        let detail = goal.saved > 0
            ? "The \(inr(goal.saved)) saved and every amount added to it go with it, and this month's amounts stop counting as saved. This can't be undone."
            : "This can't be undone."
        ask("Delete \(goal.name)?", detail, action: "Delete") { [weak self] in
            guard let self else { return }
            if leaving { self.pop() }
            self.deleteGoal(id)
        }
    }

    func saveIncome(id: String?, name: String, amount: Int, day: Int, frequency: IncomeFrequency, month: Int? = nil) {
        let lands = frequency.landsInSomeMonths ? month : nil
        if let id, let index = planner.incomes.firstIndex(where: { $0.id == id }) {
            planner.incomes[index].name = name
            planner.incomes[index].amount = amount
            planner.incomes[index].day = day
            planner.incomes[index].frequency = frequency
            planner.incomes[index].month = lands
            showToast("\(name) updated")
        } else {
            planner.incomes.append(Income(id: plannerID("in"), name: name, amount: amount, day: day, frequency: frequency,
                                          receivedThisMonth: day <= today, month: lands))
            showToast("\(name) added · \(inr(monthlyIncome)) a month in total")
        }
    }

    func deleteIncome(_ id: String) {
        let name = planner.incomes.first { $0.id == id }?.name ?? "Income"
        planner.incomes.removeAll { $0.id == id }
        showToast("\(name) removed")
    }

    func setIncomeReceived(_ id: String, _ received: Bool) {
        guard let index = planner.incomes.firstIndex(where: { $0.id == id }) else { return }
        planner.incomes[index].receivedThisMonth = received
    }

    /// A credit in review is income: matched to an expected income of the same amount, or added as a new one.
    /// Either way the sender is remembered, so the next credit from them logs itself.
    func confirmIncome(_ creditID: String) {
        guard let credit = planner.pendingIncome.first(where: { $0.id == creditID }) else { return }
        planner.pendingIncome.removeAll { $0.id == creditID }
        if let index = planner.incomes.firstIndex(where: { $0.amount == credit.amount && $0.sender == nil && !$0.receivedThisMonth }) {
            planner.incomes[index].sender = credit.sender
            planner.incomes[index].receivedThisMonth = true
            showToast("Matched to \(planner.incomes[index].name). Next time it logs itself.")
        } else {
            let name = credit.sender.capitalized
            planner.incomes.append(Income(id: plannerID("in"), name: name, amount: credit.amount, day: credit.day,
                                          sender: credit.sender, receivedThisMonth: true))
            showToast("Added as income. Next time it logs itself.")
        }
    }

    func rejectIncome(_ creditID: String) {
        planner.pendingIncome.removeAll { $0.id == creditID }
        showToast("Not counted as income")
    }

    /// Marks a bill paid or unpaid. Investment bills (a SIP) count as saving.
    func markBillPaid(_ id: String) {
        guard let bill = bills.first(where: { $0.id == id }) else { return }
        toggleBillPaid(id)
        let entryID = "bill-\(id)"
        if bill.paid {
            unfeedGoals(fromBill: id)
            planner.savings.removeAll { $0.id == entryID }
        } else {
            if planner.investmentBills.contains(id) {
                planner.savings.append(SavingsEntry(id: entryID, title: bill.name, amount: bill.amount, day: today))
            }
            // Ticked by hand: it fills a goal tied to it, but not as confirmed by the bank.
            feedGoals(fromBill: id, amount: bill.amount, bank: false)
            if let line = drawOnFund(for: id, amount: bill.amount) { showToast(line) }
        }
    }

    func setInvestment(_ billID: String, _ on: Bool) {
        if on { planner.investmentBills.insert(billID) } else { planner.investmentBills.remove(billID) }
    }

    /// Adds money to a goal and counts it as saved this month.
    func addToGoal(_ goalID: String, amount: Int) {
        contribute(goalID, amount: amount)
        let name = goals.first { $0.id == goalID }?.name ?? "Goal"
        planner.savings.append(SavingsEntry(id: plannerID("sv"), title: name, amount: amount, day: today, goalID: goalID))
    }

    func setGoalDate(_ goalID: String, _ date: Date?) {
        planner.goalDates[goalID] = date
    }

    /// Changes an existing goal. What's been saved into it stays as it is.
    func updateGoal(_ id: String, name: String, target: Int, groupID: String?, members: [String], equalShares: Bool, by date: Date?) {
        guard let index = goals.firstIndex(where: { $0.id == id }) else { return }
        goals[index].name = name
        goals[index].target = target
        goals[index].groupID = groupID
        goals[index].members = groupID == nil ? [] : members
        goals[index].equalShares = groupID == nil ? false : equalShares
        planner.goalDates[id] = date
        showToast("\(name) updated")
    }

    /// Creates a goal, with a date when one was picked.
    func addGoal(name: String, target: Int, groupID: String?, by date: Date?) {
        addGoal(name: name, target: target, groupID: groupID)
        if let date, let id = goals.last?.id { planner.goalDates[id] = date }
    }

    // MARK: EMIs

    func saveEMI(id: String?, name: String, amount: Int, day: Int, monthsLeft: Int) {
        if let id, let index = planner.emis.firstIndex(where: { $0.id == id }) {
            planner.emis[index].name = name
            planner.emis[index].amount = amount
            planner.emis[index].day = day
            planner.emis[index].monthsLeft = monthsLeft
            showToast("\(name) EMI updated")
        } else {
            planner.emis.append(EMI(id: plannerID("emi"), name: name, amount: amount, day: day, monthsLeft: monthsLeft))
            showToast("\(name) EMI added")
        }
    }

    func deleteEMI(_ id: String) {
        let name = planner.emis.first { $0.id == id }?.name ?? "EMI"
        planner.emis.removeAll { $0.id == id }
        // This month's payment only: what was paid in earlier months was still spent.
        txns.removeAll { $0.billID == "emi-\(id)" && $0.monthsAgo == 0 }
        showToast("\(name) EMI removed")
    }

    /// Paying an EMI logs it as a bill payment and counts one month off. Tapping again undoes it.
    func toggleEMIPaid(_ id: String) {
        guard let index = planner.emis.firstIndex(where: { $0.id == id }) else { return }
        let emi = planner.emis[index]
        let tag = "emi-\(id)"
        if emi.paidThisMonth {
            planner.emis[index].paidThisMonth = false
            planner.emis[index].monthsLeft += 1
            txns.removeAll { $0.billID == tag && $0.monthsAgo == 0 }
            showToast("\(emi.name) EMI marked unpaid")
        } else {
            planner.emis[index].paidThisMonth = true
            planner.emis[index].monthsLeft = max(0, emi.monthsLeft - 1)
            txns.insert(Txn(id: nextID("t"), title: "\(emi.name) EMI", total: emi.amount, share: emi.amount, category: .bills,
                            source: "Manual", day: today, minute: 1_430, billID: tag), at: 0)
            let left = planner.emis[index].monthsLeft
            showToast("\(emi.name) EMI paid · " + (left == 0 ? "that was the last one" : "\(left) to go"))
        }
    }
}
