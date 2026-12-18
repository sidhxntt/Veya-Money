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
/// starts it in the background with nothing loaded, and may stop it about 30 seconds in, or straight after.
/// So the payment is written to the waiting queue on this iPhone before anything else; then the account is
/// loaded (in the background, this iPhone's copy, without waiting for the server), the payment goes into it,
/// and it leaves the queue only once the account holding it is saved.
@MainActor
enum Capture {
    enum Readiness { case ready, signedOut, unavailable }

    static let signInFirst = "Open Veya Money and sign in first."
    static let updateLine = "Update Veya Money to log this payment. It\u{2019}s kept on this iPhone till then."
    static let lockedLine = "Your iPhone hasn\u{2019}t been unlocked since it restarted, so this payment couldn\u{2019}t be logged. Add it by hand."

    /// What logging needs from the rest of the app; tests swap in their own.
    struct Host {
        /// The phone has been unlocked since it restarted: the Keychain, settings and files can be read.
        var protectedDataAvailable: @MainActor () -> Bool
        var queue: CaptureQueue
        var prepare: @MainActor () async -> Readiness
        /// Logs what's waiting in the queue into the loaded account and saves it.
        var logWaiting: @MainActor () async -> Void
        /// The line logging one capture gave, once it's been logged.
        var result: @MainActor (UUID) -> String?
        var notify: @MainActor (_ title: String, _ body: String) -> Void
        var inBackground: @MainActor () -> Bool
        /// This version is older than the server's minimum (OP3): nothing is sent; the payment waits on this iPhone.
        var updateRequired: @MainActor () -> Bool = { false }
        /// Once a payment is logged into the loaded account: a bill it ticked off stops reminding (RP5).
        var afterLogging: @MainActor () async -> Void = {}

        @MainActor static var live: Host {
            Host(protectedDataAvailable: { UIApplication.shared.isProtectedDataAvailable },
                 queue: .shared,
                 prepare: { await Capture.prepare() },
                 logWaiting: { await SyncEngine.shared.logQueued() },
                 result: { SyncEngine.shared.takeQueuedResult($0) },
                 notify: { Notifications.shared.post("capture-waiting", title: $0, body: $1, link: "veyamoney://review") },
                 inBackground: { UIApplication.shared.applicationState == .background },
                 updateRequired: { AppConfig.tooOld },
                 // In the background nothing on screen is watching the bills, so their reminders move here.
                 afterLogging: { await Notifications.shared.scheduleBillReminders() })
        }
    }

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
    static func log(_ kind: PendingCapture.Kind, host: Host = .live) async -> String {
        var item = PendingCapture(kind: kind)
        let channel = kind.channel
        let background = host.inBackground()
        // After a restart, before the first unlock, nothing can be read or written: not the session, not the
        // settings, not the queue. Stop here rather than log into an account that looks empty.
        guard host.protectedDataAvailable() else {
            Log.capture.notice("A \(channel, privacy: .public) capture came before the first unlock: not logged")
            host.notify("A payment wasn\u{2019}t logged", lockedLine)
            return lockedLine
        }
        // Whose it is, so it's never logged into another account that signs in on this iPhone later. Signed out, it's
        // the account last signed in here (LP6); only before any sign-in is it nobody's yet.
        item.account = APIClient.shared.lastAccountID
        // On disk first: if iOS stops the action while the account loads or saves, the next run logs it. When the file
        // can't be written (the iPhone is full, SV9), it's held in memory and logged straight away below.
        if !host.queue.add(item) {
            Log.capture.notice("Couldn't write item \(item.id, privacy: .public) to the queue: logging it straight away")
        }
        Log.capture.info("Received a \(channel, privacy: .public) capture (\(background ? "background" : "foreground", privacy: .public)), item \(item.id, privacy: .public), queued")
        // Too old for the server (the app itself shows "Time to update"): keep it here, send nothing (OP3).
        if host.updateRequired() {
            Log.capture.notice("Item \(item.id, privacy: .public) waits: this version is below the server's minimum")
            host.notify("A payment is waiting", updateLine)
            return updateLine
        }
        let readiness = await host.prepare()
        if readiness == .ready {
            // Usually logged already, by the load; if not (another run was logging), now.
            if let result = host.result(item.id) {
                await host.afterLogging()
                return result
            }
            await host.logWaiting()
            if let result = host.result(item.id) {
                await host.afterLogging()
                return result
            }
        }
        let waiting = host.queue.items
        guard waiting.contains(where: { $0.id == item.id }) else { return "Logged." }
        Log.capture.notice("Item \(item.id, privacy: .public) waits (\(readiness == .signedOut ? "signed out" : "account unavailable", privacy: .public)); \(waiting.count, privacy: .public) waiting")
        // Signed out is expected; an account that won't load while an automation runs is worth knowing about.
        if readiness == .unavailable, background { Diagnostics.report(area: "capture", phase: "load", channel: channel) }
        let line = readiness == .signedOut
            ? "\(signInFirst) This payment will be logged then."
            : "Couldn\u{2019}t load your account, so this payment is kept on this iPhone. It\u{2019}ll be logged when Veya Money next opens."
        host.notify("A payment is waiting", line)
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
        IntentDescription("The one for Message automations: reads each bank SMS and logs the payment, refund, salary or transfer in Veya Money. Set Message to Shortcut Input, and Sender to its Sender.")
    }
    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Message") var message: String
    /// The automation's Sender ("VM-HDFCBK", or a phone number). Optional: automations made before it was asked
    /// for pass only the message, and still work as they did.
    @Parameter(title: "Sender") var sender: String?
    /// Only so an Email automation made for an older version is told apart and left out, not read as an SMS.
    @Parameter(title: "From an email", default: false) var fromEmail: Bool

    /// Reads as a sentence in Shortcuts, with Message as the blue slot to fill (Settings › Auto-logging's
    /// guide draws it this way).
    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$message) from \(\.$sender) as a bank alert")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        guard !fromEmail else { return .result(value: "Veya Money logs from bank SMS only now. You can delete this automation.") }
        // Before the first unlock after a restart the settings can't be read, and writing them would replace
        // what's saved: the counters are left alone then.
        let unlocked = UIApplication.shared.isProtectedDataAvailable
        if unlocked { CaptureLog.shared.markSMS(message) }
        // Read without your accounts (they may not be loaded yet): only to tell a payment from anything else.
        // A card statement or due reminder goes through too: it teaches the card's dues and limit.
        guard AlertParser.parse(message) != nil || AlertParser.cardDues(in: message) != nil
                || AlertParser.balanceOnly(in: message) != nil else {
            Log.capture.debug("An SMS handed over isn't a payment: ignored")
            // Counted by bank and why (never the text), so a bank that changes its wording shows up (P10).
            if unlocked { CaptureLog.shared.unread(message, sender: sender) }
            return .result(value: "Not a payment, so nothing was logged.")
        }
        // A promotional header (ends in P) is never a payment: stop before anything loads.
        if SMSSender(sender) == .promotional { return .result(value: "A promotional message, so nothing was logged.") }
        let result = await Capture.log(.alert(text: message, fromEmail: false, sender: sender))
        // Only what it could read keeps "gone quiet" away (an OTP doesn't; nor does an empty message). After
        // logging: the settings are loaded by then, and the session is fresh for sending the count.
        if unlocked { await CaptureLog.shared.arrived(.sms, message: message) }
        return .result(value: result)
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
        // Checked before anything is logged: a negative or zero amount, or one too large to be a whole number.
        guard amount.isFinite, amount >= 1, amount <= Double(Txn.saveLimit) else {
            return .result(dialog: "That amount can\u{2019}t be logged. It has to be between ₹1 and ₹10 crore.")
        }
        if let line = Capture.notReady(await Capture.prepare()) { return .result(dialog: "\(line)") }
        let store = AppStore.shared
        let title = String(what.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        var entry = ManualEntry()
        entry.kind = .expense
        entry.title = title
        entry.amount = Int(amount.rounded())
        entry.category = category?.category ?? MerchantNames.category(for: title) ?? .other
        entry.method = cash ? "Cash" : "UPI"
        entry.day = store.today
        store.saveManual(entry)
        await SyncEngine.shared.saveNow()
        return .result(dialog: "Logged \(store.inr(entry.amount)) for \(title).")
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
        guard amount.isFinite, amount >= 1, amount <= Double(Txn.saveLimit) else {
            return .result(dialog: "That amount can\u{2019}t be logged. It has to be between ₹1 and ₹10 crore.")
        }
        if let line = Capture.notReady(await Capture.prepare()) { return .result(dialog: "\(line)") }
        let store = AppStore.shared
        var entry = ManualEntry()
        entry.kind = .income
        entry.incomeType = kind.type
        entry.title = from.map { "\(kind.type.label) · \(String($0.prefix(100)))" } ?? kind.type.label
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
    }
}
