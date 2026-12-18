import Foundation

// MARK: - The financial picture (`docs/edge-cases.md`, section V)
//
// One view of the user's money, worked out from what the app already knows (credits, spending, balances, card
// dues, EMIs, groups, the Lent list, goals) plus a few things only the user can say (rough holdings by type,
// each loan's amount outstanding and rate, monthly investing). Both plans read from it, and a question is asked
// only when the data can't answer it. Every figure says whether it's known, estimated or asked, and since when.

/// Where a figure comes from.
enum FigureBasis: String, Codable, Hashable, Sendable {
    /// An SMS or the user said so.
    case known
    /// Worked out by the app.
    case estimated
    /// The user answered it, or corrected it.
    case asked

    var label: String {
        switch self {
        case .known: return "Known"
        case .estimated: return "Estimated"
        case .asked: return "You said"
        }
    }
}

/// One figure of the picture: rupees, where it came from, and the date it was last true (nil: worked out now).
struct Figure: Hashable, Sendable {
    var amount: Int
    var basis: FigureBasis
    var asOf: Date? = nil
    /// The user put their own figure in place of the app's.
    var corrected = false
}

/// The figures the user can correct. A correction wins over what the app works out, and is remembered.
enum PictureFigure: String, Codable, CodingKeyRepresentable, CaseIterable, Identifiable, Hashable, Sendable {
    case income, fixedCosts, everyday, saving, cash, cardDebt, investing, owedToYou, youOwe

    var id: String { rawValue }

    var title: String {
        switch self {
        case .income: return "Income a month"
        case .fixedCosts: return "Fixed costs a month"
        case .everyday: return "Everyday spending a month"
        case .saving: return "Kept each month"
        case .cash: return "Cash in the bank and in hand"
        case .cardDebt: return "Credit card dues"
        case .investing: return "Invested each month"
        case .owedToYou: return "Owed to you"
        case .youOwe: return "You owe"
        }
    }
}

/// What you hold, asked once as rough amounts. By type of asset only: never a named fund or share.
enum HoldingType: String, Codable, CodingKeyRepresentable, CaseIterable, Identifiable, Hashable, Sendable {
    case equityFunds, debtFunds, shares, deposits, retirement, nps, gold

    var id: String { rawValue }

    var name: String {
        switch self {
        case .equityFunds: return "Equity mutual funds"
        case .debtFunds: return "Debt and hybrid funds"
        case .shares: return "Shares"
        case .deposits: return "FDs and RDs"
        case .retirement: return "PF and PPF"
        case .nps: return "NPS"
        case .gold: return "Gold"
        }
    }

    var hint: String {
        switch self {
        case .equityFunds: return "Index, large, mid or small cap funds, and ELSS"
        case .debtFunds: return "Liquid, debt and hybrid funds"
        case .shares: return "Shares you hold directly"
        case .deposits: return "Fixed and recurring deposits"
        case .retirement: return "Including PF through work"
        case .nps: return "Including NPS through work"
        case .gold: return "Coins, bonds and gold funds. Not jewellery you wear"
        }
    }

    var symbol: String {
        switch self {
        case .equityFunds: return "chart.line.uptrend.xyaxis"
        case .debtFunds: return "building.columns.fill"
        case .shares: return "chart.bar.fill"
        case .deposits: return "lock.fill"
        case .retirement: return "briefcase.fill"
        case .nps: return "hourglass"
        case .gold: return "rhombus.fill"
        }
    }

}

/// An amount the user gave, and when. `amount` is a money key, so it syncs in paise.
struct Holding: Codable, Hashable, Sendable {
    var amount: Int
    var date: Date
}

/// A loan's amount outstanding (`amount`) and yearly rate, asked once per loan.
struct LoanDetail: Codable, Hashable, Sendable {
    var amount: Int
    var rate: Double?
    var date: Date
}

/// The user's own figure in place of the app's.
struct Correction: Codable, Hashable, Sendable {
    var amount: Int
    var date: Date
}

/// Everything the user told the picture. Synced as the user's own record (`picture/me`), never shared.
struct PictureAnswers: Codable, Hashable, Sendable {
    var holdings: [HoldingType: Holding] = [:]
    /// When the holdings question was last answered, also when the answer was "nothing".
    var holdingsAsked: Date? = nil
    /// By EMI id.
    var loans: [String: LoanDetail] = [:]
    var corrections: [PictureFigure: Correction] = [:]
    /// Asked by the Invest tab that Grow replaced. Kept so records saved then still load; nothing reads or sets them.
    var retireAge: Int? = nil
    var investTyped: Correction? = nil
    /// Term life cover, asked by Grow: 0 yes, 1 no, 2 no one depends on my income. Nil until answered.
    var termCover: Int? = nil

    var isEmpty: Bool { self == PictureAnswers() }
}

/// One way money comes in, at its monthly average.
struct IncomeSource: Hashable, Sendable {
    var type: IncomeType
    var monthly: Int
}

enum IncomeSteadiness: Int, Hashable, Sendable {
    case steady, varies, irregular

    var label: String {
        switch self {
        case .steady: return "Steady"
        case .varies: return "Varies a little"
        case .irregular: return "Varies a lot"
        }
    }
}

/// A loan in the picture: its EMI, and what's left on it.
struct PictureLoan: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var emi: Int
    var monthsLeft: Int
    /// Asked, or else EMIs left × the EMI (which includes interest).
    var outstanding: Figure
    var rate: Double?
}

struct FinancialPicture: Sendable {
    var sources: [IncomeSource] = []
    /// Monthly income. Nil when there's nothing to go on.
    var income: Figure?
    /// Months the income average is taken over.
    var incomeMonths = 0
    /// Nil with fewer than three months of credits.
    var steadiness: IncomeSteadiness?
    var fixedCosts = Figure(amount: 0, basis: .known)
    /// Everyday spending a month by category, rows waiting in review counted, one-off spikes left out.
    var everyday: [Category: Int] = [:]
    var everydayTotal: Figure?
    var spendMonths = 0
    /// What's kept each month: income minus spending, never below what's seen invested.
    var saving: Figure?
    var savingRate: Int?
    /// What was logged as spent a month, over `spendMonths`-style earlier months: the figure `saving` takes off
    /// income. Shown beside it, so income, spent and kept add up on the screen. Nil when `saving` isn't worked out.
    var spentLogged: Int?
    /// How many earlier months `spentLogged` is averaged over.
    var spentLoggedMonths = 0
    var cash: Figure?
    var cardDebt: Figure?
    /// The card dues came from an unpaid card bill in Bills, not from a card's own SMS.
    var cardDebtFromBills = false
    /// A card charged a fee or interest lately: its dues are carried, not cleared.
    var cardCarried = false
    var loans: [PictureLoan] = []
    var holdings: [HoldingType: Holding] = [:]
    /// Nil until the holdings question is answered.
    var holdingsTotal: Figure?
    /// Six months since holdings were asked, or a large investment since.
    var holdingsDue = true
    var investing: Figure?
    /// Kinds of investment payments seen: "market" (funds, shares) and "deposit" (FDs, RDs, PPF).
    var investingKinds: Set<String> = []
    var owedToYou = Figure(amount: 0, basis: .known)
    var youOwe = Figure(amount: 0, basis: .known)
    var goalsTarget = 0
    var goalsSaved = 0
    /// Insurance premiums seen in the last year: a hint, confirmed by asking.
    var premiumsSeen = false
    /// Fixed costs plus everyday essentials: what a month costs at the least.
    var monthlyNeeds = 0
    var netWorth = Figure(amount: 0, basis: .estimated)
    /// What net worth is missing, in words.
    var missing: [String] = []

    var loansTotal: Int { loans.reduce(0) { $0 + $1.outstanding.amount } }
}

// MARK: - Working it out

extension AppStore {
    var pictureAnswers: PictureAnswers { planner.picture }

    /// Rows that put money into savings or investments (an investment SMS, or a bill marked as a SIP).
    func isInvestmentRow(_ t: Txn) -> Bool {
        guard t.status == .logged, t.kind == .expense else { return false }
        if let billID = t.billID, planner.investmentBills.contains(billID) { return true }
        // A sweep comes back on its own: it isn't investing.
        return t.excludeReason == "Saved or invested" && !t.title.localizedCaseInsensitiveContains("sweep")
    }

    /// A payment waiting in review that would count as spending once kept.
    func isWaitingSpend(_ t: Txn) -> Bool {
        t.status == .review && t.kind == .expense && !t.notSpending && !t.inDoubt && accountCounts(t)
    }

    /// Spending in a window of earlier months, by category, with rows waiting in review counted and one-off
    /// spikes left out. `fixed` false leaves fixed costs out too. Nil without any earlier month logged.
    func usualSpend(months limit: Int = 3, fixed: Bool) -> (byCategory: [Category: Int], months: Int)? {
        let months = pastLoggedMonths.filter { $0 <= limit }
        guard !months.isEmpty else { return nil }
        var rows: [Category: [Int]] = [:]
        for ago in months {
            for entry in spendEntries(monthsAgo: ago) {
                if !fixed, fixedParts(entry.txn)[entry.category] != nil { continue }
                rows[entry.category, default: []].append(entry.amount)
            }
            for t in txns where t.monthsAgo == ago && isWaitingSpend(t) {
                if !fixed, t.billID != nil || t.recurringID != nil || t.category == .bills { continue }
                rows[t.category, default: []].append(t.share > 0 ? t.share : t.total)
            }
        }
        var out: [Category: Int] = [:]
        for (category, amounts) in rows {
            let total = amounts.reduce(0, +)
            // A one-off: at least ₹3,000 and more than twice a month of everything else in the category.
            let kept = amounts.filter { amount in
                let rest = Double(total - amount) / Double(months.count)
                return !(amount >= 3_000 && Double(amount) > 2 * rest)
            }
            let sum = kept.reduce(0, +)
            if sum > 0 { out[category] = sum / months.count }
        }
        return (out, months.count)
    }

    /// A bill's cost spread over a month, by how often it repeats.
    func monthlyCost(_ bill: Bill) -> Int {
        switch bill.repeats {
        case "Quarterly": return bill.amount / 3
        case "Yearly": return bill.amount / 12
        case "Once": return 0
        default: return bill.amount
        }
    }

    /// The day a date falls on, counted like `dayNumber(_:)`.
    private func dayIndex(_ date: Date) -> Int { moment(of: date) / 1440 }

    private func corrected(_ figure: PictureFigure, _ base: Figure?) -> Figure? {
        guard let fix = planner.picture.corrections[figure] else { return base }
        return Figure(amount: fix.amount, basis: .asked, asOf: fix.date, corrected: true)
    }

    var picture: FinancialPicture {
        var p = FinancialPicture()
        let answers = planner.picture
        let now = Date()

        // Income: each kind at its average over the last three to six months.
        let incomeMonths = pastLoggedMonths.filter { $0 <= 6 }
        if !incomeMonths.isEmpty {
            var byType: [IncomeType: Int] = [:]
            var totals: [Int] = []
            for ago in incomeMonths {
                for (type, amount) in incomeByType(monthsAgo: ago) { byType[type, default: 0] += amount }
                totals.append(moneyIn(monthsAgo: ago))
            }
            p.sources = byType.map { IncomeSource(type: $0.key, monthly: $0.value / incomeMonths.count) }
                .filter { $0.monthly > 0 }.sorted { $0.monthly > $1.monthly }
            let average = totals.reduce(0, +) / totals.count
            if average > 0 {
                p.income = Figure(amount: average, basis: .estimated)
                p.incomeMonths = incomeMonths.count
                if totals.count >= 3 {
                    let mean = Double(average)
                    let spread: Double = (totals.map { pow(Double($0) - mean, 2) }.reduce(0, +) / Double(totals.count)).squareRoot()
                    let ratio: Double = spread / mean
                    p.steadiness = ratio < 0.15 ? .steady : ratio < 0.35 ? .varies : .irregular
                }
            }
        }
        if p.income == nil, monthlyIncome > 0 { p.income = Figure(amount: monthlyIncome, basis: .asked) }
        p.income = corrected(.income, p.income)

        // Fixed costs: bills, EMIs, subscriptions and your own monthly entries.
        let bills = self.bills.filter { !$0.notSpending }.reduce(0) { $0 + monthlyCost($1) }
        let emis = planner.emis.filter { $0.monthsLeft > 0 || $0.paidThisMonth }.reduce(0) { $0 + $1.amount }
        let subs = subscriptions.reduce(0) { $0 + subscriptionShare($1) }
        let entries = recurring.filter { $0.enabled && $0.kind == .expense }.reduce(0) { $0 + $1.amount }
        p.fixedCosts = corrected(.fixedCosts, Figure(amount: bills + emis + subs + entries, basis: .known))
            ?? Figure(amount: 0, basis: .known)

        // Everyday spending.
        if let usual = usualSpend(months: 3, fixed: false) {
            p.everyday = usual.byCategory
            p.spendMonths = usual.months
            p.everydayTotal = Figure(amount: usual.byCategory.values.reduce(0, +), basis: .estimated)
        }
        p.everydayTotal = corrected(.everyday, p.everydayTotal)
        let essentials = p.everyday.filter { Planner.needs.contains($0.key) && $0.key != .bills }.values.reduce(0, +)
        p.monthlyNeeds = p.fixedCosts.amount + essentials

        // Investing seen each month.
        let spendMonths = pastLoggedMonths.filter { $0 <= 3 }
        let investRows = txns.filter(isInvestmentRow)
        if !spendMonths.isEmpty {
            let total = investRows.filter { spendMonths.contains($0.monthsAgo) }.reduce(0) { $0 + $1.total }
            if total > 0 { p.investing = Figure(amount: total / spendMonths.count, basis: .estimated) }
        } else {
            let total = investRows.filter { $0.monthsAgo == 0 }.reduce(0) { $0 + $1.total }
            if total > 0 { p.investing = Figure(amount: total, basis: .estimated) }
        }
        p.investing = corrected(.investing, p.investing)
        for t in investRows where t.monthsAgo <= 6 {
            let name = t.title.lowercased()
            if name.range(of: #"\bsip\b|mutual|fund|\bmf\b|zerodha|groww|kuvera|upstox|paytm money|iccl|clearing|\bbse\b|\bnse\b|\bcams|kfin|karvy|shares?\b|demat"#, options: .regularExpression) != nil {
                p.investingKinds.insert("market")
            } else if name.range(of: #"\bfd\b|\brd\b|deposit|\bppf\b|sukanya|\bnps\b"#, options: .regularExpression) != nil {
                p.investingKinds.insert("deposit")
            }
        }

        // What's kept: income minus spending, checked against what's seen invested.
        if let income = p.income, !spendMonths.isEmpty {
            let spent = spendMonths.reduce(0) { sum, ago in
                sum + monthTotal(ago: ago) + txns.filter { $0.monthsAgo == ago && isWaitingSpend($0) }.reduce(0) { $0 + $1.total }
            } / spendMonths.count
            let kept = max(income.amount - spent, p.investing?.amount ?? Int.min)
            p.saving = Figure(amount: kept, basis: .estimated)
            p.spentLogged = spent
            p.spentLoggedMonths = spendMonths.count
        }
        p.saving = corrected(.saving, p.saving)
        // A figure you gave yourself isn't income less what was logged, so that line doesn't go with it.
        if p.saving?.corrected == true { p.spentLogged = nil }
        if let saving = p.saving, let income = p.income, income.amount > 0 {
            p.savingRate = wholePercent(saving.amount, of: income.amount)
        }

        // Cash: bank balances rolled forward, and the wallet.
        let newest = balances.values.compactMap(\.date).max()
        if let bank = bankTotal {
            // A balance more than a month old is only an estimate.
            let stale = newest.map { now.timeIntervalSince($0) > 31 * 86_400 } ?? true
            p.cash = Figure(amount: bank.amount + cashInHand, basis: bank.estimate || stale ? .estimated : .known, asOf: newest)
        } else if cashInHand > 0 {
            p.cash = Figure(amount: cashInHand, basis: .estimated)
        }
        p.cash = corrected(.cash, p.cash)

        // Card dues, and whether they're being carried.
        let cards = accountDigits.list.filter { $0.kind == .creditCard && $0.excluded != true }
        let dues = cards.compactMap { card -> (Int, Date?)? in card.card?.due.map { ($0, card.card?.date) } }
        if !dues.isEmpty {
            let date = dues.compactMap { $0.1 }.max()
            let stale = date.map { now.timeIntervalSince($0) > 40 * 86_400 } ?? true
            p.cardDebt = Figure(amount: dues.reduce(0) { $0 + $1.0 }, basis: stale ? .estimated : .known, asOf: date)
        }
        // No dues from a card's own SMS: an unpaid card bill in Bills is still money owed on a card. Without this the
        // picture said "No card dues seen" while Bills listed the card's bill as overdue.
        if p.cardDebt == nil {
            let cardBills: Int = self.bills.filter { bill in
                isOwed(bill) && bill.notSpending && !planner.investmentBills.contains(bill.id)
                    && bill.name.range(of: #"\bcard\b"#, options: [.regularExpression, .caseInsensitive]) != nil
            }.reduce(0) { $0 + $1.amount }
            if cardBills > 0 {
                p.cardDebt = Figure(amount: cardBills, basis: .estimated)
                p.cardDebtFromBills = true
            }
        }
        p.cardDebt = corrected(.cardDebt, p.cardDebt)
        if p.cardDebt?.corrected == true { p.cardDebtFromBills = false }
        let cardIDs = Set(cards.map(\.id))
        p.cardCarried = txns.contains { t in
            t.status == .logged && t.kind == .expense && t.monthsAgo <= 2 && t.title.hasSuffix("card fee")
                && (t.accountID.map { cardIDs.contains($0) } ?? true)
        }

        // Loans: what's outstanding and the rate, asked once per loan.
        p.loans = planner.emis.filter { $0.monthsLeft > 0 }.map { emi in
            let detail = answers.loans[emi.id]
            let outstanding = detail.map { Figure(amount: $0.amount, basis: .asked, asOf: $0.date) }
                ?? Figure(amount: emi.leftToPay, basis: .estimated)
            return PictureLoan(id: emi.id, name: emi.name, emi: emi.amount, monthsLeft: emi.monthsLeft, outstanding: outstanding,
                               rate: detail?.rate ?? planner.styleSettings.rates[emi.id])
        }

        // Holdings: asked again every six months, or after a large investment.
        p.holdings = answers.holdings
        if let asked = answers.holdingsAsked {
            let total = answers.holdings.values.reduce(0) { $0 + $1.amount }
            p.holdingsTotal = Figure(amount: total, basis: .asked, asOf: asked)
            let since = dayIndex(asked)
            let investedSince = investRows.filter { dayNumber($0) > since }.reduce(0) { $0 + $1.total }
            p.holdingsDue = now.timeIntervalSince(asked) > 182 * 86_400 || investedSince >= max(50_000, total / 10)
        }

        // Money owed, both ways: groups and the Lent list.
        let lentOut = lent.filter { !$0.done && $0.direction == .lent }.reduce(0) { $0 + $1.amount }
        let borrowed = lent.filter { !$0.done && $0.direction == .borrowed }.reduce(0) { $0 + $1.amount }
        // Groups as the Groups tab says them, one figure after netting; net worth comes out the same either way.
        p.owedToYou = corrected(.owedToYou, Figure(amount: max(0, groupsNet) + lentOut, basis: .known)) ?? p.owedToYou
        p.youOwe = corrected(.youOwe, Figure(amount: max(0, -groupsNet) + borrowed, basis: .known)) ?? p.youOwe

        let personal = goals.filter { $0.groupID == nil }
        p.goalsTarget = personal.reduce(0) { $0 + $1.target }
        p.goalsSaved = personal.reduce(0) { $0 + $1.saved }

        let insurance = #"insurance|premium|\blic\b|assurance|\bergo\b|lombard|bupa|policy"#
        p.premiumsSeen = txns.contains { $0.kind == .expense && $0.monthsAgo <= 12
            && $0.title.range(of: insurance, options: [.regularExpression, .caseInsensitive]) != nil }
            || self.bills.contains { $0.name.range(of: insurance, options: [.regularExpression, .caseInsensitive]) != nil }

        // Net worth: cash, holdings and money owed to you, minus card debt, loans and money you owe.
        let assets = (p.cash?.amount ?? 0) + (p.holdingsTotal?.amount ?? 0) + p.owedToYou.amount
        let debts = (p.cardDebt?.amount ?? 0) + p.loansTotal + p.youOwe.amount
        if p.cash == nil { p.missing.append("bank balances") }
        if p.holdingsTotal == nil { p.missing.append("what you hold") }
        if p.loans.contains(where: { $0.outstanding.basis == .estimated }) { p.missing.append("what's left on your loans") }
        let estimated = !p.missing.isEmpty || p.cash?.basis == .estimated || p.cardDebt?.basis == .estimated
        p.netWorth = Figure(amount: assets - debts, basis: estimated ? .estimated : .known)
        return p
    }

    // MARK: - The asks

    /// A correction to one figure; nil goes back to the app's own.
    func correctFigure(_ figure: PictureFigure, to amount: Int?) {
        planner.picture.corrections[figure] = amount.map { Correction(amount: max(0, $0), date: Date()) }
        showToast(amount == nil ? "Back to Veya Money's figure" : "\(figure.title) updated")
    }

    /// Rough holdings by type. Types left at ₹0 are dropped; an empty answer still counts as answered.
    func saveHoldings(_ amounts: [HoldingType: Int]) {
        let date = Date()
        var holdings: [HoldingType: Holding] = [:]
        for (type, amount) in amounts where amount > 0 { holdings[type] = Holding(amount: amount, date: date) }
        planner.picture.holdings = holdings
        planner.picture.holdingsAsked = date
        showToast(holdings.isEmpty ? "Noted: nothing invested yet" : "Holdings saved · \(inr(holdings.values.reduce(0) { $0 + $1.amount }))")
    }

    /// A loan's amount outstanding and yearly rate.
    func saveLoanDetail(_ emiID: String, outstanding: Int, rate: Double?) {
        guard planner.emis.contains(where: { $0.id == emiID }) else { return }
        planner.picture.loans[emiID] = LoanDetail(amount: max(0, outstanding), rate: rate, date: Date())
        if let rate { planner.styleSettings.rates[emiID] = rate }
        showToast("Loan details saved")
    }

    /// Term life cover: 0 yes, 1 no, 2 no one depends on my income.
    func setTermCover(_ pick: Int?) { planner.picture.termCover = pick }
}

// MARK: - The money plan, built on the picture

extension AppStore {
    /// Income for the plan: the picture's (each source's recent average), or what you typed.
    var pictureIncome: Int { picture.income?.amount ?? monthlyIncome }

    /// Sets the plan's incomes to each source's recent average: an income of the same name (or the only one, when
    /// there's one of each) is updated, the rest are added.
    func useIncomeAverages() {
        let sources = picture.sources
        for source in sources {
            let named = planner.incomes.firstIndex { $0.name.localizedCaseInsensitiveContains(source.type.label) }
            let only = sources.count == 1 && planner.incomes.count == 1 ? 0 : nil
            if let index = named ?? only {
                planner.incomes[index].amount = source.monthly
                planner.incomes[index].frequency = .monthly
            } else {
                planner.incomes.append(Income(id: UUID().uuidString.lowercased(), name: source.type.label, amount: source.monthly,
                                              day: 1, receivedThisMonth: true))
            }
        }
        showToast("Income set to your averages · \(inr(monthlyIncome)) a month")
    }

    /// The kind of plan the picture points to, and why.
    var recommendedStyle: (style: PlanStyle, reason: String) {
        let p = picture
        let income = pictureIncome
        let emiTotal = planner.emis.filter { $0.monthsLeft > 0 }.reduce(0) { $0 + $1.amount }
        if p.cardCarried { return (.debtPayoff, "Your card dues are being carried, and card interest costs more than anything else.") }
        if income > 0 && emiTotal * 100 / income >= 30 {
            return (.debtPayoff, "Your EMIs take \(wholePercent(emiTotal, of: income))% of your income.")
        }
        if p.steadiness == .irregular {
            return (.unevenIncome, "Your income varied a lot over the last \(p.incomeMonths) months.")
        }
        let household = orderedGroups.first { group in
            !group.tripMode && group.members.count >= 2 && groupMonthlySpend(group.id, in: [.bills, .groceries]) > 0
        }
        if let household { return (.shared, "You share bills and groceries in \(household.name).") }
        return (.percent, "Most people start here.")
    }

    /// The lowest share of income Needs can be: fixed costs plus everyday essentials. Nil without an income.
    var needsFloor: Int? {
        let income = pictureIncome
        guard income > 0 else { return nil }
        let needs = picture.monthlyNeeds
        guard needs > 0 else { return nil }
        return min(100, Int((Double(needs) * 100 / Double(income)).rounded(.up)))
    }

    /// The real saving rate, nudged up five points: where save-first, no-budget and Kakeibo start. Nil without data.
    var suggestedSavePercent: Int? {
        guard let rate = picture.savingRate else { return nil }
        return min(50, max(5, (rate + 5 + 2) / 5 * 5))
    }

    /// Why a ready-made split doesn't fit, or nil when it does.
    func presetWarning(_ preset: SplitPreset) -> String? {
        let buckets = Planner.buckets(for: preset)
        let spending = buckets.filter { !$0.isSavings }
        if let floor = needsFloor, spending.count >= 2, let needs = spending.first, needs.percent < floor {
            return "\(needs.name) at \(needs.percent)% is less than your fixed costs and essentials, about \(floor)%."
        }
        let income = pictureIncome
        if income > 0, let everyday = picture.everydayTotal?.amount {
            let now = Int((Double(picture.fixedCosts.amount + everyday) * 100 / Double(income)).rounded())
            let room = spending.reduce(0) { $0 + $1.percent }
            if now > room + 10 { return "It leaves \(room)% to spend; you spend about \(min(now, 100))% now." }
        }
        return nil
    }

    // MARK: Debt payoff

    /// One debt to clear: an EMI, or a card's carried dues.
    struct PayoffDebt: Identifiable, Hashable {
        let id: String
        var name: String
        /// What goes to it each month.
        var payment: Int
        var balance: Int
        /// Yearly rate; nil when not known.
        var rate: Double?
        /// The balance is what's outstanding (asked), so interest is added on top.
        var bearsInterest: Bool
    }

    /// Loans with their amount outstanding and rate, and carried card dues. `rates` are the plan's own (debt payoff).
    func payoffDebts(rates: [String: Double]) -> [PayoffDebt] {
        let p = picture
        var out: [PayoffDebt] = p.loans.map { loan in
            PayoffDebt(id: loan.id, name: loan.name, payment: loan.emi, balance: loan.outstanding.amount,
                       rate: loan.rate ?? rates[loan.id], bearsInterest: loan.outstanding.basis == .asked)
        }
        if p.cardCarried {
            for card in accountDigits.list where card.kind == .creditCard && card.excluded != true {
                guard let due = card.card?.due, due > 0 else { continue }
                out.append(PayoffDebt(id: "card-\(card.id)", name: card.name, payment: card.card?.minimumDue ?? max(200, due / 20),
                                      balance: due, rate: rates["card-\(card.id)"], bearsInterest: true))
            }
        }
        return out
    }

    func payoffOrder(_ method: DebtMethod, rates: [String: Double]) -> [PayoffDebt] {
        let debts = payoffDebts(rates: rates)
        switch method {
        case .snowball: return debts.sorted { $0.balance < $1.balance }
        case .avalanche: return debts.sorted { ($0.rate ?? 0) > ($1.rate ?? 0) }
        }
    }
}
