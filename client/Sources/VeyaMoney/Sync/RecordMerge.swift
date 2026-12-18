import Foundation

/// Two phones changed the same record (`settings/me`, `plan/me`) before either heard of the other's change.
/// Instead of the first save winning whole, the two are put together field by field against the copy both
/// started from: a field only one side changed takes that side's value; maps (balances by account, the
/// deleted-SMS list) and lists of things with an identity (accounts and cards, bills) are put together entry by
/// entry; lists that are sets (reminders sent, wallets, digits that aren't yours) are joined, each side's removals
/// kept (SY6); a balance both changed keeps the one with the newer date, whole; only a field both sides changed to
/// different values goes to this phone.
enum RecordMerge {
    /// The records merged this way. The rest are one thing each (a payment, a goal): the other phone's copy wins.
    static let mergeable: Set<String> = ["settings/me", "plan/me"]

    /// `base`: the server's copy this phone last saw (nil if none). `mine`: what this phone wants to save.
    /// `theirs`: what the server has now.
    static func merge(base: Any?, mine: Any?, theirs: Any?) -> Any? {
        if same(mine, base) { return theirs }
        if same(theirs, base) || same(mine, theirs) { return mine }
        if let mine = mine as? [String: Any], let theirs = theirs as? [String: Any] {
            // A balance is one reading of the account: never half of each. The later alert's wins.
            if let newer = newerBalance(mine, theirs) { return newer }
            return object(base: base as? [String: Any] ?? [:], mine: mine, theirs: theirs)
        }
        if let mine = mine as? [Any], let theirs = theirs as? [Any], let merged = list(base: base as? [Any] ?? [], mine: mine, theirs: theirs) {
            return merged
        }
        if let mine = mine as? [Any], let theirs = theirs as? [Any], let merged = set(base: base as? [Any] ?? [], mine: mine, theirs: theirs) {
            return merged
        }
        // Both changed one value two ways: this phone's change is the newer one it knows of.
        return mine
    }

    private static func object(base: [String: Any], mine: [String: Any], theirs: [String: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        for key in Set(mine.keys).union(theirs.keys).union(base.keys) {
            if let value = merge(base: base[key], mine: mine[key], theirs: theirs[key]) { out[key] = value }
        }
        return out
    }

    /// A list whose entries each have an identity (`identity`): put together entry by entry, this phone's order
    /// first, then the other's new ones. Nil when the entries have none (a list of words): it's taken whole.
    private static func list(base: [Any], mine: [Any], theirs: [Any]) -> [Any]? {
        let all = base + mine + theirs
        guard !all.isEmpty, all.allSatisfy({ identity($0) != nil }) else { return nil }
        func byID(_ items: [Any]) -> [String: Any] {
            var out: [String: Any] = [:]
            for item in items { if let id = identity(item) { out[id] = item } }
            return out
        }
        let b = byID(base), m = byID(mine), t = byID(theirs)
        var order: [String] = []
        for item in mine + theirs { if let id = identity(item), !order.contains(id) { order.append(id) } }
        return order.compactMap { merge(base: b[$0], mine: m[$0], theirs: t[$0]) }
    }

    /// SY6: a list of words with no repeats is a set (reminders sent, wallets, digits that aren't yours): what either
    /// side added is in, what either side took out of the copy both started from is out. This phone's order first.
    /// Nil for anything else (numbers, a list with repeats): it's taken whole.
    private static func set(base: [Any], mine: [Any], theirs: [Any]) -> [Any]? {
        guard let b = words(base), let m = words(mine), let t = words(theirs) else { return nil }
        let removed = Set(b).subtracting(m).union(Set(b).subtracting(t))
        var out: [String] = []
        for word in m + t where !removed.contains(word) && !out.contains(word) { out.append(word) }
        return out
    }

    private static func words(_ list: [Any]) -> [String]? {
        let words = list.compactMap { $0 as? String }
        guard words.count == list.count, Set(words).count == words.count else { return nil }
        return words
    }

    /// SY6: two readings of a balance (`AccountBalance`: an amount and the date of the alert that gave it): the one
    /// with the newer date. Nil when these aren't balances.
    private static func newerBalance(_ mine: [String: Any], _ theirs: [String: Any]) -> Any? {
        guard mine["amount"] is NSNumber, theirs["amount"] is NSNumber, mine["day"] != nil, theirs["day"] != nil,
              mine["date"] != nil || theirs["date"] != nil else { return nil }
        let when = { (balance: [String: Any]) -> Date in
            guard let text = balance["date"] as? String else { return .distantPast }
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return ISO8601DateFormatter().date(from: text) ?? fractional.date(from: text) ?? .distantPast
        }
        return when(theirs) > when(mine) ? theirs : mine
    }

    /// What an entry is, whatever its fields say now: its `id`, or for an account or card its bank and digits.
    static func identity(_ item: Any) -> String? {
        guard let object = item as? [String: Any] else { return nil }
        if let id = object["id"] as? String { return "id:\(id)" }
        if let bank = object["bank"] as? String, let digits = object["digits"] as? String { return "account:\(bank)-\(digits)" }
        return nil
    }

    private static func same(_ a: Any?, _ b: Any?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case (nil, _), (_, nil): return false
        case let (a?, b?): return Wire.fingerprint(a) == Wire.fingerprint(b)
        }
    }
}
