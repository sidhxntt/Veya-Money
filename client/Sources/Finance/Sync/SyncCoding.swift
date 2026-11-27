import Foundation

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

/// Days in the app are stored as `day` + `monthsAgo`, counted back from this month on the phone's
/// clock; the server wants real dates.
enum DayCalendar {
    static var year: Int { Calendar(identifier: .gregorian).component(.year, from: Date()) }
    static var month: Int { Calendar(identifier: .gregorian).component(.month, from: Date()) }

    /// "2026-10-30" for day 30, one month ago.
    static func date(day: Int, monthsAgo: Int) -> String {
        let index = year * 12 + (month - 1) - monthsAgo
        return String(format: "%04d-%02d-%02d", index / 12, index % 12 + 1, day)
    }

    static func parse(_ date: String) -> (day: Int, monthsAgo: Int) {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return (1, 0) }
        return (parts[2], (year * 12 + month - 1) - (parts[0] * 12 + parts[1] - 1))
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
