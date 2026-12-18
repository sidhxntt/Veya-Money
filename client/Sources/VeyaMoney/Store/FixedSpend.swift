import SwiftUI

/// Fixed costs (rent, bills, EMIs, subscriptions, anything set to repeat) against day-to-day spending,
/// and a month-end estimate that counts fixed costs once instead of stretching them across the month.
extension AppStore {
    /// Subscriptions don't have a category of their own; their renewals land here.
    static let subscriptionCategory: Category = .fun

    // MARK: - What counts as fixed

    /// Your share of a row that's a fixed cost, by category.
    func fixedParts(_ t: Txn) -> [Category: Int] {
        guard isCounted(t) else { return [:] }
        let repeats = t.recurringID != nil || t.billID != nil
            || subscriptions.contains { MerchantNames.key($0.name) == MerchantNames.key(t.title) }
        if !t.parts.isEmpty {
            var out: [Category: Int] = [:]
            for part in t.parts where repeats || part.category == .bills { out[part.category, default: 0] += part.amount }
            return out
        }
        // Rent, electricity, Wi-Fi and the like are fixed even before you mark them as repeating.
        guard repeats || t.category == .bills else { return [:] }
        return [t.category: t.share]
    }

    func isFixed(_ t: Txn) -> Bool { !fixedParts(t).isEmpty }

    /// Fixed costs paid in a month, by category.
    func fixedByCategory(monthsAgo: Int) -> [Category: Int] {
        var out: [Category: Int] = [:]
        for t in txns where t.monthsAgo == monthsAgo {
            for (category, amount) in fixedParts(t) { out[category, default: 0] += amount }
        }
        return out
    }

    func fixedSpend(monthsAgo: Int) -> Int { fixedByCategory(monthsAgo: monthsAgo).values.reduce(0, +) }

    /// Everything else: food, shopping, travel and so on.
    func flexibleSpend(monthsAgo: Int) -> Int { max(0, monthTotal(ago: monthsAgo) - fixedSpend(monthsAgo: monthsAgo)) }

    // MARK: - Still to come this month

    /// One fixed cost that hasn't gone out yet this month.
    struct UpcomingFixed: Identifiable {
        let id: String
        let title: String
        let amount: Int
        let day: Int
        let category: Category
        let kind: String
        /// Its day has passed and it isn't paid: still counted until it's paid or skipped.
        var overdue = false
    }

    /// Bills, EMIs, subscriptions and your own monthly entries still due this month. A bill or EMI whose day has
    /// passed unpaid stays in, as overdue, until it's paid or skipped; a quarterly, yearly or one-off bill is in only
    /// in its own months.
    var upcomingFixed: [UpcomingFixed] {
        var out: [UpcomingFixed] = []
        for bill in bills where isOwed(bill) && !bill.notSpending {
            out.append(UpcomingFixed(id: "b\(bill.id)", title: bill.name, amount: bill.amount, day: bill.due, category: bill.category, kind: "Bill",
                                     overdue: isOverdue(bill)))
        }
        for emi in planner.emis where emi.isOwed {
            out.append(UpcomingFixed(id: "e\(emi.id)", title: "\(emi.name) EMI", amount: emi.amount, day: emi.day, category: .bills, kind: "EMI",
                                     overdue: emi.isOverdue(today: today)))
        }
        for sub in subscriptions {
            guard let day = renewalDay(sub) else { continue }
            // Renewed a day or two ago with no payment seen yet: still expected (`subscriptionAwaited`).
            let awaited = subscriptionAwaited(sub)
            guard day >= today || awaited else { continue }
            out.append(UpcomingFixed(id: "s\(sub.id)", title: sub.name, amount: subscriptionShare(sub), day: day,
                                     category: Self.subscriptionCategory, kind: "Subscription", overdue: awaited))
        }
        for entry in recurring where entry.enabled && !entry.skipped && entry.kind == .expense && entry.day >= today {
            guard !txns.contains(where: { $0.recurringID == entry.id && $0.monthsAgo == 0 }) else { continue }
            out.append(UpcomingFixed(id: "r\(entry.id)", title: entry.title, amount: entry.amount, day: entry.day,
                                     category: entry.category, kind: "Repeats"))
        }
        return out.sorted { $0.day < $1.day }
    }

    /// The total of `upcomingFixed`: like `stillDue`, plus your own monthly entries.
    var fixedStillDue: Int { upcomingFixed.reduce(0) { $0 + $1.amount } }

    // MARK: - Month-end estimate

    /// Fixed costs once (what's paid plus what's still due) and day-to-day spending at today's pace, or at last
    /// month's before the 5th (`PlanMath.projectedFlexible`).
    var projectedMonthSpend: Int {
        let last: Int? = pastLoggedMonths.contains(1) ? flexibleSpend(monthsAgo: 1) : nil
        let flexible = PlanMath.projectedFlexible(spent: flexibleSpend(monthsAgo: 0), day: today, days: daysInMonth(ago: 0),
                                                  lastMonth: last, lastMonthDays: daysInMonth(ago: 1))
        return fixedSpend(monthsAgo: 0) + fixedStillDue + flexible
    }

    /// The same estimate for one category, for budgets.
    func projectedSpend(_ category: Category) -> Int {
        let spent = spendByCategory(monthsAgo: 0)[category] ?? 0
        let fixed = min(spent, fixedByCategory(monthsAgo: 0)[category] ?? 0)
        let due = upcomingFixed.filter { $0.category == category }.reduce(0) { $0 + $1.amount }
        let lastSpent = spendByCategory(monthsAgo: 1)[category] ?? 0
        let last: Int? = pastLoggedMonths.contains(1) ? max(0, lastSpent - (fixedByCategory(monthsAgo: 1)[category] ?? 0)) : nil
        return fixed + due + PlanMath.projectedFlexible(spent: spent - fixed, day: today, days: daysInMonth(ago: 0),
                                                        lastMonth: last, lastMonthDays: daysInMonth(ago: 1))
    }
}
