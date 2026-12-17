import Foundation

/// Who sent a bank SMS, as the Message automation passes it (its optional Sender input). Indian businesses
/// send from registered headers: two letters for the operator, six for the sender, and since 2025 a last
/// letter for the kind of message (P promotional, S service, T transactional, G government), as in
/// "VM-HDFCBK" or "JD-SBIUPI-S". People send from phone numbers, email addresses, or a saved contact's name.
/// Automations made before this was asked for pass only the text: then there's no sender (nil) and the text
/// alone decides, as before.
enum SMSSender: Hashable, Sendable {
    /// A registered header that is a bank's ("HDFCBK"), or a saved contact named after a bank. `header` is the
    /// six-letter part when there is one.
    case bank(AccountKey, header: String?)
    /// A registered header that isn't a known bank's (a wallet, a shop, a biller).
    case business(header: String)
    /// A promotional header (ends in P): never a payment.
    case promotional
    /// A phone number, an email address or a contact's name: anyone can type a made-up alert.
    case person

    init?(_ raw: String?) {
        let text = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.contains("@") { self = .person; return }
        let digits = text.filter { !" -+()".contains($0) }
        if !digits.isEmpty, digits.allSatisfy(\.isNumber) { self = .person; return }
        // "VM-HDFCBK", "JD-SBIUPI-S" (a lowercase "Vm-hdfcbk" too): the operator's two letters, then the six of
        // a registered header. "Jo-Ann" is a contact's name.
        if let match = text.uppercased().firstMatch(of: #/^[A-Z]{2}-([A-Z0-9]{6})(?:-([PSTG]))?$/#), match.1.contains(where: \.isLetter) {
            let header = String(match.1)
            if match.2 == "P" { self = .promotional; return }
            if let bank = Self.bank(header: header) { self = .bank(bank, header: header); return }
            self = .business(header: header)
            return
        }
        // Without the operator's letters only a bank's own code counts ("HDFCBK"): "MOTHER" is a contact.
        if text.firstMatch(of: #/^[A-Z0-9]{6}$/#) != nil, let bank = Self.bank(header: text) {
            self = .bank(bank, header: text)
            return
        }
        // A contact's name. Someone who saved their bank's header as "HDFC Bank" still gets its alerts; "Bob" or
        // "Rahul Kotak" is a person.
        let lower = text.lowercased()
        if lower.range(of: #"\b(bank|bk|card|cards)\b"#, options: .regularExpression) != nil,
           let named = AlertParser.bankSignature(in: lower, mentions: [])?.bank, named.isBank {
            self = .bank(named, header: nil)
            return
        }
        self = .person
    }

    /// The bank whose sender codes (`AlertParser.bankPatterns`) the header holds.
    static func bank(header: String) -> AccountKey? {
        let lower = header.lowercased()
        return AlertParser.bankPatterns.first { entry in entry.sender.contains { lower.contains($0) } }?.bank
    }

    var isBank: Bool {
        if case .bank = self { return true }
        return false
    }

    var isPerson: Bool { self == .person }

    /// The header, for telling two senders apart (`AlertPrint`). Nil for a person or a contact name.
    var header: String? {
        switch self {
        case .bank(_, let header): return header
        case .business(let header): return header
        case .promotional, .person: return nil
        }
    }

    /// The bank the header names, to place an alert that doesn't say which bank it's from.
    var bankKey: AccountKey? {
        if case .bank(let key, _) = self { return key }
        return nil
    }
}
