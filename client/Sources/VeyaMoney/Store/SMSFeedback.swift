import Foundation

// How the team finds out the SMS reader has broken: counts of bank SMS it couldn't read, by bank and why. Never the
// text: no SMS leaves the iPhone, not even one someone would choose to send.

/// Why an SMS the automation handed over couldn't be read. Sent as a count with the bank (`/v1/captures/unread`).
enum UnreadReason: String, CaseIterable, Sendable {
    /// No amount the reader could find.
    case noAmount = "no_amount"
    /// An amount, but no word saying money went out or came in.
    case noDirection = "no_direction"
    /// The automation handed over nothing (an iOS update can do that).
    case empty
    // Which "not a payment" check stopped it (`AlertParser.notAPaymentReason`).
    case failed, notice, mandate, otp, offer
    case loanOffer = "loan_offer"
    case scam, reminder, shop
    case emiConversion = "emi_conversion"
    case hold
}

extension AlertParser {
    /// Why `parse` reads no payment in this text, in the order it checks. Nil when it does read one.
    static func unreadReason(_ text: String) -> UnreadReason? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return .empty }
        let lower = raw.lowercased()
        if let reason = notAPaymentReason(lower) { return reason }
        if amounts(in: raw) == nil { return .noAmount }
        if direction(in: lower) == nil { return .noDirection }
        return nil
    }

    /// The bank an unread SMS is counted under (`AccountKey`'s name, "other" or "unknown"), or nil when it isn't
    /// counted: from a person or a promotional header, or with no sender and nothing about a bank or an account in
    /// it (most likely a chat that says "Rs").
    static func unreadBank(_ text: String, sender: SMSSender?) -> String? {
        let lower = text.lowercased()
        let signed = bankSignature(in: lower, mentions: [])?.bank
        let named = signed?.isBank == true ? signed : nil
        switch sender {
        case .person?, .promotional?: return nil
        case .bank(let key, _)?: return key == .otherBank ? "other" : key.rawValue
        case .business?: return named.map { $0 == .otherBank ? "other" : $0.rawValue } ?? "other"
        case nil:
            if let named { return named == .otherBank ? "other" : named.rawValue }
            return namesAccount(lower) ? "unknown" : nil
        }
    }
}
