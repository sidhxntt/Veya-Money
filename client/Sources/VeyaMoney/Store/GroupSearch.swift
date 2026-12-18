import Foundation

/// Searching and filtering a group's expenses (edge case R7): by name or note, by person, by category and by amount.
extension AppStore {
    /// Whether an expense matches what's typed and the picked person and category. A number matches the amount
    /// (₹1,200 or 1200, exactly or as its start), or someone's share; words match the name, the note, the category
    /// and the names of whoever paid or shares in it.
    func groupExpenseMatches(_ e: GroupExpense, query: String, person: String? = nil, category: Category? = nil) -> Bool {
        if let category, e.category != category { return false }
        if let person, e.paidAmounts[person] == nil, (e.splits[person] ?? 0) == 0 { return false }
        let words = query.lowercased().replacingOccurrences(of: "₹", with: " ").split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return true }
        let people = Set(e.paidAmounts.keys).union(e.splits.filter { $0.value > 0 }.keys)
        let text = ([e.title, e.note, e.category.label] + people.map { $0 == "me" ? "you me" : name($0) })
            .joined(separator: " ").lowercased()
        return words.allSatisfy { word in
            let digits = word.replacingOccurrences(of: ",", with: "")
            if let number = Int(digits) {
                let amounts = [e.amount] + Array(e.splits.values)
                return amounts.contains { $0 == number || String($0).hasPrefix(digits) }
            }
            return text.contains(word)
        }
    }
}
