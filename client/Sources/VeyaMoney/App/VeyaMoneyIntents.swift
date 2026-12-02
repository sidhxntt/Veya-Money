import AppIntents
import SwiftUI
import UniformTypeIdentifiers
import Vision

// Actions Veya Money adds to the Shortcuts app. iOS doesn't let apps read SMS or Wallet directly,
// so personal automations pass each new bank SMS, Apple Pay tap or screenshot to these, and
// the app logs the payment without being opened. They also work with Siri and Spotlight.

/// Text in a screenshot, top to bottom.
enum ScreenshotReader {
    static func lines(from data: Data) async -> [String] {
        await Task.detached(priority: .userInitiated) { () -> [String] in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            let handler = VNImageRequestHandler(data: data, options: [:])
            do { try handler.perform([request]) } catch { return [] }
            let observations = (request.results ?? []).sorted { $0.boundingBox.minY > $1.boundingBox.minY }
            return observations.compactMap { $0.topCandidates(1).first?.string }
        }.value
    }
}

// MARK: - Automatic capture

/// Shortcuts: Automation → Message → Message contains "debited" (and again for "credited", "spent")
/// → Log bank alert, with the message's content.
struct LogBankAlertIntent: AppIntent {
    static var title: LocalizedStringResource { "Log bank alert" }
    static var description: IntentDescription {
        IntentDescription("Reads a bank SMS or alert email and logs the payment, refund, salary or transfer in Veya Money.")
    }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Message") var message: String
    @Parameter(title: "From an email", default: false) var fromEmail: Bool

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let result = AppStore.shared.logAlert(message, via: fromEmail ? .email : .sms)
        return .result(dialog: "\(result)")
    }
}

/// Shortcuts: Automation → Transaction (Wallet) → Log Apple Pay payment, with Merchant, Amount and Card.
struct LogApplePayIntent: AppIntent {
    static var title: LocalizedStringResource { "Log Apple Pay payment" }
    static var description: IntentDescription {
        IntentDescription("Logs a tap-to-pay payment from the Wallet transaction automation.")
    }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Merchant") var merchant: String
    @Parameter(title: "Amount") var amount: String
    @Parameter(title: "Card") var card: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let result = AppStore.shared.logApplePay(merchant: merchant, amount: amount, card: card ?? "")
        return .result(dialog: "\(result)")
    }
}

/// Share sheet or Shortcuts: a GPay, PhonePe, Paytm or bank app screenshot.
struct LogScreenshotIntent: AppIntent {
    static var title: LocalizedStringResource { "Log payment screenshot" }
    static var description: IntentDescription {
        IntentDescription("Reads a UPI app or bank app payment screen and logs the payment in Veya Money.")
    }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Screenshot", supportedContentTypes: [.image]) var screenshot: IntentFile

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let lines = await ScreenshotReader.lines(from: screenshot.data)
        let result = AppStore.shared.logScreenshot(lines: lines)
        return .result(dialog: "\(result)")
    }
}

// MARK: - Quick log with Siri

enum CategoryOption: String, AppEnum {
    case food, drinks, groceries, travel, fuel, stay, bills, shopping, fun, health, gifts, other

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Category" }
    static var caseDisplayRepresentations: [CategoryOption: DisplayRepresentation] {
        [.food: "Food", .drinks: "Drinks", .groceries: "Groceries", .travel: "Travel", .fuel: "Fuel", .stay: "Stay",
         .bills: "Bills", .shopping: "Shopping", .fun: "Fun", .health: "Health", .gifts: "Gifts", .other: "Other"]
    }

    var category: Category {
        Category.allCases.first { $0.rawValue.lowercased() == rawValue } ?? .other
    }
}

enum IncomeOption: String, AppEnum {
    case salary, freelance, rent, interest, gift, cashback, other

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Kind of income" }
    static var caseDisplayRepresentations: [IncomeOption: DisplayRepresentation] {
        [.salary: "Salary", .freelance: "Freelance", .rent: "Rent", .interest: "Interest", .gift: "Gift",
         .cashback: "Cashback", .other: "Other"]
    }

    var type: IncomeType {
        IncomeType.allCases.first { $0.rawValue.lowercased() == rawValue } ?? .other
    }
}

/// "Hey Siri, log an expense in Veya Money."
struct LogExpenseIntent: AppIntent {
    static var title: LocalizedStringResource { "Log an expense" }
    static var description: IntentDescription { IntentDescription("Adds something you spent to Home.") }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Amount (₹)") var amount: Double
    @Parameter(title: "What for") var what: String
    @Parameter(title: "Category") var category: CategoryOption?
    @Parameter(title: "Paid in cash", default: false) var cash: Bool

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = AppStore.shared
        var entry = ManualEntry()
        entry.kind = .expense
        entry.title = what
        entry.amount = Int(amount.rounded())
        entry.category = category?.category ?? MerchantNames.category(for: what) ?? .other
        entry.method = cash ? "Cash" : "UPI"
        entry.day = store.today
        store.saveManual(entry)
        return .result(dialog: "Logged \(store.inr(entry.amount)) for \(what).")
    }
}

/// "Hey Siri, log money in with Veya Money."
struct LogIncomeIntent: AppIntent {
    static var title: LocalizedStringResource { "Log money in" }
    static var description: IntentDescription { IntentDescription("Adds salary, freelance pay, rent received or a gift to Home.") }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Amount (₹)") var amount: Double
    @Parameter(title: "Kind", default: .salary) var kind: IncomeOption
    @Parameter(title: "From") var from: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = AppStore.shared
        var entry = ManualEntry()
        entry.kind = .income
        entry.incomeType = kind.type
        entry.title = from.map { "\(kind.type.label) · \($0)" } ?? kind.type.label
        entry.amount = Int(amount.rounded())
        entry.method = "Bank"
        entry.day = store.today
        store.saveManual(entry)
        return .result(dialog: "Logged \(store.inr(entry.amount)) of \(kind.type.label.lowercased()).")
    }
}

// MARK: - Siri phrases

struct VeyaMoneyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogExpenseIntent(),
                    phrases: ["Log an expense in \(.applicationName)", "Add spending to \(.applicationName)"],
                    shortTitle: "Log expense", systemImageName: "plus.circle")
        AppShortcut(intent: LogIncomeIntent(),
                    phrases: ["Log money in with \(.applicationName)", "Add income to \(.applicationName)"],
                    shortTitle: "Log money in", systemImageName: "arrow.down.circle")
        AppShortcut(intent: LogBankAlertIntent(),
                    phrases: ["Log a bank alert in \(.applicationName)"],
                    shortTitle: "Log bank alert", systemImageName: "message")
        AppShortcut(intent: LogApplePayIntent(),
                    phrases: ["Log an Apple Pay payment in \(.applicationName)"],
                    shortTitle: "Log Apple Pay", systemImageName: "wave.3.right")
        AppShortcut(intent: LogScreenshotIntent(),
                    phrases: ["Log a payment screenshot in \(.applicationName)"],
                    shortTitle: "Log screenshot", systemImageName: "photo")
    }
}
