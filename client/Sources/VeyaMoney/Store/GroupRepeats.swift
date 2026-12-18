import CryptoKit
import Foundation

/// A group expense that repeats every month (rent, Wi-Fi, the maid: edge case R4). The first one is the template
/// (`repeatMonthly`); on its day each month, whichever phone in the group opens the app first adds this month's copy
/// with the same split. The copy's id comes from the template and the month, so two phones add it only once (the
/// server keeps the first of the same id).
extension AppStore {
    /// This month's copy's id: a UUID made from the template's id and the month, the same on every phone.
    nonisolated static func repeatID(of templateID: String, month: String) -> String {
        var bytes = Array(SHA256.hash(data: Data("repeat:\(templateID):\(month)".utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x40  // version 4 layout
        bytes[8] = (bytes[8] & 0x3F) | 0x80  // RFC 4122 variant
        let hex = bytes.map { String(format: "%02x", $0) }.joined()
        let parts = [hex.prefix(8), hex.dropFirst(8).prefix(4), hex.dropFirst(12).prefix(4), hex.dropFirst(16).prefix(4), hex.dropFirst(20)]
        return parts.joined(separator: "-")
    }

    /// The template an expense repeats from: itself, or the one it was copied from.
    func repeatTemplate(of expense: GroupExpense) -> GroupExpense? {
        if expense.repeatMonthly == true { return expense }
        return expense.repeatOf.flatMap { id in groupExpenses.first { $0.id == id } }
    }

    /// Turns "Repeat monthly" on or off for an expense (on a copy, its template).
    func setExpenseRepeats(_ id: String, _ on: Bool) {
        guard let expense = groupExpenses.first(where: { $0.id == id }) else { return }
        let templateID = expense.repeatOf.flatMap { tid in groupExpenses.contains { $0.id == tid } ? tid : nil } ?? id
        guard let index = groupExpenses.firstIndex(where: { $0.id == templateID }) else { return }
        groupExpenses[index].repeatMonthly = on ? true : nil
        if !on, templateID != id { groupExpenses[index].repeatOf = nil }
        let expenseDay = groupExpenses[index].day
        showToast(on ? "\(expense.title) will be added on the \(Planner.ordinalDay(expenseDay)) of every month, split the same way"
                     : "\(expense.title) won't repeat any more")
        if on { runGroupRepeats() }
    }

    /// Adds this month's copy of every repeating expense whose day has come, once.
    func runGroupRepeats() {
        let month = DayCalendar.monthText(monthIndex)
        let days = daysInMonth(ago: 0)
        for template in groupExpenses where template.repeatMonthly == true && template.monthsAgo > 0 {
            guard let group = groups[template.groupID], min(template.day, days) <= today else { continue }
            let id = Self.repeatID(of: template.id, month: month)
            // Someone deleted this month's copy (rent wasn't due): that's "not this month", for everyone.
            guard !deletedGroupExpenseIDs.contains(id) else { continue }
            guard !groupExpenses.contains(where: { $0.id == id || ($0.repeatOf == template.id && $0.monthsAgo == 0) }) else { continue }
            // Everyone in the split still has to be in the group.
            let people = Set(template.splits.filter { $0.value > 0 }.keys).union(template.paidAmounts.keys)
            guard people.isSubset(of: Set(group.members)) else { continue }
            var copy = GroupExpense(id: id, groupID: template.groupID, title: template.title, amount: template.amount, paidBy: template.paidBy,
                                splits: template.splits, day: min(template.day, days), category: template.category, monthsAgo: 0)
            copy.note = template.note
            copy.method = template.method
            copy.payments = template.payments.map { ExpensePayment(id: "\(id)-\($0.person)", person: $0.person, amount: $0.amount, method: $0.method) }
            copy.items = template.items
            copy.extras = template.extras
            copy.discount = template.discount
            copy.reimbursed = template.reimbursed
            copy.repeatOf = template.id
            groupExpenses.insert(copy, at: 0)
            syncTxn(for: copy, source: "Group")
        }
    }
}
