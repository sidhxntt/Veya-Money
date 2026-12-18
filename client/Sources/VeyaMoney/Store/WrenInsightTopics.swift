import Foundation

// Wren on Past months and on the financial picture, as on every other insight screen: each part has its own line
// worked out from the numbers on it, and a tap that asks Wren about that part with those numbers.

extension AppStore {
    /// The months Past months compares: up to six latest earlier months, oldest first.
    private func pastShown(_ months: [Int]) -> [Int] { Array(months.prefix(6).reversed()) }

    /// Past months › Overview: the months side by side.
    func pastMonthsTopic(_ months: [Int]) -> WrenTopic? {
        let shown = pastShown(months)
        let totals = shown.map { (ago: $0, spent: monthTotal(ago: $0)) }
        guard totals.count >= 2, let high = totals.max(by: { $0.spent < $1.spent }) else { return nil }
        let average = roundedShare(totals.reduce(0) { $0 + $1.spent }, over: totals.count)
        let above = average > 0 ? wholePercent(high.spent - average, of: average) : 0
        let take = above >= 20
            ? "\(monthFullName(ago: high.ago)) ran \(above)% above your usual month."
            : "Your months have stayed close to \(inr(average)) each."
        let lines = totals.map { "\(monthTitle(ago: $0.ago)): spent \(inrShown($0.spent)), money in \(inrShown(moneyIn(monthsAgo: $0.ago)))" }
        return WrenTopic(title: "your last \(totals.count) months", take: take,
                         question: "What's been driving my spending from month to month?",
                         facts: "Average month: \(inrShown(average)).\n" + lines.joined(separator: "\n"))
    }

    /// Past months › Categories: what moved most between the months.
    func pastCategoriesTopic(_ months: [Int]) -> WrenTopic? {
        let shown = pastShown(months)
        guard shown.count >= 2, let first = shown.first, let last = shown.last else { return nil }
        let byMonth = shown.map { (ago: $0, spend: spendByCategory(monthsAgo: $0)) }
        let categories = Set(byMonth.flatMap { $0.spend.keys })
        let start = byMonth.first?.spend ?? [:], end = byMonth.last?.spend ?? [:]
        let moves = categories.map { (category: $0, change: (end[$0] ?? 0) - (start[$0] ?? 0)) }
        guard let mover = moves.max(by: { abs($0.change) < abs($1.change) }), mover.change != 0 else { return nil }
        let take = "\(mover.category.label) moved most: \(mover.change > 0 ? "up" : "down") \(inr(abs(mover.change))) "
            + "from \(shortMonthName(ago: first)) to \(shortMonthName(ago: last))."
        let total = { (category: Category) -> Int in byMonth.reduce(0) { $0 + ($1.spend[category] ?? 0) } }
        let top = categories.sorted { total($0) > total($1) }
        let lines = top.prefix(8).map { category in
            "\(category.label): " + byMonth.map { "\(shortMonthName(ago: $0.ago)) \(inrShown($0.spend[category] ?? 0))" }.joined(separator: ", ")
        }
        return WrenTopic(title: "your categories over \(shown.count) months", take: take,
                         question: "Which categories changed most, and what might be behind it?",
                         facts: lines.joined(separator: "\n"))
    }

    /// Past months › Cash flow: what came in, went out and was kept.
    func pastCashFlowTopic(_ months: [Int]) -> WrenTopic? {
        let shown = pastShown(months)
        let rows = shown.map { (ago: $0, inflow: moneyIn(monthsAgo: $0), spent: monthTotal(ago: $0)) }
        guard rows.contains(where: { $0.inflow > 0 }) else { return nil }
        let kept = rows.map { $0.inflow - $0.spent }
        let keptMonths = kept.filter { $0 > 0 }.count
        let take = keptMonths == rows.count ? "You kept something every one of these months."
            : "You kept money in \(keptMonths) of \(rows.count) months."
        let lines = rows.map { "\(monthTitle(ago: $0.ago)): in \(inrShown($0.inflow)), spent \(inrShown($0.spent)), kept \(inrShown($0.inflow - $0.spent))" }
        return WrenTopic(title: "what you kept each month", take: take,
                         question: "How steady is what I keep each month, and how could I keep more?",
                         facts: lines.joined(separator: "\n"))
    }

    // MARK: The financial picture

    /// One part of the financial picture: "overview", "monthly", "have" or "owe".
    func pictureTopic(_ part: String) -> WrenTopic? {
        let p = picture
        switch part {
        case "overview":
            let worth = (p.netWorth.amount < 0 ? "−" : "") + inr(abs(p.netWorth.amount))
            let take = p.missing.isEmpty ? "Your net worth is about \(worth)."
                : "Add \(ListFormatter.localizedString(byJoining: p.missing)) and your net worth gets sharper."
            return WrenTopic(title: "your financial picture", take: take,
                             question: "What stands out in my financial picture, and what should I look at first?",
                             facts: pictureFacts(p))
        case "monthly":
            guard let income = p.income else { return nil }
            let kept = p.saving?.amount ?? 0
            let take = p.savingRate.map { "You keep about \($0)% of what comes in." } ?? "You keep about \(inr(kept)) a month."
            return WrenTopic(title: "your money each month", take: take,
                             question: "Is what I keep each month enough for my goals?",
                             facts: "Income a month: \(inrShown(income.amount)). Fixed costs: \(inrShown(p.fixedCosts.amount)). "
                                + "Everyday spending: \(inrShown(p.everydayTotal?.amount ?? 0)). Kept: \(inrShown(kept)).")
        case "have":
            let cash = p.cash?.amount ?? 0
            let months = p.monthlyNeeds > 0 ? cash / p.monthlyNeeds : 0
            let take = p.monthlyNeeds > 0 ? "Your cash covers about \(months) month\(months == 1 ? "" : "s") of essential costs."
                : "Your cash is about \(inr(cash))."
            return WrenTopic(title: "what you have", take: take,
                             question: "Is my cash cushion enough, and what's it for?",
                             facts: "Cash: \(inrShown(cash)). Monthly needs: \(inrShown(p.monthlyNeeds)). "
                                + "Held: \(holdingsLine(p)). Owed to you: \(inrShown(p.owedToYou.amount)).")
        case "owe":
            let card = p.cardDebt?.amount ?? 0
            guard card > 0 || !p.loans.isEmpty || p.youOwe.amount > 0 else { return nil }
            let take = p.cardCarried && card > 0 ? "Card dues of \(inr(card)) are being carried, so interest is adding up."
                : "You owe about \(inr(card + p.loansTotal + p.youOwe.amount)) in all."
            return WrenTopic(title: "what you owe", take: take,
                             question: "Which of what I owe should I clear first?",
                             facts: "Card dues: \(inrShown(card))\(p.cardCarried ? " (carried)" : ""). Loans: \(loansLine(p)). "
                                + "You owe friends: \(inrShown(p.youOwe.amount)).")
        default:
            return nil
        }
    }

    /// The picture in words, for Wren: what it has to go on for any question.
    func pictureFacts(_ p: FinancialPicture) -> String {
        var lines: [String] = []
        lines.append("Net worth: \(inrShown(p.netWorth.amount)) (\(p.netWorth.basis.rawValue))")
        if let income = p.income { lines.append("Income a month: \(inrShown(income.amount)) over \(p.incomeMonths) months") }
        lines.append("Fixed costs a month: \(inrShown(p.fixedCosts.amount))")
        if let everyday = p.everydayTotal { lines.append("Everyday spending a month: \(inrShown(everyday.amount))") }
        if let saving = p.saving { lines.append("Kept a month: \(inrShown(saving.amount))" + (p.savingRate.map { " (\($0)%)" } ?? "")) }
        if let cash = p.cash { lines.append("Cash: \(inrShown(cash.amount))") }
        if let card = p.cardDebt { lines.append("Card dues: \(inrShown(card.amount))\(p.cardCarried ? ", carried" : "")") }
        if !p.loans.isEmpty { lines.append("Loans: \(loansLine(p))") }
        if p.holdingsTotal != nil { lines.append("Held: \(holdingsLine(p))") }
        if p.goalsTarget > 0 { lines.append("Goals: \(inrShown(p.goalsSaved)) saved of \(inrShown(p.goalsTarget))") }
        if !p.missing.isEmpty { lines.append("Missing: \(p.missing.joined(separator: ", "))") }
        return lines.joined(separator: "\n")
    }

    private func loansLine(_ p: FinancialPicture) -> String {
        p.loans.isEmpty ? "none" : p.loans.map { loan in
            "\(loan.name) \(inrShown(loan.outstanding.amount)) left" + (loan.rate.map { " at \($0)%" } ?? "") + ", EMI \(inrShown(loan.emi))"
        }.joined(separator: "; ")
    }

    private func holdingsLine(_ p: FinancialPicture) -> String {
        p.holdings.isEmpty ? "not given" : p.holdings.map { "\($0.key.name) \(inrShown($0.value.amount))" }.sorted().joined(separator: ", ")
    }

    /// The picture for Wren's context on every question, in rupees.
    var pictureContext: [String: Any] {
        let p = picture
        var out: [String: Any] = ["netWorth": p.netWorth.amount, "fixedCosts": p.fixedCosts.amount, "monthlyNeeds": p.monthlyNeeds]
        if let income = p.income { out["incomeMonthly"] = income.amount }
        if let saving = p.saving { out["keptMonthly"] = saving.amount }
        if let rate = p.savingRate { out["savingRatePercent"] = rate }
        if let cash = p.cash { out["cash"] = cash.amount }
        if let card = p.cardDebt { out["cardDues"] = card.amount; out["cardDuesCarried"] = p.cardCarried }
        if !p.loans.isEmpty {
            out["loans"] = p.loans.map { loan -> [String: Any] in
                var row: [String: Any] = ["name": loan.name, "outstanding": loan.outstanding.amount, "emi": loan.emi, "monthsLeft": loan.monthsLeft]
                if let rate = loan.rate { row["ratePercent"] = rate }
                return row
            }
        }
        if !p.holdings.isEmpty { out["holdingsByType"] = Dictionary(uniqueKeysWithValues: p.holdings.map { ($0.key.name, $0.value.amount) }) }
        if p.owedToYou.amount > 0 { out["owedToYou"] = p.owedToYou.amount }
        if p.youOwe.amount > 0 { out["youOwe"] = p.youOwe.amount }
        if !p.missing.isEmpty { out["missing"] = p.missing }
        return out
    }
}
