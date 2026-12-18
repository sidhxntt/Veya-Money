import Foundation

/// The money plan's sums that follow the month as it really goes: a partial first month, the pace of everyday
/// spending against fixed costs, payments still waiting in review, and money friends owe you.
/// Pure functions here, so they can be checked without the phone's clock.
enum PlanMath {
    /// `amount` scaled by a fraction of a month, rounded. A whole month (or more) leaves it alone.
    static func scaled(_ amount: Int, by fraction: Double) -> Int {
        guard fraction < 1 else { return amount }
        return Int((Double(amount) * max(0, fraction)).rounded())
    }

    /// How much of this month a plan covers: from the day it started to the month's end. 1 when it started on
    /// the 1st, in an earlier month, or the day isn't known.
    static func startFraction(started: Date?, now: Date) -> Double {
        guard let started else { return 1 }
        let calendar = Calendar.india
        guard calendar.isDate(started, equalTo: now, toGranularity: .month) else { return 1 }
        let day = calendar.component(.day, from: started)
        let days = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        guard day > 1 else { return 1 }
        return Double(days - day + 1) / Double(days)
    }

    /// Where a bucket should be by `day`: the fixed costs already paid, plus the rest of the target (what isn't
    /// fixed, paid or still due) spread evenly over the month.
    static func expected(target: Int, fixedPaid: Int, fixedDue: Int, day: Int, days: Int) -> Int {
        let everyday: Int = max(0, target - fixedPaid - fixedDue)
        let paced: Int = everyday * min(day, days) / max(1, days)
        return fixedPaid + paced
    }

    /// Everyday spending for the whole month. From the 5th on, today's pace carried to the month's end. Before that,
    /// a few days say little (one big shop on the 2nd isn't a month of them), so the rest of the month runs at last
    /// month's daily pace when there was one.
    static func projectedFlexible(spent: Int, day: Int, days: Int, lastMonth: Int?, lastMonthDays: Int) -> Int {
        if day < 5, let lastMonth, lastMonth > 0 {
            let daily: Double = Double(lastMonth) / Double(max(1, lastMonthDays))
            let rest: Double = daily * Double(max(0, days - day))
            return spent + Int(rest.rounded())
        }
        let fraction: Double = Double(max(1, day)) / Double(max(1, days))
        return Int(Double(spent) / max(0.01, fraction))
    }
}

extension AppStore {
    /// How much of this month the money plan covers (`PlanMath.startFraction`).
    var planStartFraction: Double { PlanMath.startFraction(started: planner.planStarted, now: Date()) }

    /// The plan started after the 1st of this month: its first month is partial and the spending targets are
    /// scaled to it. The day it started, or nil.
    var partialFirstMonth: Date? { planStartFraction < 1 ? planner.planStarted : nil }

    /// This month's payments still waiting in To review that would land in a spending bucket, and aren't already
    /// counted: the money has gone, so safe to spend counts them straight away.
    var waitingSpend: Int {
        guard let plan else { return 0 }
        let spending = Set(plan.buckets.filter { !$0.isSavings }.map(\.id))
        let counted = Set(spendEntries(monthsAgo: 0).map(\.txn.id))
        return txns.filter { t in
            t.status == .review && t.kind == .expense && t.monthsAgo == 0 && !t.notSpending && accountCounts(t)
                && !counted.contains(t.id) && bucketID(for: t).map(spending.contains) == true
        }.reduce(0) { $0 + ($1.share > 0 ? $1.share : $1.total) }
    }

    /// What friends owe you: what you're owed across your groups after what you owe in them (`groupsNet`, the
    /// Groups tab's figure), and money you lent outside them. Shown beside safe to spend, never taken from it:
    /// it isn't yours until it comes back.
    var owedToYou: Int { max(0, groupsNet) + lentOutside }

    /// Money you lent outside any group that hasn't come back.
    var lentOutside: Int { lent.filter { $0.direction == .lent && !$0.done }.reduce(0) { $0 + $1.amount } }

    /// An EMI you ticked as paid by hand this month, and now the bank's SMS for it, days later: the SMS joins the
    /// ticked row instead of logging the EMI twice (S13). The bank's word for it ("EMI") or the loan's name, and
    /// about the same amount. Returns what to say, or nil.
    func absorbIntoTickedEMI(_ alert: ParsedAlert, hash: String, source: String) -> String? {
        guard alert.direction == .debit, alert.amount > 0 else { return nil }
        let named = { (emi: EMI) in MerchantNames.sameMerchant(self.recurringName(emi.name), self.recurringName(alert.name)) }
        let close = { (emi: EMI) in Ledger.close(alert.amount, emi.amount, percent: alert.isEMI ? 2 : 15) }
        for emi in planner.emis where emi.paidThisMonth && close(emi) && (alert.isEMI || named(emi)) {
            guard let row = txns.firstIndex(where: { $0.billID == "emi-\(emi.id)" && $0.monthsAgo == 0 && !$0.fromAlert }) else { continue }
            txns[row].rawText = alert.raw
            txns[row].rawHash = hash
            txns[row].source = source
            txns[row].total = alert.amount
            txns[row].share = alert.amount
            let message = "\(emi.name) EMI was already ticked as paid · your bank's SMS is now on it"
            showToast(message)
            return message
        }
        return nil
    }

    // MARK: Month end (S17)

    private var thisMonthText: String { DayCalendar.monthText(DayCalendar.anchor) }

    /// Last month's unspent money in the spending buckets, to roll over or send to a goal. Nil once dealt with this
    /// month, when the plan didn't run last month, or when nothing was left.
    var lastMonthLeftover: Int? {
        guard let plan, planner.monthEnd?.month != thisMonthText, pastLoggedMonths.contains(1) else { return nil }
        if let started = planner.planStarted, started >= AppCalendar.startOfMonth(todayDate) { return nil }
        let entries = spendEntries(monthsAgo: 1)
        let left = plan.buckets.filter { !$0.isSavings }.reduce(0) { total, bucket in
            let target = monthlyIncome * bucket.percent / 100
            let spent = entries.filter { self.bucketID(for: $0.txn, category: $0.category) == bucket.id }.reduce(0) { $0 + $1.amount }
            return total + max(0, target - spent)
        }
        return left > 0 ? left : nil
    }

    /// Last month's leftover added to this month's spending room, when it was rolled over.
    var rolledOver: Int {
        guard let choice = planner.monthEnd, choice.month == thisMonthText, choice.kind == .rollOver else { return 0 }
        return choice.amount
    }

    /// Rolls last month's leftover into this month: safe to spend goes up by it.
    func rollOverLeftover() {
        guard let left = lastMonthLeftover else { return }
        planner.monthEnd = MonthEndChoice(month: thisMonthText, kind: .rollOver, amount: left)
        showToast("\(inr(left)) rolled into \(monthName)")
    }

    /// Sends last month's leftover to a goal, counted as saved this month.
    func sendLeftover(toGoal goalID: String) {
        guard let left = lastMonthLeftover, goals.contains(where: { $0.id == goalID }) else { return }
        planner.monthEnd = MonthEndChoice(month: thisMonthText, kind: .goal, amount: left)
        addToGoal(goalID, amount: left)
    }

    /// Leaves it where it is.
    func leaveLeftover() {
        guard let left = lastMonthLeftover else { return }
        planner.monthEnd = MonthEndChoice(month: thisMonthText, kind: .leave, amount: left)
    }

    /// What a category's budget can be: its plan bucket's target less the other budgets in that bucket. Nil without
    /// a plan, or for a category in no bucket: then any budget goes (S16).
    func budgetRoom(for category: Category) -> Int? {
        guard let id = plan?.mapping[category], let bucket = bucket(id), !bucket.isSavings else { return nil }
        let others = categories(in: id).filter { $0 != category }.reduce(0) { $0 + (budgets[$1] ?? 0) }
        return max(0, target(bucket) - others)
    }

    func bucketName(of category: Category) -> String {
        plan?.mapping[category].flatMap { bucket($0) }?.name ?? "Its bucket"
    }

    /// A transfer to your own account that counts as saving: it's in saved this month (S25).
    func countsAsSaving(_ txnID: String) -> Bool { planner.savings.contains { $0.id == "tx-\(txnID)" } }

    func setCountsAsSaving(_ txnID: String, _ on: Bool) {
        planner.savings.removeAll { $0.id == "tx-\(txnID)" }
        guard on, let t = txn(txnID), t.kind == .transfer, t.monthsAgo == 0 else {
            if !on { showToast("No longer counted as saving") }
            return
        }
        planner.savings.append(SavingsEntry(id: "tx-\(txnID)", title: t.title, amount: t.total, day: t.day))
        showToast("\(inr(t.total)) counted as saved this month")
    }

    /// "₹1,200 over", "₹4,000 left", for the line under safe to spend.
    var safeToSpendNote: String? {
        var parts: [String] = []
        if overspent > 0 { parts.append("\(inr(overspent)) over the plan") }
        // "Taken off", not "counted": the line above the chart says the same payments aren't in the month's total yet.
        if waitingSpend > 0 { parts.append("\(inr(waitingSpend)) in To review already taken off") }
        if owedToYou > 0 {
            // Groups says the figure without loans; say how much of this one is a loan, so the two add up.
            let loans: Int = lentOutside
            parts.append(loans > 0 && loans < owedToYou ? "you're owed \(inr(owedToYou)), \(inr(loans)) of it lent" : "you're owed \(inr(owedToYou))")
        }
        if let started = partialFirstMonth {
            parts.append("first month from \(Calendar.india.component(.day, from: started)) \(monthShort), targets scaled")
        }
        guard !parts.isEmpty else { return nil }
        let line = parts.joined(separator: " · ")
        return line.prefix(1).uppercased() + line.dropFirst()
    }
}
