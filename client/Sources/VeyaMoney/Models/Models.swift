import CryptoKit
import SwiftUI

// MARK: - Categories & accounts

enum Category: String, Codable, CodingKeyRepresentable, CaseIterable, Identifiable, Hashable, Sendable {
    case food = "Food"
    case drinks = "Drinks"
    case groceries = "Groceries"
    case travel = "Travel"
    case fuel = "Fuel"
    case stay = "Stay"
    case bills = "Bills"
    case shopping = "Shopping"
    case fun = "Fun"
    case health = "Health"
    case gifts = "Gifts"
    /// Money sent to parents, a spouse or family at home: spending, its own line (edge case I24).
    case family = "Family"
    case other = "Other"

    var id: String { rawValue }
    var label: String { rawValue }

    /// SF Symbol for category tiles and pickers.
    var symbol: String {
        switch self {
        case .food: return "fork.knife"
        case .drinks: return "wineglass.fill"
        case .groceries: return "cart.fill"
        case .travel: return "car.fill"
        case .fuel: return "fuelpump.fill"
        case .stay: return "bed.double.fill"
        case .bills: return "bolt.fill"
        case .shopping: return "bag.fill"
        case .fun: return "ticket.fill"
        case .health: return "cross.case.fill"
        case .gifts: return "gift.fill"
        case .family: return "house.fill"
        case .other: return "square.grid.2x2.fill"
        }
    }

    /// Strong colour used in bars and legends.
    var color: Color {
        switch self {
        case .food: return Color(hex: 0xFFB547)
        case .drinks: return Color(hex: 0xF472B6)
        case .groceries: return Color(hex: 0x3DDC97)
        case .travel: return Color(hex: 0x6FA3FF)
        case .fuel: return Color(hex: 0xFB923C)
        case .stay: return Color(hex: 0x38BDF8)
        case .bills: return Color(hex: 0xB9A1FF)
        case .shopping: return Color(hex: 0xFF8A8A)
        case .fun: return Color(hex: 0xC8F169)
        case .health: return Color(hex: 0x2DD4BF)
        case .gifts: return Color(hex: 0xE879F9)
        case .family: return Color(hex: 0xF5C451)
        case .other: return Color(hex: 0x9AA0A9)
        }
    }

    /// Soft tint + readable ink for avatars and chips.
    var swatch: Swatch {
        switch self {
        case .food: return Swatch(bg: Color(hex: 0xFFE9C7), fg: Color(hex: 0x7A4300))
        case .drinks: return Swatch(bg: Color(hex: 0xFCE1EF), fg: Color(hex: 0x8A1452))
        case .groceries: return Swatch(bg: Color(hex: 0xD7F7E8), fg: Color(hex: 0x0B5A37))
        case .travel: return Swatch(bg: Color(hex: 0xDCE6FF), fg: Color(hex: 0x1E3A8A))
        case .fuel: return Swatch(bg: Color(hex: 0xFFE6D2), fg: Color(hex: 0x7C2D12))
        case .stay: return Swatch(bg: Color(hex: 0xD8F1FD), fg: Color(hex: 0x0C4A6E))
        case .bills: return Swatch(bg: Color(hex: 0xEDE5FF), fg: Color(hex: 0x4B2A99))
        case .shopping: return Swatch(bg: Color(hex: 0xFFDCDC), fg: Color(hex: 0x8A1C1C))
        case .fun: return Swatch(bg: Color(hex: 0xEEF9D6), fg: Color(hex: 0x3F6212))
        case .health: return Swatch(bg: Color(hex: 0xD5F6F1), fg: Color(hex: 0x115E59))
        case .gifts: return Swatch(bg: Color(hex: 0xF9E1FD), fg: Color(hex: 0x701A75))
        case .family: return Swatch(bg: Color(hex: 0xFDF1CF), fg: Color(hex: 0x6B4E00))
        case .other: return Swatch(bg: Color(hex: 0xE4E6EA), fg: Color(hex: 0x22252B))
        }
    }

    var next: Category {
        let all = Category.allCases
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + 1) % all.count]
    }
}

/// Where payments come from. Each one can be excluded from spending totals.
enum AccountKey: String, Codable, CodingKeyRepresentable, CaseIterable, Identifiable, Hashable, Sendable {
    case hdfc, icici, sbi, axis, kotak, bob, pnb, canara, union, idfc, indusind, yes
    case federal, au, rbl, idbi, indianBank, boi, central, hsbc, standardChartered, dbs, airtel, paytm, ippb
    case amex, onecard, slice, uni, scapia, sbiCard
    /// Alerts from a bank the app doesn't know by name ("Bank SMS").
    case otherBank
    /// An "applePay" key synced by an older version (it logged Wallet taps) has no case: decoding skips it
    /// (`SettingsExtras.byKey`, `Lossy`), and its rows count under `.cash` (see `legacySources`).
    case screenshots, cash

    var id: String { rawValue }

    /// The banks whose alerts the app recognises (each gets its own row once one of its alerts arrives).
    static let banks: [AccountKey] = [.hdfc, .icici, .sbi, .axis, .kotak, .bob, .pnb, .canara, .union, .idfc, .indusind, .yes,
                                      .federal, .au, .rbl, .idbi, .indianBank, .boi, .central, .hsbc, .standardChartered, .dbs,
                                      .airtel, .paytm, .ippb]
    /// Companies that only issue credit cards. A card of theirs is a credit card unless the alert says otherwise.
    static let cardIssuers: [AccountKey] = [.amex, .onecard, .slice, .uni, .scapia, .sbiCard]
    /// The keys the first versions of the app knew. Synced data for them stays in the old shape, so an iPhone
    /// still on an older version can read it.
    static let original: Set<AccountKey> = [.hdfc, .icici, .sbi, .axis, .kotak, .bob, .pnb, .canara, .union, .idfc, .indusind, .yes,
                                            .screenshots, .cash]

    /// A bank, a card company or "other banks": alerts come from it, and it shows once one has.
    var isBank: Bool { Self.banks.contains(self) || Self.cardIssuers.contains(self) || self == .otherBank }
    var isCardIssuer: Bool { Self.cardIssuers.contains(self) }

    var label: String {
        switch self {
        case .hdfc: return "HDFC Bank"
        case .icici: return "ICICI Bank"
        case .sbi: return "State Bank of India"
        case .axis: return "Axis Bank"
        case .kotak: return "Kotak Mahindra Bank"
        case .bob: return "Bank of Baroda"
        case .pnb: return "Punjab National Bank"
        case .canara: return "Canara Bank"
        case .union: return "Union Bank of India"
        case .idfc: return "IDFC FIRST Bank"
        case .indusind: return "IndusInd Bank"
        case .yes: return "YES Bank"
        case .federal: return "Federal Bank"
        case .au: return "AU Small Finance Bank"
        case .rbl: return "RBL Bank"
        case .idbi: return "IDBI Bank"
        case .indianBank: return "Indian Bank"
        case .boi: return "Bank of India"
        case .central: return "Central Bank of India"
        case .hsbc: return "HSBC"
        case .standardChartered: return "Standard Chartered"
        case .dbs: return "DBS Bank"
        case .airtel: return "Airtel Payments Bank"
        case .paytm: return "Paytm Payments Bank"
        case .ippb: return "India Post Payments Bank"
        case .amex: return "American Express"
        case .onecard: return "OneCard"
        case .slice: return "slice"
        case .uni: return "Uni Cards"
        case .scapia: return "Scapia"
        case .sbiCard: return "SBI Card"
        case .otherBank: return "Other banks"
        case .screenshots: return "Screenshots"
        case .cash: return "Cash, UPI & manual entries"
        }
    }

    var sources: [String] {
        // Alerts from a bank the app doesn't know by name are logged as "Bank SMS" or "Email".
        if self == .otherBank { return ["Bank SMS", "Email", "Bank Email"] }
        if isBank { return ["\(shortName) SMS", "\(shortName) Email"] }
        switch self {
        case .screenshots: return ["Screenshot"]
        case .cash: return ["Cash", "Manual", "UPI", "Card", "Bank", "Bill scan", "GPay", "PhonePe", "Paytm", "BHIM", "Recurring"]
            + Self.legacySources
        default: return []
        }
    }

    /// Short name for balances and alerts.
    var shortName: String {
        switch self {
        case .hdfc: return "HDFC"
        case .icici: return "ICICI"
        case .sbi: return "SBI"
        case .axis: return "Axis"
        case .kotak: return "Kotak"
        case .bob: return "BOB"
        case .pnb: return "PNB"
        case .canara: return "Canara"
        case .union: return "Union Bank"
        case .idfc: return "IDFC FIRST"
        case .indusind: return "IndusInd"
        case .yes: return "YES Bank"
        case .federal: return "Federal"
        case .au: return "AU Bank"
        case .rbl: return "RBL"
        case .idbi: return "IDBI"
        case .indianBank: return "Indian Bank"
        case .boi: return "BOI"
        case .central: return "Central Bank"
        case .hsbc: return "HSBC"
        case .standardChartered: return "StanChart"
        case .dbs: return "DBS"
        case .airtel: return "Airtel Bank"
        case .paytm: return "Paytm Bank"
        case .ippb: return "IPPB"
        case .amex: return "Amex"
        case .onecard: return "OneCard"
        case .slice: return "slice"
        case .uni: return "Uni"
        case .scapia: return "Scapia"
        case .sbiCard: return "SBI Card"
        case .otherBank: return "Bank"
        case .screenshots: return "Screenshots"
        case .cash: return "Cash"
        }
    }

    /// Sources only older versions logged: "Apple Pay" (a Wallet tap, a card payment). Their rows still show
    /// and count, under Cash, UPI & manual entries.
    static let legacySources = ["Apple Pay"]

    /// Group shares (source "Group") always count, so they map to nil.
    static func forSource(_ source: String) -> AccountKey? {
        if source == "Group" { return nil }
        return AccountKey.allCases.first { $0.sources.contains(source) } ?? .cash
    }
}

/// One of your accounts or cards, learnt from its own alerts: the bank, the digits its alerts use, and what it is.
struct OwnAccount: Codable, Hashable, Sendable, Identifiable {
    enum Kind: String, Codable, Hashable, Sendable {
        case savings, creditCard, debitCard, prepaid

        var label: String {
            switch self {
            case .savings: return "Account"
            case .creditCard: return "Credit Card"
            case .debitCard: return "Debit Card"
            case .prepaid: return "Prepaid Card"
            }
        }

        var isCard: Bool { self != .savings }
    }

    var bank: AccountKey
    /// The last digits as its alerts write them: four, three in some ICICI alerts, five for Amex.
    var digits: String
    var kind: Kind = .savings
    /// What a credit card's alerts last said about its limit and dues.
    var card: CardLimits? = nil
    /// Switched off in Accounts & sources: its payments are kept but don't count (a spouse's add-on card,
    /// a parent's account). Nil counts.
    var excluded: Bool? = nil

    /// "hdfc-0937". A balance from an alert that named no digits is kept under the bank alone ("hdfc"),
    /// which is also how balances were kept before accounts had digits.
    var id: String { Self.id(bank, digits) }
    static func id(_ bank: AccountKey, _ digits: String?) -> String {
        guard let digits, !digits.isEmpty else { return bank.rawValue }
        return "\(bank.rawValue)-\(digits)"
    }

    /// The bank and, for a card, what kind: "HDFC", "HDFC Credit Card", "Amex".
    var shortName: String {
        guard kind.isCard, !(bank.isCardIssuer && kind == .creditCard) else { return bank.shortName }
        return "\(bank.shortName) \(kind.label)"
    }

    /// "HDFC ••0937", "HDFC Credit Card ••1234".
    var name: String { digits.isEmpty ? shortName : "\(shortName) ••\(digits)" }

    /// Whether `other` digits name this account. Banks shorten them differently ("XX937", "0937", "31004"),
    /// so the shorter must end the longer, and at least three must match.
    func matches(_ other: String) -> Bool {
        guard !digits.isEmpty, !other.isEmpty, min(digits.count, other.count) >= 3 else { return false }
        return digits.hasSuffix(other) || other.hasSuffix(digits)
    }
}

/// A credit card's limit and dues, as its alerts last gave them. Rupees.
struct CardLimits: Codable, Hashable, Sendable {
    /// The card's whole credit limit.
    var limit: Int? = nil
    /// What you can still spend ("Avl Lmt", "Available limit", a card's "Available Bal").
    var available: Int? = nil
    /// The total due on the last statement.
    var due: Int? = nil
    var minimumDue: Int? = nil
    /// When the alert that said so was sent.
    var date: Date? = nil

    var isEmpty: Bool { limit == nil && available == nil && due == nil && minimumDue == nil }
}

/// Your accounts and cards, in the order the app learnt them.
struct OwnAccounts: Codable, Hashable, Sendable, ExpressibleByDictionaryLiteral, ExpressibleByArrayLiteral {
    var list: [OwnAccount] = []

    init(_ list: [OwnAccount] = []) { self.list = list }
    init(arrayLiteral elements: OwnAccount...) { list = elements }
    /// One savings account per bank, the way the app kept them before (`[.hdfc: "0937"]`).
    init(dictionaryLiteral elements: (AccountKey, String)...) {
        list = elements.map { OwnAccount(bank: $0.0, digits: $0.1) }
    }

    var isEmpty: Bool { list.isEmpty }

    /// The digits of your first account at a bank.
    subscript(bank: AccountKey) -> String? {
        list.first { $0.bank == bank && !$0.digits.isEmpty }?.digits
    }

    /// An account's digits, nil when its alerts never named them.
    subscript(account: OwnAccount) -> String? {
        account.digits.isEmpty ? nil : account.digits
    }

    func at(_ bank: AccountKey) -> [OwnAccount] { list.filter { $0.bank == bank } }

    /// The account these digits name: at `bank` when given, else at any bank.
    func account(_ bank: AccountKey?, digits: String) -> OwnAccount? {
        list.first { (bank == nil || $0.bank == bank) && $0.matches(digits) }
    }

    func account(id: String) -> OwnAccount? { list.first { $0.id == id } }

    mutating func update(_ account: OwnAccount) {
        if let index = list.firstIndex(where: { $0.id == account.id }) { list[index] = account } else { list.append(account) }
    }

    /// Reads the list, and the `{"hdfc": "0937"}` the app synced before it knew more than one account per bank.
    /// Entries a newer version wrote that this one can't read are skipped.
    init(from decoder: Decoder) throws {
        let single = try decoder.singleValueContainer()
        if let rows = try? single.decode([Lossy<OwnAccount>].self) {
            list = rows.compactMap(\.value)
        } else {
            let old = try single.decode([String: String].self)
            list = old.compactMap { key, digits in
                AccountKey(rawValue: key).map { OwnAccount(bank: $0, digits: digits) }
            }.sorted { $0.id < $1.id }
        }
    }

    func encode(to encoder: Encoder) throws {
        var single = encoder.singleValueContainer()
        try single.encode(list)
    }
}

/// A value that decodes to nil instead of failing the whole list.
struct Lossy<Value: Decodable>: Decodable {
    var value: Value?
    init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}

// MARK: - People & groups

enum Gender: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case female, male, nonbinary, unspecified

    var id: String { rawValue }

    var label: String {
        switch self {
        case .female: return "Female"
        case .male: return "Male"
        case .nonbinary: return "Non-binary"
        case .unspecified: return "Prefer not to say"
        }
    }

    /// Name of the avatar image in the asset catalog, or nil to fall back to initials.
    var avatarAsset: String? {
        switch self {
        case .female: return "AvatarFemale"
        case .male: return "AvatarMale"
        case .nonbinary, .unspecified: return nil
        }
    }
}

/// Where you are in life, money-wise. Age is a big factor in what a good plan looks like:
/// how much cushion you need, how long your money has to grow, and what to protect.
enum LifeStage: String, CaseIterable, Hashable, Sendable {
    case startingOut, earlyCareer, building, peakEarning, preRetirement, retired

    /// Ages people can pick.
    static let ages = 16...90

    init(age: Int) {
        switch age {
        case ..<22: self = .startingOut
        case 22..<30: self = .earlyCareer
        case 30..<40: self = .building
        case 40..<50: self = .peakEarning
        case 50..<60: self = .preRetirement
        default: self = .retired
        }
    }

    var name: String {
        switch self {
        case .startingOut: return "Starting out"
        case .earlyCareer: return "Early career"
        case .building: return "Building years"
        case .peakEarning: return "Peak earning"
        case .preRetirement: return "Nearing retirement"
        case .retired: return "Retirement"
        }
    }

    /// What matters most with money at this stage, in a line.
    var focus: String {
        switch self {
        case .startingOut: return "Build the habit: track spends and keep a small cushion."
        case .earlyCareer: return "Time is on your side, so saving early counts the most."
        case .building: return "Home, family and EMIs: keep 6 months of costs aside."
        case .peakEarning: return "Your best saving years. Health cover matters more now."
        case .preRetirement: return "Clear loans and keep more of your money safe."
        case .retired: return "Make savings last, with a steady monthly income."
        }
    }

    /// A few words for small spaces, like the profile card.
    var tagline: String {
        switch self {
        case .startingOut: return "Build the habit first."
        case .earlyCareer: return "Time is on your side."
        case .building: return "Keep six months aside."
        case .peakEarning: return "Your best saving years."
        case .preRetirement: return "Make your money safer."
        case .retired: return "Make your savings last."
        }
    }

    var symbol: String {
        switch self {
        case .startingOut: return "leaf.fill"
        case .earlyCareer: return "bolt.fill"
        case .building: return "house.fill"
        case .peakEarning: return "chart.line.uptrend.xyaxis"
        case .preRetirement: return "shield.fill"
        case .retired: return "sun.max.fill"
        }
    }
}

struct Person: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var initials: String
    /// One UPI ID, or several separated by commas or spaces. Payment links use the first (`mainUPI`).
    var upi: String
    var gender: Gender = .unspecified
    /// Someone outside your contacts added for one expense (a friend's friend, a parent who paid).
    var isGuest: Bool = false
    /// Their Veya Money account, once they've joined a group with you: they can be added to another straight away.
    var accountID: String? = nil

    /// The UPI ID to pay them on: the first of theirs.
    var mainUPI: String { Ledger.mainUPI(upi) }
}

struct FinGroup: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var colorIndex: Int
    var members: [String]
    var tripMode: Bool
    var simplifyDebts: Bool
    var meta: String
    /// Spending cap for a trip, in ₹. Nil when no budget is set.
    var budget: Int? = nil
    /// How new expenses are split unless changed.
    var defaultSplit: SplitDefault = .equal
    /// Whether your share counts towards Logger totals and budgets (off for reimbursed costs).
    var countInSpending: Bool = true
    /// A shared pot people put money into and pay from. Shows up as "Kitty" in the group.
    var hasKitty: Bool = false
    /// On trips: the days each member was there, as ordinals (see `AppStore.ordinal`). Missing = whole trip.
    var presence: [String: DayRange] = [:]
    /// The numbers of the default split when it's by percent or shares (a couple at 60/40), by person. Nil or empty:
    /// none remembered yet.
    var defaultValues: [String: Int]? = nil
    /// True when someone else owns the group: you can leave it, but only its owner can delete it (GE14).
    var leaveOnly: Bool? = nil
}

/// First and last day someone was around. Either end can be open.
struct DayRange: Codable, Hashable, Sendable {
    var from: Int?
    var to: Int?

    func contains(_ day: Int) -> Bool { (from.map { day >= $0 } ?? true) && (to.map { day <= $0 } ?? true) }
}

/// One payment towards an expense. Several of these cover bills paid by more than one person,
/// or one person paying part in cash and part on UPI, or a deposit now and the rest later.
struct ExpensePayment: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var person: String
    var amount: Int
    var method: String
    /// Optional label, like "Deposit" or "Balance".
    var label: String = ""
}

/// A line on an itemised bill and who had it.
struct ExpenseItem: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var price: Int
    var people: [String]
}

/// Starting split mode for new group expenses.
enum SplitDefault: String, Codable, CaseIterable, Hashable, Sendable {
    case equal = "Equally"
    case exact = "Exact ₹"
    case percent = "%"
    case shares = "Shares"
}

struct GroupExpense: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var groupID: String
    var title: String
    var amount: Int
    var paidBy: String
    var splits: [String: Int]
    var day: Int
    var category: Category
    /// 0 = this month, 1 = last month, and so on.
    var monthsAgo: Int = 0
    /// Optional free-text note.
    var note: String = ""
    /// How it was paid: UPI, Cash, Card or Bank. Nil for older entries.
    var method: String? = nil
    /// Photo of the receipt, when one was scanned or picked.
    var receipt: Data? = nil
    /// The photo's key in your account (`/v1/uploads`), once it's uploaded. A new photo clears it.
    var receiptKey: String? = nil
    /// Who paid what. Empty means `paidBy` paid the whole amount.
    var payments: [ExpensePayment] = []
    /// Itemised lines, when the bill was split item by item.
    var items: [ExpenseItem] = []
    /// Tax, service charge and tip added to the items, and any discount taken off.
    var extras: Int = 0
    var discount: Int = 0
    /// Paid in another currency: the code and the original amount. `amount` is always in ₹.
    var currency: String? = nil
    var foreignAmount: Double? = nil
    /// Your share gets paid back by work, so it doesn't count as your spending.
    var reimbursed: Bool = false
    /// How much has been refunded so far (already taken off `amount` and the splits).
    var refunded: Int = 0
    /// Added again on its day every month, with the same split (GroupRepeats.swift). Set on the first one.
    var repeatMonthly: Bool? = nil
    /// For a month's copy: the expense it repeats.
    var repeatOf: String? = nil
    /// On the template: the month ("2026-12") it didn't repeat because someone in its split has left the group. Set
    /// once, by the first phone to find it, so the group is told once (RP3).
    var repeatHeld: String? = nil
    /// Someone else in the group added it (from the server, on load). Deleting your own payment tied to it
    /// leaves the expense where it is.
    var addedByOther: Bool? = nil
    /// The name its writer had in the group when they added it (GE15), kept by the server for when they've left.
    var addedByName: String? = nil

    /// What each person paid towards this expense.
    var paidAmounts: [String: Int] {
        if payments.isEmpty { return [paidBy: amount] }
        var out: [String: Int] = [:]
        for payment in payments { out[payment.person, default: 0] += payment.amount }
        return out
    }

    /// Everyone who paid something, biggest first.
    var payers: [String] { paidAmounts.sorted { $0.value > $1.value }.map(\.key) }
}

struct Settlement: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var groupID: String
    var from: String
    var to: String
    var amount: Int
    var day: Int
    /// 0 = this month, 1 = last month, and so on.
    var monthsAgo: Int = 0
    var kind: SettlementKind = .settle
    var note: String = ""
    /// The bank SMS for it came in on the payer's or payee's phone: it really happened, not just a tap.
    var bankConfirmed: Bool? = nil
}

/// What a money movement between two people was.
enum SettlementKind: String, Codable, Hashable, Sendable {
    /// Paying back what you owe.
    case settle
    /// Lending money, not spending it.
    case loan
    /// Putting money into the group kitty.
    case kitty
    /// Paying someone what a third person owed them.
    case onBehalf
}

/// "from owes to amount".
struct Debt: Hashable, Sendable {
    let from: String
    let to: String
    let amount: Int
}

// MARK: - Personal ledger

enum TxnStatus: String, Codable, Hashable, Sendable { case review, logged }

/// A question a caught payment asks in To review, beyond "personal or split" (`docs/edge-cases.md`, section I).
enum ReviewAsk: String, Codable, Hashable, Sendable {
    /// Money to or from an account that might be yours ("Is ••5555 yours?").
    case ownAccount
    /// Paid to CRED: a card bill only once the card says the payment arrived.
    case cardApp
    /// A card bill for a card that isn't one of yours: spending, or money lent?
    case othersCard
    /// Cash paid into your account with none of your own ATM cash before it: yours, or someone's (rent)?
    case cashDeposit
}
/// What a Logger row is. Only `.expense` counts as spending; refunds take money off it.
enum TxnKind: String, Codable, Hashable, Sendable {
    /// Money you spent (or your share of a group bill).
    case expense
    /// Someone paid you back (a settle-up).
    case received
    /// You paid someone back (a settle-up).
    case paidBack
    /// Salary, freelance, rent received, interest, gifts, cashback.
    case income
    /// Money back from a shop; comes off that category's spending.
    case refund
    /// Between your own accounts. Never counted.
    case transfer
    /// Cash taken out. Counted when you log what the cash was spent on.
    case atm

    var isMoneyIn: Bool { self == .received || self == .income || self == .refund }
}

/// Kinds of money coming in, for the income picker.
enum IncomeType: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case salary = "Salary"
    case freelance = "Freelance"
    case rent = "Rent"
    case interest = "Interest"
    case gift = "Gift"
    case cashback = "Cashback"
    case other = "Other"

    var id: String { rawValue }
    var label: String { rawValue }

    var symbol: String {
        switch self {
        case .salary: return "briefcase.fill"
        case .freelance: return "laptopcomputer"
        case .rent: return "house.fill"
        case .interest: return "percent"
        case .gift: return "gift.fill"
        case .cashback: return "arrow.uturn.backward.circle.fill"
        case .other: return "plus.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .salary: return Color(hex: 0x3DDC97)
        case .freelance: return Color(hex: 0x6FA3FF)
        case .rent: return Color(hex: 0xFFB547)
        case .interest: return Color(hex: 0xB9A1FF)
        case .gift: return Color(hex: 0xFF8A8A)
        case .cashback: return Color(hex: 0xC8F169)
        case .other: return Color(hex: 0xB4B9C2)
        }
    }
}

/// One slice of a payment that covered several categories (a big Amazon order, say).
struct TxnPart: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var category: Category
    var amount: Int
}

/// Something that happens every month, like salary or a gym fee. Logged automatically on its day.
struct Recurring: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var amount: Int
    /// `.expense` or `.income`.
    var kind: TxnKind
    var category: Category
    var incomeType: IncomeType? = nil
    var source: String
    var day: Int
    var enabled: Bool = true
    /// Skipped for this month only; it comes back next month.
    var skipped: Bool = false
    /// The last month ("2026-12") it was logged or skipped in. A load after months the app wasn't opened logs each
    /// month in between (DT5).
    var loggedThrough: String? = nil
}

/// The balance a bank alert last reported.
struct AccountBalance: Codable, Hashable, Sendable {
    var amount: Int
    var day: Int
    var monthsAgo: Int = 0
    /// When the alert that gave it was sent, so a late, older alert doesn't replace it.
    var date: Date? = nil
}

struct Txn: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var total: Int
    var share: Int
    var category: Category
    var source: String
    var day: Int
    var minute: Int
    var groupID: String? = nil
    var status: TxnStatus = .logged
    var kind: TxnKind = .expense
    var suggestedGroupID: String? = nil
    var groupExpenseID: String? = nil
    var billID: String? = nil
    var notSpending: Bool = false
    /// Set on settle-ups so the row can show that person's avatar.
    var personID: String? = nil
    /// The settle-up this row records, so undoing it removes the row too.
    var settlementID: String? = nil
    /// 0 for this month, 1 for last month, and so on. The Logger home shows only this month;
    /// earlier months live in Past months.
    var monthsAgo: Int = 0
    var note: String = ""
    var receipt: Data? = nil
    /// The photo's key in your account (`/v1/uploads`), once it's uploaded. A new photo clears it.
    var receiptKey: String? = nil
    /// When set, spending is counted against these categories instead of `category`.
    var parts: [TxnPart] = []
    /// Why `notSpending` is on, shown under the row ("Reimbursed by work", "Card bill").
    var excludeReason: String? = nil
    var incomeType: IncomeType? = nil
    var recurringID: String? = nil
    /// The alert this was read from, so you can check what the app saw. Stays on this iPhone.
    var rawText: String? = nil
    /// SHA-256 of `rawText`. It syncs instead of the message, so every device can still spot the same
    /// alert twice and tell a row your bank confirmed from one typed in.
    var rawHash: String? = nil
    /// The hash of a second alert about the same money: the other side of a transfer or card bill, or
    /// the bank putting back cash an ATM didn't give. Seen again, it's already logged.
    var pairedHash: String? = nil
    /// For a transfer or card bill read from an alert: true for the side where the money arrived, so the
    /// other side can be paired with it.
    var arriving: Bool? = nil
    /// Cash you paid into a bank account: it comes out of cash in hand.
    var cashDeposit: Bool? = nil
    /// Which of your accounts or cards the alert was about (`OwnAccount.id`, "hdfc-1234"), so switching one
    /// off in Accounts & sources leaves its rows out. Nil for rows from before, and when the alert named none.
    var accountID: String? = nil
    /// From a message that may be made up (a person sent it, or it names an account that isn't yours at no
    /// bank): waits in review with the reason in `note`, and nothing else is matched to it. Cleared once kept.
    var doubtful: Bool? = nil
    /// A "not logged" row the balance check offered: the moment its window started (`AppStore.moment`). A
    /// payment SMS that arrives late, dated in that window, takes its amount off this row.
    var gapFrom: Int? = nil
    /// Digits the alert named for the other side ("to A/c XX5555"), so the other side of your own transfer can
    /// be found and that account learnt. Parsed from the SMS, which stays on the phone.
    var otherDigits: String? = nil
    /// The question this row asks in To review (`ReviewAsk`), as its raw value so an unknown one reads as none.
    var ask: String? = nil
    /// The other side as the SMS wrote it ("q81234567@ybl", "NEFT-PIXEL LABS PVT LTD"), the account digits it
    /// named, and its UPI reference, RRN or UTR (the same one on a debit and a credit of yours is a transfer).
    /// Review learns from these, so they're kept on the row: the SMS text never leaves this iPhone and is gone
    /// after a reload (edge cases P2, J2, I4).
    var counterparty: String? = nil
    var digits: String? = nil
    var reference: String? = nil
    /// A plain payment: logged and counted as personal from the moment it came in, and still in To review until
    /// you look at it (edge case P1). Review can still change it.
    var toReview: Bool? = nil
    /// Still waiting for you to say whether it's real.
    var inDoubt: Bool { doubtful == true && status == .review }
    /// The question it asks in To review, while it waits there.
    var reviewAsk: ReviewAsk? { status == .review ? ask.flatMap(ReviewAsk.init) : nil }
    /// In To review: waiting for a decision (not counted yet), or counted and not looked at yet.
    var waitingForReview: Bool { status == .review || toReview == true }

    /// The most one amount can be for your account to save it (₹10 crore, `server/src/lib/validate.ts`).
    static let saveLimit = 100_000_000
    /// Too big for the server to take (a misread, or a real amount above ₹10 crore): it stays on this iPhone,
    /// held back from saving, until the amount is fixed.
    var tooBigToSave: Bool { total > Self.saveLimit || share > Self.saveLimit || parts.contains { $0.amount > Self.saveLimit } }
    static let tooBigNote = "More than \u{20B9}10 crore, which is more than your account can save. Check the amount: until it\u{2019}s fixed, this stays on this iPhone only."
    /// A card hold (a hotel, fuel, a cab), not charged yet: when it came, in seconds since 1970. The charge's SMS
    /// takes its place; with none after three days, it's asked about in review (edge case N4).
    var heldAt: Double? = nil
    /// A hold younger than three days: kept out of review until the charge has had time to come.
    func heldQuietly(now: Date = Date()) -> Bool {
        heldAt.map { now.timeIntervalSince1970 - $0 < 3 * 86_400 } ?? false
    }

    var sortKey: Int { day * 10_000 + minute }
    /// How its source reads on screen.
    var sourceLabel: String { source == "Bank" ? "Bank transfer" : source }

    /// Read from a bank alert, an email or a screenshot, here or on another device.
    var fromAlert: Bool { rawText != nil || rawHash != nil }

    static func alertHash(_ raw: String) -> String {
        // Lowercase hex, byte by byte (the same text "%02x" gives, without a String(format:) per byte).
        let digits = Array("0123456789abcdef".utf8)
        var hex: [UInt8] = []
        hex.reserveCapacity(64)
        for byte in SHA256.hash(data: Data(raw.utf8)) {
            hex.append(digits[Int(byte >> 4)])
            hex.append(digits[Int(byte & 0x0F)])
        }
        return String(decoding: hex, as: UTF8.self)
    }
}

// MARK: - Plans

struct Bill: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var amount: Int
    var due: Int
    var paid: Bool
    var source: String
    var repeats: String
    var category: Category
    var notSpending: Bool = false
    /// For a quarterly, yearly or one-off bill: a month it's due in ("2026-12"). See BillSchedule.swift.
    var fromMonth: String? = nil
    /// Skipped for this month only: it stops counting as due. Cleared when the month changes (`MonthRoll`).
    var skipped: Bool? = nil
    /// Names the bank has used for this bill (`AppStore.recurringKey`), learnt when you said a payment was it.
    var aliases: [String]? = nil
}

struct Subscription: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var amount: Int
    var renews: String
    var groupID: String?
    /// Renews once a year, in the month `renews` names, instead of every month.
    var yearly: Bool? = nil
    /// Billed through Apple or Google ("apple", "google"): the bank names the store, never the app, so it's matched
    /// by amount among these.
    var billedVia: String? = nil
}

enum LentDirection: String, Codable, Hashable, Sendable { case lent, borrowed }

struct LentItem: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var amount: Int
    var direction: LentDirection
    var note: String
    var done: Bool = false
    var reminded: Bool = false
}

/// One amount into a goal, or out of it (a negative amount: money taken out).
struct Contribution: Codable, Hashable, Sendable {
    var who: String
    var amount: Int
    /// When it was added. Nil for amounts added before entries were dated.
    var date: Date? = nil
    /// Older entries have none; they can't be deleted one by one.
    var id: String? = nil
    /// Where it came from: nil when typed in (self-reported: nothing checked that money moved), "bank" when the bank
    /// SMS of a bill, SIP or rule tied to the goal put it there, "bill" when that bill was ticked by hand.
    var source: String? = nil

    var fromBank: Bool { source == "bank" }
    /// The day of the month it went in, from `date`.
    var day: Int? { date.map { Calendar.india.component(.day, from: $0) } }
    /// The month it went in, "2026-12", from `date`.
    var month: String? {
        date.map { (date: Date) -> String in
            let index: Int = DayCalendar.index(of: date)
            return String(format: "%04d-%02d", index / 12, index % 12 + 1)
        }
    }
}

struct Goal: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var target: Int
    var saved: Int
    var groupID: String?
    var contributions: [Contribution]
    /// For a group goal: who's in on it (empty means everyone in the group).
    var members: [String] = []
    /// Each person aims for an equal part of the target, instead of everyone pooling freely.
    var equalShares: Bool = false
    /// The emergency fund, switched on the goal. Nil for goals from before the switch: then a name with
    /// "emergency" in it still counts.
    var isEmergency: Bool? = nil
    /// Finished with "I spent it": kept for the record, out of the goals list, the plan and Grow.
    var archived: Bool? = nil
    /// A bill, SIP or RD (`Bill.id`) whose payment fills the goal: its bank SMS adds the amount (GoalMoney.swift).
    var billID: String? = nil

    var progress: Double { target > 0 ? Double(saved) / Double(target) : 0 }
    var isArchived: Bool { archived == true }
    /// Whether this is the emergency fund: the switch, or the name for goals that never had it set.
    var isEmergencyFund: Bool { isEmergency ?? name.localizedCaseInsensitiveContains("emergency") }
}

struct Rule: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var match: String
    var category: Category
    var groupID: String?
    var enabled: Bool
    /// Log matching payments straight away instead of asking in To review.
    var autoConfirm: Bool = false
    /// A name you gave a payee the SMS doesn't name well (`PayeeKey`): matching payments are called this.
    /// For a UPI ID, `match` is the ID. A gateway (`gateway`) also needs the same `amount`; a payment with no
    /// name at all needs the same account (`digits`), `amount`, and a `day` of the month within a few days.
    var name: String? = nil
    var gateway: String? = nil
    var digits: String? = nil
    var amount: Int? = nil
    var day: Int? = nil
    /// The UPI ID it was learnt from ("rahulk@okicici"), lowercased. A payment that names a UPI ID matches only
    /// this one, so two payees with the same name keep their own categories. Nil: by name alone.
    var upi: String? = nil
    /// Money saved or invested that matches (an RD, a SIP's SMS) goes into this goal.
    var goalID: String? = nil
}

// MARK: - Settings

struct AppSettings: Codable, Hashable, Sendable {
    var name = ""
    /// Your UPI ID, or several separated by commas or spaces (to spot money moving between them). Friends
    /// pay the first (`mainUPI`).
    var upi = ""
    var phone = ""
    var gender: Gender = .unspecified
    /// The year you were born, so your age stays right as the years pass. Nil if you'd rather not say.
    var birthYear: Int? = nil
    var smsCapture = true
    var faceID = true
    var hideAmounts = false
    var indianFormat = true
    var showPaise = false
    /// The taps, clicks and chimes (Blip).
    var appSounds = true
    var notifyReview = true
    var notifyBills = true
    var notifyGroups = true
    var notifyWeekly = true
    var notifyAI = true
    var notifyBudgets = true
    var notifyGoals = true
    var notifyIncome = true
    var notifyPlan = true
    /// Groups whose pushes you muted, by group id. The server's push worker reads it (`mutedGroups`).
    var mutedGroups: [String] = []

    /// The UPI ID friends pay you on: the first of yours.
    var mainUPI: String { Ledger.mainUPI(upi) }

    var initials: String {
        let letters = name.split(separator: " ").compactMap { $0.first }.map { String($0).uppercased() }
        let joined = letters.prefix(2).joined()
        return joined.isEmpty ? "?" : joined
    }
}

// MARK: - Wren

enum AIAction: Hashable, Sendable {
    case openGroups, openBudgets, openBills, openGoals, openPlan, openInvest, addGoal, openRecurring, openInsights, openPicture

    var label: String {
        switch self {
        case .openGroups: return "Open Groups"
        case .openBudgets: return "Edit budgets"
        case .openBills: return "Open bills"
        case .openGoals: return "Open goals"
        case .openPlan: return "See my plan"
        case .openInvest: return "Open Grow"
        case .addGoal: return "Add a goal"
        case .openRecurring: return "See repeats"
        case .openInsights: return "Month insights"
        case .openPicture: return "Your financial picture"
        }
    }
}

struct AIBar: Identifiable, Hashable, Sendable {
    let id = UUID()
    var label: String
    var value: String
    var fraction: Double
    var color: Color
}

/// What an answer settles into on the Wren screen: a black tile (a short kicker over a big
/// number), a title and one line of detail.
struct AICard: Hashable, Sendable {
    var kicker: String
    var big: String
    var title: String
    var meta: String
}

struct ChatMessage: Identifiable, Hashable, Sendable {
    var id = UUID()
    var fromAI: Bool
    var text: String
    var bars: [AIBar] = []
    var action: AIAction? = nil
    /// What the AI looked at, ticked off one by one while it works.
    var steps: [String] = []
    var card: AICard? = nil
    /// The phone had no answer of its own (Wren then asks the server).
    var unknown = false
    /// The server's answer ran out of room mid-way: it ends in "…" and the screen offers "Go on" (WR4).
    var cut = false
}

// MARK: - UPI apps

enum UPIApp: String, CaseIterable, Identifiable, Hashable, Sendable {
    case gpay = "GPay", phonepe = "PhonePe", paytm = "Paytm", bhim = "BHIM"

    var id: String { rawValue }

    var initials: String {
        switch self {
        case .gpay: return "G"
        case .phonepe: return "Pe"
        case .paytm: return "Pt"
        case .bhim: return "B"
        }
    }

    var color: Color {
        switch self {
        case .gpay: return Color(hex: 0x1F6FEB)
        case .phonepe: return Color(hex: 0x5F259F)
        case .paytm: return Color(hex: 0x0B4F9E)
        case .bhim: return Color(hex: 0xE8561F)
        }
    }

    /// Deep link that opens the app with payee and amount filled in.
    func paymentURL(payee: String, name: String, amount: Int, note: String) -> URL? {
        var components = URLComponents()
        switch self {
        case .gpay:
            components.scheme = "gpay"; components.host = "upi"; components.path = "/pay"
        case .phonepe:
            components.scheme = "phonepe"; components.host = "pay"
        case .paytm:
            components.scheme = "paytmmp"; components.host = "pay"
        case .bhim:
            components.scheme = "upi"; components.host = "pay"
        }
        components.queryItems = Self.payItems(payee: payee, name: name, amount: amount, note: note)
        return components.url
    }

    /// The plain UPI link any UPI app answers (UP7): tried when the chosen app's own link doesn't open (it isn't
    /// installed, or has changed its link), before falling back to copying the UPI ID.
    static func plainPaymentURL(payee: String, name: String, amount: Int, note: String) -> URL? {
        var components = URLComponents()
        components.scheme = "upi"
        components.host = "pay"
        components.queryItems = payItems(payee: payee, name: name, amount: amount, note: note)
        return components.url
    }

    private static func payItems(payee: String, name: String, amount: Int, note: String) -> [URLQueryItem] {
        [URLQueryItem(name: "pa", value: payee), URLQueryItem(name: "pn", value: name), URLQueryItem(name: "am", value: String(amount)),
         URLQueryItem(name: "cu", value: "INR"), URLQueryItem(name: "tn", value: Self.note(note))]
    }

    /// The app on its own, with nothing filled in (UP1): for paying by UPI ID when a link won't go through.
    var homeURL: URL? {
        switch self {
        case .gpay: return URL(string: "gpay://")
        case .phonepe: return URL(string: "phonepe://")
        case .paytm: return URL(string: "paytmmp://")
        case .bhim: return URL(string: "bhim://")
        }
    }

    /// A payment's note as UPI apps take it (UP2): letters, digits and spaces only, at most 50 characters, ended at a
    /// word. A group named "Goa 🏖️ & co." goes as "Goa co". Nothing left: "Settle up".
    nonisolated static func note(_ text: String) -> String {
        // Accents come off first, so "Café" reads "Cafe" rather than losing the letter.
        let plain: String = text.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_IN"))
        let kept = String(plain.unicodeScalars.map { scalar -> Character in
            scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == " ") ? Character(scalar) : " "
        })
        var out = ""
        for word in kept.split(separator: " ") {
            let next = out.isEmpty ? String(word) : out + " " + word
            if next.count > 50 { break }
            out = next
        }
        if out.isEmpty, let first = kept.split(separator: " ").first { out = String(first.prefix(50)) }
        return out.isEmpty ? "Settle up" : out
    }

    /// Above this, some UPI apps refuse a link to a personal UPI ID (UP1): paying by the ID in the app works.
    static let linkLimit = 2_000
    /// The most one UPI payment to a person can be in most banks (UP6).
    static let paymentLimit = 1_00_000

    /// An amount above one payment's limit as payments under it: as many full ones as fit, then the rest (UP6).
    nonisolated static func parts(_ amount: Int, limit: Int = paymentLimit) -> [Int] {
        guard amount > limit, limit > 0 else { return amount > 0 ? [amount] : [] }
        return Array(repeating: limit, count: amount / limit) + (amount % limit > 0 ? [amount % limit] : [])
    }
}

/// Where a group member's UPI ID came from (UP5): whose phone set it, and when. From the server, on load.
struct UPISource: Hashable, Sendable {
    enum Who: Hashable, Sendable {
        /// From their own Veya Money profile.
        case themselves
        /// Typed on this phone.
        case you
        /// Typed on someone else's phone (their name in the group).
        case someone(String)
    }
    /// The ID it's about: one saved in your contacts instead says nothing of this.
    var upi: String
    var who: Who
    var at: Date?

    /// "From Ravi's own app · 3 Dec", "Added by Asha · 3 Dec", "Added on this iPhone · 3 Dec".
    func line(calendar: Calendar = .current, now: Date = Date()) -> String {
        let from: String
        switch who {
        case .themselves: from = "From their own app"
        case .you: from = "Added by you"
        case .someone(let name): from = "Added by \(name)"
        }
        guard let at else { return from }
        let style = calendar.isDate(at, equalTo: now, toGranularity: .year)
            ? Date.FormatStyle().day().month(.abbreviated) : Date.FormatStyle().day().month(.abbreviated).year()
        return "\(from) \u{00B7} \(at.formatted(style))"
    }
}

struct UPIHandoff: Hashable, Sendable {
    var app: UPIApp
    var groupID: String
    var from: String
    var to: String
    var amount: Int
}

// MARK: - Currencies

/// Currencies a group expense can be entered in, with rough ₹ rates that can be changed per expense.
enum Currency {
    struct Option: Hashable, Sendable {
        let code: String
        let symbol: String
        let rate: Double
    }

    static let all: [Option] = [
        Option(code: "INR", symbol: "₹", rate: 1),
        Option(code: "USD", symbol: "$", rate: 84),
        Option(code: "EUR", symbol: "€", rate: 90),
        Option(code: "GBP", symbol: "£", rate: 107),
        Option(code: "AED", symbol: "AED ", rate: 22.9),
        Option(code: "THB", symbol: "฿", rate: 2.4),
        Option(code: "SGD", symbol: "S$", rate: 63),
        Option(code: "IDR", symbol: "Rp ", rate: 0.0053),
        Option(code: "JPY", symbol: "¥", rate: 0.55),
        Option(code: "VND", symbol: "₫", rate: 0.0033),
        Option(code: "LKR", symbol: "LKR ", rate: 0.28),
        Option(code: "NPR", symbol: "NPR ", rate: 0.63),
    ]

    static func symbol(_ code: String) -> String { all.first { $0.code == code }?.symbol ?? code + " " }

    static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }

    static func format(_ value: Double, code: String) -> String { symbol(code) + number(value) }
}
