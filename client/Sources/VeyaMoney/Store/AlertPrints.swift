import Foundation

/// What tells one bank message from another, without its words: its UPI reference, a hash of how it's phrased, and
/// whether it's a biller's thank-you. Enough to see that two differently worded SMS are about one payment.
struct AlertPrint: Codable, Equatable, Sendable {
    var reference: String?
    var wording: String
    var fromBiller: Bool

    init(_ text: String) {
        let lower = text.lowercased()
        reference = Self.reference(in: text)
        // The words alone: no figures, dates, references or anything else with a digit in it.
        let words = lower.split { $0.isWhitespace || $0 == "." || $0 == "," || $0 == ":" }.filter { !$0.contains(where: \.isNumber) }
        wording = Txn.alertHash(words.joined(separator: " "))
        fromBiller = AlertParser.isBillerNote(lower)
    }

    /// The 12-digit UPI or IMPS reference in a message. (Twelve digits starting 91 and then 6 to 9 is a phone number.)
    static func reference(in text: String) -> String? {
        AlertParser.firstMatch(#"(?<![\dx*])((?!91[6-9])\d{12})(?!\d)"#, in: text)
    }

    /// Whether this and another message with the same amount are about one payment. The reference settles it when both
    /// give one. Otherwise: a biller's thank-you goes with the bank's debit within two days, and two messages a few
    /// minutes apart are one payment only if they're worded differently. The same wording again is a second payment.
    func samePayment(as other: AlertPrint, minutesApart: Int, namesFit: Bool) -> Bool {
        if let reference, let theirs = other.reference { return reference == theirs }
        guard wording != other.wording else { return false }
        if fromBiller != other.fromBiller { return minutesApart <= 2 * 1440 }
        return namesFit && minutesApart <= 5
    }
}

/// The prints of the last payments logged from SMS, on this iPhone. The message itself goes when the account reloads
/// (it never reaches the server), and a second SMS can arrive after iOS has closed the app in between.
@MainActor
enum AlertPrints {
    private static let key = "alertPrints"
    private static let most = 60

    private struct Entry: Codable {
        let id: String
        let print: AlertPrint
    }

    private static var entries: [Entry] = {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }()

    static func remember(_ id: String, _ text: String) {
        entries.removeAll { $0.id == id }
        entries.append(Entry(id: id, print: AlertPrint(text)))
        entries = Array(entries.suffix(most))
        UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: key)
    }

    static func of(_ t: Txn) -> AlertPrint? {
        t.rawText.map { AlertPrint($0) } ?? entries.first { $0.id == t.id }?.print
    }

    /// Signing out.
    static func clear() {
        entries = []
        UserDefaults.standard.removeObject(forKey: key)
    }
}
