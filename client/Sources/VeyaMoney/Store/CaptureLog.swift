import Foundation
import Observation
import UserNotifications

/// Which automations have actually handed this iPhone something: Settings › Auto-logging lights each one up
/// only once it has worked (the app can't see the automations in Shortcuts itself). Per device, like the
/// automations.
@MainActor
@Observable
final class CaptureLog {
    static let shared = CaptureLog()

    enum Channel: String, CaseIterable {
        /// The four Message automations Settings asks for: an SMS containing "Rs", "INR", "A/c" or "₹".
        case smsRs, smsINR, smsAccount, smsRupee

        /// The SMS triggers.
        static let sms: [Channel] = [.smsRs, .smsINR, .smsAccount, .smsRupee]
    }

    private static let key = "captureSeen"
    private static let lastKey = "captureLast"
    private static let unsentKey = "captureUnsent"
    /// Messages counted lately (fingerprint → when), so one SMS that two or three automations hand over is
    /// counted once.
    private static let countedKey = "captureCounted"
    /// The "gone quiet" notification, on this iPhone only (Settings › Notifications), like the automations.
    static let nudgeKey = "notifyCaptureQuiet"
    private(set) var seen = Set(UserDefaults.standard.stringArray(forKey: CaptureLog.key) ?? [])
    /// When each way (`Way.key`) last logged something, in seconds since 1970: what "nothing since…" reads.
    private(set) var last: [String: Double]

    private init() {
        var last = UserDefaults.standard.dictionary(forKey: Self.lastKey) as? [String: Double] ?? [:]
        // Working before this was kept: count from the first launch with it, so a stopped automation still
        // shows up once the wait has passed. Written only when that adds something, so a launch that can't
        // read the defaults yet (before the first unlock) never writes over them.
        let now = Date().timeIntervalSince1970
        let seen = Set(UserDefaults.standard.stringArray(forKey: Self.key) ?? [])
        var added = false
        for way in AutoLogState.Way.allCases where last[way.key] == nil && way.delivered(seen) {
            last[way.key] = now
            added = true
        }
        self.last = last
        if added { UserDefaults.standard.set(last, forKey: Self.lastKey) }
    }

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

    // MARK: Gone quiet

    /// A Shortcuts automation just handed over something it could read: a payment, or a
    /// card's dues. Not every SMS with "Rs": an OTP or an offer says nothing about whether payments still get
    /// through, and an iOS update that hands over an empty message shouldn't count as working. Notes when,
    /// moves the "gone quiet" nudge a full wait on, and counts it for the server (only the way and the iOS
    /// version), sent without ever renewing the session from the background.
    func arrived(_ way: AutoLogState.Way, message: String? = nil, now: Date = .now) async {
        last[way.key] = now.timeIntervalSince1970
        UserDefaults.standard.set(last, forKey: Self.lastKey)
        var counted = UserDefaults.standard.dictionary(forKey: Self.countedKey) as? [String: Double] ?? [:]
        let first = message.map { Self.firstTime(Txn.alertHash($0), counted: &counted, now: now.timeIntervalSince1970) } ?? true
        UserDefaults.standard.set(counted, forKey: Self.countedKey)
        if first {
            // Your own rhythm: the last few arrivals, one per message, for how long a silence is unusual.
            arrivals[way.key] = Array(((arrivals[way.key] ?? []) + [now.timeIntervalSince1970]).suffix(Self.rhythmCount))
            UserDefaults.standard.set(arrivals, forKey: Self.arrivalsKey)
            var unsent = UserDefaults.standard.dictionary(forKey: Self.unsentKey) as? [String: Int] ?? [:]
            unsent[way.key, default: 0] += 1
            UserDefaults.standard.set(unsent, forKey: Self.unsentKey)
        }
        await scheduleNudge(way, settings: AppStore.shared.settings, now: now)
        // Not awaited: the automation shouldn't wait on the network. What doesn't get through goes next launch.
        Task { await flush(renewing: false) }
    }

    /// Whether this message is counted for the first time: the same SMS caught by the "Rs", "INR" and "A/c"
    /// automations arrives two or three times within seconds, and would inflate the server's count. Keeps
    /// what it has seen for ten minutes.
    nonisolated static func firstTime(_ hash: String, counted: inout [String: Double], now: Double) -> Bool {
        counted = counted.filter { now - $0.value < 600 }
        guard counted[hash] == nil else { return false }
        counted[hash] = now
        return true
    }

    /// When it last logged something this way, if it ever has on this iPhone.
    func lastArrived(_ way: AutoLogState.Way) -> Date? {
        last[way.key].map { Date(timeIntervalSince1970: $0) }
    }

    /// Switched on and working once, but nothing that way for longer than its wait: the date it last came.
    /// An iOS update may have switched the automation off; or there just haven't been any payments.
    func quietSince(_ way: AutoLogState.Way, _ settings: AppSettings, now: Date = .now) -> Date? {
        Self.quietSince(way, settings, last: lastArrived(way), now: now, arrivals: arrivals[way.key] ?? [])
    }

    nonisolated static func quietSince(_ way: AutoLogState.Way, _ settings: AppSettings, last: Date?, now: Date,
                                       arrivals: [Double] = []) -> Date? {
        guard way.isOn(settings), let wait = wait(way, arrivals: arrivals), let last, now.timeIntervalSince(last) >= wait else { return nil }
        return last
    }

    /// How long nothing can come this way before it's unusual for you: three times your usual gap between bank
    /// SMS (the middle one of your recent gaps), between two days and the week it is for someone the app doesn't
    /// know yet. Someone who pays daily hears in two or three days, not seven.
    nonisolated static func wait(_ way: AutoLogState.Way, arrivals: [Double]) -> TimeInterval? {
        guard let longest = way.quietAfter else { return nil }
        let times = arrivals.sorted()
        let gaps = zip(times.dropFirst(), times).map { $0 - $1 }.filter { $0 > 0 }.sorted()
        guard gaps.count >= minimumGaps else { return longest }
        let usual: TimeInterval = gaps[gaps.count / 2]
        let shortest: TimeInterval = 2 * 86_400
        return min(longest, max(shortest, 3 * usual))
    }

    /// Fewer gaps than this and the week stands: too little to know your rhythm.
    nonisolated static let minimumGaps = 5
    private static let arrivalsKey = "captureArrivals"
    private static let rhythmCount = 21
    /// When each way's last few messages came (`Way.key` → seconds since 1970), oldest first.
    private(set) var arrivals: [String: [Double]] = UserDefaults.standard.dictionary(forKey: CaptureLog.arrivalsKey) as? [String: [Double]] ?? [:]

    /// The ways that have gone quiet, SMS first.
    func quiet(_ settings: AppSettings, now: Date = .now) -> [AutoLogState.Way] {
        AutoLogState.Way.allCases.filter { quietSince($0, settings, now: now) != nil }
    }

    /// A source was just switched on: its clock starts now, so the time it was off doesn't read as quiet.
    func switchedOn(_ way: AutoLogState.Way, now: Date = .now) {
        guard last[way.key] != nil else { return }
        last[way.key] = now.timeIntervalSince1970
        UserDefaults.standard.set(last, forKey: Self.lastKey)
    }

    private var flushing = false

    /// Sends the server the captures counted since it last heard (`POST /v1/captures`). From an automation in
    /// the background (`renewing: false`) it never renews the session: iOS can suspend the app between the
    /// server issuing new tokens and the app keeping them, and the old refresh token then reads as stolen.
    func flush(renewing: Bool = true) async {
        guard !flushing, APIClient.shared.isSignedIn else { return }
        flushing = true
        defer { flushing = false }
        let unsent = UserDefaults.standard.dictionary(forKey: Self.unsentKey) as? [String: Int] ?? [:]
        for (key, count) in unsent where count > 0 {
            let sent = min(count, 500)
            guard (try? await APIClient.shared.send("POST", "/v1/captures", ["channel": key, "count": sent], renewing: renewing)) != nil
            else { return }
            var left = UserDefaults.standard.dictionary(forKey: Self.unsentKey) as? [String: Int] ?? [:]
            left[key] = max(0, (left[key] ?? 0) - sent)
            UserDefaults.standard.set(left, forKey: Self.unsentKey)
        }
        // The SMS it couldn't read, all in one request (`POST /v1/captures/unread`).
        let unread = UserDefaults.standard.dictionary(forKey: Self.unreadKey) as? [String: Int] ?? [:]
        guard let payload = Self.unreadBody(unread, words: AlertWords.current.version),
              (try? await APIClient.shared.send("POST", "/v1/captures/unread", payload.body, renewing: renewing)) != nil else { return }
        var left = UserDefaults.standard.dictionary(forKey: Self.unreadKey) as? [String: Int] ?? [:]
        for (key, count) in payload.sent { left[key] = max(0, (left[key] ?? 0) - count) }
        UserDefaults.standard.set(left.filter { $0.value > 0 }, forKey: Self.unreadKey)
    }

    // MARK: SMS it couldn't read

    /// Bank SMS it couldn't read, counted since the server last heard ("hdfc|no_amount" → how many).
    private static let unreadKey = "captureUnread"

    /// An SMS a Message automation handed over that the reader found no payment in (nor a card's dues or a
    /// balance): counted by bank and why, for the server, so a bank that changes its wording shows up the same day
    /// (P10). Never the text, an amount or a name. Not counted: one from a person or a promotional header, one
    /// with no sender that says nothing about a bank or an account (most likely a chat), or SMS logging off.
    func unread(_ text: String, sender: String?, now: Date = .now) {
        guard AppStore.shared.settings.smsCapture else { return }
        var counted = UserDefaults.standard.dictionary(forKey: Self.countedKey) as? [String: Double] ?? [:]
        var unread = UserDefaults.standard.dictionary(forKey: Self.unreadKey) as? [String: Int] ?? [:]
        guard Self.tallyUnread(text, sender: SMSSender(sender), into: &unread, counted: &counted, now: now.timeIntervalSince1970) else { return }
        UserDefaults.standard.set(counted, forKey: Self.countedKey)
        UserDefaults.standard.set(unread, forKey: Self.unreadKey)
        Task { await flush(renewing: false) }
    }

    /// Adds one unread SMS to the counts ("bank|reason"), once per message (the "Rs", "INR" and "A/c" automations
    /// all hand it over). Returns whether it was counted.
    nonisolated static func tallyUnread(_ text: String, sender: SMSSender?, into unread: inout [String: Int],
                                        counted: inout [String: Double], now: Double) -> Bool {
        guard let reason = AlertParser.unreadReason(text), let bank = AlertParser.unreadBank(text, sender: sender),
              firstTime("unread-" + Txn.alertHash(text), counted: &counted, now: now) else { return false }
        unread["\(bank)|\(reason.rawValue)", default: 0] += 1
        return true
    }

    /// What `/v1/captures/unread` is sent: the word lists' version and up to 60 counts (at most 500 each), and
    /// what that takes off the counts once the server has them. Nil when there's nothing to send.
    nonisolated static func unreadBody(_ unread: [String: Int], words: Int) -> (body: [String: Any], sent: [String: Int])? {
        var items: [[String: Any]] = []
        var sent: [String: Int] = [:]
        for (key, count) in unread.sorted(by: { $0.key < $1.key }) where count > 0 && items.count < 60 {
            let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            let n = min(count, 500)
            items.append(["bank": parts[0], "reason": parts[1], "count": n])
            sent[key] = n
        }
        return items.isEmpty ? nil : (["words": words, "items": items], sent)
    }

    /// "No bank SMS logged this week": for each way that's switched on and has worked, a notification one full
    /// wait after the last arrival, so it only ever shows if nothing comes (each arrival moves it on). Already
    /// past (the card in Auto-logging says so), switched off, or the switch in Settings › Notifications off:
    /// none. Run at launch, going to the background, when a source is switched, and on each arrival.
    func reconcileNudges(_ settings: AppSettings, now: Date = .now) async {
        for way in AutoLogState.Way.allCases { await scheduleNudge(way, settings: settings, now: now) }
    }

    private func scheduleNudge(_ way: AutoLogState.Way, settings: AppSettings, now: Date) async {
        let center = UNUserNotificationCenter.current()
        let id = "capture-quiet-\(way.key)"
        center.removePendingNotificationRequests(withIdentifiers: [id])
        let allowed = UserDefaults.standard.object(forKey: Self.nudgeKey) as? Bool ?? true
        guard allowed, APIClient.shared.isSignedIn, way.isOn(settings), let wait = Self.wait(way, arrivals: arrivals[way.key] ?? []),
              let text = way.nudge(after: wait), let last = lastArrived(way) else { return }
        let left = last.addingTimeInterval(wait).timeIntervalSince(now)
        guard left > 60 else { return }
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.userInfo = ["link": "veyamoney://autologging"]
        try? await center.add(UNNotificationRequest(identifier: id, content: content,
                                                    trigger: UNTimeIntervalNotificationTrigger(timeInterval: left, repeats: false)))
    }

    /// Log out: no "gone quiet" nudges for an account that isn't here.
    func cancelAllNudges() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: AutoLogState.Way.allCases.map { "capture-quiet-\($0.key)" })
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
        if text.contains("\u{20B9}") { out.append(.smsRupee) }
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

    /// The ways payments log themselves. One: every payment sends a bank SMS, whichever app or card paid, and a
    /// second way only told the app about the same payment twice.
    enum Way: CaseIterable, Sendable {
        case sms

        func isOn(_ settings: AppSettings) -> Bool { settings[keyPath: setting] }

        /// Its switch in Settings › Auto-logging.
        var setting: WritableKeyPath<AppSettings, Bool> {
            switch self {
            case .sms: return \.smsCapture
            }
        }

        /// How it's named in storage and to the server.
        var key: String {
            switch self {
            case .sms: return "sms"
            }
        }

        /// The longest nothing can come this way before it counts as gone quiet: a week for bank SMS (most people
        /// pay something most days). Shorter for someone who pays more often (`CaptureLog.wait`).
        var quietAfter: TimeInterval? {
            switch self {
            case .sms: return 7 * 86_400
            }
        }

        /// The notification when it's gone quiet, after `wait` with nothing.
        func nudge(after wait: TimeInterval) -> (title: String, body: String)? {
            switch self {
            case .sms:
                let days = Int((wait / 86_400).rounded())
                let title = days >= 7 ? "No bank SMS logged this week" : "No bank SMS logged for \(days) days"
                let body = "If you\u{2019}ve paid since, your Shortcuts automation may have stopped. Tap to check it."
                return (title, days >= 7 ? body : "That\u{2019}s longer than usual for you. " + body)
            }
        }

        /// Something has come through this way (`CaptureLog` raw values). For SMS, any of the three triggers.
        func delivered(_ seen: Set<String>) -> Bool {
            switch self {
            case .sms: return CaptureLog.Channel.sms.contains { seen.contains($0.rawValue) }
            }
        }
    }

    /// The ways that are switched on and have delivered: what Settings says is working.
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
        case .alert(_, let fromEmail, _): return fromEmail ? "email" : "sms"
        case .screenshot: return "screenshot"
        }
    }
}

/// Something Shortcuts handed over that couldn't be logged yet: signed out, onboarding not finished, or the
/// account couldn't load. It's kept on this iPhone and logged the next time the account loads.
struct PendingCapture: Codable, Equatable, Sendable {
    enum Kind: Codable, Equatable, Sendable {
        /// `sender`: the header or number the automation passed (`SMSSender`), when it passes one.
        case alert(text: String, fromEmail: Bool, sender: String? = nil)
        case screenshot(lines: [String])
    }

    var id = UUID()
    var kind: Kind
    /// When it arrived.
    var received = Date()
    /// The account signed in when it arrived, so it's never logged into someone else's. Nil: before the first
    /// unlock, signed out, or queued by a version before this.
    var account: String? = nil

    /// Logs it the way its action would have. Returns the line for Shortcuts.
    @MainActor
    @discardableResult
    func log(in store: AppStore) -> String {
        switch kind {
        case .alert(let text, let fromEmail, let sender):
            store.logAlert(text, via: fromEmail ? .email : .sms, received: received, sender: sender)
        case .screenshot(let lines): store.logScreenshot(lines: lines, received: received)
        }
    }
}

/// The captures waiting for the account, oldest first, in a small file in Application Support: readable once
/// the phone has been unlocked since it started (automations run on a locked phone), left out of backups.
/// At most 200 are kept, none older than 30 days; what goes unlogged is counted (`Dropped`) and said at the next
/// sign-in. Logging out here clears it.
@MainActor
final class CaptureQueue {
    static let shared = CaptureQueue(file: URL.applicationSupportDirectory.appending(path: "Capture/pending.json"))

    let file: URL

    init(file: URL) {
        self.file = file
    }

    /// The most kept, and for how long.
    nonisolated static let limit = 200
    nonisolated static let maxAge: TimeInterval = 30 * 86_400

    /// SV9: captures the file couldn't take (the iPhone is full). They're logged straight away from here, in this
    /// run, and go into the file with the next write that works.
    private var unwritten: [PendingCapture] = []

    /// One this version can't read (an Apple Pay tap kept by an older version) is skipped, not the whole file.
    var items: [PendingCapture] { (((try? readAll()) ?? []) + unwritten).filter { !Self.expired($0) } }

    nonisolated static func expired(_ item: PendingCapture, now: Date = Date()) -> Bool {
        now.timeIntervalSince(item.received) >= maxAge
    }

    /// Throws when the file is there but can't be read, so a write never replaces captures it couldn't see.
    /// Expired ones too: `current` notes them as dropped before they go.
    private func readAll() throws -> [PendingCapture] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        let rows = try JSONDecoder().decode([Lossy<PendingCapture>].self, from: Data(contentsOf: file))
        return rows.compactMap(\.value)
    }

    /// The captures already kept (expired ones noted as dropped), or, when the file can't be read, none: it's
    /// moved aside first (never written over), so what it holds isn't lost.
    private func current() -> [PendingCapture] {
        do {
            let all = try readAll()
            noteDropped(all.filter { Self.expired($0) })
            return all.filter { !Self.expired($0) }
        } catch {
            let aside = file.deletingLastPathComponent().appending(path: "unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: file, to: aside)
            Log.capture.error("The capture queue couldn't be read; kept it aside: \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)")
            Diagnostics.report(area: "capture", phase: "queue-read")
            return []
        }
    }

    /// False when the file couldn't be written: the capture is held in memory instead (`unwritten`).
    @discardableResult
    func add(_ item: PendingCapture) -> Bool {
        let all = current() + unwritten + [item]
        // Past the limit the oldest go, and are noted so the next sign-in can say so.
        noteDropped(Array(all.dropLast(Self.limit)))
        if write(Array(all.suffix(Self.limit))) {
            unwritten = []
            return true
        }
        unwritten = Array((unwritten + [item]).suffix(Self.limit))
        return false
    }

    // MARK: Dropped without being logged

    /// Captures let go unlogged (more than 200 waiting, or older than 30 days): how many, and the dates they
    /// arrived between. Never their text. Said once at the next sign-in (`takeDropped`).
    struct Dropped: Codable, Equatable, Sendable {
        var count: Int
        var first: Date
        var last: Date

        /// "3 bank SMS that came while you were signed out couldn't be kept (from 2 Nov to 20 Nov)…"
        var message: String {
            let format = Date.FormatStyle.india.day().month(.abbreviated)
            let from = first.formatted(format), to = last.formatted(format)
            let when = from == to ? "from \(from)" : "from \(from) to \(to)"
            let what = count == 1 ? "1 bank SMS that came while you were signed out wasn\u{2019}t logged"
                                  : "\(count) bank SMS that came while you were signed out weren\u{2019}t logged"
            return "\(what) (\(when)): only 200 are kept, for 30 days. Check those days in your bank app."
        }
    }

    private var droppedFile: URL { file.deletingLastPathComponent().appending(path: "dropped.json") }

    /// What has been dropped since it was last said.
    var dropped: Dropped? {
        (try? Data(contentsOf: droppedFile)).flatMap { try? JSONDecoder().decode(Dropped.self, from: $0) }
    }

    private func noteDropped(_ items: [PendingCapture]) {
        guard let first = items.map(\.received).min(), let last = items.map(\.received).max() else { return }
        var note = dropped ?? Dropped(count: 0, first: first, last: last)
        note.count += items.count
        note.first = min(note.first, first)
        note.last = max(note.last, last)
        do {
            try FileManager.default.createDirectory(at: droppedFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(note).write(to: droppedFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            Log.capture.error("Couldn't note \(items.count, privacy: .public) dropped captures: \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)")
        }
    }

    /// Lets go of expired captures (noting them), then hands back what was dropped since it was last said, once.
    func takeDropped() -> Dropped? {
        if let all = try? readAll(), all.contains(where: { Self.expired($0) }) { write(current()) }
        guard let note = dropped else { return nil }
        try? FileManager.default.removeItem(at: droppedFile)
        return note
    }

    func remove(_ ids: Set<UUID>) {
        unwritten.removeAll { ids.contains($0.id) }
        write(current().filter { !ids.contains($0.id) })
    }

    /// Logs everything waiting into the account, oldest first, and lets go of it only once `kept` says the
    /// account is saved on this iPhone. Until then a payment is in both, which is safe: logging the same
    /// message again is spotted (`AppStore.duplicate`), so if iOS stops the app before the save, the next run
    /// logs it from here. Returns the line for each, and whether they were let go.
    @discardableResult
    func logWaiting(in store: AppStore, kept: () -> Bool) -> (results: [UUID: String], removed: Bool) {
        let waiting = items
        guard !waiting.isEmpty else { return ([:], true) }
        var results: [UUID: String] = [:]
        for item in waiting { results[item.id] = item.log(in: store) }
        guard kept() else { return (results, false) }
        remove(Set(waiting.map(\.id)))
        return (results, true)
    }

    func clear() {
        unwritten = []
        try? FileManager.default.removeItem(at: file)
    }

    /// Logging out: what was dropped for this account isn't the next person's to hear about.
    func clearAll() {
        clear()
        try? FileManager.default.removeItem(at: droppedFile)
    }

    @discardableResult
    private func write(_ items: [PendingCapture]) -> Bool {
        guard !items.isEmpty else {
            try? FileManager.default.removeItem(at: file)
            return true
        }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(items).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var url = file
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
            return true
        } catch {
            Log.capture.error("Couldn't keep \(items.count, privacy: .public) captures for later: \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)")
            Diagnostics.report(area: "capture", phase: "queue")
            StorageFull.check(error)
            return false
        }
    }
}
