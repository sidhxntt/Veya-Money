import Foundation

// How the team finds out the SMS reader has broken: counts of bank SMS it couldn't read (by bank and why, never
// the text), and one SMS someone chooses to send, digits masked, after seeing exactly what goes.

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

/// One SMS someone chooses to send because it was read wrong or not at all (`POST /v1/captures/report`). Only ever
/// from a tap on that one message, after the sheet shows exactly what goes: the text with every digit replaced
/// by X (amounts, account numbers, dates, references and phone numbers don't go), the bank, what was wrong, and the
/// word lists' version. It isn't kept with the account, and the server deletes it after 90 days.
enum SMSReport {
    enum Problem: String, CaseIterable, Hashable, Sendable {
        case missed, amount, direction, name, kind, date, other

        var label: String {
            switch self {
            case .missed: return "Not logged"
            case .amount: return "Amount"
            case .direction: return "In or out"
            case .name: return "Who was paid"
            case .kind: return "Kind of payment"
            case .date: return "Date"
            case .other: return "Something else"
            }
        }
    }

    /// Every digit, in any script, replaced with X: "Rs.450 on 02-12" reads "Rs.XXX on XX-XX".
    static func masked(_ text: String) -> String {
        let numeric: Set<Unicode.GeneralCategory> = [.decimalNumber, .otherNumber, .letterNumber]
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.map { character -> Character in
            character.unicodeScalars.contains { numeric.contains($0.properties.generalCategory) } ? "X" : character
        })
    }

    /// The bank the text names (`AccountKey`'s name), or "unknown".
    static func bank(of text: String) -> String {
        guard let named = AlertParser.bankSignature(in: text.lowercased(), mentions: [])?.bank, named.isBank else { return "unknown" }
        return named == .otherBank ? "other" : named.rawValue
    }

    /// Everything that's sent: nothing else goes with it.
    static func payload(_ text: String, problem: Problem, words: Int) -> [String: Any] {
        ["text": masked(text), "bank": bank(of: text), "problem": problem.rawValue, "words": words]
    }

    /// Sends it. Returns whether the server took it.
    @MainActor
    static func send(_ text: String, problem: Problem) async -> Bool {
        let body = payload(text, problem: problem, words: AlertWords.current.version)
        return (try? await APIClient.shared.send("POST", "/v1/captures/report", body)) != nil
    }
}

/// What the "Send this SMS?" sheet opens with: the message, and what was wrong if it's already known (an SMS
/// pasted into Add that couldn't be read was missed).
struct SMSReportDraft: Hashable, Sendable {
    var text: String
    var problem: SMSReport.Problem?
}
