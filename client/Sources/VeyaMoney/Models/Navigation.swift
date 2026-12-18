import SwiftUI

enum AppTab: Hashable, Sendable {
    case plan, logger, groups
}

/// The two sides of the Money plan screen: the plan itself, and how its savings should be invested.
enum MoneyPlanTab: Hashable, Sendable {
    case plan, invest
}

/// The three segments of Goals & plans.
enum PlanMain: Hashable, Sendable {
    case plan, goals, bills
}

enum PlanSection: String, CaseIterable, Hashable, Sendable {
    case bills = "Bills"
    case subs = "Subs"
    case budgets = "Budgets"
    case lent = "Lent"
}

enum LoggerFilter: String, CaseIterable, Hashable, Sendable {
    case all = "All"
    case personal = "Personal"
    case shared = "Shared"
    case moneyIn = "Money in"
    case recurring = "Recurring"
}

enum GroupTab: String, CaseIterable, Hashable, Sendable {
    case activity = "Activity"
    case balances = "Balances"
    case insights = "Insights"
}

/// A loan or a kitty top-up to record in a group.
struct MoneyMove: Hashable, Sendable {
    var groupID: String
    var kind: SettlementKind
}

struct SettleTarget: Hashable, Sendable {
    var groupID: String
    var from: String?
    var to: String?
    var amount: Int?
}

/// Every pushed screen in the app.
enum Route: Hashable, Sendable {
    // Logger
    case review
    case transaction(String)
    case addExpense
    case addIncome
    case editTxn(String)
    case recurring
    case weeklySummary
    case loggerMonths
    case loggerMonth(Int)
    case monthInsights
    case statement(Int)
    case bills
    case planAdd(PlanAddPage)
    /// Set up or edit one kind of money plan from the catalogue.
    case planStyle(PlanStyle)
    /// The Invest tab's questions about you.
    case investQuiz
    // Groups
    case group(String)
    case groupExpense(String)
    case addGroupExpense(String)
    case editGroupExpense(String)
    case acrossGroups
    case settle(SettleTarget)
    case newGroup
    /// A new group with this person already picked.
    case newGroupWith(String)
    /// Everyone you've been in a group with.
    case people
    case groupSettings(String)
    // Goals & plans
    case bill(String)
    case goals
    /// One goal, opened as a Till tank.
    case goal(String)
    /// Change an existing goal: its name, amount, date and who it's shared with.
    case editGoal(String)
    /// Your financial picture: what you have, owe, earn, spend and keep.
    case picture
    // Profile
    case profile
    case help
    case settings
    case settingsAutoLogging
    case settingsSources
    case settingsRules
    case settingsNotifications
    case settingsPrivacy
    case settingsFormat
    case settingsShortcuts
    case settingsProfile
    /// Your stats, from the Profile screen.
    case stats
    case veyaMoneyAI
    /// Wren, already asking about one insight or a magazine story.
    case askWren(WrenTopic)
    /// The weekly money magazine.
    case magazine
    case moneyPlan
}

/// Every bottom sheet in the app.
enum AppSheet: Identifiable, Hashable, Sendable {
    case splitTransaction(String)
    case splitSubscription(String)
    case addBill
    case addSubscription
    case budget(Category?)
    case lent
    case rule
    case contribute(String)
    case upiHandoff(UPIHandoff)
    /// Your UPI QR; the group ID, when opened from a group, picks the card pattern.
    case myQR(String?)
    case inviteQR(String)
    /// An invite link opened: its code.
    case joinGroup(String)
    /// Create a group: make a new one, or join one with a code.
    case startGroup
    case balanceCard(String)
    case moneyMove(MoneyMove)
    case refund(String)
    /// Add (nil) or edit an income.
    case income(String?)
    /// Add (nil) or edit an EMI.
    case emi(String?)
    /// What you hold, by type of asset.
    case holdings
    /// A loan's amount outstanding and rate, by EMI id.
    case loanDetail(String)
    /// Put your own figure in place of one the picture worked out.
    case correctFigure(PictureFigure)
    /// "Send this SMS?": one message someone chose to send because it was read wrong.
    case reportSMS(SMSReportDraft)
    /// A group's history and its recently deleted expenses.
    case groupHistory(String)
    /// Groups you deleted in the last 30 days.
    case deletedGroups

    var id: String {
        switch self {
        case .splitTransaction(let id): return "split-t-\(id)"
        case .splitSubscription(let id): return "split-s-\(id)"
        case .addBill: return "add-bill"
        case .addSubscription: return "add-sub"
        case .budget(let c): return "budget-\(c?.rawValue ?? "new")"
        case .lent: return "lent"
        case .rule: return "rule"
        case .contribute(let id): return "contribute-\(id)"
        case .upiHandoff(let h): return "upi-\(h.app.rawValue)-\(h.to)-\(h.amount)"
        case .myQR(let id): return "qr-\(id ?? "none")"
        case .inviteQR(let id): return "invite-qr-\(id)"
        case .joinGroup(let code): return "join-\(code)"
        case .startGroup: return "start-group"
        case .balanceCard(let id): return "balance-card-\(id)"
        case .moneyMove(let move): return "move-\(move.groupID)-\(move.kind.rawValue)"
        case .refund(let id): return "refund-\(id)"
        case .income(let id): return "income-\(id ?? "new")"
        case .emi(let id): return "emi-\(id ?? "new")"
        case .holdings: return "holdings"
        case .loanDetail(let id): return "loan-\(id)"
        case .correctFigure(let figure): return "correct-\(figure.rawValue)"
        case .reportSMS(let draft): return "report-sms-\(Txn.alertHash(draft.text))"
        case .groupHistory(let id): return "history-\(id)"
        case .deletedGroups: return "deleted-groups"
        }
    }
}

/// A destructive action waiting for the user to confirm.
struct ConfirmRequest: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let actionLabel: String
    let action: @MainActor () -> Void
    /// A second, gentler answer besides the main one and Cancel ("Add it anyway").
    var otherLabel: String? = nil
    var other: (@MainActor () -> Void)? = nil
    /// Only something to read: one button, `actionLabel`, that closes it (`AppStore.tell`).
    var readOnly = false
}
