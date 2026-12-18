import Foundation

/// What tells one bank message from another, without its words: its UPI reference, a hash of how it's phrased, and
/// whether it's a biller's thank-you. Enough to see that two differently worded SMS are about one payment.
struct AlertPrint: Codable, Equatable, Sendable {
    var reference: String?
    var wording: String
    var fromBiller: Bool
    /// The sender's header ("HDFCBK"), when the automation passed one. Never a phone number or name.
    var sender: String? = nil
    /// A transfer's second SMS, "credited to beneficiary" (K6): the money left with an earlier debit SMS.
    /// Optional so prints kept before it existed still read.
    var toBeneficiary: Bool? = nil

    init(_ text: String, sender: String? = nil) {
        self.sender = sender
        let lower = text.lowercased()
        reference = Self.reference(in: text)
        // The words alone: no figures, dates, references or anything else with a digit in it.
        let words = lower.split { $0.isWhitespace || $0 == "." || $0 == "," || $0 == ":" }.filter { !$0.contains(where: \.isNumber) }
        wording = Txn.alertHash(words.joined(separator: " "))
        fromBiller = AlertParser.isBillerNote(lower)
        toBeneficiary = AlertParser.matches(#"credited\s+to\s+(?:the\s+)?(?:beneficiary|benef|payee)"#, lower)
    }

    /// The reference a message labels (K4, K5): what follows Ref, RRN, UTR or Txn ID, whatever its shape (12 UPI digits,
    /// a NEFT UTR with letters, a 6-digit card approval code), or the number in "UPI/P2M/433412345678/…". An unlabelled
    /// number is never one: a 12-digit loan account or consumer number is the same every month.
    static func reference(in text: String) -> String? {
        let label = #"(?:\b(?:ref(?:erence)?|rrn|utr|txn\s*id|transaction\s*id|trans\s*id|txnid|approval\s*code|auth\s*code)\b\.?(?:\s*(?:no|num|number|id)\b\.?)?\s*[:#=-]?\s*|\b(?:upi|imps|neft|rtgs)\s*/\s*(?:p2[am]\s*/\s*)?)"#
        return AlertParser.allMatches(label + #"([a-z0-9][a-z0-9-]{3,34})(?![a-z0-9])"#, in: text)
            .first { $0.contains(where: \.isNumber) }?
            .uppercased()
    }

    /// Two messages naming one reference are one payment only this close together: a reference read from the wrong
    /// place mustn't make next month's payment look like this one.
    static let referenceMinutes = 3 * 1440

    /// Whether this and another message with the same amount are about one payment. The reference settles it when both
    /// give one (within three days). Otherwise: a biller's thank-you, or a transfer's "credited to beneficiary", goes
    /// with the bank's debit within two days, and two messages a few minutes apart are one payment only if they're
    /// worded differently. The same wording again is a second payment.
    func samePayment(as other: AlertPrint, minutesApart: Int, namesFit: Bool) -> Bool {
        if let reference, let theirs = other.reference {
            guard reference == theirs else { return false }
            if minutesApart <= Self.referenceMinutes { return true }
        }
        guard wording != other.wording else { return false }
        if fromBiller != other.fromBiller { return minutesApart <= 2 * 1440 }
        if (toBeneficiary ?? false) != (other.toBeneficiary ?? false) { return namesFit && minutesApart <= 2 * 1440 }
        // Two senders (the bank and the UPI app or shop) telling one payment can be hours apart.
        if let sender, let theirs = other.sender, sender != theirs { return namesFit && minutesApart <= 180 }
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
        /// The message's fingerprint (`Txn.alertHash`): an id alone could be another account's row.
        var hash: String? = nil
    }

    private static var entries: [Entry] = {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }()

    static func remember(_ id: String, _ text: String, sender: String? = nil) {
        let hash = Txn.alertHash(text)
        entries.removeAll { $0.id == id && $0.hash == hash }
        entries.append(Entry(id: id, print: AlertPrint(text, sender: sender), hash: hash))
        entries = Array(entries.suffix(most))
        UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: key)
    }

    /// From the message while the row still has it (with the sender kept here, when it's the same message),
    /// else what was kept here.
    static func of(_ t: Txn) -> AlertPrint? {
        let hash = t.rawHash ?? t.rawText.map(Txn.alertHash)
        let stored = entries.last { $0.id == t.id && ($0.hash == nil || $0.hash == hash) }?.print
        guard let raw = t.rawText else { return stored }
        var print = AlertPrint(raw)
        if let stored, stored.wording == print.wording { print.sender = stored.sender }
        return print
    }

    /// Signing out.
    static func clear() {
        entries = []
        UserDefaults.standard.removeObject(forKey: key)
    }
}
