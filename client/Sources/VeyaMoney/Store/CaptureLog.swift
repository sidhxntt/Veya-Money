import Foundation
import Observation

/// Which automations have actually handed this iPhone something: Settings › Auto-logging lights each one up
/// only once it has worked (the app can't see the automations in Shortcuts itself). Per device, like the
/// automations.
@MainActor
@Observable
final class CaptureLog {
    static let shared = CaptureLog()

    enum Channel: String, CaseIterable {
        /// The three Message automations Settings asks for: an SMS containing "Rs", "INR" or "A/c".
        case smsRs, smsINR, smsAccount
        case screenshot, email

        /// The SMS triggers.
        static let sms: [Channel] = [.smsRs, .smsINR, .smsAccount]
    }

    private static let key = "captureSeen"
    private(set) var seen = Set(UserDefaults.standard.stringArray(forKey: CaptureLog.key) ?? [])

    func has(_ channel: Channel) -> Bool { seen.contains(channel.rawValue) }

    func mark(_ channel: Channel) {
        guard !seen.contains(channel.rawValue) else { return }
        seen.insert(channel.rawValue)
        UserDefaults.standard.set(Array(seen), forKey: Self.key)
    }

    /// An SMS a Message automation handed over: lights the trigger words it contains.
    func markSMS(_ text: String) {
        for channel in Self.smsChannels(in: text) { mark(channel) }
    }

    /// Which of the recommended trigger words an SMS contains, as the automation would see it.
    nonisolated static func smsChannels(in text: String) -> [Channel] {
        let lower = text.lowercased()
        var out: [Channel] = []
        if lower.range(of: #"\brs\b"#, options: .regularExpression) != nil || lower.range(of: #"\brs\d"#, options: .regularExpression) != nil {
            out.append(.smsRs)
        }
        if lower.range(of: #"\binr"#, options: .regularExpression) != nil { out.append(.smsINR) }
        if lower.contains("a/c") { out.append(.smsAccount) }
        return out
    }
}

// MARK: - Is it working

/// Auto-logging on this iPhone, honestly: off, switched on but nothing has come through yet (the automation
/// may not exist: the app can't see Shortcuts), or something has. Shown as "Paused", "Set up" and "Live".
enum AutoLogState: Equatable, Sendable {
    /// Every capture switch is off.
    case paused
    /// A switch is on, but no automation or share has handed this iPhone anything that way yet.
    case setUp
    /// At least one switched-on way has delivered here.
    case live

    /// The ways payments log themselves: bank SMS, payment screenshots and alert emails.
    enum Way: CaseIterable, Sendable {
        case sms, screenshot, email

        func isOn(_ settings: AppSettings) -> Bool {
            switch self {
            case .sms: return settings.smsCapture
            case .screenshot: return settings.screenshotCapture
            case .email: return settings.emailCapture
            }
        }

        /// Something has come through this way (`CaptureLog` raw values). For SMS, any of the three triggers.
        func delivered(_ seen: Set<String>) -> Bool {
            switch self {
            case .sms: return CaptureLog.Channel.sms.contains { seen.contains($0.rawValue) }
            case .screenshot: return seen.contains(CaptureLog.Channel.screenshot.rawValue)
            case .email: return seen.contains(CaptureLog.Channel.email.rawValue)
            }
        }
    }

    /// The ways that are switched on and have delivered: Settings' "N of 3 working".
    static func working(_ settings: AppSettings, seen: Set<String>) -> [Way] {
        Way.allCases.filter { $0.isOn(settings) && $0.delivered(seen) }
    }

    init(_ settings: AppSettings, seen: Set<String>) {
        if !Way.allCases.contains(where: { $0.isOn(settings) }) {
            self = .paused
        } else {
            self = Self.working(settings, seen: seen).isEmpty ? .setUp : .live
        }
    }
}

// MARK: - Waiting to be logged

extension PendingCapture.Kind {
    /// How it came in, for logs and crash reports: "sms", "email" or "screenshot". Never its text.
    var channel: String {
        switch self {
        case .alert(_, let fromEmail): return fromEmail ? "email" : "sms"
        case .screenshot: return "screenshot"
        }
    }
}

/// Something Shortcuts handed over that couldn't be logged yet: signed out, onboarding not finished, or the
/// account couldn't load. It's kept on this iPhone and logged the next time the account loads.
struct PendingCapture: Codable, Equatable, Sendable {
    enum Kind: Codable, Equatable, Sendable {
        case alert(text: String, fromEmail: Bool)
        case screenshot(lines: [String])
    }

    var id = UUID()
    var kind: Kind
    /// When it arrived.
    var received = Date()

    /// Logs it the way its action would have. Returns the line for Shortcuts.
    @MainActor
    @discardableResult
    func log(in store: AppStore) -> String {
        switch kind {
        case .alert(let text, let fromEmail): store.logAlert(text, via: fromEmail ? .email : .sms, received: received)
        case .screenshot(let lines): store.logScreenshot(lines: lines, received: received)
        }
    }
}

/// The captures waiting for the account, oldest first, in a small file in Application Support: readable once
/// the phone has been unlocked since it started (automations run on a locked phone), left out of backups.
/// At most 200 are kept, none older than 30 days. Logging out here clears it.
@MainActor
final class CaptureQueue {
    static let shared = CaptureQueue(file: URL.applicationSupportDirectory.appending(path: "Capture/pending.json"))

    let file: URL

    init(file: URL) {
        self.file = file
    }

    /// One this version can't read (an Apple Pay tap kept by an older version) is skipped, not the whole file.
    var items: [PendingCapture] {
        guard let data = try? Data(contentsOf: file),
              let rows = try? JSONDecoder().decode([Lossy<PendingCapture>].self, from: data) else { return [] }
        return rows.compactMap(\.value).filter { $0.received.timeIntervalSinceNow > -30 * 86_400 }
    }

    func add(_ item: PendingCapture) {
        write(Array((items + [item]).suffix(200)))
    }

    func remove(_ ids: Set<UUID>) {
        write(items.filter { !ids.contains($0.id) })
    }

    func clear() {
        try? FileManager.default.removeItem(at: file)
    }

    private func write(_ items: [PendingCapture]) {
        guard !items.isEmpty else { return clear() }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(items).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var url = file
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
        } catch {
            Log.capture.error("Couldn't keep \(items.count, privacy: .public) captures for later: \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)")
            Diagnostics.report(area: "capture", phase: "queue")
        }
    }
}
