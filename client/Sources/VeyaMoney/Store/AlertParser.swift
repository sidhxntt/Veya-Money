import Foundation

/// What a bank SMS, alert email, Apple Pay tap or payment screenshot said, after reading it.
struct ParsedAlert: Hashable, Sendable {
    enum Direction: Hashable, Sendable { case debit, credit }

    var direction: Direction
    var amount: Int
    /// Cleaned-up merchant or person ("Swiggy", "Kabir R").
    var name: String
    /// The other side as written in the alert ("swiggy@icici", "UPI/P2M/1234/SWIGGY").
    var counterparty: String = ""
    var account: AccountKey? = nil
    /// The account digits the alert named for `account`, so the app can learn which accounts are yours.
    var lastFour: String? = nil
    /// "Avl bal" from the alert, when the bank includes it.
    var balance: Int? = nil
    var isATM = false
    var isRefund = false
    var isCardBill = false
    var isSalary = false
    var isInterest = false
    var isCashback = false
    /// Between two of your own accounts.
    var isSelfTransfer = false
    /// GPay, PhonePe, Paytm… for screenshots.
    var app: String? = nil
    var raw: String
}

/// Reads Indian bank alerts. Banks word them differently, so this looks for the common pieces
/// (amount, debited or credited, account digits, merchant or VPA, balance) rather than one format.
enum AlertParser {
    // MARK: Bank SMS and email

    /// `ownDigits` are the last four digits of your accounts the app has learnt so far.
    static func parse(_ text: String, ownUPI: String = "", ownDigits: [AccountKey: String] = [:]) -> ParsedAlert? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, let amount = transactionAmount(in: raw) else { return nil }
        let lower = raw.lowercased()

        // Direction: whichever kind of word comes first.
        let creditWords = ["credited", "received", "deposited", "refund", "reversed", "reversal", "cashback", "added to your"]
        let debitWords = ["debited", "spent", "withdrawn", "paid", "sent", "purchase", "debit", "transferred", "payment of", "txn of", "used at", "used for"]
        let credit = firstIndex(of: creditWords, in: lower)
        let debit = firstIndex(of: debitWords, in: lower)
        let direction: ParsedAlert.Direction
        switch (credit, debit) {
        case let (c?, d?): direction = c < d ? .credit : .debit
        case (_?, nil): direction = .credit
        case (nil, _?): direction = .debit
        case (nil, nil): return nil
        }

        var alert = ParsedAlert(direction: direction, amount: amount, name: "", raw: raw)
        alert.balance = balance(in: raw)

        // Accounts: the first digits named are usually yours; a second set can be the other side.
        let digits = accountDigits(in: raw)
        let known = digits.compactMap { account(lastFour: $0, in: ownDigits) }
        alert.account = known.first ?? bankAccount(in: lower)
        if known.isEmpty, alert.account != nil { alert.lastFour = digits.first }
        let ownAccounts = known

        alert.isATM = lower.contains("atm") || lower.contains("cash withdrawal") || lower.contains("withdrawn")
        alert.isRefund = lower.contains("refund") || lower.contains("reversal") || lower.contains("reversed")
        alert.isCashback = lower.contains("cashback")
        alert.isInterest = lower.contains("interest")
        alert.isSalary = lower.contains("salary") || lower.contains("payroll") || lower.range(of: #"\bsal\b"#, options: .regularExpression) != nil
        alert.isCardBill = lower.contains("credit card") && (lower.contains("payment") || lower.contains("bill")) && !lower.contains("spent")
        if alert.isCardBill { alert.direction = .debit }
        if alert.isATM && direction == .credit && !alert.isRefund { alert.isATM = false }

        let vpa = firstMatch(#"([a-z0-9._\-]{2,}@[a-z][a-z0-9.]{1,})"#, in: raw)
        let counterparty: String? = {
            if let vpa { return vpa }
            let stops = #"(?=\s+on\b|\s+ref|\s*\(|\s*\.\s|\s*\.$|\s*,|\s+avl|\s+via|\s+upi|\s+for\b|\s+info|\s+credited|\s+debited|$)"#
            let name = #"([A-Za-z0-9&'._\- ]{2,40}?)"#
            if direction == .debit {
                if let at = firstMatch(#"\bat\s+(?!atm)"# + name + stops, in: raw) { return at }
                if let to = firstMatch(#"\b(?:to|towards)\s+(?!a/?c\b|ac\b|your\b|vpa\b|card\b)"# + name + stops, in: raw) { return to }
            } else {
                let skip = #"(?!a/?c\b|ac\b|your\b|vpa\b|neft\b|imps\b|rtgs\b|upi\b)"#
                if let from = firstMatch(#"\bfrom\s+"# + skip + name + stops, in: raw) { return from }
                if let by = firstMatch(#"\bby\s+"# + skip + name + stops, in: raw) { return by }
            }
            if let info = firstMatch(#"info[:\s]+([A-Za-z0-9/ \-_@*]+?)(?=\.\s|\.$|,|$)"#, in: raw) { return info }
            return nil
        }()
        alert.counterparty = counterparty ?? ""

        // Your own money moving: to another account of yours, or to your own UPI ID.
        let ownVPA = !ownUPI.isEmpty && (vpa?.lowercased() == ownUPI.lowercased())
        let twoOwnAccounts = Set(ownAccounts).count >= 2
        let selfWords = lower.contains("self transfer") || lower.contains("own account")
        alert.isSelfTransfer = ownVPA || twoOwnAccounts || selfWords

        if alert.isATM {
            alert.name = "ATM withdrawal"
        } else if alert.isSelfTransfer {
            let other = ownAccounts.dropFirst().first ?? ownAccounts.first
            alert.name = other.map { "\(direction == .debit ? "To" : "From") \($0.shortName)" + (ownDigits[$0].map { " ••\($0)" } ?? "") } ?? "Own account"
        } else if alert.isCardBill {
            alert.name = "Credit card bill"
        } else if alert.isInterest && direction == .credit {
            alert.name = "\(alert.account?.shortName ?? "Bank") interest"
        } else if let counterparty {
            alert.name = MerchantNames.clean(counterparty)
        } else {
            alert.name = direction == .debit ? "Payment" : "Money received"
        }
        if alert.isSalary && direction == .credit {
            // "Pixel Labs Salary Nov" → "Salary · Pixel Labs", to match a recurring salary entry.
            let employer = alert.name
                .replacingOccurrences(of: #"\b(salary|sal|payroll|money received|jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)\b"#,
                                      with: "", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            alert.name = employer.isEmpty ? "Salary" : "Salary · \(employer)"
        }
        return alert
    }

    // MARK: Payment screenshots

    /// Lines of text read from a GPay, PhonePe, Paytm, BHIM or bank app screenshot.
    static func parseScreenshot(_ lines: [String]) -> ParsedAlert? {
        let cleaned = lines.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let joined = cleaned.joined(separator: "\n")
        let lower = joined.lowercased()

        var amount: Int?
        for line in cleaned {
            if let found = firstMatch(#"(?:₹|rs\.?|inr)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)"#, in: line).flatMap(money) , found > 0 {
                amount = found
                break
            }
        }
        if amount == nil {
            // Big amount on its own line, as UPI apps show it.
            amount = cleaned.compactMap { line -> Int? in
                guard line.range(of: #"^[0-9][0-9,]*(?:\.[0-9]{1,2})?$"#, options: .regularExpression) != nil else { return nil }
                return money(line)
            }.filter { $0 > 0 && $0 < 10_000_000 }.max()
        }
        guard let amount else { return nil }

        let received = lower.contains("received from") || lower.contains("money received") || lower.contains("credited")
        var alert = ParsedAlert(direction: received ? .credit : .debit, amount: amount, name: "", raw: joined)

        if lower.contains("google pay") || lower.contains("gpay") { alert.app = "GPay" }
        else if lower.contains("phonepe") { alert.app = "PhonePe" }
        else if lower.contains("paytm") { alert.app = "Paytm" }
        else if lower.contains("bhim") { alert.app = "BHIM" }
        else if lower.contains("cred") { alert.app = "CRED" }

        let prefixes = received ? ["received from", "from"] : ["paid to", "sent to", "payment to", "to"]
        search: for (index, line) in cleaned.enumerated() {
            let lowerLine = line.lowercased()
            for prefix in prefixes where lowerLine.hasPrefix(prefix) {
                var rest = String(line.dropFirst(prefix.count)).trimmingCharacters(in: CharacterSet(charactersIn: " :-"))
                if rest.isEmpty, index + 1 < cleaned.count { rest = cleaned[index + 1] }
                if !rest.isEmpty, rest.rangeOfCharacter(from: .letters) != nil {
                    alert.counterparty = rest
                    break search
                }
            }
        }
        if alert.counterparty.isEmpty, let vpa = firstMatch(#"([a-z0-9._\-]{2,}@[a-z][a-z0-9.]{1,})"#, in: joined) {
            alert.counterparty = vpa
        }
        alert.name = alert.counterparty.isEmpty ? (received ? "Money received" : "UPI payment") : MerchantNames.clean(alert.counterparty)
        alert.isRefund = lower.contains("refund")
        alert.isCashback = lower.contains("cashback")
        return alert
    }

    // MARK: Pieces

    /// The first money amount that isn't the balance.
    static func transactionAmount(in text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"(?:₹|rs\.?|inr)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)"#, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let before = ns.substring(with: NSRange(location: max(0, match.range.location - 24), length: min(24, match.range.location))).lowercased()
            if before.contains("bal") || before.contains("limit") { continue }
            if let value = money(ns.substring(with: match.range(at: 1))), value > 0 { return value }
        }
        return nil
    }

    static func balance(in text: String) -> Int? {
        firstMatch(#"(?:avl\.?\s*bal(?:ance)?|available\s+bal(?:ance)?|a/c\s+bal(?:ance)?|\bbal(?:ance)?)\s*(?:is|:|-)?\s*(?:₹|rs\.?|inr)?\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)"#, in: text)
            .flatMap(money)
    }

    /// Every "XX4821", "a/c **0937", "card ending 7702" in the alert, in order.
    static func accountDigits(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"(?:a/?c|acct|account|card)\s*(?:no\.?\s*)?(?:ending\s*(?:in|with)?\s*)?[x*•\.]*\s*(\d{4})\b"#, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)) }
    }

    static func account(lastFour: String, in ownDigits: [AccountKey: String]) -> AccountKey? {
        ownDigits.first { $0.value == lastFour }?.key
    }

    /// Which bank sent the alert, from its name in the text. Short names that are ordinary words ("yes",
    /// "union") only count next to "bank".
    static func bankAccount(in lower: String) -> AccountKey? {
        let names: [(AccountKey, [String])] = [
            (.hdfc, ["hdfc"]), (.icici, ["icici"]), (.sbi, ["sbi ", "sbi.", "sbi-", "state bank of india", "-sbiinb", "sbiinb"]),
            (.axis, ["axis bank", "axisbk", "axis bk"]), (.kotak, ["kotak"]), (.bob, ["bank of baroda", "bob ", "barodampay"]),
            (.pnb, ["pnb", "punjab national"]), (.canara, ["canara"]), (.union, ["union bank"]),
            (.idfc, ["idfc"]), (.indusind, ["indusind"]), (.yes, ["yes bank", "yesbnk"]),
        ]
        return names.first { $0.1.contains(where: lower.contains) }?.0
    }

    static func money(_ text: String) -> Int? {
        Double(text.replacingOccurrences(of: ",", with: "")).map { Int($0.rounded()) }
    }

    static func firstIndex(of words: [String], in lower: String) -> Int? {
        words.compactMap { lower.range(of: $0).map { lower.distance(from: lower.startIndex, to: $0.lowerBound) } }.min()
    }

    static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), match.numberOfRanges > 1 else { return nil }
        let range = match.range(at: 1)
        guard range.location != NSNotFound else { return nil }
        return ns.substring(with: range).trimmingCharacters(in: .whitespaces)
    }
}

/// Turns "UPI/P2M/431298/SWIGGY", "swiggy.order@icici" or "AMZN MKTP IN" into a name people recognise.
enum MerchantNames {
    /// Known merchants: a squashed-down key that appears in alerts, the display name, and a category.
    private static let known: [(key: String, name: String, category: Category)] = [
        ("swiggyinstamart", "Swiggy Instamart", .groceries), ("instamart", "Swiggy Instamart", .groceries),
        ("swiggy", "Swiggy", .food), ("zomato", "Zomato", .food), ("eatsure", "EatSure", .food),
        ("zepto", "Zepto", .groceries), ("blinkit", "Blinkit", .groceries), ("grofers", "Blinkit", .groceries),
        ("bigbasket", "Big Basket", .groceries), ("bbnow", "Big Basket", .groceries), ("dmart", "DMart", .groceries),
        ("jiomart", "JioMart", .groceries),
        ("uber", "Uber", .travel), ("olacabs", "Ola", .travel), ("ola", "Ola", .travel), ("rapido", "Rapido", .travel),
        ("irctc", "IRCTC", .travel), ("indigo", "IndiGo", .travel), ("makemytrip", "MakeMyTrip", .travel),
        ("redbus", "redBus", .travel), ("metro", "Metro", .travel), ("fastag", "FASTag", .travel),
        ("shell", "Shell", .fuel), ("hpcl", "HP Petrol", .fuel), ("iocl", "Indian Oil", .fuel),
        ("indianoil", "Indian Oil", .fuel), ("bpcl", "BPCL", .fuel),
        ("amazonpay", "Amazon", .shopping), ("amzn", "Amazon", .shopping), ("amazon", "Amazon", .shopping),
        ("flipkart", "Flipkart", .shopping), ("myntra", "Myntra", .shopping), ("ajio", "AJIO", .shopping),
        ("nykaa", "Nykaa", .shopping), ("croma", "Croma", .shopping), ("decathlon", "Decathlon", .shopping),
        ("bescom", "BESCOM", .bills), ("jio", "Jio", .bills), ("airtel", "Airtel", .bills), ("actfibernet", "ACT Fibernet", .bills),
        ("tatapower", "Tata Power", .bills), ("bwssb", "BWSSB", .bills),
        ("netflix", "Netflix", .fun), ("spotify", "Spotify", .fun), ("bookmyshow", "BookMyShow", .fun),
        ("pvr", "PVR Cinemas", .fun), ("inox", "INOX", .fun), ("hotstar", "Disney+ Hotstar", .fun),
        ("starbucks", "Starbucks", .food), ("thirdwave", "Third Wave Coffee", .food), ("chaipoint", "Chai Point", .food),
        ("bluetokai", "Blue Tokai", .food), ("dominos", "Domino's", .food), ("mcdonald", "McDonald's", .food),
        ("barbeque", "Barbeque Nation", .food),
        ("apollo", "Apollo Pharmacy", .health), ("pharmeasy", "PharmEasy", .health), ("1mg", "Tata 1mg", .health),
        ("cultfit", "Cult.fit", .health), ("practo", "Practo", .health),
        ("toit", "Toit", .drinks),
        ("oyo", "OYO", .stay), ("airbnb", "Airbnb", .stay),
        ("archies", "Archies", .gifts), ("fnp", "Ferns N Petals", .gifts),
    ]

    /// Lowercase letters and digits only, for matching.
    static func key(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// The known merchant in some text. Short keys ("ola", "jio", "pvr") must be a whole word,
    /// so "Coca Cola" isn't read as Ola.
    private static func lookup(_ text: String) -> (key: String, name: String, category: Category)? {
        let squashed = key(text)
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return known.first { entry in
            entry.key.count <= 4 ? words.contains(entry.key) : squashed.contains(entry.key)
        }
    }

    static func clean(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // "UPI/P2M/431298/SWIGGY" or "UPI-SWIGGY-431298": keep the most name-like piece.
        if text.contains("/") || text.uppercased().hasPrefix("UPI-") {
            let pieces = text.split(whereSeparator: { $0 == "/" || $0 == "-" }).map(String.init)
            let skip: Set<String> = ["upi", "p2m", "p2a", "imps", "neft", "rtgs", "pos", "ecom"]
            text = pieces.filter { piece in
                piece.rangeOfCharacter(from: .letters) != nil && !skip.contains(piece.lowercased())
            }.max { $0.count < $1.count } ?? text
        }
        if let match = lookup(text) { return match.name }
        // A VPA: the part before @, unless it's just a phone number.
        if let at = text.firstIndex(of: "@") {
            let handle = String(text[..<at])
            if handle.allSatisfy({ $0.isNumber }) { return "UPI payment" }
            text = handle
        }
        let words = text
            .replacingOccurrences(of: #"[._\-*]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\b(pvt|ltd|private|limited|india|in|mktp|payments?)\b"#, with: "", options: [.regularExpression, .caseInsensitive])
            .split(separator: " ")
            .filter { !$0.allSatisfy(\.isNumber) }
            .map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }
        let name = words.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "UPI payment" : name
    }

    /// A best guess at the category for a cleaned-up name, if it's a merchant we know.
    static func category(for name: String) -> Category? {
        lookup(name)?.category
    }
}
