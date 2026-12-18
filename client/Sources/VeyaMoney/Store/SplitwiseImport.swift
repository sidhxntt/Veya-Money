import Foundation

/// Moving over from Splitwise (edge case R10): a group's CSV export (Splitwise › group › Export as spreadsheet) becomes a
/// group here with the same people, expenses and balances.
///
/// The export has one row per expense: date, description, category, cost, currency, then one column per person with
/// their net for it (what they paid less their share). Payments are rows in the "Payment" category, and the last line
/// is Splitwise's own "Total balance". Each expense comes in at its cost, with the people who were owed as payers, those
/// who owed in the split, and the payers' own share as the cost less what the others owe (SW5).
///
/// Files opened and saved again in Excel, Numbers or Google Sheets read too (SW3): the byte-order mark, semicolons or
/// tabs between fields, dates with slashes or dots, amounts with ₹ or brackets, and headers in other words (the columns
/// are then taken by position). A description with a line break in it stays one row (SW4).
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
    /// The currencies those rows were in ("USD", "EUR").
    var otherCurrencies: [String] = []
    /// Rows that couldn't be read (no date, a broken line, an amount that isn't one), left out (SW4).
    var unreadable: Int = 0
    /// The first few of those, by description, so the review can name them.
    var unreadableTitles: [String] = []
    /// Rows where nobody owed anybody anything (someone's own spend): there's nothing in them to bring in.
    var nothingOwed: Int = 0
    /// Splitwise's own "Total balance" line in rupees, each person's in paise, in `names` order (SW6). Nil without one.
    var totals: [Int]? = nil

    enum Failure: Error, Equatable { case notSplitwise, empty }

    /// Rows that had money in them and were left out.
    var leftOut: Int { skipped + unreadable }

    /// Each person's balance as it comes in, in rupees, `names` order.
    var balances: [Int] {
        var out = [Int](repeating: 0, count: names.count)
        for row in rows { for (i, net) in row.nets.enumerated() where i < out.count { out[i] += net } }
        return out
    }

    /// The people whose balance here isn't Splitwise's own "Total balance" by a rupee or more (SW6): index, Splitwise's in
    /// paise, and the one here in rupees.
    var differences: [(index: Int, splitwise: Int, here: Int)] {
        guard let totals else { return [] }
        let here = balances
        return names.indices.compactMap { i in
            guard i < totals.count, abs(here[i] * 100 - totals[i]) >= 100 else { return nil }
            return (i, totals[i], here[i])
        }
    }

    // MARK: Reading the file

    /// The file's text: UTF-8 (with or without the mark Excel puts first), UTF-16 (Excel's "Unicode text"), or the
    /// Windows code page Excel writes plain CSV in.
    static func text(_ data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { return String(data: data, encoding: .utf16) }
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1)
    }

    /// Splits the whole file into rows of fields. Quoted fields may hold the separator, doubled quotes and line breaks
    /// (a description typed on two lines). `swallowed`: lines lost to a quote that's never closed.
    static func records(_ text: String, separator: Unicode.Scalar = ",") -> (rows: [[String]], swallowed: Int) {
        var scalars = Array(text.unicodeScalars)
        if scalars.first == "\u{FEFF}" { scalars.removeFirst() }
        var rows: [[String]] = []
        var row: [String] = []
        var field = String.UnicodeScalarView()
        var quoted = false
        var started = false
        func endField() {
            row.append(String(field).trimmingCharacters(in: .whitespaces))
            field = String.UnicodeScalarView()
            started = false
        }
        func endRow() {
            endField()
            if !row.allSatisfy(\.isEmpty) { rows.append(row) }
            row = []
        }
        var i = 0
        while i < scalars.count {
            let c = scalars[i]
            let next: Unicode.Scalar? = i + 1 < scalars.count ? scalars[i + 1] : nil
            if quoted {
                if c == "\"" {
                    if next == "\"" { field.append("\""); i += 1 } else { quoted = false }
                } else if c == "\r" {
                    field.append("\n")
                    if next == "\n" { i += 1 }
                } else {
                    field.append(c)
                }
            } else if c == "\"", !started {
                quoted = true
                started = true
            } else if c == separator {
                endField()
            } else if c == "\n" || c == "\r" {
                if c == "\r", next == "\n" { i += 1 }
                endRow()
            } else {
                if c != " " { started = true }
                field.append(c)
            }
            i += 1
        }
        let swallowed = quoted ? String(field).filter { $0 == "\n" }.count : 0
        if !field.isEmpty || !row.isEmpty { endRow() }
        return (rows, swallowed)
    }

    /// Splits one CSV line, with quoted fields ("Dinner, drinks").
    static func fields(_ line: Substring) -> [String] {
        records(String(line)).rows.first ?? [""]
    }

    /// Comma, semicolon (Excel in much of Europe) or tab (Excel's "Unicode text"): whichever the header line has most of.
    static func separator(_ text: String) -> Unicode.Scalar {
        let first = text.prefix { $0 != "\n" && $0 != "\r\n" && $0 != "\r" }
        let counts: [(Unicode.Scalar, Int)] = [(",", first.filter { $0 == "," }.count), (";", first.filter { $0 == ";" }.count),
                                              ("\t", first.filter { $0 == "\t" }.count)]
        return counts.max { $0.1 < $1.1 }.map { $0.1 > 0 ? $0.0 : "," } ?? ","
    }

    /// Paise from "1,234.50", "₹1,234.50", "(300.00)", "-300", or "1.234,50" in a file whose decimal mark is a comma.
    static func paise(_ text: String, decimalComma: Bool = false) -> Int? {
        var t = text.trimmingCharacters(in: .whitespaces)
        var negative = false
        if t.hasPrefix("("), t.hasSuffix(")") { negative = true; t = String(t.dropFirst().dropLast()) }
        t = String(t.filter { "0123456789.,-".contains($0) })
        if t.hasPrefix("-") { negative.toggle(); t.removeFirst() } else if t.hasSuffix("-") { negative.toggle(); t.removeLast() }
        guard !t.isEmpty, !t.contains("-"), t.contains(where: \.isNumber) else { return nil }
        let dots = t.filter { $0 == "." }.count, commas = t.filter { $0 == "," }.count
        var decimal: Character?
        if dots > 0, commas > 0 {
            decimal = t.lastIndex(of: ".")! > t.lastIndex(of: ",")! ? "." : ","
        } else if dots == 1 {
            decimal = "."
        } else if commas == 1, decimalComma, let comma = t.lastIndex(of: ","), t[t.index(after: comma)...].count != 3 {
            decimal = ","
        }
        var whole = t, fraction = ""
        if let decimal, let mark = t.lastIndex(of: decimal) {
            whole = String(t[..<mark])
            fraction = String(t[t.index(after: mark)...])
        }
        whole = whole.filter(\.isNumber)
        guard fraction.allSatisfy(\.isNumber), let units = Int(whole.isEmpty ? "0" : whole) else { return nil }
        let digits = Array(fraction) + ["0", "0", "0"]
        let cents = Int(String(digits[0..<2]))!
        let up = Int(String(digits[2]))! >= 5 ? 1 : 0
        let value = units * 100 + cents + up
        return negative ? -value : value
    }

    /// Rupees from "1,234.50" (rounded to the rupee).
    static func rupees(_ text: String) -> Int? {
        paise(text).map(roundToRupees)
    }

    /// Paise to the nearest rupee, halves away from zero.
    static func roundToRupees(_ paise: Int) -> Int {
        paise >= 0 ? (paise + 50) / 100 : -((-paise + 50) / 100)
    }

    /// Paise to rupees for amounts that must add up to zero (a row's nets, or everyone's balance): each is rounded,
    /// then the rupee or two that rounding leaves over is taken from (or given to) whoever was rounded furthest that way.
    /// Someone at zero stays at zero.
    static func zeroSumRupees(_ paise: [Int]) -> [Int] {
        var out = paise.map(roundToRupees)
        var off = out.reduce(0, +)
        let inRow = paise.indices.filter { paise[$0] != 0 }
        while off != 0, !inRow.isEmpty {
            // How far each was rounded the way the total is off.
            let lean: (Int) -> Int = { i in off > 0 ? out[i] * 100 - paise[i] : paise[i] - out[i] * 100 }
            guard let i = inRow.max(by: { lean($0) < lean($1) }) else { break }
            out[i] += off > 0 ? -1 : 1
            off += off > 0 ? -1 : 1
        }
        return out
    }

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    /// The parts of a date: "2026-10-02" as Splitwise writes it, "2026/10/02", "02/10/2026" or "10/02/26" as a
    /// spreadsheet saves it, "02-Oct-2026", with any time after it. `dayFirst` settles 02/10 (it is in India).
    static func date(_ text: String, dayFirst: Bool = true) -> (year: Int, month: Int, day: Int)? {
        let main = text.split(whereSeparator: { $0 == " " || $0 == "T" }).first.map(String.init) ?? ""
        let parts = main.split(whereSeparator: { "-/.".contains($0) }).map(String.init)
        guard parts.count == 3 else { return nil }
        func month(_ part: String) -> Int? { Int(part) ?? months.firstIndex(of: String(part.prefix(3)).lowercased()).map { $0 + 1 } }
        var year: Int, mon: Int, day: Int
        if parts[0].count == 4 {
            guard let y = Int(parts[0]), let m = month(parts[1]), let d = Int(parts[2]) else { return nil }
            (year, mon, day) = (y, m, d)
        } else {
            guard let a = Int(parts[0]) ?? month(parts[0]), let b = month(parts[1]), let c = Int(parts[2]) else { return nil }
            year = c < 100 ? 2000 + c : c
            // A month written as a word is the month, wherever it is.
            if Int(parts[1]) == nil { (day, mon) = (a, b) } else if Int(parts[0]) == nil { (mon, day) = (a, b) } else { (day, mon) = dayFirst ? (a, b) : (b, a) }
        }
        guard (1...12).contains(mon), (1...31).contains(day), (1990...2100).contains(year) else { return nil }
        return (year, mon, day)
    }

    /// Whether the file's dates with slashes put the day first: a part over 12 settles it; otherwise day first, as in India.
    static func dayFirst(_ dates: [String]) -> Bool {
        for text in dates {
            let main = text.split(separator: " ").first.map(String.init) ?? ""
            let parts = main.split(whereSeparator: { "-/.".contains($0) }).compactMap { Int($0) }
            guard parts.count == 3, String(main.prefix { $0.isNumber }).count != 4 else { continue }
            if parts[0] > 12 { return true }
            if parts[1] > 12 { return false }
        }
        return true
    }

    static func parse(_ text: String) throws -> SplitwiseExport {
        let separator = separator(text)
        let decimalComma = separator != ","
        let (records, swallowed) = records(text, separator: separator)
        guard let header = records.first?.map({ $0.lowercased() }), header.count > 5 else { throw Failure.notSplitwise }
        // Columns by name, as Splitwise writes them; failing that (another language, a renamed header), by position.
        func column(_ name: String, _ position: Int) -> Int { header.firstIndex { $0 == name || $0.hasPrefix(name + " ") } ?? position }
        let dateAt = column("date", 0), titleAt = column("description", 1), categoryAt = column("category", 2)
        let costAt = column("cost", 3), currencyAt = column("currency", 4)
        let firstPerson = max(dateAt, titleAt, categoryAt, costAt, currencyAt) + 1
        let people: [(column: Int, name: String)] = (firstPerson..<max(firstPerson, header.count))
            .compactMap { records[0][$0].isEmpty ? nil : ($0, records[0][$0]) }
        guard !people.isEmpty else { throw Failure.notSplitwise }
        let body = records.dropFirst()
        let order = dayFirst(body.map { $0[safe: dateAt] ?? "" })
        // Not a Splitwise export (or not one this can read) unless some row has a date and a cost where they should be.
        guard body.contains(where: { date($0[safe: dateAt] ?? "", dayFirst: order) != nil && paise($0[safe: costAt] ?? "", decimalComma: decimalComma) != nil })
        else { throw Failure.notSplitwise }

        var out = SplitwiseExport(names: people.map(\.name), rows: [], skipped: 0)
        out.unreadable = swallowed
        var exact: [(row: Row, nets: [Int])] = []
        func unreadable(_ record: [String]) {
            out.unreadable += 1
            let title = (record[safe: titleAt] ?? "").replacingOccurrences(of: "\n", with: " ")
            if !title.isEmpty, out.unreadableTitles.count < 3 { out.unreadableTitles.append(title) }
        }
        for record in body {
            let title = (record[safe: titleAt] ?? "").replacingOccurrences(of: "\n", with: " ")
            let currency = (record[safe: currencyAt] ?? "").uppercased()
            let rupee = currency.isEmpty || currency == "INR" || currency == "₹"
            if title.lowercased() == "total balance" {
                // Splitwise's own last line: everyone's balance, one line per currency.
                if rupee {
                    let totals = people.map { paise(record[safe: $0.column] ?? "", decimalComma: decimalComma) }
                    if totals.contains(where: { $0 != nil }) { out.totals = totals.map { $0 ?? 0 } }
                }
                continue
            }
            guard let day = date(record[safe: dateAt] ?? "", dayFirst: order), let cost = paise(record[safe: costAt] ?? "", decimalComma: decimalComma) else {
                unreadable(record)
                continue
            }
            guard rupee else {
                out.skipped += 1
                if !out.otherCurrencies.contains(currency) { out.otherCurrencies.append(currency) }
                continue
            }
            var nets: [Int] = []
            for person in people {
                let cell = record[safe: person.column] ?? ""
                if cell.isEmpty { nets.append(0); continue }
                guard let value = paise(cell, decimalComma: decimalComma) else { break }
                nets.append(value)
            }
            // A short or broken row: its nets would be wrong, so it's left out and counted. Splitwise's own add up to
            // zero, give or take a paisa each.
            guard nets.count == people.count, abs(nets.reduce(0, +)) <= people.count else {
                unreadable(record)
                continue
            }
            guard nets.contains(where: { $0 != 0 }) else {
                out.nothingOwed += 1
                continue
            }
            let category = record[safe: categoryAt] ?? ""
            exact.append((Row(year: day.year, month: day.month, day: day.day, title: title.isEmpty ? "Expense" : title, category: category,
                              cost: roundToRupees(cost), nets: zeroSumRupees(nets), isPayment: category.lowercased() == "payment"), nets))
        }
        reconcile(&exact)
        for (row, _) in exact {
            if row.nets.contains(where: { $0 != 0 }) { out.rows.append(row) } else { out.nothingOwed += 1 }
        }
        guard !out.rows.isEmpty else { throw Failure.empty }
        return out
    }

    /// Rounding each row to rupees can leave someone's balance a few rupees off the paise one over hundreds of rows. This
    /// moves a rupee at a time between two people, each time in an earlier row they share (latest first, so no one row
    /// takes more than its rupee), until each balance is its paise total rounded.
    private static func reconcile(_ rows: inout [(row: Row, nets: [Int])]) {
        guard let count = rows.first?.nets.count else { return }
        var exact = [Int](repeating: 0, count: count), shown = exact
        for (row, nets) in rows {
            for i in 0..<count { exact[i] += nets[i]; shown[i] += row.nets[i] }
        }
        let target = zeroSumRupees(exact)
        var drift = (0..<count).map { target[$0] - shown[$0] }
        var cursor = rows.count - 1
        var tries = 0
        while tries < 10_000, let up = drift.firstIndex(where: { $0 > 0 }), let down = drift.firstIndex(where: { $0 < 0 }) {
            tries += 1
            // Both in it, and neither drops out of it or changes side.
            var found: Int?
            for step in 0..<rows.count {
                let k = (cursor - step + rows.count) % rows.count
                let n = rows[k].row.nets
                if n[up] != 0, n[down] != 0, n[up] + 1 != 0, n[down] - 1 != 0 { found = k; break }
            }
            guard let k = found else { break }
            rows[k].row.nets[up] += 1
            rows[k].row.nets[down] -= 1
            drift[up] -= 1
            drift[down] += 1
            cursor = (k - 1 + rows.count) % rows.count
        }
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

    // MARK: Who's who (SW2)

    /// Who a column of the file is, as answered before anything is made.
    enum Same: Hashable, Sendable {
        /// Someone already in your People.
        case person(String)
        /// The same person as an earlier column with the same name (one person with two Splitwise accounts).
        case column(Int)
        /// Someone new.
        case new
    }

    /// A column whose name is someone already in your People, or another column's: "Same Rahul?" is asked for it.
    struct Match: Equatable, Sendable {
        var column: Int
        /// People ids, from your People.
        var people: [String]
        /// Earlier columns with the same name.
        var columns: [Int]
    }

    /// A name as compared: no case, accents or extra spaces.
    static func key(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The same name, or the same first name when one of the two is only a first name ("Rahul" and "Rahul Mehta").
    static func mayBeSame(_ a: String, _ b: String) -> Bool {
        let x = key(a), y = key(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        if x == y { return true }
        let xs = x.split(separator: " "), ys = y.split(separator: " ")
        return (xs.count == 1 || ys.count == 1) && xs.first == ys.first
    }
}

extension AppStore {
    /// Every column besides yours that might be someone already here: a person in your People by the same name, or an
    /// earlier column by the same name.
    func splitwiseMatches(_ export: SplitwiseExport, me: Int?) -> [SplitwiseExport.Match] {
        let known = people.values.filter { $0.id != "me" && !$0.isGuest && !isKitty($0.id) }.sorted { $0.name < $1.name }
        return export.names.indices.compactMap { i in
            guard i != me else { return nil }
            let who = export.names[i]
            let people = known.filter { SplitwiseExport.mayBeSame($0.name, who) }.map(\.id)
            let columns = export.names.indices.filter { $0 < i && $0 != me && SplitwiseExport.key(export.names[$0]) == SplitwiseExport.key(who) }
            return people.isEmpty && columns.isEmpty ? nil : SplitwiseExport.Match(column: i, people: people, columns: columns)
        }
    }

    /// The column that's most likely you: the one with your own name, when exactly one has it.
    func splitwiseMe(_ export: SplitwiseExport) -> Int? {
        let mine = export.names.indices.filter { SplitwiseExport.key(export.names[$0]) == SplitwiseExport.key(me.name) }
        return mine.count == 1 ? mine[0] : nil
    }

    /// A group you already have with this name and as many people: importing would make a second one (SW1).
    func splitwiseTwin(_ export: SplitwiseExport, name: String) -> FinGroup? {
        let wanted = SplitwiseExport.key(name)
        return groups.values.first { SplitwiseExport.key($0.name) == wanted && $0.members.count == export.names.count }
    }

    /// Makes a group from a Splitwise export. `me`: which column is you. `same`: who each matched column is (asked
    /// first, SW2); a column without an answer is someone new. Returns the new group's id.
    @discardableResult
    func importSplitwise(_ export: SplitwiseExport, me: Int, name: String, same: [Int: SplitwiseExport.Same] = [:]) -> String {
        var personFor: [Int: String] = [me: "me"]
        var made: [String: Int] = [:]
        for (i, who) in export.names.enumerated() where i != me {
            switch same[i] {
            case .person(let id) where people[id] != nil:
                personFor[i] = id
                continue
            case .column(let earlier):
                if let id = personFor[earlier] { personFor[i] = id; continue }
            default: break
            }
            // Two new people with one name: the second is "Rahul 2", so they can be told apart.
            let base = who.trimmingCharacters(in: .whitespaces)
            made[SplitwiseExport.key(base), default: 0] += 1
            let count = made[SplitwiseExport.key(base)] ?? 1
            let shown = count > 1 ? "\(base) \(count)" : base
            let id = nextID("p")
            let initials = shown.split(separator: " ").compactMap(\.first).prefix(2).map { String($0).uppercased() }.joined()
            people[id] = Person(id: id, name: shown, initials: initials.isEmpty ? "?" : initials, upi: "")
            personFor[i] = id
        }
        var members: [String] = []
        for i in export.names.indices where i != me {
            if let id = personFor[i], id != "me", !members.contains(id) { members.append(id) }
        }
        let groupID = createGroup(name: name, colorIndex: 2, members: members, tripMode: false)
        var expenses: [GroupExpense] = []
        var payments: [Settlement] = []
        for row in export.rows {
            let ago = max(0, monthIndex - (row.year * 12 + row.month - 1))
            // Each person's net for the row (two columns found to be one person add up).
            var net: [String: Int] = [:]
            for (i, value) in row.nets.enumerated() {
                guard let person = personFor[i] else { continue }
                net[person, default: 0] += value
            }
            let owed = net.filter { $0.value > 0 }
            let owes = net.filter { $0.value < 0 }.mapValues { -$0 }
            if row.isPayment {
                // Whoever paid has the plus: money went from them to whoever has the minus.
                for (to, amount) in owes.sorted(by: { $0.key < $1.key }) {
                    guard let from = owed.max(by: { $0.value < $1.value })?.key else { continue }
                    payments.append(Settlement(id: nextID("s"), groupID: groupID, from: from, to: to, amount: amount,
                                               day: row.day, monthsAgo: ago, note: "From Splitwise"))
                }
                continue
            }
            guard !owed.isEmpty else { continue }
            let owedTotal = owed.values.reduce(0, +)
            var paid = owed
            var splits = owes
            // The payers' own share (SW5): the cost less what the others owe, between the payers by what they're owed.
            let theirs = row.cost - owedTotal
            if theirs > 0 {
                let payers = owed.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
                var left = theirs
                for (index, payer) in payers.enumerated() {
                    let share = index == payers.count - 1 ? left : theirs * payer.value / owedTotal
                    left -= share
                    guard share > 0 else { continue }
                    splits[payer.key, default: 0] += share
                    paid[payer.key, default: 0] += share
                }
            }
            let amount = paid.values.reduce(0, +)
            let payers = paid.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            let id = nextID("e")
            var expense = GroupExpense(id: id, groupID: groupID, title: row.title, amount: amount, paidBy: payers.first?.key ?? "me",
                                       splits: splits, day: row.day, category: SplitwiseExport.category(row.category), monthsAgo: ago)
            if payers.count > 1 {
                expense.payments = payers.map { ExpensePayment(id: "\(id)-\($0.key)", person: $0.key, amount: $0.value, method: "UPI") }
            }
            expense.note = "From Splitwise" + (theirs < 0 ? " · cost \(inrShown(row.cost)), shown as what was owed" : "")
            expenses.append(expense)
        }
        // History, not new spending: it stays out of the Logger.
        groupExpenses.insert(contentsOf: expenses.reversed(), at: 0)
        settlements.append(contentsOf: payments)
        var said = "\(name) imported · \(export.rows.count) entries"
        if export.leftOut > 0 { said += " · \(export.leftOut) \(export.leftOut == 1 ? "row" : "rows") left out" }
        showToast(said)
        return groupID
    }
}
