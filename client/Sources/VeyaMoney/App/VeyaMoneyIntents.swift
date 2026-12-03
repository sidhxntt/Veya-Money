import AppIntents
import SwiftUI
import UniformTypeIdentifiers
import Vision

// Actions Veya Money adds to the Shortcuts app. iOS doesn't let apps read SMS or email directly,
// so personal automations pass each new bank SMS or alert email to these (and the share sheet a
// payment screenshot), and the app logs the payment without being opened. They also work with Siri
// and Spotlight.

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

// MARK: - Logging from a closed app

/// What every logging action does around the payment. A Shortcut usually runs with the app closed: iOS
/// starts it in the background with nothing loaded. So the account is loaded first (this iPhone's copy when
/// offline), the payment goes into it (and so isn't replaced when the app opens), and it's saved before the
/// action ends, as iOS may suspend the app straight after.
@MainActor
enum Capture {
    enum Readiness { case ready, signedOut, unavailable }

    static let signInFirst = "Open Veya Money and sign in first."

    /// Signed in, through onboarding, and the account loaded. Also logs anything that was waiting for it.
    static func prepare() async -> Readiness {
        let sync = SyncEngine.shared
        guard sync.isSignedIn, UserDefaults.standard.bool(forKey: onboardingDoneKey) else {
            Log.capture.info("Not ready: signed out or onboarding not finished")
            return .signedOut
        }
        let started = ContinuousClock.now
        guard await sync.ensureLoaded() else {
            Log.capture.notice("Not ready: the account didn't load (\(Log.ms(since: started), privacy: .public) ms)")
            return sync.isSignedIn ? .unavailable : .signedOut
        }
        Log.capture.debug("Account ready in \(Log.ms(since: started), privacy: .public) ms")
        await sync.logQueued()
        return .ready
    }

    /// Logs a payment an automation handed over and saves it at once. When there's no account to log it
    /// into yet, it's kept on this iPhone, logged the next time the account loads, and a notification says so
    /// (an automation's reply may never be seen).
    static func log(_ kind: PendingCapture.Kind) async -> String {
        let item = PendingCapture(kind: kind)
        let channel = kind.channel
        let background = UIApplication.shared.applicationState == .background
        Log.capture.info("Received a \(channel, privacy: .public) capture (\(background ? "background" : "foreground", privacy: .public)), item \(item.id, privacy: .public)")
        let readiness = await prepare()
        guard readiness != .ready else {
            let result = item.log(in: AppStore.shared)
            Log.capture.info("Logged item \(item.id, privacy: .public); saving")
            await SyncEngine.shared.saveNow()
            return result
        }
        CaptureQueue.shared.add(item)
        Log.capture.notice("Queued item \(item.id, privacy: .public) (\(readiness == .signedOut ? "signed out" : "account unavailable", privacy: .public)); \(CaptureQueue.shared.items.count, privacy: .public) waiting")
        // Signed out is expected; an account that won't load while an automation runs is worth knowing about.
        if readiness == .unavailable, background { Diagnostics.report(area: "capture", phase: "load", channel: channel) }
        let line = readiness == .signedOut
            ? "\(signInFirst) This payment will be logged then."
            : "Couldn\u{2019}t load your account, so this payment is kept on this iPhone. It\u{2019}ll be logged when Veya Money next opens."
        Notifications.shared.post("capture-waiting", title: "A payment is waiting", body: line, link: "veyamoney://review")
        return line
    }

    /// For Siri's quick log, which you're there to answer: the line to say when it can't be logged now.
    static func notReady(_ readiness: Readiness) -> String? {
        switch readiness {
        case .ready: return nil
        case .signedOut: return signInFirst
        case .unavailable: return "Couldn\u{2019}t load your account. Check your connection and try again."
        }
    }
}

// MARK: - Automatic capture

/// Shortcuts: Automation → Message → Message Contains "Rs" (and again for "INR" and "A/c") → Run Immediately
/// → Log bank alert, with the message. Those three words are in nearly every Indian bank alert however it's
/// worded (sent, paid, debited, withdrawn…); whatever isn't a payment (OTPs, offers, chats) stops here,
/// before anything loads. The same SMS caught by two automations is logged once (`AppStore.duplicate`).
/// A long alert split into two SMS: the first part carries the amount and logs; the rest has none and stops.
/// It answers with a value, not a spoken reply: with broad triggers most runs aren't payments, and a reply
/// could show on the lock screen for each. Anything to review, or waiting for sign-in, comes as a notification.
struct LogBankAlertIntent: AppIntent {
    static var title: LocalizedStringResource { "Log bank alert" }
    static var description: IntentDescription {
        IntentDescription("The one for Message and Email automations: reads each bank SMS or alert email and logs the payment, refund, salary or transfer in Veya Money. Set Message to Shortcut Input.")
    }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Message") var message: String
    @Parameter(title: "From an email", default: false) var fromEmail: Bool

    /// Reads as a sentence in Shortcuts, with Message as the blue slot to fill (Settings › Auto-logging's
    /// guide draws it this way).
    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$message) as a bank alert") {
            \.$fromEmail
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        if fromEmail { CaptureLog.shared.mark(.email) } else { CaptureLog.shared.markSMS(message) }
        // Read without your accounts (they may not be loaded yet): only to tell a payment from anything else.
        // A card statement or due reminder goes through too: it teaches the card's dues and limit.
        guard AlertParser.parse(message) != nil || AlertParser.cardDues(in: message) != nil else {
            Log.capture.debug("\(fromEmail ? "email" : "sms", privacy: .public) handed over isn't a payment: ignored")
            return .result(value: "Not a payment, so nothing was logged.")
        }
        let result = await Capture.log(.alert(text: message, fromEmail: fromEmail))
        // Only what it could read keeps "gone quiet" away (an OTP doesn't; nor does an empty message). After
        // logging: the settings are loaded by then, and the session is fresh for sending the count.
        await CaptureLog.shared.arrived(fromEmail ? .email : .sms)
        return .result(value: result)
    }
}

/// Share sheet or Shortcuts: a GPay, PhonePe, Paytm or bank app screenshot.
struct LogScreenshotIntent: AppIntent {
    static var title: LocalizedStringResource { "Log payment screenshot" }
    static var description: IntentDescription {
        IntentDescription("The one for a share-sheet shortcut: reads a UPI app or bank app payment screen and logs the payment in Veya Money. Set Screenshot to Shortcut Input.")
    }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Screenshot", supportedContentTypes: [.image]) var screenshot: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$screenshot) payment")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        CaptureLog.shared.mark(.screenshot)
        let lines = await ScreenshotReader.lines(from: screenshot.data)
        guard AlertParser.parseScreenshot(lines) != nil else {
            Log.capture.info("No payment found in a screenshot (\(lines.count, privacy: .public) lines read)")
            return .result(dialog: "Couldn\u{2019}t find a payment in that screenshot.")
        }
        let result = await Capture.log(.screenshot(lines: lines))
        await CaptureLog.shared.arrived(.screenshot)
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
    static var description: IntentDescription { IntentDescription("Adds something you spent to Home. For automations, use Log bank alert.") }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Amount (₹)") var amount: Double
    @Parameter(title: "What for") var what: String
    @Parameter(title: "Category") var category: CategoryOption?
    @Parameter(title: "Paid in cash", default: false) var cash: Bool

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        if let line = Capture.notReady(await Capture.prepare()) { return .result(dialog: "\(line)") }
        let store = AppStore.shared
        var entry = ManualEntry()
        entry.kind = .expense
        entry.title = what
        entry.amount = Int(amount.rounded())
        entry.category = category?.category ?? MerchantNames.category(for: what) ?? .other
        entry.method = cash ? "Cash" : "UPI"
        entry.day = store.today
        store.saveManual(entry)
        await SyncEngine.shared.saveNow()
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
        if let line = Capture.notReady(await Capture.prepare()) { return .result(dialog: "\(line)") }
        let store = AppStore.shared
        var entry = ManualEntry()
        entry.kind = .income
        entry.incomeType = kind.type
        entry.title = from.map { "\(kind.type.label) · \($0)" } ?? kind.type.label
        entry.amount = Int(amount.rounded())
        entry.method = "Bank"
        entry.day = store.today
        store.saveManual(entry)
        await SyncEngine.shared.saveNow()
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
        AppShortcut(intent: LogScreenshotIntent(),
                    phrases: ["Log a payment screenshot in \(.applicationName)"],
                    shortTitle: "Log screenshot", systemImageName: "photo")
    }
}
