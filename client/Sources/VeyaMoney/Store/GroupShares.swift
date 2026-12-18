import Foundation

/// Your share of the group expenses you're in, as rows in Home (GE1, GE2), and the rounding every split shares
/// (GE4, GE7).
extension AppStore {
    // MARK: Your share in Home

    /// The Home row for your share of an expense someone else's phone added: the same id on every iPhone of yours,
    /// so two of them adding it at once make one row.
    nonisolated static func shareRowID(of expenseID: String) -> String { repeatID(of: expenseID, month: "share") }

    /// Whether you paid towards an expense or have a share of it.
    nonisolated static func involvesYou(_ expense: GroupExpense) -> Bool {
        (expense.splits["me"] ?? 0) > 0 || (expense.paidAmounts["me"] ?? 0) > 0
    }

    /// After a load: every expense this month that you're in has its row in Home, whoever added it (GE1), and every
    /// row follows its expense as it is now (GE2). A row whose expense was deleted, or that no longer has you in it,
    /// goes back to being a personal payment (or goes, when it was only ever your share). Someone else's expense
    /// whose row you deleted stays unlogged (`unloggedShares`). True when anything changed.
    @discardableResult
    func followGroupShares(gone: Set<String>) -> Bool {
        var byID: [String: GroupExpense] = [:]
        for expense in groupExpenses where byID[expense.id] == nil { byID[expense.id] = expense }
        var rows = txns
        var changed = false
        for index in rows.indices.reversed() {
            guard let expenseID = rows[index].groupExpenseID else { continue }
            if let expense = byID[expenseID], Self.involvesYou(expense) {
                var row = rows[index]
                Self.follow(&row, expense)
                if row != rows[index] {
                    rows[index] = row
                    changed = true
                }
            } else if byID[expenseID] != nil || gone.contains(expenseID)
                        || rows[index].groupID.map({ groups[$0] != nil }) == true {
                // Taken out of the split, or the expense was deleted (here, or by whoever else could).
                Self.unlink(&rows, at: index)
                changed = true
            }
            // Otherwise the whole group is gone from here (left, or deleted): the row stays as it is, the way
            // deleting a group leaves your share on Home.
        }
        let linked = Set(rows.compactMap(\.groupExpenseID))
        let ids = Set(rows.map(\.id))
        for expense in groupExpenses where expense.monthsAgo == 0 && Self.involvesYou(expense) && groups[expense.groupID] != nil
            && !linked.contains(expense.id) && !unloggedShares.contains(expense.id) {
            let id = Self.shareRowID(of: expense.id)
            guard !ids.contains(id) else { continue }
            var row = Txn(id: id, title: expense.title, total: expense.amount, share: 0, category: expense.category, source: "Group",
                          day: expense.day, minute: tick(), groupID: expense.groupID, groupExpenseID: expense.id,
                          notSpending: expense.reimbursed, monthsAgo: expense.monthsAgo)
            Self.follow(&row, expense)
            rows.insert(row, at: 0)
            changed = true
        }
        if changed { txns = rows }
        // Only expenses still here need remembering.
        let remembered = unloggedShares.filter { byID[$0] != nil }
        if remembered != unloggedShares { unloggedShares = remembered }
        return changed
    }

    /// A row as its expense says now. A payment caught from your bank keeps what the bank said (amount, day, where
    /// it came from); only your share and whether it counts follow the expense.
    private static func follow(_ row: inout Txn, _ expense: GroupExpense) {
        row.share = expense.splits["me"] ?? 0
        row.notSpending = expense.reimbursed
        row.groupID = expense.groupID
        guard !row.fromAlert else { return }
        row.title = expense.title
        row.total = expense.amount
        row.category = expense.category
        row.day = expense.day
        row.monthsAgo = expense.monthsAgo
        let iPaid = (expense.paidAmounts["me"] ?? 0) > 0
        let method = expense.payments.first { $0.person == "me" }?.method ?? expense.method
        if row.source == "Group", iPaid, let method { row.source = method }
    }

    /// The expense is gone, or you're not in it: a row that was only your share goes; a payment you made stays,
    /// as yours alone.
    private static func unlink(_ rows: inout [Txn], at index: Int) {
        if rows[index].source == "Group" {
            rows.remove(at: index)
        } else {
            rows[index].groupID = nil
            rows[index].groupExpenseID = nil
            rows[index].share = rows[index].total
        }
    }

    // MARK: Rounding (GE4, GE7)

    /// One person's share of an expense, owed to its payers in proportion to what each paid (GE4). The server does
    /// the same (`apportion` in `server/src/services/balances.ts`): round each part down, then hand out the rupees
    /// left one at a time, biggest remainder first, then whoever paid more, then by person. The parts always add up.
    nonisolated static func apportion(_ share: Int, among paid: [String: Int]) -> [String: Int] {
        let total = paid.values.reduce(0, +)
        guard total > 0, share != 0 else { return [:] }
        var out: [String: Int] = [:]
        var rests: [(person: String, rest: Int, paid: Int)] = []
        for (person, amount) in paid {
            let exact = share.multipliedFullWidth(by: amount)
            let (part, rest) = total.dividingFullWidth(exact)
            out[person] = part
            rests.append((person, rest, amount))
        }
        var left = share - out.values.reduce(0, +)
        let ranked = rests.sorted { a, b in
            a.rest != b.rest ? a.rest > b.rest : a.paid != b.paid ? a.paid > b.paid : a.person < b.person
        }
        for row in ranked where left > 0 {
            out[row.person, default: 0] += 1
            left -= 1
        }
        return out
    }

    /// Weights (percent, shares, what each person had) as whole rupees that add up to `total` (GE7): each rounded
    /// down, then the rupees left go to the biggest remainders. Equal remainders go by the group's order of people,
    /// starting `rotate` places along, so the same person doesn't always take the extra rupee.
    nonisolated static func wholeParts(_ weights: [String: Double], total: Int, order: [String], rotate: Int = 0) -> [String: Int] {
        let sum = weights.values.reduce(0, +)
        guard sum > 0, total > 0 else { return [:] }
        let people = order.filter { weights[$0] != nil } + weights.keys.filter { !order.contains($0) }.sorted()
        let start = people.isEmpty ? 0 : ((rotate % people.count) + people.count) % people.count
        let turn = Array(people[start...] + people[..<start])
        var out: [String: Int] = [:]
        var rests: [(person: String, rest: Double, place: Int)] = []
        for (place, person) in turn.enumerated() {
            let exact: Double = Double(total) * (weights[person] ?? 0) / sum
            let down: Double = exact.rounded(.down)
            out[person] = Int(down)
            // Rounded to a millionth: a third computed two ways must count as the same remainder.
            rests.append((person, ((exact - down) * 1_000_000).rounded(), place))
        }
        var left = total - out.values.reduce(0, +)
        for row in rests.sorted(by: { $0.rest != $1.rest ? $0.rest > $1.rest : $0.place < $1.place }) where left > 0 {
            out[row.person, default: 0] += 1
            left -= 1
        }
        return out.filter { $0.value > 0 }
    }

    /// Whether a split saved earlier is still a fair rounding of these weights (GE7): it adds up to `total`, and nobody
    /// is a rupee or more away from their exact part. Saving an expense again without changing its split keeps it
    /// as it was, instead of moving a rupee from one person to another.
    nonisolated static func stillFits(_ saved: [String: Int], weights: [String: Double], total: Int) -> Bool {
        let sum = weights.values.reduce(0, +)
        guard sum > 0, saved.values.reduce(0, +) == total else { return false }
        for person in Set(saved.keys).union(weights.keys) {
            let exact: Double = Double(total) * (weights[person] ?? 0) / sum
            if abs(Double(saved[person] ?? 0) - exact) >= 1 - 1e-9 { return false }
        }
        return true
    }

    /// A number that stays put for an expense, to rotate who takes the leftover rupee (GE7).
    nonisolated static func rotation(for seed: String) -> Int {
        seed.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
    }

    // MARK: Paise from older rows (GE11)

    /// An expense's parts from the server, in paise, as whole rupees that add up to the expense's amount in rupees.
    /// Group amounts are whole rupees (the server refuses anything else), but a row saved before that may have paise:
    /// each part is rounded down and the rupees left go to the biggest remainders, so the parts still add up.
    nonisolated static func wholeRupees(_ paise: [String: Int], total: Int) -> [String: Int] {
        guard paise.values.contains(where: { $0 % 100 != 0 }) || paise.values.reduce(0, +) != total * 100 else {
            return paise.mapValues { $0 / 100 }
        }
        var out = paise.mapValues { $0 / 100 }
        var left = total - out.values.reduce(0, +)
        for person in paise.keys.sorted(by: { (paise[$0]! % 100, $1) > (paise[$1]! % 100, $0) }) where left > 0 {
            out[person, default: 0] += 1
            left -= 1
        }
        return out
    }
}
