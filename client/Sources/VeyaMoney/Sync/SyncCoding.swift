import SwiftUI

/// JSON helpers shared by load and save. Models go through Codable, then travel as plain JSON objects
/// so money can be converted and group rows assembled field by field.
enum Wire {
    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// A model as a JSON object (or array, or value).
    static func object<T: Encodable>(_ value: T) -> Any {
        guard let data = try? encoder.encode(value),
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return NSNull() }
        return object
    }

    static func decode<T: Decodable>(_ type: T.Type, from object: Any) throws -> T {
        try decoder.decode(type, from: JSONSerialization.data(withJSONObject: object, options: [.fragmentsAllowed]))
    }

    /// Stable bytes for a JSON value, to tell whether it changed since the last save.
    static func fingerprint(_ object: Any) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .fragmentsAllowed])) ?? Data()
    }
}

/// The app counts whole rupees; the server stores whole paise.
enum Paise {
    /// Keys that hold rupees in the app's models, at any depth of a synced record.
    static let moneyKeys: Set<String> = [
        "amount", "total", "share", "limit", "target", "saved", "price", "extras", "discount", "refunded",
        "budget", "cashAtMonthStart",
    ]

    static func from(rupees: Int) -> Int { rupees * 100 }
    static func rupees(_ paise: Any?) -> Int { ((paise as? NSNumber)?.intValue ?? 0) / 100 }

    /// Every money field in a record, rupees → paise.
    static func toServer(_ value: Any) -> Any { convert(value) { $0 * 100 } }
    /// Every money field in a record, paise → rupees.
    static func fromServer(_ value: Any) -> Any { convert(value) { $0 / 100 } }

    private static func convert(_ value: Any, _ change: (Double) -> Double) -> Any {
        if let dict = value as? JSON {
            var out: JSON = [:]
            for (key, inner) in dict {
                if moneyKeys.contains(key), let number = inner as? NSNumber, !isBool(number) {
                    let changed = change(number.doubleValue)
                    out[key] = changed == changed.rounded() ? NSNumber(value: Int(changed)) : NSNumber(value: changed)
                } else {
                    out[key] = convert(inner, change)
                }
            }
            return out
        }
        if let array = value as? [Any] { return array.map { convert($0, change) } }
        return value
    }

    private static func isBool(_ number: NSNumber) -> Bool { CFGetTypeID(number) == CFBooleanGetTypeID() }
}

/// Days in the app are stored as `day` + `monthsAgo`, counted back from the month the store was loaded
/// in (`anchor`); the server wants real dates. Months are indexed as year × 12 + month − 1.
@MainActor
enum DayCalendar {
    /// The month every `monthsAgo` in the store counts back from. Set on each load, so a store loaded in
    /// November keeps meaning November until the next load, even when midnight on the 30th passes.
    static var anchor = index(of: Date())

    /// The month a date falls in on the phone's calendar.
    nonisolated static func index(of date: Date) -> Int {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: date)
        return (parts.year ?? 2000) * 12 + (parts.month ?? 1) - 1
    }

    /// "2026-10-30" for day 30, one month ago.
    static func date(day: Int, monthsAgo: Int) -> String {
        let index = anchor - monthsAgo
        return String(format: "%04d-%02d-%02d", index / 12, index % 12 + 1, day)
    }

    static func parse(_ date: String) -> (day: Int, monthsAgo: Int) {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return (1, 0) }
        return (parts[2], anchor - (parts[0] * 12 + parts[1] - 1))
    }

    /// "2026-11" for a month index, and back.
    static func monthText(_ index: Int) -> String { String(format: "%04d-%02d", index / 12, index % 12 + 1) }
    static func month(from text: String) -> Int? {
        let parts = text.split(separator: "-").prefix(2).compactMap { Int($0) }
        return parts.count == 2 ? parts[0] * 12 + parts[1] - 1 : nil
    }
}

/// A `monthsAgo` only means something next to the month it was counted from. Every synced object that
/// holds one also carries `inMonth` ("2026-11", the month it falls in), so a load in a later month
/// counts it back from that month instead of showing last month's payments as this month's.
@MainActor
enum MonthStamp {
    static let key = "inMonth"

    /// Adds `inMonth` beside every `monthsAgo`, at any depth of a record.
    static func stamp(_ value: Any) -> Any {
        rewrite(value) { object in
            guard let ago = object["monthsAgo"] as? Int else { return object }
            var object = object
            object[key] = DayCalendar.monthText(DayCalendar.anchor - ago)
            return object
        }
    }

    /// Turns each `inMonth` back into `monthsAgo` from the anchor month. Objects saved before `inMonth`
    /// existed are counted from `savedIn`, the month the server last stored them.
    static func age(_ value: Any, savedIn: Int?) -> Any {
        rewrite(value) { object in
            guard let ago = object["monthsAgo"] as? Int else { return object }
            var object = object
            if let month = (object[key] as? String).flatMap(DayCalendar.month(from:)) {
                object["monthsAgo"] = DayCalendar.anchor - month
            } else if let savedIn {
                object["monthsAgo"] = ago + DayCalendar.anchor - savedIn
            }
            object.removeValue(forKey: key)
            return object
        }
    }

    private static func rewrite(_ value: Any, _ change: (JSON) -> JSON) -> Any {
        if let object = value as? JSON { return change(object.mapValues { rewrite($0, change) }) }
        if let array = value as? [Any] { return array.map { rewrite($0, change) } }
        return value
    }
}

// MARK: - Kept Wren answers

/// An answer kept from Wren, as it syncs: the bars' colours as hex, the button as its server name.
struct KeptAnswer: Codable {
    struct Bar: Codable { var label: String; var value: String; var fraction: Double; var color: UInt32 }
    var id: String
    var text: String
    var bars: [Bar]
    var action: String?
    var card: Card?
    struct Card: Codable { var kicker: String; var big: String; var title: String; var meta: String }

    init(_ message: ChatMessage) {
        id = message.id.uuidString
        text = message.text
        bars = message.bars.map { Bar(label: $0.label, value: $0.value, fraction: $0.fraction, color: $0.color.hexValue) }
        action = message.action?.serverName
        card = message.card.map { Card(kicker: $0.kicker, big: $0.big, title: $0.title, meta: $0.meta) }
    }

    var message: ChatMessage {
        ChatMessage(id: UUID(uuidString: id) ?? UUID(), fromAI: true, text: text,
                    bars: bars.map { AIBar(label: $0.label, value: $0.value, fraction: $0.fraction, color: Color(hex: $0.color)) },
                    action: action.flatMap(AIAction.init(server:)),
                    card: card.map { AICard(kicker: $0.kicker, big: $0.big, title: $0.title, meta: $0.meta) })
    }
}

extension Color {
    /// The colour as 0xRRGGBB, as it looks right now (light or dark).
    var hexValue: UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        let byte = { (v: CGFloat) in UInt32(max(0, min(255, (v * 255).rounded()))) }
        return byte(r) << 16 | byte(g) << 8 | byte(b)
    }
}

// MARK: - Singleton records

/// Goals & plans state that isn't its own list: the money plan, its style and answers.
struct PlanDoc: Codable {
    var plan: MoneyPlan?
    var pendingIncome: [IncomeCredit]
    var overrides: [String: String]
    var goalDates: [String: Date]
    var investmentBills: Set<String>
    var style: PlanStyle
    var styleSettings: PlanStyleSettings
    var invest: InvestAnswers?

    init(_ planner: PlannerState) {
        plan = planner.plan
        pendingIncome = planner.pendingIncome
        overrides = planner.overrides
        goalDates = planner.goalDates
        investmentBills = planner.investmentBills
        style = planner.style
        styleSettings = planner.styleSettings
        invest = planner.invest
    }

    func apply(to planner: inout PlannerState) {
        planner.plan = plan
        planner.pendingIncome = pendingIncome
        planner.overrides = overrides
        planner.goalDates = goalDates
        planner.investmentBills = investmentBills
        planner.style = style
        planner.styleSettings = styleSettings
        planner.invest = invest
    }
}

/// Device-wide state stored next to the settings toggles in the `settings` record.
struct SettingsExtras: Codable {
    var balances: [AccountKey: AccountBalance] = [:]
    var cashAtMonthStart = 0
    var accountIncluded: [AccountKey: Bool] = [:]
    var accountDigits: [AccountKey: String] = [:]
    var reminded: Set<String> = []
    var dismissedRecurring: Set<String> = []
    /// The order of the group cards.
    var groupOrder: [String] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        balances = try c.decodeIfPresent([AccountKey: AccountBalance].self, forKey: .balances) ?? [:]
        cashAtMonthStart = try c.decodeIfPresent(Int.self, forKey: .cashAtMonthStart) ?? 0
        accountIncluded = try c.decodeIfPresent([AccountKey: Bool].self, forKey: .accountIncluded) ?? [:]
        accountDigits = try c.decodeIfPresent([AccountKey: String].self, forKey: .accountDigits) ?? [:]
        reminded = try c.decodeIfPresent(Set<String>.self, forKey: .reminded) ?? []
        dismissedRecurring = try c.decodeIfPresent(Set<String>.self, forKey: .dismissedRecurring) ?? []
        groupOrder = try c.decodeIfPresent([String].self, forKey: .groupOrder) ?? []
    }
}

// MARK: - Group extras

/// Group fields the server keeps for the app without reading them.
struct GroupExtra: Codable {
    var meta = ""
    var presence: [String: DayRange] = [:]
    /// Members in the order the app shows them (contact ids, "me" for you).
    var memberOrder: [String] = []
}

/// Who a group member is in the app: the contact id, avatar and initials.
struct MemberExtra: Codable {
    var personId: String?
    var initials: String?
    var gender: Gender?
}

/// Expense fields beyond title, amount, payers and splits. Money here is in paise, like the rest of the row.
struct ExpenseExtra: Codable {
    var paidBy: String?
    var payments: [ExpensePayment] = []
    var extras = 0
    var discount = 0
    var currency: String?
    var foreignAmount: Double?
    var reimbursed = false
    var refunded = 0
}

/// Settle-up fields beyond who paid whom: the kind and the day.
struct SettlementExtra: Codable {
    var kind: SettlementKind = .settle
    var day = 1
    var monthsAgo = 0
}
