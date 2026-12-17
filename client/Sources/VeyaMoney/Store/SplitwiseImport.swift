import Foundation

/// Moving over from Splitwise (edge case R10): a group's CSV export (Splitwise › group › Export as spreadsheet) becomes a
/// group here with the same people, expenses and balances.
///
/// The export has one row per expense: date, description, category, cost, currency, then one column per person with
/// their net for it (what they paid less their share). Payments are rows in the "Payment" category. Each expense comes
/// in with the people who were owed as payers and those who owed as the split, so every balance is exactly Splitwise's.
struct SplitwiseExport: Equatable, Sendable {
    struct Row: Equatable, Sendable {
        var year: Int
        var month: Int
        var day: Int
        var title: String
        var category: String
        /// In rupees.
        var cost: Int
        /// Each person's net for the row, in rupees, in `names` order. They add up to zero.
        var nets: [Int]
        var isPayment: Bool
    }

    var names: [String]
    var rows: [Row]
    /// Rows in another currency, left out (balances here are in rupees).
    var skipped: Int

    enum Failure: Error, Equatable { case notSplitwise, empty }

    /// Splits one CSV line, with quoted fields ("Dinner, drinks").
    static func fields(_ line: Substring) -> [String] {
        var out: [String] = []
        var field = ""
        var quoted = false
        var chars = line.makeIterator()
        while let c = chars.next() {
            if c == "\"" {
                if quoted, let next = chars.next() {
                    if next == "\"" { field.append("\"") } else {
                        quoted = false
                        if next == "," { out.append(field); field = "" } else { field.append(next) }
                    }
                } else { quoted.toggle() }
            } else if c == ",", !quoted {
                out.append(field)
                field = ""
            } else {
                field.append(c)
            }
        }
        out.append(field)
        return out.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// Rupees from "1,234.50" (rounded to the rupee).
    static func rupees(_ text: String) -> Int? {
        Double(text.replacingOccurrences(of: ",", with: "")).map { Int($0.rounded()) }
    }

    static func parse(_ text: String) throws -> SplitwiseExport {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: true)
        guard let header = lines.first.map(fields), header.count > 5,
              header[0].lowercased() == "date", header[1].lowercased() == "description", header[3].lowercased() == "cost" else {
            throw Failure.notSplitwise
        }
        let names = Array(header[5...]).filter { !$0.isEmpty }
        var rows: [Row] = []
        var skipped = 0
        for line in lines.dropFirst() {
            let f = fields(line)
            guard f.count >= 5 + names.count else { continue }
            let date = f[0].split(separator: "-").compactMap { Int($0) }
            // The last line is the total balance, with no date of its own that counts.
            guard date.count == 3, f[1].lowercased() != "total balance" else { continue }
            guard f[4].isEmpty || f[4].uppercased() == "INR" else { skipped += 1; continue }
            var nets = (0..<names.count).map { rupees(f[5 + $0]) ?? 0 }
            // Rounding to whole rupees can leave a rupee over: it goes to the biggest net, so the row still adds up.
            let off = nets.reduce(0, +)
            if off != 0, let i = nets.indices.max(by: { abs(nets[$0]) < abs(nets[$1]) }) { nets[i] -= off }
            guard nets.contains(where: { $0 != 0 }) else { continue }
            rows.append(Row(year: date[0], month: date[1], day: date[2], title: f[1].isEmpty ? "Expense" : f[1], category: f[2],
                            cost: rupees(f[3]) ?? 0, nets: nets, isPayment: f[2].lowercased() == "payment"))
        }
        guard !rows.isEmpty else { throw Failure.empty }
        return SplitwiseExport(names: names, rows: rows, skipped: skipped)
    }

    /// Splitwise's categories, as this app's.
    static func category(_ name: String) -> Category {
        let n = name.lowercased()
        if n.contains("dining") || n.contains("food") || n.contains("restaurant") { return .food }
        if n.contains("liquor") || n.contains("drink") { return .drinks }
        if n.contains("grocer") { return .groceries }
        if n.contains("rent") || n.contains("mortgage") || n.contains("electric") || n.contains("water") || n.contains("utilit")
            || n.contains("internet") || n.contains("phone") || n.contains("tv") || n.contains("heat") || n.contains("insurance") { return .bills }
        if n.contains("gas/fuel") || n.contains("fuel") { return .fuel }
        if n.contains("taxi") || n.contains("bus") || n.contains("plane") || n.contains("train") || n.contains("car") || n.contains("parking") || n.contains("transport") { return .travel }
        if n.contains("hotel") { return .stay }
        if n.contains("movie") || n.contains("music") || n.contains("game") || n.contains("sport") || n.contains("entertain") { return .fun }
        if n.contains("medical") || n.contains("health") { return .health }
        if n.contains("gift") { return .gifts }
        if n.contains("cloth") || n.contains("electronics") || n.contains("household") || n.contains("furniture") { return .shopping }
        return .other
    }
}

extension AppStore {
    /// Makes a group from a Splitwise export. `me`: which column is you. People already here with the same name are
    /// reused; the rest are added. Returns the new group's id.
    @discardableResult
    func importSplitwise(_ export: SplitwiseExport, me: Int, name: String) -> String {
        var personFor: [Int: String] = [me: "me"]
        for (i, who) in export.names.enumerated() where i != me {
            if let known = people.values.first(where: { $0.id != "me" && !$0.isGuest && $0.name.caseInsensitiveCompare(who) == .orderedSame }) {
                personFor[i] = known.id
            } else {
                let id = nextID("p")
                let initials = who.split(separator: " ").compactMap(\.first).prefix(2).map { String($0).uppercased() }.joined()
                people[id] = Person(id: id, name: who, initials: initials.isEmpty ? "?" : initials, upi: "")
                personFor[i] = id
            }
        }
        let members = export.names.indices.filter { $0 != me }.compactMap { personFor[$0] }
        let groupID = createGroup(name: name, colorIndex: 2, members: members, tripMode: false)
        for row in export.rows {
            let ago = max(0, monthIndex - (row.year * 12 + row.month - 1))
            var owed: [String: Int] = [:], owes: [String: Int] = [:]
            for (i, net) in row.nets.enumerated() {
                guard let person = personFor[i] else { continue }
                if net > 0 { owed[person] = net } else if net < 0 { owes[person] = -net }
            }
            if row.isPayment {
                // Whoever paid has the plus: money went from them to whoever has the minus.
                for (to, amount) in owes {
                    guard let from = owed.max(by: { $0.value < $1.value })?.key else { continue }
                    settlements.append(Settlement(id: nextID("s"), groupID: groupID, from: from, to: to, amount: amount,
                                                  day: row.day, monthsAgo: ago, note: "From Splitwise"))
                }
                continue
            }
            let amount = owed.values.reduce(0, +)
            let payers = owed.sorted { $0.value > $1.value }
            let id = nextID("e")
            var expense = GroupExpense(id: id, groupID: groupID, title: row.title, amount: amount, paidBy: payers.first?.key ?? "me",
                                       splits: owes, day: row.day, category: SplitwiseExport.category(row.category), monthsAgo: ago)
            if payers.count > 1 {
                expense.payments = payers.map { ExpensePayment(id: "\(id)-\($0.key)", person: $0.key, amount: $0.value, method: "UPI") }
            }
            expense.note = "From Splitwise" + (row.cost != amount ? " · cost \(inrShown(row.cost)), shown as what was owed" : "")
            // History, not new spending: it stays out of the Logger.
            groupExpenses.insert(expense, at: 0)
        }
        showToast("\(name) imported · \(export.rows.count) entries" + (export.skipped > 0 ? " · \(export.skipped) in another currency left out" : ""))
        return groupID
    }
}
