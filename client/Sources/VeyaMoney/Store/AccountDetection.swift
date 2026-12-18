import Foundation

/// What an alert says about the account: the bank or card, its digits, and which of your accounts it is.
struct AccountRead: Sendable {
    /// The bank or card the alert is about.
    var account: AccountKey?
    /// The digits of your account or card the alert is about ("from your A/c XX0937", "your card ending 1234"),
    /// so the app can remember them as yours. Never the other side's.
    var lastFour: String?
    /// Digits named for the other side ("to A/c XX5555"), never yours.
    var counterpartyDigits: String?
    var instrument: ParsedAlert.Instrument?
    /// Your own accounts the alert names: the one it's about first, then any other of yours on the other side.
    /// Two of them means money moving between your accounts.
    var own: [OwnAccount]
    /// An account of yours whose digits the other side ends with, when nothing else says it's yours: the bank
    /// named with them is another, or none is and the alert is from another bank (`docs/edge-cases.md`, F5).
    var maybeOwn: OwnAccount? = nil
}

/// Account digits named in an alert, and whose they are.
struct AccountMention: Sendable {
    enum Side: Sendable { case yours, other }

    var digits: String
    var kind: OwnAccount.Kind?
    var side: Side
    /// Where the mention starts and ends in the alert, in UTF-16 offsets.
    var start: Int
    var end: Int
}

extension AlertParser {
    /// Reads the account part of a bank alert.
    static func accounts(in raw: String, ownDigits: OwnAccounts) -> AccountRead {
        let lower = raw.lowercased()
        let mentions = accountMentions(in: raw)
        let yours = mentions.first { $0.side == .yours }
        let others = mentions.filter { $0.side == .other }

        // The bank: from its signature ("Dear ICICI Bank Customer", "-HDFC Bank", "Your SBI A/c"), else from the
        // account the digits belong to, else from its name anywhere but the merchant's.
        let signed = bankSignature(in: lower, mentions: mentions)
        let signedBank = signed?.strong == true ? signed?.bank : nil
        let knownYours = yours.flatMap { ownAccount(digits: $0.digits, at: signedBank, in: ownDigits) }
        let bank = signedBank ?? knownYours?.bank ?? signed?.bank

        // What paid: the kind the digits were named with ("Credit Card XX1234"), else the kind of your account
        // with those digits, else what the alert says without digits.
        let instrument = yours?.kind.map(instrument(for:)) ?? knownYours.map { instrument(for: $0.kind) }
            ?? looseInstrument(in: lower, bank: bank)

        // Your accounts named: the one the alert is about (known, or new and clearly yours), then any known ones
        // on the other side.
        var own: [OwnAccount] = []
        if let yours {
            let kind = yours.kind ?? OwnAccount.Kind(rawValue: instrument?.rawValue ?? "") ?? .savings
            own.append(knownYours ?? OwnAccount(bank: bank ?? .otherBank, digits: yours.digits, kind: kind))
        }
        var maybeOwn: OwnAccount?
        for other in others {
            guard let known = ownDigits.account(nil, digits: other.digits), !own.contains(where: { $0.id == known.id }) else { continue }
            // Digits alone can be a stranger's account that ends the same way (F5): the bank has to match too, the
            // one named with them or, when none is, the alert's own. A card of yours is its bill being paid, and one
            // under "other banks" was learnt as yours with no bank to match (or you said it's yours).
            let floor = mentions.filter { $0.end <= other.start }.map(\.end).max() ?? 0
            let named = bankNamed(before: other.start, after: floor, in: lower)
            if known.kind == .creditCard || known.bank == .otherBank
                || (named.map { $0 == known.bank } ?? (bank != nil && known.bank == bank)) {
                own.append(known)
            } else if maybeOwn == nil {
                maybeOwn = known
            }
        }
        // Money to your account at another bank, from an alert that named no digits of its own: the alert's
        // bank account is yours too.
        if yours == nil, let bank, bank != .otherBank, !own.isEmpty, !own.contains(where: { $0.bank == bank }) {
            let kind = OwnAccount.Kind(rawValue: instrument?.rawValue ?? "") ?? .savings
            own.insert(OwnAccount(bank: bank, digits: "", kind: kind), at: 0)
        }
        return AccountRead(account: bank, lastFour: yours?.digits, counterpartyDigits: others.first?.digits,
                           instrument: instrument, own: own, maybeOwn: maybeOwn)
    }

    /// A bank named just before an account mention ("to ICICI Bank A/c XX4411"), by its names, not sender codes.
    /// `after`: where the mention before it ended, so its bank isn't read as this one's.
    static func bankNamed(before start: Int, after floor: Int = 0, in lower: String) -> AccountKey? {
        let ns = lower as NSString
        let from = max(floor, start - 28, 0)
        let range = NSRange(location: from, length: max(0, min(start, ns.length) - from))
        var best: (bank: AccountKey, end: Int, length: Int)?
        for (bank, regex, sender) in bankRegexes where !sender {
            for match in regex.matches(in: lower, range: range) {
                // The one ending last wins, and the longer name where two end together ("Central Bank of India").
                let end = NSMaxRange(match.range)
                if best == nil || end > best!.end || (end == best!.end && match.range.length > best!.length) {
                    best = (bank, end, match.range.length)
                }
            }
        }
        return best?.bank
    }

    /// Every "XX4821", "a/c **0937", "card ending 7702", "A/c 50100XXXX0937", "** 31004" in the alert, in order.
    static func accountDigits(in text: String) -> [String] {
        accountMentions(in: text).map(\.digits)
    }

    static func account(lastFour: String, in ownDigits: OwnAccounts) -> OwnAccount? {
        ownDigits.account(nil, digits: lastFour)
    }

    /// Which bank sent the alert, from its name in the text (lowercased). Its own signature wins over a bank named
    /// in the merchant ("paid to HDFC Life" in an ICICI alert). Short names that are ordinary words ("yes",
    /// "union") only count next to "bank".
    static func bankAccount(in lower: String) -> AccountKey? {
        bankSignature(in: lower, mentions: accountMentions(in: lower))?.bank
    }

    // MARK: Digits

    /// The account and card digits in an alert, with which side each is on. The account the alert is about is
    /// "yours": named after "your", the subject ("A/c XX0937 debited"), the side the money left in a debit
    /// ("from A/c") or arrived in a credit ("credited to A/c"), or a card used ("spent on Card XX1234"). The other
    /// side is "to A/c XX5555" in a debit, "from A/c XX5555" in a credit, or a beneficiary.
    static func accountMentions(in text: String) -> [AccountMention] {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        let lower = text.lowercased() as NSString
        var found: [(digits: String, kind: OwnAccount.Kind?, keyword: Bool, start: Int, end: Int)] = []

        let keyword = #"(?<![a-z])(a/c|acct|account|ac|card|cc)(?![a-wyz])\.?\s*(?:no\.?|number|num)?\s*(?:ending\s*(?:in|with)?|ends?\s*with)?\s*[:#\-]?\s*((?:[0-9]*[x*•.]+\s?)*[0-9]{3,})(?![0-9]|[.,][0-9])"#
        if let regex = try? NSRegularExpression(pattern: keyword, options: [.caseInsensitive]) {
            for match in regex.matches(in: text, range: full) {
                let word = lower.substring(with: match.range(at: 1))
                let run = ns.substring(with: match.range(at: 2))
                guard let digits = lastDigits(run) else { continue }
                let before = lower.substring(with: NSRange(location: max(0, match.range.location - 24), length: min(24, match.range.location)))
                found.append((digits, mentionKind(word: word, before: before), true, match.range.location, NSMaxRange(match.range)))
            }
        }
        // Bare masked digits ("debited from XX0937") that no "A/c" or "card" introduced.
        if let regex = try? NSRegularExpression(pattern: #"(?<![a-z0-9])[x*•]{2,}\s?([0-9]{3,5})(?![0-9])"#, options: [.caseInsensitive]) {
            for match in regex.matches(in: text, range: full)
            where !found.contains(where: { NSLocationInRange(match.range.location, NSRange(location: $0.start, length: $0.end - $0.start)) }) {
                found.append((ns.substring(with: match.range(at: 1)), nil, false, match.range.location, NSMaxRange(match.range)))
            }
        }
        found.sort { $0.start < $1.start }

        let incoming = creditFirst(lower as String)
        var mentions: [AccountMention] = []
        var previousEnd = 0
        for item in found {
            // What's said between the previous mention (or the sentence start) and this one, and right after it.
            var from = max(previousEnd, item.start - 48)
            let lead = lower.substring(with: NSRange(location: from, length: item.start - from))
            if let stop = lead.range(of: #"[.;!?]\s(?!.*[.;!?]\s)"#, options: .regularExpression) {
                from += (lead as NSString).length - (String(lead[stop.upperBound...]) as NSString).length
            }
            let before = lower.substring(with: NSRange(location: from, length: item.start - from))
            let after = lower.substring(with: NSRange(location: item.end, length: min(24, lower.length - item.end)))
            previousEnd = item.end

            let hasYours = mentions.contains { $0.side == .yours }
            let side: AccountMention.Side
            if before.range(of: #"\b(your|ur|yr)\b"#, options: .regularExpression) != nil || before.contains("linked") {
                side = .yours
            } else if before.range(of: #"\b(beneficiary|benef|payee|favou?r of)\b"#, options: .regularExpression) != nil {
                side = .other
            } else if !hasYours, after.range(of: #"^\s*(is\s+|has\s+been\s+|was\s+)?(debited|credited|used|spent)\b"#, options: .regularExpression) != nil {
                side = .yours
            } else {
                switch lastPreposition(in: before) {
                case "from": side = incoming ? .other : .yours
                case "by": side = .other
                case "to", "towards": side = incoming && !hasYours ? .yours : .other
                case "on", "using", "with", "via", "in", "into", "at": side = hasYours && !item.keyword ? .other : .yours
                default: side = hasYours ? .other : .yours
                }
            }
            mentions.append(AccountMention(digits: item.digits, kind: item.kind, side: side, start: item.start, end: item.end))
        }
        return mentions
    }

    /// The digits to remember from a masked run: "XX0937" → 0937, "XX937" → 937, "50100XXXX0937" → 0937,
    /// "** 31004" (Amex) → 31004, a full "123456780937" → 0937.
    static func lastDigits(_ run: String) -> String? {
        let tail = String(run.reversed().prefix { $0.isNumber }.reversed())
        guard tail.count >= 3 else { return nil }
        let masked = run.count > tail.count
        if tail.count == 5 && masked { return tail }
        return String(tail.suffix(4))
    }

    /// What kind of account a mention names, from its word and what's just before it.
    static func mentionKind(word: String, before: String) -> OwnAccount.Kind? {
        switch word {
        case "cc": return .creditCard
        case "card":
            if before.range(of: #"credit\s*$|credit\s+card\s*$|cr\.?\s*$"#, options: .regularExpression) != nil { return .creditCard }
            if before.range(of: #"debit\s*$|db\.?\s*$|atm\s*$"#, options: .regularExpression) != nil { return .debitCard }
            if before.range(of: #"(prepaid|forex|gift|travel|meal|food|pluxee|sodexo|zeta)\s*$"#, options: .regularExpression) != nil { return .prepaid }
            return nil
        default: return .savings
        }
    }

    static func instrument(for kind: OwnAccount.Kind) -> ParsedAlert.Instrument {
        switch kind {
        case .savings: return .savings
        case .creditCard: return .creditCard
        case .debitCard: return .debitCard
        case .prepaid: return .prepaid
        }
    }

    /// What paid, when no digits say: a card named without digits, UPI Lite, a wallet. A card with no kind
    /// given is a credit card when the alert talks about a limit or the issuer only makes credit cards.
    static func looseInstrument(in lower: String, bank: AccountKey?) -> ParsedAlert.Instrument? {
        if lower.contains("upi lite") { return .upiLite }
        if lower.range(of: #"credit\s*card|\bcc\b|rupay credit"#, options: .regularExpression) != nil { return .creditCard }
        if lower.contains("debit card") { return .debitCard }
        if lower.range(of: #"\b(prepaid|forex|gift|meal|food|pluxee|sodexo|zeta)\s+card|\bpluxee\b|\bsodexo\b"#, options: .regularExpression) != nil { return .prepaid }
        if lower.range(of: #"\bwallet\b"#, options: .regularExpression) != nil { return .wallet }
        if lower.range(of: #"\bcard\b"#, options: .regularExpression) != nil {
            return bank?.isCardIssuer == true || mentionsLimit(lower) ? .creditCard : .debitCard
        }
        if lower.range(of: #"a/c|\bacct\b|\baccount\b"#, options: .regularExpression) != nil { return .savings }
        return nil
    }

    static func mentionsLimit(_ lower: String) -> Bool {
        lower.range(of: #"\b(avl|avbl|available|total|credit|cr)\.?\s*(cr\.?\s*|credit\s*)?(lmt|limit)\b"#, options: .regularExpression) != nil
    }

    /// Your account with these digits: at the alert's bank when it's certain (or one learnt before its bank was
    /// known, under "other banks"), else at any bank.
    static func ownAccount(digits: String, at bank: AccountKey?, in ownDigits: OwnAccounts) -> OwnAccount? {
        guard let bank else { return ownDigits.account(nil, digits: digits) }
        return ownDigits.account(bank, digits: digits) ?? ownDigits.account(.otherBank, digits: digits)
    }

    /// Money in: a credit word comes before any debit word.
    static func creditFirst(_ lower: String) -> Bool {
        func first(_ words: [String]) -> String.Index? { words.compactMap { lower.range(of: $0)?.lowerBound }.min() }
        let credit = first(["credited", "received", "deposited", "added to"])
        let debit = first(["debited", "debit ", "sent", "spent", "transferred", "withdrawn", "paid", "purchase", "used", "deducted", "charged"])
        switch (credit, debit) {
        case let (c?, d?): return c < d
        case (_?, nil): return true
        default: return false
        }
    }

    /// The last little word that says which side an account is on ("from", "to", "using"...), in `text`.
    static func lastPreposition(in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"\b(from|to|towards|by|on|using|with|via|in|into|at)\b"#) else { return nil }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).last.map { ns.substring(with: $0.range(at: 1)) }
    }

    // MARK: Bank

    /// Each bank's names, as regular expressions over the lowercased alert. `sender` ones are SMS sender codes
    /// ("VM-HDFCBK") and always mean the bank sent it.
    static let bankPatterns: [(bank: AccountKey, names: [String], sender: [String])] = [
        (.hdfc, ["hdfc"], ["hdfcbk"]),
        (.icici, ["icici"], ["icicib", "icicit"]),
        (.sbi, [#"\bsbi\b"#, "state bank of india"], ["sbiinb", "sbipsg", "sbiupi", "atmsbi", "cbssbi"]),
        (.axis, ["axis bank", "axis bk"], ["axisbk"]),
        (.kotak, ["kotak"], ["kotakb"]),
        (.bob, ["bank of baroda", #"\bbob\b"#, "barodampay"], ["bobtxn", "bobsms"]),
        (.pnb, [#"\bpnb"#, "punjab national"], ["pnbsms"]),
        (.canara, ["canara"], ["canbnk"]),
        (.union, ["union bank of india", "union bank"], ["unionb"]),
        (.idfc, ["idfc"], ["idfcfb"]),
        (.indusind, ["indusind"], ["indusb"]),
        (.yes, ["yes bank", "yesbank"], ["yesbnk"]),
        (.federal, ["federal bank", "federalbank"], ["fedbnk"]),
        (.au, ["au small finance", #"\bau bank"#, #"\bau sfb\b"#], ["aubank"]),
        (.rbl, [#"\brbl\b"#, "rbl bank"], ["rblbnk", "rblcrd"]),
        (.idbi, ["idbi"], ["idbibk"]),
        (.indianBank, ["indian bank"], ["indbnk"]),
        (.boi, ["bank of india", #"\bboi\b"#], ["boiind"]),
        (.central, ["central bank of india", "central bank"], ["centbk", "cboi"]),
        (.hsbc, ["hsbc"], ["hsbcin"]),
        (.standardChartered, ["standard chartered", "stanchart", #"\bsc bank\b"#], ["scbank"]),
        (.dbs, [#"\bdbs\b"#, "digibank"], ["dbsbnk"]),
        (.airtel, ["airtel payments bank", "airtel bank"], ["airbnk"]),
        (.paytm, ["paytm payments bank", "paytm bank"], ["paytmb", "pytmpb"]),
        (.ippb, ["india post payments bank", #"\bippb\b"#], ["ippbnk"]),
        (.amex, ["american express", #"\bamex"#, "americanexpress"], ["amexin"]),
        (.onecard, ["onecard"], ["onecrd"]),
        (.slice, [#"\bslice\b"#, "sliceit"], ["slceit"]),
        (.uni, ["uni card", "unicard", "uni pay", #"\buni gold"#], ["unicrd"]),
        (.scapia, ["scapia"], []),
        (.sbiCard, ["sbi card", "sbicard", "sbi credit card", "sbi cards"], ["sbicrd"]),
    ]

    /// `bankPatterns`, compiled once. NSRegularExpression is immutable, so sharing it across threads is safe.
    nonisolated(unsafe) static let bankRegexes: [(bank: AccountKey, regex: NSRegularExpression, sender: Bool)] =
        bankPatterns.flatMap { entry in
            (entry.names.map { ($0, false) } + entry.sender.map { ($0, true) }).compactMap { pattern, sender in
                (try? NSRegularExpression(pattern: pattern)).map { (entry.bank, $0, sender) }
            }
        }

    /// Companies in a bank's group that turn up as merchants: "HDFC Life", "ICICI Lombard", "SBI MF".
    static let groupCompanies = #"^\s?(life|ergo|lombard|prudential|pru\b|mf\b|mutual|amc\b|securities|sec\b|direct|general|health|sun life|home finance|cap\b|capital)"#

    /// The bank the alert is from, and whether that's certain (a signature, not just its name somewhere).
    static func bankSignature(in lower: String, mentions: [AccountMention]) -> (bank: AccountKey, strong: Bool)? {
        let ns = lower as NSString
        let full = NSRange(location: 0, length: ns.length)
        var hits: [(bank: AccountKey, range: NSRange, sender: Bool)] = []
        for (bank, regex, sender) in bankRegexes {
            for match in regex.matches(in: lower, range: full) { hits.append((bank, match.range, sender)) }
        }
        // "SBI Card" holds "SBI", "Central Bank of India" holds "Bank of India": the longer name wins.
        hits = hits.filter { hit in
            !hits.contains { other in
                other.range.length > hit.range.length && NSIntersectionRange(other.range, hit.range).length > 0
            }
        }

        var best: (bank: AccountKey, score: Int, at: Int)?
        for hit in hits {
            let end = NSMaxRange(hit.range)
            let token = enclosingToken(ns, around: hit.range)
            if token.contains("@") { continue }   // a UPI ID: "swiggy@icici"
            let after = ns.substring(with: NSRange(location: end, length: min(30, ns.length - end)))
            if !hit.sender, after.range(of: groupCompanies, options: .regularExpression) != nil { continue }
            let before = ns.substring(with: NSRange(location: max(0, hit.range.location - 16), length: min(16, hit.range.location)))

            var score = 1
            // Right before an account or card of yours: "From HDFC Bank A/C *0937", "ICICI Bank Acct XX937".
            if let mention = mentions.first(where: { $0.start >= hit.range.location && $0.start - end <= 24 }),
               mention.start <= end || ns.substring(with: NSRange(location: end, length: mention.start - end)).range(of: #"^[a-z ]*$"#, options: .regularExpression) != nil {
                if mention.side == .other { continue }
                score = 3
            } else if hit.sender || before.range(of: #"\b(dear|your|ur|team|regards,?)\s*$"#, options: .regularExpression) != nil {
                score = 3
            } else if end >= ns.length - 32, before.range(of: #"[-–—]\s*$|\bfrom\s*$"#, options: .regularExpression) != nil {
                score = 3   // the sign-off: "...-ICICI Bank", "- SBI"
            } else if before.range(of: #"\b(to|at|towards|for|trf to|paid to|info:?|vpa)\s*$"#, options: .regularExpression) != nil {
                continue    // the merchant: "paid to HDFC Life", "at SBI Canteen"
            } else if token.contains("http") || token.contains("www") || token.contains(".com") {
                score = 2   // the bank's site: "sbicard.com/Dispute"
            }
            if best == nil || score > best!.score || (score == best!.score && hit.range.location < best!.at) {
                best = (hit.bank, score, hit.range.location)
            }
        }
        return best.map { ($0.bank, $0.score >= 3) }
    }

    /// The run of non-space characters around a range.
    static func enclosingToken(_ text: NSString, around range: NSRange) -> String {
        var start = range.location
        var end = NSMaxRange(range)
        let space = CharacterSet.whitespacesAndNewlines
        while start > 0, let scalar = UnicodeScalar(text.character(at: start - 1)), !space.contains(scalar) { start -= 1 }
        while end < text.length, let scalar = UnicodeScalar(text.character(at: end)), !space.contains(scalar) { end += 1 }
        return text.substring(with: NSRange(location: start, length: end - start))
    }

    // MARK: Card limits

    /// A credit card statement or due reminder ("Total Amount Due Rs 12,345 on your Credit Card XX1234"): not a
    /// payment, but it says what the card owes and its limit. A minimal alert carrying the card, for
    /// `learnAccount`; nil for anything else, OTPs and links included (they can name a card and an amount too).
    static func cardDues(in text: String, ownDigits: OwnAccounts = [:]) -> ParsedAlert? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cardLimits(in: raw).isEmpty,
              !matches(#"\b(?:otp|one[- ]time\s+password|verification\s+code)\b|https?://|www\."#, raw.lowercased()) else { return nil }
        let read = accounts(in: raw, ownDigits: ownDigits)
        guard let digits = read.lastFour, let bank = read.account, bank.isBank else { return nil }
        let known = ownDigits.account(bank, digits: digits) ?? ownDigits.account(.otherBank, digits: digits)
        guard read.instrument == .creditCard || known?.kind == .creditCard else { return nil }
        var alert = ParsedAlert(direction: .debit, amount: 0, name: "", account: bank, lastFour: digits, raw: raw)
        alert.instrument = .creditCard
        return alert
    }

    /// A credit card's limit and dues from an alert: "Avl Lmt: Rs 48,800", "Available limit", "Credit limit
    /// Rs 50,000", "Total due Rs 12,345", "Min due Rs 620". A card alert's "Available Bal" is the limit left.
    static func cardLimits(in raw: String) -> CardLimits {
        let amount = #"\s*(?:is|of|:|-)?\s*(?:₹|rs\.?|inr)?\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)"#
        func value(_ names: String) -> Int? { firstMatch("(?:" + names + ")" + amount, in: raw).flatMap(money) }
        var limits = CardLimits()
        limits.available = value(#"(?:avl\.?|avbl\.?|available)\s*(?:cr\.?\s*|credit\s*)?(?:lmt|limit)|(?:avl\.?|avbl\.?|available)\s*bal(?:ance)?"#)
        limits.limit = value(#"(?<!avl |avl\. |avbl |available |avl cr |available credit )(?:total\s+)?(?:credit|cr\.?)\s*(?:lmt|limit)(?!\s*(?:left|available))"#)
        limits.minimumDue = value(#"(?:min(?:imum)?\.?\s*(?:amt\.?|amount)?\s*due)"#)
        limits.due = value(#"(?<!min |minimum |min\. )(?:total\s*(?:amt\.?|amount)?\s*due|(?<!min\s)(?:amt\.?|amount)\s*due|total\s+outstanding|outstanding\s*(?:amt|amount)?)"#)
        return limits
    }
}
