import Foundation

/// The Invest tab keeping up with you: asking again after a year or a new EMI, and noticing cash sitting idle. By type of asset only; nothing here names a product.
enum InvestMath {
    /// The line under the split. Tax stays out of it, and it says so.
    static let notice = "A guide worked out from your financial picture and your answers, by type of asset only. It isn't investment advice. "
        + "Tax isn't considered: not 80C, NPS, the old or new tax regime, or tax on gains. Returns aren't guaranteed, and "
        + "equity can fall in the short term. Check with a SEBI-registered adviser before big decisions."

    /// Why the answers should be looked at again, or nil. After a year, or when an EMI appears that wasn't there.
    static func recheck(answeredOn: Date?, emisThen: [String]?, emisNow: [String], now: Date) -> String? {
        if let emisThen, emisNow.contains(where: { !emisThen.contains($0) }) {
            return "You've added an EMI since you answered. It changes how much risk fits."
        }
        if let answeredOn, now.timeIntervalSince(answeredOn) > 365 * 24 * 3600 {
            return "It's been a year since you answered. Life moves: a new job, a child, a loan."
        }
        return nil
    }

    /// Cash above what the emergency fund needs, worth a mention once it's at least a month of needs more.
    static func idle(cash: Int, emergencyTarget: Int, monthlyNeeds: Int) -> Int? {
        let spare = cash - emergencyTarget
        guard emergencyTarget > 0, spare > max(10_000, monthlyNeeds) else { return nil }
        return spare
    }
}

extension AppStore {
    /// Why to look at your answers again (`InvestMath.recheck`).
    var investRecheck: String? {
        guard let answers = planner.invest, answers.isComplete else { return nil }
        return InvestMath.recheck(answeredOn: answers.answeredOn, emisThen: answers.emisThen,
                                  emisNow: planner.emis.filter { $0.monthsLeft > 0 }.map(\.id), now: Date())
    }

    /// "Still right" on the recheck card: the answers count as fresh from today.
    func keepInvestAnswers() {
        guard var answers = planner.invest else { return }
        answers.answeredOn = Date()
        answers.emisThen = planner.emis.map(\.id)
        planner.invest = answers
    }

    /// Money in your savings accounts from balances in SMS from this month or last.
    var savingsCash: Int {
        accountRows.filter { $0.kind == .savings }.compactMap(\.balance).filter { $0.monthsAgo <= 1 }.reduce(0) { $0 + $1.amount }
    }

    /// Cash far above the emergency fund, as an observation at most once a month. Nil once put away this month.
    var idleCash: (spare: Int, cash: Int)? {
        guard planner.idleCashSeen != DayCalendar.monthText(DayCalendar.anchor), let invest = investPlan else { return nil }
        let cash = savingsCash
        guard let spare = InvestMath.idle(cash: cash, emergencyTarget: invest.emergencyTarget, monthlyNeeds: monthlyNeeds) else { return nil }
        return (spare, cash)
    }

    /// Puts the idle-cash note away until next month.
    func dismissIdleCash() {
        planner.idleCashSeen = DayCalendar.monthText(DayCalendar.anchor)
    }
}
