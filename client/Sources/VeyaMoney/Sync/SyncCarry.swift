import Foundation

// MARK: - SY2: values a newer version saved

// A category or kind this version has never seen (a newer one added it) reads as the nearest it knows, instead of
// making the whole payment unreadable. The original is kept: `Carry` puts it back when the row is saved unchanged.

extension Category {
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Category(rawValue: raw) ?? .other
    }
}

extension TxnKind {
    /// An unknown kind is read as a transfer: never counted as spending or income until a version that knows it does.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = TxnKind(rawValue: raw) ?? .transfer
    }
}

extension IncomeType {
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = IncomeType(rawValue: raw) ?? .other
    }
}

extension SettlementKind {
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = SettlementKind(rawValue: raw) ?? .settle
    }
}

// MARK: - SY1: fields a newer version saved

/// One phone can run an older version of the app than another. Whatever the newer one saved that this one doesn't
/// know (a field, a category) is carried through when this one saves the same record: the server's JSON is kept and
/// the fields this version knows are laid over it. For personal records, and for a group's, an expense's and a
/// settle-up's extra details.
@MainActor
enum Carry {
    /// A value this version reads as something it knows (`fallback`), and the values it really knows.
    struct Fallback {
        let fallback: String
        let known: Set<String>
    }

    static let category = Fallback(fallback: Category.other.rawValue, known: Set(Category.allCases.map(\.rawValue)))
    static let txnKind = Fallback(fallback: TxnKind.transfer.rawValue,
                                  known: ["expense", "received", "paidBack", "income", "refund", "transfer", "atm"])
    static let incomeType = Fallback(fallback: IncomeType.other.rawValue, known: Set(IncomeType.allCases.map(\.rawValue)))
    static let settlementKind = Fallback(fallback: SettlementKind.settle.rawValue, known: ["settle", "loan", "kitty", "onBehalf"])

    /// The fields of each record that read an unknown value as a fallback.
    static let fallbacks: [String: [String: Fallback]] = [
        "txn": ["category": category, "kind": txnKind, "incomeType": incomeType],
        "recurring": ["category": category, "kind": txnKind, "incomeType": incomeType],
        "rule": ["category": category],
    ]

    /// Keys the sync layer adds to a record itself.
    static let syncKeys: Set<String> = ["_order", MonthStamp.key, MonthRoll.key]

    private static var known: [String: Set<String>] = [:]

    /// The fields this version knows for one kind of record, from a value of its type: its stored properties, which
    /// are its JSON keys (an optional left empty is still one). Worked out once per kind.
    static func fields(_ name: String, _ sample: @autoclosure () -> Any, plus more: [Any] = []) -> Set<String> {
        if let kept = known[name] { return kept }
        var keys = syncKeys
        for value in [sample()] + more {
            keys.formUnion(Mirror(reflecting: value).children.compactMap(\.label))
        }
        known[name] = keys
        return keys
    }

    /// `mine` (what this version would save) laid over `server` (the server's JSON for it): the server's fields this
    /// version doesn't know stay, and a value read as a fallback that wasn't changed goes back to the original.
    static func over(_ mine: Any, server: Any?, known: Set<String>, fallbacks: [String: Fallback] = [:]) -> Any {
        guard var out = mine as? JSON, let server = server as? JSON else { return mine }
        for (key, value) in server {
            if let have = out[key] {
                if let rule = fallbacks[key], let theirs = original(have, server: value, rule) { out[key] = theirs }
            } else if !known.contains(key) {
                out[key] = value
            }
        }
        return out
    }

    /// The server's value when this version read it as the fallback and `mine` is still that: a category or kind
    /// a newer version saved. Nil to keep `mine`.
    static func original(_ mine: Any, server: Any?, _ rule: Fallback) -> String? {
        guard let theirs = server as? String, (mine as? String) == rule.fallback, !rule.known.contains(theirs) else { return nil }
        return theirs
    }
}
