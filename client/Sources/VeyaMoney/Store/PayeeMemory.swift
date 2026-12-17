import Foundation

/// Payees the SMS doesn't name well, and the name you give them once (`docs/edge-cases.md`, rows H3, H4, H6):
/// an opaque UPI ID (a shop's QR code, a phone number), a gateway with no shop after it (RAZORPAY, BILLDESK,
/// PAYU), or no name at all ("Rs 450 debited from A/c XX1234. Ref 4321"). The name is kept as a rule, and the next
/// payment from the same payee is called by it and takes its category.
///
/// Rows keep what the SMS said about the other side (`Txn.counterparty`, `digits`, `reference`, row P2), so this
/// works on a payment reviewed days later, after the SMS text itself is gone.
enum PayeeKey: Equatable, Sendable {
    /// A UPI ID that names no one ("q81234567@ybl", "9876543210@paytm").
    case upi(String)
    /// Only a gateway, and the amount: the same gateway takes many shops' money, so the amount tells them apart.
    case gateway(String, amount: Int)
    /// Nothing at all: the account it left, the amount, and the day of the month.
    case nameless(digits: String, amount: Int, day: Int)

    /// How far apart in the month two nameless payments can be and still be the same one.
    static let dayWindow = 3

    /// `counterparty` is the other side as the SMS wrote it (empty when it named none); `digits` the account
    /// digits it named; `day` the day of the month. Nil when the SMS names the payee well enough.
    init?(counterparty: String, digits: String?, amount: Int, day: Int) {
        let other = counterparty.trimmingCharacters(in: .whitespacesAndNewlines)
        if let vpa = AlertParser.upiID(in: other)?.lowercased() {
            guard Self.isOpaque(vpa) else { return nil }
            self = .upi(vpa)
            return
        }
        let name = other.isEmpty ? "" : MerchantNames.clean(AlertParser.withoutRail(other))
        if let gateway = MerchantNames.gatewayOnly(name) {
            guard amount > 0 else { return nil }
            self = .gateway(gateway, amount: amount)
            return
        }
        if Ledger.isGeneric(name), let digits, !digits.isEmpty, amount > 0 {
            self = .nameless(digits: digits, amount: amount, day: day)
            return
        }
        return nil
    }

    /// A UPI ID whose handle is mostly a number: a QR code's ID or a phone number, not a name.
    static func isOpaque(_ vpa: String) -> Bool {
        let handle = vpa.prefix { $0 != "@" }
        return handle.filter(\.isNumber).count >= 4 || MerchantNames.clean(vpa).hasPrefix("UPI ••")
    }

    /// Whether a payee rule was made for this payee.
    func fits(_ rule: Rule) -> Bool {
        guard rule.enabled, rule.name != nil else { return false }
        switch self {
        case .upi(let vpa):
            return rule.gateway == nil && rule.digits == nil && rule.match.lowercased() == vpa
        case .gateway(let gateway, let amount):
            return rule.gateway == gateway && rule.amount == amount
        case .nameless(let digits, let amount, let day):
            guard rule.gateway == nil, rule.digits == digits, rule.amount == amount, let ruleDay = rule.day else { return false }
            let apart = abs(ruleDay - day)
            return min(apart, 31 - apart) <= Self.dayWindow
        }
    }

    /// A new rule that calls this payee `name`.
    func rule(id: String, name: String, category: Category) -> Rule {
        var rule = Rule(id: id, match: match, category: category, groupID: nil, enabled: true)
        rule.name = name
        switch self {
        case .upi: break
        case .gateway(let gateway, let amount):
            rule.gateway = gateway
            rule.amount = amount
        case .nameless(let digits, let amount, let day):
            rule.digits = digits
            rule.amount = amount
            rule.day = day
        }
        return rule
    }

    /// The rule's text in Settings: the UPI ID, or what the payee is matched by. Never a name a shop could have,
    /// so an older version that matches rules by name alone doesn't take it for one.
    var match: String {
        switch self {
        case .upi(let vpa): return vpa
        case .gateway(let gateway, let amount): return "\(gateway) · ₹\(amount)"
        case .nameless(let digits, let amount, _): return "₹\(amount) from ••\(digits)"
        }
    }

    /// How the payee is described when you name it, at the start of a sentence.
    var label: String {
        switch self {
        case .upi(let vpa): return "Payments to \(vpa)"
        case .gateway(let gateway, let amount): return "\(gateway) payments of ₹\(amount)"
        case .nameless(let digits, let amount, _): return "₹\(amount) payments from ••\(digits)"
        }
    }
}

extension AlertParser {
    /// The bank's reference for the payment ("UPI Ref No 433412345678", "Ref 4321", "RRN 512345678901",
    /// "UTR HDFCN52026121712345"), when the SMS gives one.
    static func reference(in raw: String) -> String? {
        let label = #"\b(?:upi\s*ref(?:erence)?|imps\s*ref(?:erence)?|ref(?:erence)?|rrn|utr|txn\s*(?:id|no|ref)|transaction\s*(?:id|ref(?:erence)?))"#
        let value = #"\s*(?:no\.?|number|num|id)?\s*[:.#\-]?\s*([A-Za-z0-9]{4,24})\b"#
        return allMatches(label + value, in: raw).first { $0.contains(where: \.isNumber) }
    }
}

extension AppStore {
    /// The payee a row was paid to, when the SMS named it too poorly to tell (a plain payment only).
    func payeeKey(of t: Txn) -> PayeeKey? {
        guard t.kind == .expense, !t.notSpending, t.billID == nil, t.counterparty != nil || t.digits != nil else { return nil }
        return PayeeKey(counterparty: t.counterparty ?? "", digits: t.digits, amount: t.total, day: t.day)
    }

    /// The name rule for a payee, if you named it.
    func payeeRule(for key: PayeeKey?) -> Rule? {
        guard let key else { return nil }
        return rules.first { key.fits($0) }
    }

    /// Whether a row is one whose payee you can name once ("Name this payee").
    func canNamePayee(_ t: Txn) -> Bool { payeeKey(of: t) != nil }

    /// What the SMS said, from the parts kept on the row, for when the SMS itself is gone (it stays on the iPhone
    /// that read it, until a reload): "To q81234567@ybl · A/c ••1234 · Ref 433412345678".
    func savedParts(of t: Txn) -> String? {
        var parts: [String] = []
        if let other = t.counterparty { parts.append("\(t.kind.isMoneyIn ? "From" : "To") \(other)") }
        if let digits = t.digits { parts.append("A/c ••\(digits)") }
        if let reference = t.reference { parts.append("Ref \(reference)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Names the payee of a row the SMS didn't name well: the row is called `name`, and so is every later payment
    /// from the same payee (and any other already logged under the SMS's name).
    func namePayee(_ id: String, as given: String) {
        let name = given.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let t = txn(id) else { return }
        guard let key = payeeKey(of: t) else {
            updateTxn(id) { $0.title = name }
            return
        }
        let category = t.category != .other ? t.category : MerchantNames.category(for: name) ?? .other
        let rule: Rule
        if let index = rules.firstIndex(where: { key.fits($0) }) {
            rules[index].name = name
            rules[index].category = category
            rule = rules[index]
        } else {
            // First, so it wins over a broader rule that also matches.
            rule = key.rule(id: nextID("ru"), name: name, category: category)
            rules.insert(rule, at: 0)
        }
        let before = t.title
        for i in txns.indices where txns[i].id == id || (txns[i].title == before && payeeKey(of: txns[i]).map { $0.fits(rule) } == true) {
            txns[i].title = name
            if txns[i].category == .other { txns[i].category = category }
        }
        showToast("\(key.label) will be called \(name)")
    }
}
