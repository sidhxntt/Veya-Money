import CryptoKit
import Foundation
import Observation
import UIKit

/// Keeps AppStore and the backend in step.
///
/// On launch it signs in, pulls everything (personal records from /v1/sync, shared groups from
/// /v1/groups) and fills the store. After that it watches the store: a moment after anything changes it
/// works out what differs from what the server last saw and sends just that. The store's actions don't
/// know the server exists.
@MainActor
@Observable
final class SyncEngine {
    static let shared = SyncEngine()

    enum Phase: Equatable {
        case signedOut, loading, ready
        /// Opened on this iPhone's copy for an automation in the background, without asking the server.
        /// Coming to the front loads in full.
        case onCopy
        case failed(String)
    }

    private(set) var phase: Phase = .signedOut
    /// Sign in with Apple opens this account (it was used to sign up, or linked in Edit profile).
    private(set) var hasApple = false
    /// The same for Google.
    private(set) var hasGoogle = false
    /// This iPhone has a session (the account may not be loaded yet).
    var isSignedIn: Bool { api.isSignedIn }

    @ObservationIgnored private let api: APIClient
    @ObservationIgnored private let ownStore: AppStore?
    @ObservationIgnored private var store: AppStore { ownStore ?? AppStore.shared }

    /// Whether the phone has been unlocked since it restarted.
    @ObservationIgnored private let protectedDataAvailable: @MainActor () -> Bool

    /// Tests hand in their own client and store; the app uses the shared ones.
    init(api: APIClient = .shared, store: AppStore? = nil,
         protectedDataAvailable: @escaping @MainActor () -> Bool = { UIApplication.shared.isProtectedDataAvailable }) {
        self.api = api
        ownStore = store
        self.protectedDataAvailable = protectedDataAvailable
    }

    /// What the server has, as fingerprints, so a save only sends what changed.
    @ObservationIgnored private var sentRecords: [String: Data] = [:]
    @ObservationIgnored private var sentMe: Data?
    @ObservationIgnored private var sentGroups: [String: SentGroup] = [:]
    /// Each group's member row id for each person in it ("me" is you).
    @ObservationIgnored private var memberIDs: [String: [String: String]] = [:]
    /// Your member row in a group, to tell your own changes in its history.
    func myMemberID(in groupID: String) -> String? { memberIDs[groupID]?["me"] }

    @ObservationIgnored private var watching = false
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var saving = false
    @ObservationIgnored private var saveAgain = false
    @ObservationIgnored private var warned = false
    /// The store holds a loaded account (so its changes can be saved, even while a reload runs).
    private(set) var loaded = false
    /// The last load failed because there's no connection, rather than because the server said no.
    private(set) var lostConnection = false
    /// Records the server has that this version can't read ("settings/me"). Never saved over.
    @ObservationIgnored private var unreadable: Set<String> = []
    /// Records the server turned down ("txn/a12" → its fingerprint then, and why), so they aren't sent again
    /// unchanged. They stay on this iPhone, held back, like a payment too big to save (`Txn.tooBigToSave`).
    @ObservationIgnored private var refused: [String: (fingerprint: Data?, reason: String)] = [:]
    /// The version of each record ("entity/id") and group expense the server last told us about, sent with a
    /// change so one made meanwhile on another phone comes back as a conflict instead of being overwritten.
    @ObservationIgnored private var recordVersions: [String: Int] = [:]
    @ObservationIgnored private var expenseVersions: [String: Int] = [:]
    /// One Idempotency-Key per write until it gets through, so sending it again after a dropped connection
    /// can't apply it twice. Keyed by what the write is.
    @ObservationIgnored private var pendingKeys: [String: String] = [:]
    /// What the last save ran into: a write that didn't reach the server, or one it turned down.
    @ObservationIgnored private var offline = false
    @ObservationIgnored private var rejected = false
    /// A save merged the settings or the plan with another phone's change (`mergeAndSend`): reload to show it.
    @ObservationIgnored private var mergedFromElsewhere = false

    /// The server's copy as last pulled, so a reload only asks for what changed since. In memory only: a
    /// launch pulls everything, and so does a load a day after the last full pull (a cursor can, rarely,
    /// step past a write that committed late).
    @ObservationIgnored private var recordCache: [String: JSON] = [:] { didSet { recordsRevision &+= 1 } }
    @ObservationIgnored private var recordCursor = 0 { didSet { recordsRevision &+= 1 } }
    @ObservationIgnored private var groupCache: [String: GroupCache] = [:] { didSet { groupsRevision &+= 1 } }
    @ObservationIgnored private var fullPullAt: Date? { didSet { recordsRevision &+= 1 } }
    /// SV10: bumped with every change to the pulled records and groups, so the offline copy rewrites their files
    /// only when they changed (`keepOfflineCopy`), not with every save.
    @ObservationIgnored private var recordsRevision = 0
    @ObservationIgnored private var groupsRevision = 0
    @ObservationIgnored private var writtenParts: (userID: String, records: Int, groups: Int)?
    /// SY5: groups loaded again in full this session because the server's balance for you didn't match this iPhone's.
    @ObservationIgnored private var reloadedInFull: Set<String> = []
    /// SV4: drafts read from this iPhone's copy, put in the store by the next load.
    @ObservationIgnored private var savedDrafts: [GroupDraft]?
    /// SV3: the groups as the last save worked them out, to tell when an expense's receipt key has gone up.
    @ObservationIgnored private var lastWires: [String: GroupWire] = [:]
    /// The rest of the last load, kept with the caches for the offline copy (`OfflineCache`).
    @ObservationIgnored private var meCache: JSON?
    @ObservationIgnored private var groupSummaries: [JSON] = []
    /// Everyone with the app you've ever been in a group with (`/v1/people`).
    @ObservationIgnored private var peopleCache: [JSON] = []

    /// Someone who put you in a group without an invite: their account and their name in that group.
    struct AddedBy: Equatable { var userID: String; var name: String }
    /// Groups you were put in without opening an invite and haven't kept yet (GP5), from each load's group list:
    /// you keep it, or leave whatever it says you owe.
    private(set) var addedBy: [String: AddedBy] = [:]
    /// Someone you've blocked: they can't put you in a group.
    struct Blocked: Identifiable, Equatable { var id: String; var name: String }
    /// People you've blocked, as the server last said (`loadBlocked`).
    private(set) var blocked: [Blocked] = []
    /// Personal changes not sent before the app last closed ("entity/id" → the change to push).
    @ObservationIgnored private var pendingOverlay: [String: JSON] = [:]
    /// Group changes not sent before the app last closed: each group as this iPhone had it (or that it was
    /// deleted here). Put back over the server's copy when the app opens on its own copy (`applyPendingGroups`).
    @ObservationIgnored private var pendingGroups: [String: JSON] = [:]
    /// Changes not yet sent for a group its owner deleted, by group, kept for 30 days in case it's brought back (GE14).
    @ObservationIgnored private var heldGroups: [String: JSON] = [:]
    /// A group write in this save found the group deleted (`group_gone`).
    @ObservationIgnored private var groupGone = false
    /// The server ended the session: this account's copy, with what it hadn't sent, stays on this iPhone for
    /// when the same account signs in again (`signOut`).
    @ObservationIgnored private var keepCopyOnSignOut = false
    /// Background time asked of iOS to finish a save as the app leaves the screen (`leaving`).
    @ObservationIgnored private var leavingTask: UIBackgroundTaskIdentifier = .invalid

    private struct GroupCache {
        var group: JSON?
        var members: [String: JSON] = [:]
        var expenses: [String: JSON] = [:]
        var settlements: [String: JSON] = [:]
        var cursor = 0
    }

    private struct SentGroup: Equatable {
        var group = Data()
        var members: [String: Data] = [:]
        var expenses: [String: Data] = [:]
        var settlements: [String: Data] = [:]
    }

    // MARK: - Start

    /// Loads the signed-in account. Safe to call again (pull to refresh, retry). Without a session, or
    /// once the server stops taking it (signed out elsewhere, account deleted), you're back at sign-in.
    func start(sendFirst: Bool = true) async {
        guard phase != .loading else { return }
        guard api.isSignedIn else {
            // Before the first unlock after a restart the Keychain can't be read, so the session only looks
            // gone: logging out then would delete this iPhone's copy and the changes in it.
            if protectedDataAvailable() { store.logOut() }
            return
        }
        phase = .loading
        let started = ContinuousClock.now
        Log.sync.debug("Loading the account")
        // What this iPhone saved last time is on screen straight away; the server's answer refills it in a moment.
        var onCopy = false
        if !loaded, (try? await load(sendFirst: false, copyOnly: true)) == true {
            onCopy = true
            Log.sync.debug("Opened on this iPhone's copy in \(Log.ms(since: started), privacy: .public) ms")
            watch()
        }
        do {
            try await load(sendFirst: sendFirst)
            phase = .ready
            lostConnection = false
            lastLoad = Date()
            Log.sync.info("Loaded in \(Log.ms(since: started), privacy: .public) ms: \(self.recordCache.count, privacy: .public) records, \(self.groupCache.count, privacy: .public) groups")
            AppLock.shared.followSynced(store.settings.faceID)
            watch()
            await logQueued()
            sayDropped()
            ClockWarning.checkAfterLoad()
            await checkBalances()
            // Started in the background for a Shortcut: nobody's there to answer a permission prompt. It asks at
            // the end of onboarding; here it only registers if allowed (and asks someone who finished onboarding
            // on an older version, before it asked there).
            if UIApplication.shared.applicationState != .background {
                await Notifications.shared.setUp(ask: UserDefaults.standard.bool(forKey: onboardingDoneKey))
            }
        } catch let error as APIError where error.isUnauthorized {
            Log.sync.notice("The server ended the session: signing out")
            // What hadn't been sent stays on this iPhone, for when this account signs in again.
            keepCopyOnSignOut = loaded && keepOfflineCopy()
            store.logOut()
            store.showToast("You were signed out. Sign in again.")
        } catch where onCopy && error is URLError {
            Log.sync.notice("Server unreachable: staying on this iPhone's copy (\(Self.summary(error), privacy: .public))")
            // Usable, with changes queued until the server is back.
            lostConnection = true
            phase = .failed("This is what was saved on this iPhone. Changes go up when you\u{2019}re back online.")
            AppLock.shared.followSynced(store.settings.faceID)
            store.runRecurring(quiet: true)
            await logQueued()
        } catch {
            lostConnection = error is URLError
            Log.sync.error("Load failed after \(Log.ms(since: started), privacy: .public) ms: \(Self.summary(error), privacy: .public)")
            if let error = error as? APIError, Diagnostics.worthReporting(status: error.status) {
                Diagnostics.report(area: "sync", phase: "load", status: error.status, requestID: error.requestID)
            }
            phase = .failed(Self.describe(error))
            // Already open, and a new month began with no server to reload from: move on from this iPhone's copy.
            if error is URLError { await rollOnCopy() }
        }
    }

    /// The app is leaving the screen. What changed is written to this iPhone's copy at once (so it's there even
    /// if iOS ends the app), then sent, with a little background time from iOS for the send to finish.
    func leaving() {
        guard loaded, phase != .signedOut, phase != .loading else { return }
        guard saving || hasUnsentChanges() else { return }
        keepOfflineCopy()
        if leavingTask == .invalid {
            leavingTask = UIApplication.shared.beginBackgroundTask(withName: "Save changes") { [weak self] in
                Task { @MainActor [weak self] in self?.endLeaving() }
            }
        }
        Task { @MainActor [weak self] in
            await self?.saveNow()
            self?.endLeaving()
        }
    }

    private func endLeaving() {
        guard leavingTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(leavingTask)
        leavingTask = .invalid
    }

    /// The date changed while the app was open (midnight, or the clock was set). A new month needs every
    /// "months ago" in the store counted again: from the server when it answers, else from this iPhone's copy.
    func dateChanged() async {
        guard loaded, phase != .loading, DayCalendar.anchor != DayCalendar.index(of: Date()) else { return }
        await start()
        await rollOnCopy()
    }

    /// Moves the store on to the phone's month without the server: everything unsent is written to this iPhone's
    /// copy, and the store is filled again from it. Without this, a payment typed "today" on the 1st, offline,
    /// would be filed under the month before.
    private func rollOnCopy() async {
        guard loaded, !saving, phase != .loading, phase != .signedOut,
              DayCalendar.anchor != DayCalendar.index(of: Date()) else { return }
        guard keepOfflineCopy(), let userID = api.userID, let saved = OfflineCache.read(userID: userID) else { return }
        restoreOfflineCopy(saved)
        // `load` only opens on the copy when nothing is loaded.
        loaded = false
        let opened: Bool = (try? await load(sendFirst: false, copyOnly: true)) == true
        // The copy was written a moment ago, so this doesn't fail; if it somehow did, the store is as it was.
        loaded = true
        if opened {
            Log.sync.notice("A new month began offline: counted from this iPhone's copy")
            store.runRecurring(quiet: true)
        }
    }

    /// Picks up what changed elsewhere (other devices, people in your groups). Saves first, so nothing
    /// made here in the last moment is lost when the store is refilled.
    /// `ifStale`: coming back to the app. A load in the last 30 seconds is fresh enough, so it only saves.
    func refresh(ifStale: Bool = false) async {
        guard phase != .loading else { return }
        // Never loaded in this run (an automation started the app and found nothing to log): load now.
        guard loaded else {
            if api.isSignedIn { await start() }
            return
        }
        saveTask?.cancel()
        await save()
        if ifStale, phase == .ready, let lastLoad, lastLoad.timeIntervalSinceNow > -30 { return }
        await start()
    }

    /// The server's data was restored from a backup (`AppConfig.followEpoch`): forget the cursors and what was
    /// pulled, and load everything again. Unsent changes are kept and sent first, as on any load.
    func fetchEverything() async {
        // Kept on this iPhone until a full pull is done, so quitting first doesn't skip it.
        UserDefaults.standard.set(true, forKey: Self.pullEverythingKey)
        guard loaded else { return }
        await refresh()
    }

    static let pullEverythingKey = "sync.pullEverything"

    /// When the store was last filled from the server.
    @ObservationIgnored private var lastLoad: Date?

    #if DEBUG
    /// Development only: the demo account the backend seeds (`make up`), through its development sign-in
    /// (`/v1/auth/dev`). People sign in with Apple or Google.
    func signInToDemo() async throws -> Bool {
        let isNew = try await api.signInToDemo()
        try await loadAfterSignIn()
        return isNew
    }
    #endif

    /// Signs in with Apple, then loads the account. Returns whether it's new.
    func signInWithApple() async throws -> Bool {
        let apple = try await AppleSignIn().run()
        let isNew = try await api.signIn(apple: apple)
        AppleCredential.userID = apple.user.isEmpty ? nil : apple.user
        // Each check is for the way this session signed in: none left from an earlier one.
        GoogleCredential.refreshToken = nil
        try await loadAfterSignIn()
        return isNew
    }

    /// Signs in with Google, then loads the account. Returns whether it's new.
    func signInWithGoogle() async throws -> Bool {
        let google = try await GoogleSignIn().run()
        let isNew = try await api.signIn(google: google)
        GoogleCredential.refreshToken = google.refreshToken
        AppleCredential.userID = nil
        try await loadAfterSignIn()
        return isNew
    }

    private func loadAfterSignIn() async throws {
        await start()
        if case .failed(let message) = phase { throw APIError(status: 0, code: "load_failed", message: message) }
    }

    /// Attaches Sign in with Apple to this account, so "Continue with Apple" opens it on another phone.
    func linkApple() async throws {
        let apple = try await AppleSignIn().run()
        var body: JSON = ["identityToken": apple.identityToken, "nonce": apple.nonce]
        if let code = apple.authorizationCode { body["authorizationCode"] = code }
        let reply = try await link("/v1/me/link/apple", body)
        hasApple = (reply["user"] as? JSON)?["hasApple"] as? Bool ?? true
    }

    /// The same for Google.
    func linkGoogle() async throws {
        let google = try await GoogleSignIn().run()
        let reply = try await link("/v1/me/link/google", ["idToken": google.idToken, "nonce": google.nonce])
        hasGoogle = (reply["user"] as? JSON)?["hasGoogle"] as? Bool ?? true
    }

    /// Linking a sign-in that already has its own Veya Money account. `merge()` moves that account into this one.
    struct MergeNeeded: LocalizedError {
        var errorDescription: String?
        /// What the merge would bring over, show twice or drop, from the server (AC6).
        var preview: MergePreview? = nil
    }

    /// The server's `preview` of a merge (AC6), said in the question before anything moves.
    struct MergePreview: Equatable {
        var payments = 0
        var records = 0
        var groups = 0
        var doubledPayments = 0
        var doubledNamed = 0
        /// Record kind → how many of the other account's this one already has (this one's are kept).
        var dropped: [String: Int] = [:]

        init(payments: Int = 0, records: Int = 0, groups: Int = 0, doubledPayments: Int = 0, doubledNamed: Int = 0,
             dropped: [String: Int] = [:]) {
            self.payments = payments
            self.records = records
            self.groups = groups
            self.doubledPayments = doubledPayments
            self.doubledNamed = doubledNamed
            self.dropped = dropped
        }

        init?(_ json: JSON?) {
            guard let json else { return nil }
            payments = json["payments"] as? Int ?? 0
            records = json["records"] as? Int ?? 0
            groups = json["groups"] as? Int ?? 0
            let doubled = json["doubled"] as? JSON
            doubledPayments = doubled?["payments"] as? Int ?? 0
            doubledNamed = doubled?["named"] as? Int ?? 0
            dropped = (json["dropped"] as? JSON)?.compactMapValues { $0 as? Int } ?? [:]
        }

        /// "It has 120 payments, 14 other entries and 2 groups. 3 of its payments look like ones here…"
        var summary: String {
            func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
            var moving: [String] = []
            if payments > 0 { moving.append(count(payments, "payment", "payments")) }
            if records > 0 { moving.append(count(records, "other entry", "other entries")) }
            if groups > 0 { moving.append(count(groups, "group", "groups")) }
            var lines: [String] = [moving.isEmpty ? "It has nothing in it yet." : "It has \(Self.list(moving)), which move here."]
            if doubledPayments > 0 {
                lines.append(doubledPayments == 1
                    ? "1 of its payments looks like one already here (the same amount on the same day) and would show twice."
                    : "\(doubledPayments) of its payments look like ones already here (the same amount on the same day) and would show twice.")
            }
            if doubledNamed > 0 {
                lines.append("\(count(doubledNamed, "bill, goal or contact has", "bills, goals or contacts have")) the same name as one here and would show twice.")
            }
            let names: [String: String] = ["plan": "money plan", "invest": "Grow answers", "picture": "financial picture",
                                           "txn": "payments", "goal": "goals", "bill": "bills", "person": "contacts"]
            let kept = dropped.filter { $0.value > 0 }.keys.sorted().map { names[$0] ?? "\($0) entries" }
            if !kept.isEmpty {
                lines.append("Where both have the same one, this account\u{2019}s is kept and the other\u{2019}s is dropped: its \(Self.list(Array(Set(kept)).sorted())).")
            }
            return lines.joined(separator: " ")
        }

        private static func list(_ items: [String]) -> String {
            guard items.count > 1 else { return items.first ?? "" }
            return items.dropLast().joined(separator: ", ") + " and " + items.last!
        }
    }

    /// The link that found the other account, to send again with `merge: true` once you say so.
    @ObservationIgnored private var pendingMerge: (path: String, body: JSON)?

    private func link(_ path: String, _ body: JSON) async throws -> JSON {
        do {
            return try await api.send("POST", path, body)
        } catch let error as APIError where error.status == 409 && ["apple_in_use", "google_in_use"].contains(error.code) {
            pendingMerge = (path, body)
            throw MergeNeeded(errorDescription: error.message, preview: MergePreview(error.details?["preview"] as? JSON))
        }
    }

    /// Moves the other account (its payments, plans, groups and sign-ins) into this one, deletes it, and
    /// reloads everything.
    func merge() async throws {
        guard let pending = pendingMerge else { return }
        var body = pending.body
        body["merge"] = true
        let user = try await api.send("POST", pending.path, body)["user"] as? JSON
        pendingMerge = nil
        hasApple = user?["hasApple"] as? Bool ?? hasApple
        hasGoogle = user?["hasGoogle"] as? Bool ?? hasGoogle
        fullPullAt = nil  // a lot is new: pull everything, not just what changed
        await refresh()
    }

    // MARK: - Invites

    /// What an invite is for: the group, and the people in it nobody has joined as yet.
    struct InvitePreview {
        struct Member: Identifiable {
            var id: String; var name: String; var claimed: Bool
            /// Beside a name another place shares: "phone ending 42", "UPI ra…@okaxis", "added 4 Mar" (GP11).
            var hint: String? = nil
        }
        var groupID: String
        var groupName: String
        var colorIndex: Int
        var members: [Member]
        var alreadyMember: Bool
        /// A personal invite: the one person it was made for ("Is this you?"). Nil for the group's own link.
        var forMember: Member? = nil
        /// Who made the invite, by their name in the group.
        var invitedBy: String? = nil
    }

    /// Links made this session, by group. Each lasts 14 days on the server.
    @ObservationIgnored private var inviteLinks: [String: (link: String, made: Date, expires: Date?)] = [:]
    /// Personal links made this session, by group and person.
    @ObservationIgnored private var personalLinks: [String: (link: String, made: Date)] = [:]

    private static func link(in reply: JSON) throws -> String {
        guard let link = reply["url"] as? String ?? reply["link"] as? String else {
            throw APIError(status: 0, code: "bad_invite", message: "Couldn't make an invite link. Try again.")
        }
        return link
    }

    /// A link that joins the group: https once the backend has a domain for them, veyamoney:// until then.
    /// Anyone holding it can join until it ends.
    func inviteLink(group groupID: String) async throws -> String {
        if let saved = inviteLinks[groupID], saved.made.timeIntervalSinceNow > -7 * 86_400, await stillWorks(saved.link, group: groupID) {
            return saved.link
        }
        await save()  // a group made a moment ago has to be on the server first
        let reply = try await api.send("POST", "/v1/groups/\(groupID)/invites")
        let link = try Self.link(in: reply)
        inviteLinks[groupID] = (link, Date(), (reply["expiresAt"] as? String).flatMap(Self.serverDate))
        return link
    }

    /// When the group's link (made this session) stops working.
    func inviteExpiry(group groupID: String) -> Date? { inviteLinks[groupID]?.expires }

    /// Ends every link to the group that anyone could join with, at once, and makes a new one.
    func resetInviteLink(group groupID: String) async throws -> String {
        await save()
        let reply = try await api.send("POST", "/v1/groups/\(groupID)/invites/reset")
        let link = try Self.link(in: reply)
        inviteLinks[groupID] = (link, Date(), (reply["expiresAt"] as? String).flatMap(Self.serverDate))
        return link
    }

    /// A link for one person who was added by name and hasn't joined: it works once, for them. Asking again within
    /// the day gives the same link; after that a new one, which ends the one before.
    func personalInviteLink(group groupID: String, person personID: String) async throws -> String {
        let key = groupID + "|" + personID
        if let saved = personalLinks[key], saved.made.timeIntervalSinceNow > -86_400, await stillWorks(saved.link, group: groupID) {
            return saved.link
        }
        await save()  // someone added a moment ago has to be on the server first
        guard let memberID = memberIDs[groupID]?[personID] else {
            throw APIError(status: 0, code: "not_saved", message: "This person hasn\u{2019}t been saved yet. Check your connection, then try again.")
        }
        let reply = try await api.send("POST", "/v1/groups/\(groupID)/invites", ["memberId": memberID])
        let link = try Self.link(in: reply)
        personalLinks[key] = (link, Date())
        return link
    }

    /// Whether a link made earlier still works, asked before it's shared again (GP12): someone may have reset the
    /// group's link, or the person a personal one was for has joined since. Unsure (offline, an older server): no.
    private func stillWorks(_ link: String, group groupID: String) async -> Bool {
        guard let code = AppStore.inviteCode(from: link),
              let reply = try? await api.send("GET", "/v1/groups/\(groupID)/invites/\(code)") else { return false }
        return reply["live"] as? Bool == true
    }

    // MARK: - Put in a group without asking, and blocks

    /// Who put you in each group you haven't kept yet, from the group list (`/v1/groups`).
    static func addedBy(in summaries: [JSON]) -> [String: AddedBy] {
        var out: [String: AddedBy] = [:]
        for summary in summaries {
            guard let id = summary["id"] as? String, let by = summary["addedBy"] as? JSON, let user = by["userId"] as? String else { continue }
            out[id] = AddedBy(userID: user, name: by["name"] as? String ?? "Someone")
        }
        return out
    }

    /// Keeps a group someone put you in: it stays, like any group you joined.
    func keepGroup(_ groupID: String) async throws {
        _ = try await api.send("POST", "/v1/groups/\(groupID)/keep")
        addedBy[groupID] = nil
    }

    /// Leaves a group someone put you in without asking, whatever it says you owe; `block` also blocks them. Your
    /// place stays in the group with its balance, without your account.
    func leaveUnkept(_ groupID: String, block: Bool) async throws {
        _ = try await api.send("POST", "/v1/groups/\(groupID)/leave", ["block": block])
        // Gone on the server: nothing to send for it from here.
        sentGroups[groupID] = nil
        memberIDs[groupID] = nil
        groupCache[groupID] = nil
        addedBy[groupID] = nil
        groupSummaries.removeAll { $0["id"] as? String == groupID }
        await refresh()
        if block { await loadBlocked() }
    }

    /// The people you've blocked, from the server. Offline, the list stays as it was.
    func loadBlocked() async {
        guard let reply = try? await api.send("GET", "/v1/people/blocked") else { return }
        blocked = (reply["people"] as? [JSON] ?? []).compactMap { row in
            (row["userId"] as? String).map { Blocked(id: $0, name: row["name"] as? String ?? "Someone") }
        }
    }

    /// Blocks someone you've shared a group with: they can't put you in a group again. Groups you share stay.
    func block(_ userID: String) async throws {
        _ = try await api.send("PUT", "/v1/people/\(userID)/block")
        await loadBlocked()
    }

    func unblock(_ userID: String) async throws {
        _ = try await api.send("DELETE", "/v1/people/\(userID)/block")
        blocked.removeAll { $0.id == userID }
    }

    /// The last time someone else changed this person's UPI ID or phone number (GP6): who, by name ("you" for you),
    /// and when. In one group, or the latest in any you share. Older than 90 days isn't worth a word.
    func contactChange(of personID: String, in groupID: String? = nil) -> (by: String, at: Date)? {
        var latest: (by: String, at: Date)?
        for (id, members) in memberIDs where groupID == nil || id == groupID {
            guard let memberID = members[personID], let row = groupCache[id]?.members[memberID],
                  let changer = row["contactChangedBy"] as? String,
                  let at = (row["contactChangedAt"] as? String).flatMap(Self.serverDate),
                  at.timeIntervalSinceNow > -90 * 86_400 else { continue }
            let who = members.first { $0.value == changer }?.key
            let name = who == "me" ? "you" : who.map { store.name($0) } ?? (groupCache[id]?.members[changer]?["name"] as? String ?? "someone")
            if latest.map({ at > $0.at }) ?? true { latest = (name, at) }
        }
        return latest
    }

    /// The group's owner undoes a join that reached the wrong person: the place goes back to "not joined yet", with
    /// its name, expenses and balance as they were.
    func undoJoin(group groupID: String, person personID: String) async throws {
        guard let memberID = memberIDs[groupID]?[personID] else {
            throw APIError(status: 0, code: "not_saved", message: "Couldn\u{2019}t find this person in the group. Try again in a moment.")
        }
        _ = try await api.send("POST", "/v1/groups/\(groupID)/members/\(memberID)/unclaim")
        // Not joined in this group from now; a group they joined elsewhere is untouched.
        store.notJoinedIn[groupID, default: []].insert(personID)
        personalLinks[groupID + "|" + personID] = nil
        await refresh()
    }

    func invite(_ code: String) async throws -> InvitePreview {
        let reply = try await api.send("GET", "/v1/invites/\(code)")
        let group = reply["group"] as? JSON ?? [:]
        return InvitePreview(
            groupID: group["id"] as? String ?? "", groupName: group["name"] as? String ?? "A group",
            colorIndex: group["colorIndex"] as? Int ?? 0,
            members: (reply["members"] as? [JSON] ?? []).compactMap { m in
                guard let id = m["id"] as? String else { return nil }
                return .init(id: id, name: m["name"] as? String ?? "Someone", claimed: m["claimed"] as? Bool ?? false, hint: m["hint"] as? String)
            },
            alreadyMember: reply["alreadyMember"] as? Bool ?? false,
            forMember: (reply["for"] as? JSON).flatMap { m in
                (m["id"] as? String).map { InvitePreview.Member(id: $0, name: m["name"] as? String ?? "Someone", claimed: false) }
            },
            invitedBy: reply["invitedBy"] as? String)
    }

    /// Joins the group as one of its people (`memberID`) or as someone new, then loads it.
    func acceptInvite(_ code: String, as memberID: String?) async throws -> String {
        var body: JSON = [:]
        if let memberID { body["memberId"] = memberID }
        let reply = try await api.send("POST", "/v1/invites/\(code)/accept", body)
        await refresh()
        return reply["groupId"] as? String ?? ""
    }

    /// Before logging out: saves what the server hasn't got, then ends this session there and stops push to
    /// this iPhone. Best effort: offline, the session still ends here, and the server lets it lapse.
    func endSession() async {
        if phase == .ready || phase == .onCopy {
            saveTask?.cancel()
            await save()
        }
        var body: JSON = [:]
        if let token = Notifications.shared.deviceToken { body["deviceToken"] = token }
        do { try await api.send("POST", "/v1/auth/logout", body) } catch {
            Log.auth.notice("Logout didn't reach the server (\(Self.summary(error), privacy: .public)); ending the session here")
        }
        // Alerts still waiting for an account aren't the next person's.
        CaptureQueue.shared.clearAll()
    }

    /// Stops saving and forgets the session. Call before clearing the store, or the clear would be saved.
    func signOut() {
        phase = .signedOut
        saveTask?.cancel()
        loaded = false
        hasApple = false
        hasGoogle = false
        fullPullAt = nil
        recordCache = [:]
        groupCache = [:]
        meCache = nil
        peopleCache = []
        groupSummaries = []
        pendingOverlay = [:]
        pendingGroups = [:]
        heldGroups = [:]
        if keepCopyOnSignOut, let userID = api.userID {
            OfflineCache.clear(keeping: userID)
        } else {
            OfflineCache.clear()
            ReceiptFiles.clear()
        }
        keepCopyOnSignOut = false
        writtenParts = nil
        reloadedInFull = []
        savedDrafts = nil
        lastWires = [:]
        receiptFilesKept = nil
        endLeaving()
        sentRecords = [:]
        refused = [:]
        sentMe = nil
        sentGroups = [:]
        memberIDs = [:]
        inviteLinks = [:]
        personalLinks = [:]
        receiptCache = [:]
        receiptsRefused = []
        recordVersions = [:]
        expenseVersions = [:]
        pendingKeys = [:]
        unsentMemberIDs = [:]
        api.signOut()
    }

    /// An error as it may be logged: its kind, HTTP status and the server's code, never its message (a
    /// server message can name people).
    nonisolated static func summary(_ error: Error) -> String {
        if let error = error as? APIError { return "HTTP \(error.status) \(error.code)" }
        if let error = error as? URLError { return "URLError \(error.code.rawValue)" }
        let ns = error as NSError
        return "\(ns.domain) \(ns.code)"
    }

    static func describe(_ error: Error) -> String {
        if let error = error as? APIError { return error.message }
        if let error = error as? URLError {
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
                return "You\u{2019}re not connected to the internet. Check your Wi-Fi or mobile data, then try again."
            default:
                return "Couldn\u{2019}t connect. Check your internet, then try again."
            }
        }
        return error.localizedDescription
    }

    // MARK: - Load

    /// `sendFirst` sends what the server hasn't got before the store is refilled. It's off for the reload
    /// after the server turned a change down, which is there to put back the server's copy.
    /// `copyOnly`: fills the store from this iPhone's copy without asking the server; throws when there's none.
    /// Returns true when the store was filled from that copy.
    @discardableResult
    private func load(sendFirst: Bool = true, copyOnly: Bool = false) async throws -> Bool {
        while saving { try await Task.sleep(for: .milliseconds(100)) }
        if !loaded, recordCache.isEmpty, let userID = api.userID, let saved = OfflineCache.read(userID: userID) {
            restoreOfflineCopy(saved)
        }
        // Group changes waiting from last time can only go up from the store, so it opens on this iPhone's copy
        // first (launching already has; this is signing in again after the server ended the session).
        if !loaded, !copyOnly, !pendingGroups.isEmpty, meCache != nil {
            _ = try? await load(sendFirst: false, copyOnly: true)
        }
        var fromCopy = false
        var meReply: JSON = [:]
        var records: [JSON] = []
        var groupRows: [(summary: JSON, changes: JSON)] = []
        /// SY8: groups this iPhone showed that you're no longer in, and why.
        var gone: [String: JSON] = [:]
        let shownBefore = Set(store.groups.keys)
        do {
            if copyOnly { throw URLError(.notConnectedToInternet) }
            meReply = try await api.send("GET", "/v1/me")
            // Changes made offline before the app last closed go up before anything is pulled. Once the store is
            // open on the copy it holds them too (marked unsent), along with anything changed since: save that.
            if !pendingOverlay.isEmpty || !pendingGroups.isEmpty {
                if loaded {
                    while saving { try await Task.sleep(for: .milliseconds(100)) }
                    await save()
                    if offline { throw URLError(.networkConnectionLost) }
                    pendingOverlay = [:]
                    pendingGroups = [:]
                } else {
                    // Not open on the copy (so no group changes were put back): personal changes go up as they are.
                    try await pushPending()
                }
            }
            // A pull cut off half-way (the once-a-day full one empties these first) must not leave half an
            // account in memory, to be written over this iPhone's copy by the next save.
            let kept = (records: recordCache, cursor: recordCursor, groups: groupCache, pulledAt: fullPullAt,
                        summaries: groupSummaries, people: peopleCache)
            do {
            records = try await pullRecords()
            let groupList = try await api.send("GET", "/v1/groups")
            groupSummaries = groupList["groups"] as? [JSON] ?? []
            // Every group's changes in one request, each from its own cursor.
            let ids = groupSummaries.compactMap { $0["id"] as? String }
            var since: JSON = [:]
            for id in ids { since[id] = groupCache[id]?.cursor ?? 0 }
            // SY8: a group the server had that isn't listed any more: the reply says why (taken out, deleted).
            for id in store.groups.keys where since[id] == nil && sentGroups[id] != nil { since[id] = 0 }
            // Only for suggestions: a server without it, or a miss, keeps what was there.
            if let reply = try? await api.send("GET", "/v1/people") { peopleCache = reply["people"] as? [JSON] ?? peopleCache }
            // A page at a time: a group with years of history never comes down in one reply (GE12). The first page also
            // says which groups asked about you're no longer in, and why (SY8).
            var answered: Set<String> = []
            if !since.isEmpty {
                let api = self.api
                var firstPage = true
                var goneNow: [String: JSON] = [:]
                try await Self.pagedGroupChanges(since.compactMapValues { $0 as? Int }, ask: { cursors in
                    let reply = try await api.send("POST", "/v1/groups/changes", ["since": cursors, "limit": Self.groupPage])
                    if firstPage { goneNow = reply["gone"] as? [String: JSON] ?? [:] }
                    firstPage = false
                    return reply["groups"] as? [String: JSON] ?? [:]
                }, each: { id, reply in
                    _ = self.mergeGroup(id, reply)
                    answered.insert(id)
                })
                gone = goneNow
            }
            for summary in groupSummaries {
                guard let id = summary["id"] as? String, answered.contains(id), let cache = groupCache[id] else { continue }
                groupRows.append((summary, Self.changes(cache)))
            }
            let listed = Set(groupRows.compactMap { $0.summary["id"] as? String })
            groupCache = groupCache.filter { listed.contains($0.key) }
            meCache = meReply
            // Everything was pulled again after a restore (`fetchEverything`): done.
            UserDefaults.standard.removeObject(forKey: Self.pullEverythingKey)
            } catch {
                recordCache = kept.records
                recordCursor = kept.cursor
                groupCache = kept.groups
                fullPullAt = kept.pulledAt
                groupSummaries = kept.summaries
                peopleCache = kept.people
                groupRows = []
                throw error
            }
        } catch where !loaded && error is URLError && meCache != nil {
            // Launching: open on the copy kept on this iPhone.
            meReply = meCache ?? [:]
            var merged = recordCache
            let now = ISO8601DateFormatter().string(from: Date())
            for (key, change) in pendingOverlay {
                let deleted = change["op"] as? String == "delete"
                merged[key] = ["entity": change["entity"] ?? "", "id": change["id"] ?? "", "data": change["data"] ?? [:],
                               "deleted": deleted, "updatedAt": now]
            }
            records = Array(merged.values)
            groupRows = groupSummaries.compactMap { summary in
                guard let id = summary["id"] as? String, let cache = groupCache[id] else { return nil }
                return (summary, Self.changes(cache))
            }
            fromCopy = true
        }

        // Refilling the store would drop changes the server hasn't got (made while this loaded, or a
        // save that didn't get through): send them and fetch again, or keep what's on screen.
        if sendFirst, loaded, !fromCopy, saving || hasUnsentChanges() {
            while saving { try await Task.sleep(for: .milliseconds(100)) }
            await save()
            if offline {
                throw APIError(status: 0, code: "unsaved", message: "Couldn't save your latest changes. Check your connection and try again.")
            }
            return try await load(sendFirst: false)
        }

        // Every monthsAgo loaded below counts back from this month.
        DayCalendar.anchor = DayCalendar.index(of: Date())
        let monthOf = { (text: Any?) in (text as? String).flatMap(Self.serverDate).map(DayCalendar.index(of:)) }

        // Personal records, by entity.
        var byEntity: [String: [(id: String, data: Any, savedIn: Int?)]] = [:]
        for change in records where (change["deleted"] as? Bool) != true {
            guard let entity = change["entity"] as? String, let id = change["id"] as? String, let data = change["data"] else { continue }
            let savedIn = monthOf(change["updatedAt"])
            byEntity[entity, default: []].append((id, MonthStamp.age(Paise.fromServer(data), savedIn: savedIn), savedIn))
        }
        /// `roll` starts a row over when it's from an earlier month (`MonthRoll`), or leaves it out.
        func list<T: Decodable>(_ entity: String, _ type: T.Type, roll: (@MainActor (T, Int) -> T?)? = nil) -> [T] {
            let rows = (byEntity[entity] ?? []).sorted {
                (($0.data as? JSON)?["_order"] as? Int ?? .max, $0.id) < (($1.data as? JSON)?["_order"] as? Int ?? .max, $1.id)
            }
            return rows.compactMap { row in
                do {
                    let item = try Wire.decode(type, from: row.data)
                    guard let roll else { return item }
                    return roll(item, MonthRoll.passed(row.data, savedIn: row.savedIn))
                } catch {
                    Log.sync.error("Skipped \(entity, privacy: .public)/\(row.id, privacy: .public): unreadable (\(String(describing: error), privacy: .private))")
                    return nil
                }
            }
        }
        func single(_ entity: String) -> Any? { byEntity[entity]?.first { $0.id == "me" }?.data }
        /// A one-per-account record read over the app's defaults, so a field added since it was saved
        /// doesn't make it unreadable. One that still can't be read is never saved over.
        unreadable = []
        func singleton<T: Codable>(_ entity: String, _ fallback: T) -> T {
            guard let data = single(entity) as? JSON else { return fallback }
            var merged = Wire.object(fallback) as? JSON ?? [:]
            for (key, value) in data { merged[key] = value }
            do { return try Wire.decode(T.self, from: merged) } catch {
                Log.sync.error("Can't read \(entity, privacy: .public)/me, leaving the server's copy alone (\(String(describing: error), privacy: .private))")
                unreadable.insert("\(entity)/me")
                return fallback
            }
        }

        let store = self.store
        var settings = singleton("settings", AppSettings())
        let extras = (single("settings").flatMap { try? Wire.decode(SettingsExtras.self, from: $0) }) ?? SettingsExtras()
        if let user = meReply["user"] as? JSON {
            settings.name = user["name"] as? String ?? settings.name
            // The server keeps one UPI ID, the one friends pay; the settings record keeps all of yours.
            settings.upi = Self.upiList(saved: settings.upi, server: user["upi"] as? String)
            settings.phone = Self.displayPhone(user["phone"] as? String) ?? settings.phone
            settings.gender = (user["gender"] as? String).flatMap(Gender.init(rawValue:)) ?? .unspecified
            settings.birthYear = user["birthYear"] as? Int
            store.memberSince = (user["createdAt"] as? String).flatMap(Self.serverDate)
            hasApple = user["hasApple"] as? Bool ?? false
            hasGoogle = user["hasGoogle"] as? Bool ?? false
        }
        store.refill(\.settings, settings)

        var people: [String: Person] = ["me": store.me]
        for person in list("person", Person.self) { people[person.id] = person }

        var txns = list("txn", Txn.self)
        // Payments held back from saving (too big, or turned down) aren't on the server: this iPhone's copy stays.
        let held = store.txns.filter { heldBack("txn/\($0.id)", $0) }
        if !held.isEmpty {
            let heldIDs = Set(held.map(\.id))
            txns = txns.filter { !heldIDs.contains($0.id) } + held
        }
        let twins = Self.twins(in: txns)
        store.refill(\.txns, txns.filter { !twins.contains($0.id) }.sorted { ($0.monthsAgo, -$0.sortKey) < ($1.monthsAgo, -$1.sortKey) })
        var endedBills: [String] = []
        store.refill(\.bills, list("bill", Bill.self) { bill, passed in
            guard !MonthRoll.billEnded(bill, passed: passed) else { endedBills.append(bill.id); return nil }
            return MonthRoll.bill(bill, passed: passed)
        })
        store.refill(\.subscriptions, list("subscription", Subscription.self) { MonthRoll.subscription($0, passed: $1) })
        store.refill(\.lent, list("lent", LentItem.self))
        store.refill(\.goals, list("goal", Goal.self))
        store.refill(\.rules, list("rule", Rule.self))
        store.refill(\.recurring, list("recurring", Recurring.self) { MonthRoll.recurring($0, passed: $1) })
        var budgets: [Category: Int] = [:]
        for row in byEntity["budget"] ?? [] {
            guard let data = row.data as? JSON, let category = (data["category"] as? String).flatMap(Category.init(rawValue:)) else { continue }
            budgets[category] = data["limit"] as? Int ?? 0
        }
        store.refill(\.budgets, budgets)
        store.refill(\.balances, extras.allBalances)
        let cashFrom = byEntity["settings"]?.first { $0.id == "me" }.map { MonthRoll.passed($0.data, savedIn: $0.savedIn) } ?? 0
        store.refill(\.cashAtMonthStart, store.cashCarriedOver(extras.cashAtMonthStart, months: cashFrom))
        store.refill(\.accountIncluded, extras.allIncluded)
        store.refill(\.accountDigits, extras.accounts)
        store.refill(\.reminded, extras.reminded)
        store.refill(\.dismissedRecurring, extras.dismissedRecurring)
        store.refill(\.unloggedShares, Set(extras.unloggedShares ?? []))
        store.refill(\.walletsSpentOnTopUp, Set(extras.walletsSpentOnTopUp ?? []))
        store.refill(\.notOwnDigits, Set(extras.notOwnDigits ?? []))
        store.refill(\.personAliases, extras.personAliases ?? [:])
        store.keepDeletedAlerts(store.deletedAlerts.merging(extras.deletedAlerts ?? [:]) { max($0, $1) })

        var planner = PlannerState()
        planner.incomes = list("income", Income.self) { MonthRoll.income($0, passed: $1) }
        planner.emis = list("emi", EMI.self) { MonthRoll.emi($0, passed: $1) }
        planner.savings = list("savings", SavingsEntry.self) { MonthRoll.saving($0, passed: $1) }
        store.refill(\.aiKept, list("kept", KeptAnswer.self).map(\.message))
        if single("plan") != nil { singleton("plan", PlanDoc(planner)).apply(to: &planner) }
        // Its own record, so an older app that rewrites the plan never drops it.
        if single("picture") != nil { planner.picture = singleton("picture", PictureAnswers()) }
        store.planner = planner

        // Groups.
        var groups: [String: FinGroup] = [:]
        var expenses: [GroupExpense] = []
        var settlements: [Settlement] = []
        var notJoinedIn: [String: Set<String>] = [:]
        var upiSources: [String: [String: UPISource]] = [:]
        memberIDs = [:]
        // Who each account is here, so the same friend is one person in every group: whoever this iPhone already has
        // for them, else the contact they were added as (one of yours first), else the account itself.
        var contactFor: [String: String] = [:]
        for person in people.values.sorted(by: { $0.id < $1.id }) where person.id != "me" {
            if let user = person.accountID, contactFor[user] == nil { contactFor[user] = person.id }
        }
        let settled = Set(contactFor.keys)
        for member in groupRows.flatMap({ $0.changes["members"] as? [JSON] ?? [] }) {
            guard let user = member["userId"] as? String, !settled.contains(user),
                  let contact = (member["extra"] as? JSON)?["personId"] as? String, contact != "me" else { continue }
            let rank = { (id: String) -> (Int, String) in (people[id] == nil ? 1 : 0, id) }
            if let now = contactFor[user], rank(now) <= rank(contact) { continue }
            contactFor[user] = contact
        }
        for (summary, changes) in groupRows {
            guard let row = changes["group"] as? JSON, let groupID = row["id"] as? String, (row["deleted"] as? Bool) != true else { continue }
            let myMemberID = summary["myMemberId"] as? String
            let shared = SharedPeople(members: changes["members"] as? [JSON] ?? [], myMemberID: myMemberID, myUserID: api.userID,
                                      kittyID: store.kittyID(groupID), known: contactFor)
            memberIDs[groupID] = shared.memberFor
            var current: [String] = []
            for member in shared.rows {
                guard let memberID = member["id"] as? String, let personID = shared.personFor[memberID] else { continue }
                let role = member["role"] as? String ?? "member"
                // Kept by an older version, which knew them by their row in this group.
                if personID != memberID { people[memberID] = nil }
                if role == "kitty" {
                    people[personID] = Person(id: personID, name: "Kitty", initials: "₹", upi: "", isGuest: true)
                } else if people[personID] == nil {
                    let extra = (member["extra"]).flatMap { try? Wire.decode(MemberExtra.self, from: $0) } ?? MemberExtra()
                    let name = member["name"] as? String ?? "Someone"
                    people[personID] = Person(id: personID, name: name, initials: extra.initials ?? Self.initials(name),
                                              upi: member["upi"] as? String ?? "", gender: extra.gender ?? .unspecified,
                                              isGuest: role == "guest")
                }
                if let user = member["userId"] as? String, personID != "me", role != "kitty" {
                    people[personID]?.accountID = user
                    people[personID]?.isGuest = false
                    // Someone with the app goes by their own name, not the one they were added by ("Arnavv").
                    if let own = member["name"] as? String, !own.isEmpty, own != "Someone", people[personID]?.name != own {
                        people[personID]?.name = own
                        people[personID]?.initials = Self.initials(own)
                    }
                }
                if member["leftAt"] is NSNull, role != "guest", role != "kitty" {
                    current.append(personID)
                    // Nobody has joined as this place. It stays so until this group's own link is used, whatever
                    // other group the same person has joined.
                    if personID != "me", !(member["userId"] is String) { notJoinedIn[groupID, default: []].insert(personID) }
                }
            }
            upiSources[groupID] = Self.upiSources(shared.rows, personFor: shared.personFor, me: api.userID)
            let extra = shared.groupExtra(row)
            let ordered = extra.memberOrder.filter(current.contains) + current.filter { !extra.memberOrder.contains($0) }
            let members = ["me"] + ordered.filter { $0 != "me" }
            groups[groupID] = FinGroup(
                id: groupID, name: row["name"] as? String ?? "Group", colorIndex: row["colorIndex"] as? Int ?? 0, members: members,
                tripMode: row["tripMode"] as? Bool ?? false, simplifyDebts: row["simplifyDebts"] as? Bool ?? true, meta: extra.meta,
                budget: (row["budget"] as? NSNumber).map { Paise.rupees($0) },
                defaultSplit: (row["defaultSplit"] as? String).flatMap(SplitDefault.init(rawValue:)) ?? .equal,
                countInSpending: row["countInSpending"] as? Bool ?? true, hasKitty: row["hasKitty"] as? Bool ?? false,
                presence: extra.presence, defaultValues: extra.defaults)
            // Only the owner deletes a group; anyone else leaves it (GE14).
            let myRow = shared.memberFor["me"].flatMap { id in shared.rows.first { $0["id"] as? String == id } }
            if let role = myRow?["role"] as? String, role != "owner" { groups[groupID]?.leaveOnly = true }

            for e in changes["expenses"] as? [JSON] ?? [] where (e["deleted"] as? Bool) != true {
                guard let id = e["id"] as? String else { continue }
                expenses.append(shared.expense(e, id: id, groupID: groupID))
            }
            for s in changes["settlements"] as? [JSON] ?? [] where (s["deleted"] as? Bool) != true {
                guard let id = s["id"] as? String, let from = s["fromMember"] as? String, let to = s["toMember"] as? String else { continue }
                let extra = (s["extra"]).flatMap { try? Wire.decode(SettlementExtra.self, from: MonthStamp.age($0, savedIn: monthOf(s["createdAt"]))) }
                    ?? SettlementExtra()
                settlements.append(Settlement(id: id, groupID: groupID, from: shared.personFor[from] ?? from, to: shared.personFor[to] ?? to,
                                              amount: Paise.rupees(s["amount"]), day: extra.day, monthsAgo: extra.monthsAgo,
                                              kind: extra.kind, note: s["note"] as? String ?? "", bankConfirmed: extra.bankConfirmed))
            }
        }
        // Everyone else you've been in a group with, even one that's gone: for the People list and new groups.
        for known in peopleCache {
            guard let user = known["userId"] as? String, let name = known["name"] as? String else { continue }
            let id = contactFor[user] ?? user
            if people[id] == nil { people[id] = Person(id: id, name: name, initials: Self.initials(name), upi: "") }
            people[id]?.accountID = user
        }
        store.refill(\.people, people)
        store.refill(\.groups, groups)
        store.refill(\.notJoinedIn, notJoinedIn)
        addedBy = Self.addedBy(in: groupSummaries)
        store.refill(\.upiSources, upiSources)
        store.refill(\.groupOrder, extras.groupOrder.filter { groups[$0] != nil } + groups.keys.filter { !extras.groupOrder.contains($0) }.sorted())
        store.refill(\.groupExpenses, expenses.sorted { ($0.monthsAgo, -$0.day) < ($1.monthsAgo, -$1.day) })
        store.refill(\.settlements, settlements)
        // Expenses someone deleted: a repeating expense's copy among them means "not this month", so it isn't
        // added again (`runGroupRepeats`).
        var deletedExpenses: Set<String> = []
        for (_, changes) in groupRows {
            for e in changes["expenses"] as? [JSON] ?? [] where (e["deleted"] as? Bool) == true {
                if let id = e["id"] as? String { deletedExpenses.insert(id) }
            }
        }
        store.deletedGroupExpenseIDs = deletedExpenses
        if store.selectedGroupID.map({ groups[$0] == nil }) ?? true { store.selectedGroupID = store.groupOrder.first }

        // What the server has now is exactly what was just loaded.
        recordVersions = recordCache.compactMapValues { $0["version"] as? Int }
        expenseVersions = [:]
        for cache in groupCache.values {
            for (id, row) in cache.expenses { if let version = row["version"] as? Int { expenseVersions[id] = version } }
        }
        sentRecords = personalRecords().mapValues { Wire.fingerprint($0.data) }
        // A twin left out above is still on the server: the next save deletes it there. So is a one-off bill that's over.
        for id in twins { sentRecords["txn/\(id)"] = Data() }
        // Held back: never sent, so the offline copy keeps them with the changes still to go.
        for t in held { sentRecords["txn/\(t.id)"] = Data() }
        for id in endedBills { sentRecords["bill/\(id)"] = Data() }
        sentMe = Wire.fingerprint(meDoc())
        sentGroups = groupWires().mapValues(Self.fingerprints)
        loaded = true
        if !twins.isEmpty || !endedBills.isEmpty, !fromCopy { scheduleSave() }
        if fromCopy {
            // What hadn't gone up before the app closed still has to: mark it unsent.
            for key in pendingOverlay.keys { sentRecords[key] = Data() }
            // The same for groups: `sentGroups` is the server's copy, so putting the changes back leaves them unsent.
            applyPendingGroups()
        } else {
            // A group deleted while it had changes not sent from here, and brought back since: they go up now (GE14).
            restoreHeldGroups()
            // In the background: a full pull of thousands of rows would hold up the screen as JSON (SV10).
            keepOfflineCopy(wait: false)
            // Loaded from the server as this account: nobody else's copy stays on this iPhone. (The app's own
            // engine only: tests run several accounts side by side.)
            if ownStore == nil, let userID = api.userID { OfflineCache.clear(keeping: userID, wait: false) }
        }
        // SV4: drafts kept on this iPhone from last time.
        if let drafts = savedDrafts {
            if store.groupDrafts.isEmpty { store.groupDrafts = drafts }
            savedDrafts = nil
        }
        // SV3: photos still waiting to go up, which only this iPhone has.
        restoreReceipts(fromServer: !fromCopy)
        if !fromCopy { sayGone(gone, shown: shownBefore) }
        if store.chat.isEmpty { store.resetChat() }  // a reload keeps the conversation
        // Not on the copy: another phone may have logged this month's already.
        if !fromCopy {
            store.runRecurring(quiet: true)
            // Group expenses that repeat monthly: this month's copy, on its day (R4).
            store.runGroupRepeats()
            // Your share of every expense you're in, whoever added or changed it, and none for one that's gone (GE1, GE2).
            store.followGroupShares(gone: deletedExpenses)
            // Envelopes whose leftover goes to savings: last month's counts as saved this month.
            store.settleEnvelopeLeftover()
        }
        return fromCopy
    }

    // MARK: - Offline copy

    /// Writes the server's copy as last pulled, plus the personal changes it hasn't got yet. True once it's on disk.
    /// The pulled records and groups are written only when they changed since they were last written (SV10).
    /// `wait: false` writes in the background (after a save); otherwise it's on disk when this returns.
    @discardableResult
    func keepOfflineCopy(wait: Bool = true) -> Bool {
        guard loaded, let userID = api.userID, meCache != nil else { return false }
        var pending: JSON = [:]
        // The save just before worked every record out; reuse that unless anything has changed since.
        let snapshot = recordSnapshot.flatMap { $0.revision == storeRevision ? $0 : nil }
        recordSnapshot = nil
        let current = snapshot?.records ?? personalRecords()
        for (key, record) in current where !unreadable.contains(key)
            && sentRecords[key] != (snapshot?.prints[key] ?? Wire.fingerprint(record.data)) {
            pending[key] = ["entity": record.entity, "id": record.id, "op": "upsert", "data": record.data]
        }
        for key in sentRecords.keys where current[key] == nil {
            let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
            if parts.count == 2 { pending[key] = ["entity": parts[0], "id": parts[1], "op": "delete"] }
        }
        var parts: [String: JSON] = [:]
        if OfflineCache.takeFailure() { writtenParts = nil }
        let written = writtenParts?.userID == userID ? writtenParts : nil
        if written?.records != recordsRevision {
            parts["records"] = ["records": recordCache, "cursor": recordCursor, "fullPullAt": fullPullAt?.timeIntervalSince1970 ?? 0]
        }
        if written?.groups != groupsRevision {
            var groups: JSON = [:]
            for (id, cache) in groupCache {
                groups[id] = ["group": cache.group ?? NSNull(), "members": cache.members, "expenses": cache.expenses,
                              "settlements": cache.settlements, "cursor": cache.cursor]
            }
            parts["groups"] = ["groups": groups]
        }
        // Photos stay out of the copy (they have files of their own until uploaded, `ReceiptFiles`).
        let drafts: [GroupDraft] = store.groupDrafts.map { draft in
            var draft = draft
            draft.expense.receipt = nil
            return draft
        }
        let main: JSON = [
            "me": meCache ?? [:], "groupSummaries": groupSummaries, "people": peopleCache, "pending": pending,
            "pendingGroups": unsentGroups(), "heldGroups": heldGroups, "drafts": Wire.object(drafts),
        ]
        let ok = OfflineCache.write(main, parts: parts, userID: userID, wait: wait)
        // A part that didn't get to disk is written again next time.
        if ok { writtenParts = (userID, recordsRevision, groupsRevision) } else { writtenParts = nil }
        keepReceiptFiles()
        return ok
    }

    /// Every group that differs from what the server has, as this iPhone has it now: the group, its expenses and
    /// settle-ups, and the people in them. A group deleted here is kept as that.
    private func unsentGroups() -> JSON {
        var out: JSON = [:]
        let prints = groupWires().mapValues(Self.fingerprints)
        for (id, mark) in prints where sentGroups[id] != mark {
            guard let group = store.groups[id] else { continue }
            let expenses = store.groupExpenses.filter { $0.groupID == id }
            let settlements = store.settlements.filter { $0.groupID == id }
            var ids = Set(group.members)
            for e in expenses { ids.formUnion(e.paidAmounts.keys); ids.formUnion(e.splits.keys) }
            for s in settlements { ids.insert(s.from); ids.insert(s.to) }
            ids.remove("me")
            let people: [Person] = ids.sorted().compactMap { store.people[$0] }
            let notJoined: [String] = Array(store.notJoinedIn[id] ?? []).sorted()
            let row: JSON = ["group": Wire.object(group), "expenses": Wire.object(expenses), "settlements": Wire.object(settlements),
                             "people": Wire.object(people), "notJoined": notJoined, "anchor": DayCalendar.anchor]
            out[id] = row
        }
        let gone: JSON = ["deleted": true]
        for id in sentGroups.keys where prints[id] == nil { out[id] = gone }
        return out
    }

    /// Puts back the group changes that hadn't gone up when the app last closed, over the server's copy the
    /// store was just filled from. The next save sends them, as it would have.
    private func applyPendingGroups() {
        guard !pendingGroups.isEmpty else { return }
        var groups = store.groups
        var order = store.groupOrder
        var expenses = store.groupExpenses
        var settlements = store.settlements
        var people = store.people
        var notJoined = store.notJoinedIn
        for (id, saved) in pendingGroups {
            if (saved["deleted"] as? Bool) == true {
                groups[id] = nil
                order.removeAll { $0 == id }
                expenses.removeAll { $0.groupID == id }
                settlements.removeAll { $0.groupID == id }
                continue
            }
            let none: [JSON] = []
            guard let groupJSON = saved["group"], let group = try? Wire.decode(FinGroup.self, from: groupJSON),
                  let savedExpenses = try? Wire.decode([GroupExpense].self, from: saved["expenses"] ?? none),
                  let savedSettlements = try? Wire.decode([Settlement].self, from: saved["settlements"] ?? none) else {
                Log.sync.error("Couldn't read the unsent changes of group \(id, privacy: .public)")
                continue
            }
            // Months that began since it was written: everything in it is that much further back.
            let passed: Int = max(0, DayCalendar.anchor - (saved["anchor"] as? Int ?? DayCalendar.anchor))
            groups[id] = group
            if !order.contains(id) { order.append(id) }
            expenses.removeAll { $0.groupID == id }
            expenses.append(contentsOf: savedExpenses.map { (expense: GroupExpense) -> GroupExpense in
                var expense = expense
                expense.monthsAgo += passed
                return expense
            })
            settlements.removeAll { $0.groupID == id }
            settlements.append(contentsOf: savedSettlements.map { (settlement: Settlement) -> Settlement in
                var settlement = settlement
                settlement.monthsAgo += passed
                return settlement
            })
            let savedPeople: [Person] = (try? Wire.decode([Person].self, from: saved["people"] ?? none)) ?? []
            for person in savedPeople where person.id != "me" { people[person.id] = person }
            if let names = saved["notJoined"] as? [String] { notJoined[id] = names.isEmpty ? nil : Set(names) }
        }
        store.refill(\.people, people)
        store.refill(\.groups, groups)
        store.refill(\.notJoinedIn, notJoined)
        store.refill(\.groupOrder, order)
        store.refill(\.groupExpenses, expenses.sorted { ($0.monthsAgo, -$0.day) < ($1.monthsAgo, -$1.day) })
        store.refill(\.settlements, settlements)
        if store.selectedGroupID.map({ groups[$0] == nil }) ?? true { store.selectedGroupID = store.groupOrder.first }
        Log.sync.info("Put back unsent changes in \(self.pendingGroups.count, privacy: .public) groups")
    }

    private func restoreOfflineCopy(_ saved: JSON) {
        savedDrafts = (saved["drafts"]).flatMap { try? Wire.decode([GroupDraft].self, from: $0) }
        meCache = saved["me"] as? JSON
        recordCache = saved["records"] as? [String: JSON] ?? [:]
        recordCursor = saved["cursor"] as? Int ?? 0
        groupSummaries = saved["groupSummaries"] as? [JSON] ?? []
        peopleCache = saved["people"] as? [JSON] ?? []
        pendingOverlay = saved["pending"] as? [String: JSON] ?? [:]
        pendingGroups = saved["pendingGroups"] as? [String: JSON] ?? [:]
        heldGroups = saved["heldGroups"] as? [String: JSON] ?? heldGroups
        let pulled = saved["fullPullAt"] as? Double ?? 0
        fullPullAt = pulled > 0 ? Date(timeIntervalSince1970: pulled) : nil
        groupCache = [:]
        for (id, value) in saved["groups"] as? [String: JSON] ?? [:] {
            groupCache[id] = GroupCache(group: value["group"] as? JSON, members: value["members"] as? [String: JSON] ?? [:],
                                        expenses: value["expenses"] as? [String: JSON] ?? [:],
                                        settlements: value["settlements"] as? [String: JSON] ?? [:], cursor: value["cursor"] as? Int ?? 0)
        }
    }

    /// Sends the changes left over from the last time the app was open offline. The server keeps the latest
    /// of each; one it turns down is dropped (the reload that follows shows the server's copy).
    private func pushPending() async throws {
        let changes = pendingOverlay.filter { key, change in !Self.tooBig(change["data"]) && refused[key] == nil }.map(\.value)
        for start in stride(from: 0, to: changes.count, by: 500) {
            do {
                try await api.send("POST", "/v1/sync/push", ["changes": Array(changes[start..<min(start + 500, changes.count)])])
            } catch where Self.turnedDown(error) {
                Log.sync.notice("Offline changes turned down: \(Self.summary(error), privacy: .public)")
            }
        }
        if !changes.isEmpty { Log.sync.info("Sent \(changes.count, privacy: .public) changes made offline") }
        pendingOverlay = [:]
    }

    /// How many expenses and settle-ups one page of a group's changes holds.
    static let groupPage = 500

    /// Every group's changes since its cursor, a page at a time (GE12). A group whose reply says `more` is asked again
    /// from the cursor it returned, until none does; a server without pages answers once, with everything. `ask`
    /// sends one request for these cursors; `each` takes each group's page as it comes.
    static func pagedGroupChanges(_ since: [String: Int], ask: ([String: Int]) async throws -> [String: JSON],
                                  each: (String, JSON) -> Void) async throws {
        var cursors = since
        for _ in 0..<1_000 where !cursors.isEmpty {
            let replies = try await ask(cursors)
            var next: [String: Int] = [:]
            for (id, reply) in replies.sorted(by: { $0.key < $1.key }) {
                each(id, reply)
                // Another page only while the cursor moves on: a reply that doesn't can't loop.
                if reply["more"] as? Bool == true, let cursor = reply["cursor"] as? Int, cursor > cursors[id] ?? 0 {
                    next[id] = cursor
                }
            }
            cursors = next
        }
    }

    private static func changes(_ cache: GroupCache) -> JSON {
        ["group": cache.group ?? NSNull(), "members": Array(cache.members.values),
         "expenses": Array(cache.expenses.values), "settlements": Array(cache.settlements.values)]
    }

    /// Every personal record the server has, asking only for what changed since the last pull.
    private func pullRecords() async throws -> [JSON] {
        if UserDefaults.standard.bool(forKey: Self.pullEverythingKey) || fullPullAt.map({ $0.timeIntervalSinceNow < -86_400 }) ?? true {
            recordCache = [:]
            recordCursor = 0
            groupCache = [:]
            fullPullAt = Date()
        }
        var pulled = 0
        while true {
            let page = try await api.send("GET", "/v1/sync/pull?since=\(recordCursor)&limit=1000")
            for change in page["changes"] as? [JSON] ?? [] {
                guard let entity = change["entity"] as? String, let id = change["id"] as? String else { continue }
                recordCache["\(entity)/\(id)"] = change
                pulled += 1
            }
            recordCursor = page["cursor"] as? Int ?? recordCursor
            if (page["hasMore"] as? Bool) != true {
                Log.sync.debug("Pulled \(pulled, privacy: .public) changed records (cursor \(self.recordCursor, privacy: .public))")
                return Array(recordCache.values)
            }
        }
    }

    /// A group as the server has it (the same shape as its /changes reply), asking only for what changed.
    /// Adds a group's changes (the backend's /changes reply) to what's kept of it, and returns the whole group.
    private func mergeGroup(_ id: String, _ reply: JSON) -> JSON {
        var cache = groupCache[id] ?? GroupCache()
        if let group = reply["group"] as? JSON { cache.group = group }
        for row in reply["members"] as? [JSON] ?? [] { if let key = row["id"] as? String { cache.members[key] = row } }
        for row in reply["expenses"] as? [JSON] ?? [] { if let key = row["id"] as? String { cache.expenses[key] = row } }
        for row in reply["settlements"] as? [JSON] ?? [] { if let key = row["id"] as? String { cache.settlements[key] = row } }
        cache.cursor = reply["cursor"] as? Int ?? cache.cursor
        groupCache[id] = cache
        return Self.changes(cache)
    }

    // MARK: - Watch

    /// Re-arms on every change, so it hears each one; saves are debounced.
    private func watch() {
        guard !watching else { return }
        watching = true
        observe()
    }

    private func observe() {
        let store = self.store
        withObservationTracking {
            _ = store.people; _ = store.groups; _ = store.groupOrder; _ = store.groupExpenses; _ = store.settlements
            _ = store.txns; _ = store.bills; _ = store.subscriptions; _ = store.budgets; _ = store.lent; _ = store.goals
            _ = store.rules; _ = store.recurring; _ = store.balances; _ = store.cashAtMonthStart; _ = store.settings
            _ = store.planner; _ = store.accountIncluded; _ = store.accountDigits; _ = store.reminded; _ = store.dismissedRecurring
            _ = store.unloggedShares
            _ = store.walletsSpentOnTopUp; _ = store.notOwnDigits
            _ = store.personAliases
            _ = store.aiKept; _ = store.deletedAlerts
        } onChange: { [weak self] in
            // Right away (this runs just before the change), so a records snapshot taken earlier reads as old.
            MainActor.assumeIsolated { self?.storeRevision &+= 1 }
            Task { @MainActor [weak self] in
                self?.scheduleSave()
                self?.observe()
            }
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            await self?.save()
        }
    }

    // MARK: - Shortcuts and Siri

    /// Shortcuts and Siri run their actions while the app is closed: iOS starts it in the background, with
    /// nothing loaded. Load the account first (from the server, or this iPhone's copy when offline), so the
    /// payment is checked against your rules and earlier payments, and then saved. False when signed out,
    /// or when there's no account to log into (the server can't be reached and there's no copy here).
    /// In the background (an automation started the app) it opens on this iPhone's copy and doesn't wait for
    /// the server: iOS gives an automation about 30 seconds, and one request can take 20. What's logged goes
    /// up with the save that follows, or when the app next opens.
    func ensureLoaded(inBackground: Bool = UIApplication.shared.applicationState == .background) async -> Bool {
        guard api.isSignedIn else { return false }
        // A load under way refills the store: wait for it, so the payment lands in what it loads.
        for _ in 0..<150 where phase == .loading { try? await Task.sleep(for: .milliseconds(100)) }
        if inBackground, !loaded, phase != .loading, await openOnCopy() { return true }
        // Still open from last month: load again first, so this payment counts for (and ticks off) this month.
        if !loaded || DayCalendar.anchor != DayCalendar.index(of: Date()), phase != .loading { await start() }
        return loaded
    }

    /// Fills the store from this iPhone's copy only, for an automation in the background. False when there's
    /// no copy (a new install): then the server has to be asked. The next time the app opens it loads in full.
    private func openOnCopy() async -> Bool {
        let started = ContinuousClock.now
        guard (try? await load(sendFirst: false, copyOnly: true)) == true else { return false }
        Log.sync.info("Opened on this iPhone's copy for an automation in \(Log.ms(since: started), privacy: .public) ms")
        // Not .ready: coming to the front loads from the server (`refresh(ifStale:)`, ContentView).
        phase = .onCopy
        AppLock.shared.followSynced(store.settings.faceID)
        watch()
        return true
    }

    /// Sends what changed now, without the usual pause: iOS may suspend the app as soon as a Shortcut ends.
    /// Waits for a save already running, so this change isn't left for later.
    func saveNow() async {
        saveTask?.cancel()
        while saving { try? await Task.sleep(for: .milliseconds(100)) }
        await save()
    }

    @ObservationIgnored private var loggingQueued = false
    /// What logging each queued capture said, until `Capture.log` picks up its own.
    @ObservationIgnored private var queuedResults: [UUID: String] = [:]

    /// Every capture is written to the queue before anything else (`Capture.log`), and logged from it here,
    /// oldest first: one handed over just now, and any that waited (signed out, onboarding, no account here,
    /// or iOS stopped the app last time before the save). Each leaves the queue once the account holding it is
    /// saved on this iPhone, before the server is asked; failing that, once the server has it.
    func logQueued() async {
        let queue = CaptureQueue.shared
        // Another run is logging: wait for it, then log what came in meanwhile, so nothing handed over now is
        // left for the next run.
        for _ in 0..<300 where loggingQueued { try? await Task.sleep(for: .milliseconds(100)) }
        guard loaded, !loggingQueued else { return }
        loggingQueued = true
        defer { loggingQueued = false }
        // Alerts that arrived while another account was signed in here aren't this one's.
        if let userID = api.userID {
            let others = Set(queue.items.filter { $0.account != nil && $0.account != userID }.map(\.id))
            if !others.isEmpty {
                Log.capture.notice("Dropped \(others.count, privacy: .public) queued captures that were another account's")
                queue.remove(others)
            }
        }
        var tried: Set<UUID> = []
        while loaded {
            let ids = Set(queue.items.map(\.id)).subtracting(tried)
            guard !ids.isEmpty else { return }
            tried.formUnion(ids)
            Log.capture.info("Logging \(ids.count, privacy: .public) queued captures")
            let logged = queue.logWaiting(in: store) { keepOfflineCopy() }
            queuedResults.merge(logged.results) { $1 }
            await saveNow()
            if !logged.removed, !offline, !rejected { queue.remove(ids) }
        }
    }

    /// Bank SMS that waited too long or too many to be kept (`CaptureQueue.Dropped`): said once, with how many and
    /// from which dates, when someone is looking. In the background it waits for the next load in front.
    func sayDropped() {
        guard UIApplication.shared.applicationState == .active, let dropped = CaptureQueue.shared.takeDropped() else { return }
        Log.capture.notice("\(dropped.count, privacy: .public) queued captures were dropped before sign-in")
        store.tell("Some bank SMS weren\u{2019}t logged", dropped.message)
    }

    /// SY8: groups this iPhone was showing that you're no longer in, said once as the load takes them away: taken
    /// out by someone, or deleted. One you left (here, or on another iPhone of yours) says nothing.
    private func sayGone(_ gone: [String: JSON], shown: Set<String>) {
        let lines: [String] = gone.compactMap { id, info -> String? in
            guard shown.contains(id), store.groups[id] == nil, let name = info["name"] as? String else { return nil }
            switch info["reason"] as? String {
            case "removed": return "You were taken out of \(name)."
            case "deleted": return "\(name) was deleted."
            default: return nil
            }
        }.sorted()
        guard !lines.isEmpty else { return }
        Log.sync.notice("No longer in \(lines.count, privacy: .public) groups")
        store.tell(lines.count == 1 ? "No longer in a group" : "No longer in \(lines.count) groups",
                   lines.joined(separator: " ") + " Your own payments from it stay in the Logger.")
    }

    /// SY5: the server keeps your balance in each group. When this iPhone's copy works it out differently (it's
    /// missing a row, or has one too many), it says so and loads that group again in full, once per group while the
    /// app runs.
    private func checkBalances() async {
        var stale: [String] = []
        for summary in groupSummaries {
            guard let id = summary["id"] as? String, let net = summary["myNet"] as? NSNumber, store.groups[id] != nil,
                  !reloadedInFull.contains(id), Paise.rupees(net) != store.myNet(id) else { continue }
            stale.append(id)
        }
        guard !stale.isEmpty else { return }
        Log.sync.notice("\(stale.count, privacy: .public) groups' balances differ from the server's: loading them again in full")
        for id in stale {
            reloadedInFull.insert(id)
            groupCache[id] = nil
        }
        let names = stale.compactMap { store.groups[$0]?.name }.sorted()
        store.showToast(names.count == 1 ? "Your balance in \(names[0]) didn\u{2019}t match, so it\u{2019}s loading again"
                                         : "Your balances in \(names.count) groups didn\u{2019}t match, so they\u{2019}re loading again")
        // Anything changed here a moment ago goes up first, as with any load.
        await start()
    }

    /// SV6: how many changes this iPhone has that your account hasn't (records, your profile, group changes,
    /// photos waiting, and expenses the server turned down), for logging out without a connection.
    func unsentCount() -> Int {
        guard loaded else { return 0 }
        var count = 0
        let current = personalRecords()
        for (key, record) in current where !unreadable.contains(key) && sentRecords[key] != Wire.fingerprint(record.data) { count += 1 }
        count += sentRecords.keys.filter { current[$0] == nil }.count
        if Wire.fingerprint(meDoc()) != sentMe { count += 1 }
        let wires = groupWires()
        for (id, wire) in wires {
            guard let sent = sentGroups[id] else {
                count += 1 + wire.expenses.count + wire.settlements.count
                continue
            }
            if Wire.fingerprint(wire.group) != sent.group { count += 1 }
            for (key, row) in wire.members where sent.members[key] != Wire.fingerprint(row) { count += 1 }
            for (key, row) in wire.expenses where sent.expenses[key] != Wire.fingerprint(row) { count += 1 }
            for (key, row) in wire.settlements where sent.settlements[key] != Wire.fingerprint(row) { count += 1 }
            count += sent.expenses.keys.filter { wire.expenses[$0] == nil }.count
            count += sent.settlements.keys.filter { wire.settlements[$0] == nil }.count
        }
        count += sentGroups.keys.filter { wires[$0] == nil }.count
        count += store.txns.filter { $0.receipt != nil && $0.receiptKey == nil }.count
        count += store.groupExpenses.filter { $0.receipt != nil && $0.receiptKey == nil }.count
        return count + store.groupDrafts.count
    }

    /// The line logging this capture gave, once it's been logged from the queue.
    func takeQueuedResult(_ id: UUID) -> String? {
        queuedResults.removeValue(forKey: id)
    }

    /// Rows that repeat another: the same bank SMS or email logged on two iPhones before either had synced
    /// (one message fingerprint, the same amount, a day apart at most). Returns the ids to drop. Every phone
    /// keeps the same one: one already split with a group, then one you've sorted, then the lower id. A row
    /// split with a group is never dropped. Screenshots (and old Apple Pay rows) are left alone: they come
    /// from one phone only, and the same coffee twice reads the same.
    nonisolated static func twins(in txns: [Txn]) -> Set<String> {
        var byMessage: [String: [Txn]] = [:]
        for t in txns where t.source.contains("SMS") || t.source.contains("Email") {
            guard let hash = t.rawHash ?? t.rawText.map(Txn.alertHash) else { continue }
            byMessage[hash, default: []].append(t)
        }
        var dropped: Set<String> = []
        for rows in byMessage.values where rows.count > 1 {
            let rank = { (t: Txn) -> (Int, Int, String) in (t.groupExpenseID == nil ? 1 : 0, t.waitingForReview ? 1 : 0, t.id) }
            let ranked = rows.sorted { rank($0) < rank($1) }
            var kept: [Txn] = []
            for row in ranked {
                let twin = kept.contains { $0.monthsAgo == row.monthsAgo && abs($0.day - row.day) <= 1 && $0.total == row.total && $0.kind == row.kind }
                if twin, row.groupExpenseID == nil, row.settlementID == nil { dropped.insert(row.id) } else { kept.append(row) }
            }
        }
        return dropped
    }

    /// Sends everything that changed since the last save. One at a time; a change mid-save queues another.
    func save() async {
        guard loaded, phase != .signedOut else { return }
        if saving { saveAgain = true; return }
        saving = true
        // The last try didn't reach the server: this one may wait on it for a long time, so what changed goes
        // to this iPhone's copy first.
        // So does a group made here that the server hasn't got yet (an import, say), so iOS stopping the app while it's on
        // its way doesn't lose it (SW1).
        if offline || lostConnection || store.groups.keys.contains(where: { sentGroups[$0] == nil }) { keepOfflineCopy() }
        offline = false
        rejected = false
        failedStatus = nil
        failedRequestID = nil
        let started = ContinuousClock.now
        var failures = 0
        failures += await saveMe()
        failures += await saveRecords()
        failures += await saveGroups()
        // SV3: photos last. On a slow network a photo can take a minute; the records and groups don't wait for it.
        // A key it gets goes up with the next save (the store changed), and the photo's file stays until then.
        failures += await uploadReceipts()
        releaseReceiptFiles()
        saving = false
        // In the background: with thousands of rows, turning the copy into JSON would hold up the screen (SV10).
        keepOfflineCopy(wait: false)
        if failures > 0 || rejected {
            Log.sync.notice("Saved with \(failures, privacy: .public) failures in \(Log.ms(since: started), privacy: .public) ms (offline: \(self.offline, privacy: .public), turned down: \(self.rejected, privacy: .public))")
        } else {
            Log.sync.debug("Saved in \(Log.ms(since: started), privacy: .public) ms")
        }
        // A server fault or a malformed write is worth a crash report, once until a save goes through.
        if let status = failedStatus {
            if !reportedSave { Diagnostics.report(area: "sync", phase: "save", status: status, requestID: failedRequestID) }
            reportedSave = true
        } else if failures == 0 {
            reportedSave = false
        }
        if failures > 0, !warned {
            warned = true
            store.showToast("Couldn't save some changes. They'll go with the next one.")
        } else if failures == 0 {
            warned = false
        }
        if saveAgain {
            saveAgain = false
            await save()
        } else if UIApplication.shared.applicationState == .background {
            // An automation: no reload now (it would wait on the server). Opening the app reloads.
        } else if rejected || mergedFromElsewhere, !offline {
            // Put back the server's copy of what it turned down, or show what a merge took from another phone.
            mergedFromElsewhere = false
            await start(sendFirst: false)
        } else if failures == 0, DayCalendar.anchor != DayCalendar.index(of: Date()) {
            // A new month began since the load: reload so this month's payments count from it.
            await start()
        } else if offline {
            // The same, with no server to reload from.
            await rollOnCopy()
        }
    }

    /// The HTTP status of a failed write this save that's worth a report (`Diagnostics.worthReporting`).
    @ObservationIgnored private var failedStatus: Int?
    @ObservationIgnored private var failedRequestID: String?
    @ObservationIgnored private var reportedSave = false

    /// Whether the store holds anything the server hasn't got yet.
    private func hasUnsentChanges() -> Bool {
        let readable = { (key: String) in !self.unreadable.contains(key) && !self.heldBack(key) }
        let records = personalRecords().filter { readable($0.key) }.mapValues { Wire.fingerprint($0.data) }
        return records != sentRecords.filter { readable($0.key) }
            || Wire.fingerprint(meDoc()) != sentMe
            || groupWires().mapValues(Self.fingerprints) != sentGroups
    }

    /// A record that stays on this iPhone instead of being sent: a payment too big for the server, or one the server
    /// turned down and that hasn't changed since (`fingerprint`, when known).
    private func heldBack(_ key: String, _ txn: Txn? = nil, fingerprint: Data? = nil) -> Bool {
        if let refusal = refused[key], fingerprint == nil || refusal.fingerprint == fingerprint { return true }
        guard key.hasPrefix("txn/") else { return false }
        return (txn ?? store.txn(String(key.dropFirst(4))))?.tooBigToSave == true
    }

    /// A record's data (in paise) with an amount above what the server takes.
    nonisolated static func tooBig(_ data: Any?) -> Bool {
        guard let row = data as? [String: Any] else { return false }
        let limit = Txn.saveLimit * 100
        return ["total", "share", "amount"].contains { (row[$0] as? Int).map { $0 > limit } ?? false }
    }

    private static func fingerprints(_ wire: GroupWire) -> SentGroup {
        SentGroup(group: Wire.fingerprint(wire.group), members: wire.members.mapValues(Wire.fingerprint),
                  expenses: wire.expenses.mapValues(Wire.fingerprint), settlements: wire.settlements.mapValues(Wire.fingerprint))
    }

    // MARK: - Personal records

    /// Every personal record as the server stores it, keyed "entity/id". Money in paise.
    /// SY1, SY2: laid over the server's copy, so what a newer version saved that this one doesn't know (a field, a
    /// category) is sent back as it was. `known`: the fields this version has for the record.
    private func personalRecords() -> [String: (entity: String, id: String, data: Any)] {
        var out: [String: (entity: String, id: String, data: Any)] = [:]
        func put(_ entity: String, _ id: String, _ object: Any, order: Int? = nil, known: Set<String>) {
            var data = MonthRoll.stamp(MonthStamp.stamp(Paise.toServer(object)), entity: entity)
            if let order, var dict = data as? JSON { dict["_order"] = order; data = dict }
            let key = "\(entity)/\(id)"
            if let server = recordCache[key], (server["deleted"] as? Bool) != true {
                data = Carry.over(data, server: server["data"], known: known, fallbacks: Carry.fallbacks[entity] ?? [:])
            }
            out[key] = (entity, id, data)
        }
        func putAll<T: Encodable & Identifiable>(_ entity: String, _ items: [T]) where T.ID == String {
            guard let first = items.first else { return }
            let known = Carry.fields(entity, first)
            for (index, item) in items.enumerated() { put(entity, item.id, Wire.object(item), order: index, known: known) }
        }
        let txnFields = store.txns.first.map { Carry.fields("txn", $0) } ?? []
        for txn in store.txns {
            var copy = txn
            copy.receipt = nil  // Photos go through /v1/uploads, not the record.
            // The message itself never leaves the phone; its hash is enough to spot it again.
            // A row given its own fingerprint (a second payment with the same words, A13) keeps it.
            copy.rawHash = copy.rawHash ?? copy.rawText.map { hashOf($0) }
            copy.rawText = nil
            put("txn", txn.id, Wire.object(copy), known: txnFields)
        }
        putAll("bill", store.bills)
        putAll("subscription", store.subscriptions)
        putAll("lent", store.lent)
        putAll("goal", store.goals)
        putAll("rule", store.rules)
        putAll("recurring", store.recurring)
        putAll("income", store.planner.incomes)
        putAll("emi", store.planner.emis)
        putAll("savings", store.planner.savings)
        for (index, kept) in store.aiKept.enumerated() {
            put("kept", kept.id.uuidString, Wire.object(KeptAnswer(kept)), order: index, known: Carry.fields("kept", KeptAnswer(kept)))
        }
        for person in store.people.values where person.id != "me" && !person.isGuest {
            put("person", person.id, Wire.object(person), known: Carry.fields("person", person))
        }
        for (category, limit) in store.budgets {
            put("budget", category.rawValue, ["category": category.rawValue, "limit": limit], known: Carry.syncKeys.union(["category", "limit"]))
        }
        let plan = PlanDoc(store.planner)
        put("plan", "me", Wire.object(plan), known: Carry.fields("plan", plan))
        // Holdings, loan details and corrections: the user's own, sent only once there's something in it.
        if !store.planner.picture.isEmpty {
            // Term cover is always sent, null when not answered: the server keeps the saved answer only when an older
            // app (which doesn't know the field) leaves it out.
            var picture = Wire.object(store.planner.picture) as? [String: Any] ?? [:]
            if picture["termCover"] == nil { picture["termCover"] = NSNull() }
            put("picture", "me", picture, known: Carry.fields("picture", store.planner.picture))
        }

        var extras = SettingsExtras()
        extras.setAccounts(store.accountDigits, balances: store.balances, included: store.accountIncluded)
        extras.cashAtMonthStart = store.cashAtMonthStart
        extras.reminded = store.reminded
        extras.dismissedRecurring = store.dismissedRecurring
        extras.unloggedShares = store.unloggedShares.isEmpty ? nil : store.unloggedShares.sorted()
        extras.walletsSpentOnTopUp = store.walletsSpentOnTopUp.isEmpty ? nil : store.walletsSpentOnTopUp.sorted()
        extras.notOwnDigits = store.notOwnDigits.isEmpty ? nil : store.notOwnDigits.sorted()
        extras.personAliases = store.personAliases.isEmpty ? nil : store.personAliases
        extras.groupOrder = store.groupOrder
        extras.deletedAlerts = store.deletedAlerts.isEmpty ? nil : store.deletedAlerts
        // One flat object: the server's push worker reads notifyBills / notifyGroups straight off it.
        var settings = Wire.object(store.settings) as? JSON ?? [:]
        for (key, value) in Wire.object(extras) as? JSON ?? [:] { settings[key] = value }
        put("settings", "me", settings, known: Carry.fields("settings", store.settings, plus: [extras]))
        return out
    }

    private func saveRecords() async -> Int {
        let current = personalRecords()
        var prints: [String: Data] = [:]
        var changes: [(key: String, body: JSON, fingerprint: Data?)] = []
        for (key, record) in current where !unreadable.contains(key) {
            let fingerprint = Wire.fingerprint(record.data)
            prints[key] = fingerprint
            // Held back (too big to save, or turned down as it is): stays on this iPhone until it's changed.
            if heldBack(key, fingerprint: fingerprint) { continue }
            if sentRecords[key] != fingerprint {
                var body: JSON = ["entity": record.entity, "id": record.id, "op": "upsert", "data": record.data]
                if let version = recordVersions[key] { body["baseVersion"] = version }
                changes.append((key, body, fingerprint))
            }
        }
        for key in sentRecords.keys where current[key] == nil {
            let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
            var body: JSON = ["entity": parts[0], "id": parts[1], "op": "delete"]
            if let version = recordVersions[key] { body["baseVersion"] = version }
            changes.append((key, body, nil))
        }
        recordSnapshot = (storeRevision, current, prints)
        guard !changes.isEmpty else { return 0 }
        Log.sync.debug("Pushing \(changes.count, privacy: .public) record changes")
        var failures = 0
        for start in stride(from: 0, to: changes.count, by: 500) {
            failures += await push(Array(changes[start..<min(start + 500, changes.count)]))
        }
        return failures
    }

    /// Sends one batch. SV7: one the server turns down whole (too large for it, 413, or one record it won't take)
    /// goes again in two halves, and so on down, rather than one record at a time: a few requests, not hundreds.
    private func push(_ batch: [(key: String, body: JSON, fingerprint: Data?)]) async -> Int {
        do {
            let reply = try await write("POST", "/v1/sync/push", ["changes": batch.map(\.body)])
            return await pushed(batch, reply)
        } catch where Self.turnedDown(error) && batch.count > 1 {
            Log.sync.notice("A push of \(batch.count, privacy: .public) was turned down (\(Self.summary(error), privacy: .public)): halving it")
            let half = batch.count / 2
            let first = await push(Array(batch[..<half]))
            return await first + push(Array(batch[half...]))
        } catch {
            return fail(batch.count == 1 ? "record \(batch[0].key)" : "push", error)
        }
    }

    /// What a push did: the new version of each record it applied, and the ones changed meanwhile on
    /// another phone. Those keep the other phone's copy: the save ends with a reload that shows it.
    /// The settings and the plan are merged field by field instead (`RecordMerge`) and sent again. Returns the
    /// failures sending a merge again.
    private func pushed(_ batch: [(key: String, body: JSON, fingerprint: Data?)], _ reply: JSON) async -> Int {
        var conflicted: Set<String> = []
        var failures = 0
        // Records the server skipped as not valid (it applies the rest): held back here, saying why.
        var turnedDown: Set<String> = []
        for row in reply["rejected"] as? [JSON] ?? [] {
            guard let entity = row["entity"] as? String, let id = row["id"] as? String else { continue }
            let key = "\(entity)/\(id)"
            turnedDown.insert(key)
            let reason = row["reason"] as? String ?? "not valid"
            let fingerprint = batch.first { $0.key == key }?.fingerprint
            let new = refused[key] == nil
            refused[key] = (fingerprint, reason)
            Log.sync.notice("Server turned down \(key, privacy: .public): \(reason, privacy: .public)")
            if new { store.heldBack(entity: entity, id: id, reason: reason) }
        }
        for row in reply["applied"] as? [JSON] ?? [] {
            if let entity = row["entity"] as? String, let id = row["id"] as? String, let version = row["version"] as? Int {
                recordVersions["\(entity)/\(id)"] = version
            }
        }
        for row in reply["conflicts"] as? [JSON] ?? [] {
            guard let entity = row["entity"] as? String, let id = row["id"] as? String else { continue }
            let key = "\(entity)/\(id)"
            if let change = batch.first(where: { $0.key == key }) {
                switch await mergeAndSend(change, server: row["server"] as? JSON ?? [:]) {
                case .sent: continue
                case .failed: failures += 1
                case .notMergeable: break
                }
            }
            conflicted.insert(key)
        }
        for change in batch where !conflicted.contains(change.key) && !turnedDown.contains(change.key) {
            sentRecords[change.key] = change.fingerprint
            pendingOverlay[change.key] = nil
            refused[change.key] = nil
        }
        if !conflicted.isEmpty {
            Log.sync.notice("\(conflicted.count, privacy: .public) changed on another device: \(conflicted.sorted().joined(separator: ", "), privacy: .public)")
            if !rejected { store.showToast("Changed on another device, so you're seeing the latest.") }
            rejected = true
        }
        return failures
    }

    private enum MergeOutcome { case sent, failed, notMergeable }

    /// O3: the settings or the plan changed here and on another phone. Both changes are kept, field by field
    /// (`RecordMerge`), and sent on the server's latest version. This phone's copy then reloads to show the
    /// other phone's part; until then its own copy reads as sent, so the next save doesn't send it whole.
    private func mergeAndSend(_ change: (key: String, body: JSON, fingerprint: Data?), server: JSON) async -> MergeOutcome {
        guard RecordMerge.mergeable.contains(change.key), (change.body["op"] as? String) == "upsert",
              server["deleted"] as? Bool != true, let theirs = server["data"] as? JSON, let version = server["version"] as? Int,
              let mine = change.body["data"] else { return .notMergeable }
        let base = recordCache[change.key]?["data"]
        guard let merged = RecordMerge.merge(base: base, mine: mine, theirs: theirs) else { return .notMergeable }
        var body = change.body
        body["data"] = merged
        body["baseVersion"] = version
        do {
            let reply = try await write("POST", "/v1/sync/push", ["changes": [body]])
            guard let applied = (reply["applied"] as? [JSON])?.first(where: { "\($0["entity"] ?? "")/\($0["id"] ?? "")" == change.key }),
                  let newVersion = applied["version"] as? Int else { return .notMergeable }
            recordVersions[change.key] = newVersion
            var cached = recordCache[change.key] ?? ["entity": body["entity"] ?? "", "id": body["id"] ?? ""]
            cached["data"] = merged
            recordCache[change.key] = cached
            Log.sync.notice("Merged \(change.key, privacy: .public) with another device's change")
            // Reload after this save, quietly, for the other phone's part.
            mergedFromElsewhere = true
            return .sent
        } catch {
            Log.sync.notice("Couldn't send a merged \(change.key, privacy: .public): \(Self.summary(error), privacy: .public)")
            return .failed
        }
    }

    /// A write that keeps its Idempotency-Key until it gets through (or is turned down), so a retry after a
    /// dropped connection replays the first answer instead of applying it twice.
    @discardableResult
    private func write(_ method: String, _ path: String, _ body: Any? = nil) async throws -> JSON {
        let digest = SHA256.hash(data: Wire.fingerprint(body ?? NSNull())).map { String(format: "%02x", $0) }.joined()
        let what = "\(method) \(path) \(digest)"
        let key = pendingKeys[what] ?? UUID().uuidString
        pendingKeys[what] = key
        do {
            let reply = try await api.send(method, path, body, idempotencyKey: key)
            pendingKeys[what] = nil
            return reply
        } catch {
            if Self.turnedDown(error) { pendingKeys[what] = nil }
            throw error
        }
    }

    // MARK: - Receipts

    /// Photos by key: uploaded from here, or fetched to be shown. For this session only.
    @ObservationIgnored private var receiptCache: [String: Data] = [:]
    /// Alert fingerprints by message, so each is worked out once rather than on every save.
    @ObservationIgnored private var alertHashes: [String: String] = [:]
    /// Bumped just before anything saved changes (see `observe`), so a snapshot of the records can tell
    /// whether it's still current.
    @ObservationIgnored private var storeRevision = 0
    /// Every record and its fingerprint as the last save worked them out, and the revision they were taken
    /// at. The offline copy written right after the save reuses them, instead of turning every payment,
    /// bill and goal into JSON a second time, unless something changed in between.
    @ObservationIgnored private var recordSnapshot: (revision: Int, records: [String: (entity: String, id: String, data: Any)],
                                                    prints: [String: Data])?

    /// An alert's fingerprint (`Txn.alertHash`), remembered: every save fingerprints every row's message.
    private func hashOf(_ raw: String) -> String {
        if let known = alertHashes[raw] { return known }
        let hash = Txn.alertHash(raw)
        alertHashes[raw] = hash
        return hash
    }
    /// Payments and expenses whose photo the server turned down: not tried again this session.
    @ObservationIgnored private var receiptsRefused: Set<String> = []

    /// Uploads receipt photos the server hasn't got and puts their keys on the payment or expense, so the
    /// photo follows it to your other phones and to the group. One that doesn't get through goes again
    /// with the next save; one the server turns down is said once and left on this phone.
    private func uploadReceipts() async -> Int {
        var failures = 0
        for txn in store.txns where txn.receiptKey == nil && !receiptsRefused.contains(txn.id) {
            guard let photo = txn.receipt else { continue }
            do {
                let key = try await upload(photo)
                store.updateTxn(txn.id) { if $0.receipt == photo { $0.receiptKey = key } }
            } catch {
                failures += receiptFailed(txn.id, error)
            }
        }
        for expense in store.groupExpenses where expense.receiptKey == nil && !receiptsRefused.contains(expense.id) {
            guard let photo = expense.receipt else { continue }
            do {
                let key = try await upload(photo)
                if let i = store.groupExpenses.firstIndex(where: { $0.id == expense.id }), store.groupExpenses[i].receipt == photo {
                    store.groupExpenses[i].receiptKey = key
                }
            } catch {
                failures += receiptFailed(expense.id, error)
            }
        }
        return failures
    }

    /// SV3: the photos waiting to go up, each kept in a file until the key its upload gave is saved with the record.
    /// Ids already in a file (with the photo's size), so a photo is written once.
    @ObservationIgnored private var receiptFilesKept: [String: Int]?

    private func keepReceiptFiles() {
        var kept = receiptFilesKept ?? Dictionary(uniqueKeysWithValues: ReceiptFiles.ids.map { ($0, -1) })
        func keep(_ id: String, _ photo: Data?) {
            guard let photo, kept[id] != photo.count else { return }
            if ReceiptFiles.keep(photo, for: id) { kept[id] = photo.count }
        }
        for txn in store.txns where txn.receiptKey == nil { keep(txn.id, txn.receipt) }
        for expense in store.groupExpenses where expense.receiptKey == nil { keep(expense.id, expense.receipt) }
        for draft in store.groupDrafts where draft.expense.receiptKey == nil { keep(draft.id, draft.expense.receipt) }
        receiptFilesKept = kept
    }

    /// Lets go of the files whose key the server now has with the record (or whose payment or expense is gone).
    private func releaseReceiptFiles() {
        guard var kept = receiptFilesKept, !kept.isEmpty else { return }
        let records = recordSnapshot.flatMap { $0.revision == storeRevision ? $0 : nil }
        for id in Array(kept.keys) {
            if store.groupDrafts.contains(where: { $0.id == id }) { continue }
            let saved: Bool
            if store.txn(id) != nil {
                let key = "txn/\(id)"
                let row = records?.records[key]?.data as? JSON
                saved = row?["receiptKey"] is String && records?.prints[key] != nil && sentRecords[key] == records?.prints[key]
            } else if let expense = store.groupExpenses.first(where: { $0.id == id }) {
                let row = lastWires[expense.groupID]?.expenses[id]
                saved = row?["receiptKey"] is String && row.map(Wire.fingerprint) == sentGroups[expense.groupID]?.expenses[id]
            } else {
                saved = true  // deleted
            }
            guard saved else { continue }
            ReceiptFiles.remove(id)
            kept[id] = nil
        }
        receiptFilesKept = kept
    }

    /// After a load, which fills the store from the server (photos aren't in it): puts back the photos still waiting
    /// to go up. One whose key the server already has is let go.
    private func restoreReceipts(fromServer: Bool) {
        let waiting = Set(ReceiptFiles.ids)
        guard !waiting.isEmpty else { return }
        for i in store.txns.indices where waiting.contains(store.txns[i].id) && store.txns[i].receipt == nil {
            if store.txns[i].receiptKey == nil { store.txns[i].receipt = ReceiptFiles.read(store.txns[i].id) }
            else if fromServer { ReceiptFiles.remove(store.txns[i].id) }
        }
        for i in store.groupExpenses.indices where waiting.contains(store.groupExpenses[i].id) && store.groupExpenses[i].receipt == nil {
            if store.groupExpenses[i].receiptKey == nil { store.groupExpenses[i].receipt = ReceiptFiles.read(store.groupExpenses[i].id) }
            else if fromServer { ReceiptFiles.remove(store.groupExpenses[i].id) }
        }
        for i in store.groupDrafts.indices where waiting.contains(store.groupDrafts[i].id) && store.groupDrafts[i].expense.receipt == nil {
            store.groupDrafts[i].expense.receipt = ReceiptFiles.read(store.groupDrafts[i].id)
        }
        receiptFilesKept = nil
    }

    private func receiptFailed(_ id: String, _ error: Error) -> Int {
        Log.sync.error("Receipt for \(id, privacy: .public) failed: \(Self.summary(error), privacy: .public)")
        guard Self.turnedDown(error) else {
            offline = true
            return 1
        }
        receiptsRefused.insert(id)
        store.showToast("Couldn't upload a receipt photo: \(Self.describe(error))")
        return 0
    }

    /// Asks the server for a one-time link, then puts the photo there. Returns its key.
    private func upload(_ photo: Data) async throws -> String {
        let (file, type) = Self.receiptFile(photo)
        let reply = try await api.send("POST", "/v1/uploads", ["contentType": type, "size": file.count])
        guard let key = reply["key"] as? String, let link = reply["uploadUrl"] as? String, let url = URL(string: link) else {
            throw APIError(status: 0, code: "bad_upload", message: "Couldn't upload the receipt photo")
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.httpMethod = reply["method"] as? String ?? "PUT"
        for (name, value) in reply["headers"] as? [String: String] ?? ["Content-Type": type] {
            request.setValue(value, forHTTPHeaderField: name)
        }
        let (_, response) = try await URLSession.shared.upload(for: request, from: file)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            // The storage didn't take it: a passing failure, so it goes again with the next save.
            throw APIError(status: 503, code: "upload_failed", message: "Couldn't upload the receipt photo (\(status))")
        }
        receiptCache[key] = file
        return key
    }

    /// A receipt photo from your account, to show it. Nil when it can't be fetched right now.
    func receipt(_ key: String) async -> Data? {
        if let cached = receiptCache[key] { return cached }
        guard let query = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        do {
            let reply = try await api.send("GET", "/v1/uploads/url?key=\(query)")
            guard let link = reply["url"] as? String, let url = URL(string: link) else { return nil }
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0) else { return nil }
            receiptCache[key] = data
            return data
        } catch {
            return nil
        }
    }

    /// The photo as a file the server takes (JPEG, PNG, HEIC or PDF, up to 10 MB): as it is when it fits,
    /// else a JPEG at most 2,400 points on its long side.
    private static func receiptFile(_ photo: Data) -> (Data, String) {
        let limit = 10 * 1024 * 1024
        let head = [UInt8](photo.prefix(12))
        let brand = head.count >= 12 ? String(decoding: head[4..<12], as: UTF8.self) : ""
        let type: String?
        if head.starts(with: [0xFF, 0xD8]) { type = "image/jpeg" }
        else if head.starts(with: [0x89, 0x50, 0x4E, 0x47]) { type = "image/png" }
        else if head.starts(with: [0x25, 0x50, 0x44, 0x46]) { type = "application/pdf" }
        else if ["ftypheic", "ftypheix", "ftyphevc", "ftypmif1"].contains(brand) { type = "image/heic" }
        else { type = nil }
        if let type, photo.count <= limit { return (photo, type) }
        guard let image = UIImage(data: photo) else { return (photo, type ?? "image/jpeg") }
        let side: CGFloat = max(image.size.width, image.size.height)
        let scale: CGFloat = min(1, 2400 / max(side, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let jpeg = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.75) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return (jpeg, "image/jpeg")
    }

    // MARK: - You

    /// Your UPI IDs after a load: the settings record's list when it holds the one the server has, else the
    /// server's (changed on another iPhone, or by an older version that keeps one).
    nonisolated static func upiList(saved: String, server: String?) -> String {
        guard let server, !server.isEmpty else { return "" }
        return Ledger.upiIDs(saved).contains(server.lowercased()) ? saved : server
    }

    private func meDoc() -> JSON {
        let s = store.settings
        return ["name": s.name, "upi": s.upi, "gender": s.gender.rawValue, "birthYear": s.birthYear ?? NSNull()]
    }

    private func saveMe() async -> Int {
        let doc = meDoc()
        let fingerprint = Wire.fingerprint(doc)
        guard fingerprint != sentMe else { return 0 }
        let s = store.settings
        var body: JSON = ["gender": s.gender.rawValue, "birthYear": s.birthYear ?? NSNull()]
        if !s.name.trimmingCharacters(in: .whitespaces).isEmpty { body["name"] = s.name }
        // The server keeps one UPI ID: the first of yours, the one friends pay.
        let upi = s.mainUPI
        if upi.isEmpty { body["upi"] = NSNull() } else if upi.range(of: #"^[\w.\-]{2,}@[a-zA-Z][a-zA-Z0-9.\-]{1,}$"#, options: .regularExpression) != nil {
            body["upi"] = upi
        }
        do {
            try await write("PATCH", "/v1/me", body)
            sentMe = fingerprint
            return 0
        } catch {
            Log.sync.error("Profile save failed: \(Self.summary(error), privacy: .public)")
            if let error = error as? APIError, Diagnostics.worthReporting(status: error.status) { failedStatus = error.status; failedRequestID = error.requestID }
            return 1
        }
    }

    // MARK: - Groups

    /// A group as the server stores it. People are app ids here; member row ids are filled in when sending.
    private struct GroupWire {
        var group: JSON
        var members: [String: JSON]
        var expenses: [String: JSON]
        var settlements: [String: JSON]
    }

    private func groupWires() -> [String: GroupWire] {
        var out: [String: GroupWire] = [:]
        // SY1: the extra details a newer version wrote that this one doesn't know are sent back as they were.
        let groupFields = Carry.fields("groupExtra", GroupExtra())
        let expenseFields = Carry.fields("expenseExtra", ExpenseExtra())
        let settlementFields = Carry.fields("settlementExtra", SettlementExtra())
        for (groupID, group) in store.groups {
            let expenses = store.groupExpenses.filter { $0.groupID == groupID }
            let settlements = store.settlements.filter { $0.groupID == groupID }
            let cache = groupCache[groupID]

            var extra = GroupExtra()
            extra.meta = group.meta
            extra.presence = group.presence
            extra.memberOrder = group.members
            if let defaults = group.defaultValues, !defaults.isEmpty { extra.defaults = defaults }
            let groupRow: JSON = [
                "name": group.name, "colorIndex": group.colorIndex, "tripMode": group.tripMode, "simplifyDebts": group.simplifyDebts,
                "defaultSplit": group.defaultSplit.rawValue, "countInSpending": group.countInSpending, "hasKitty": group.hasKitty,
                "budget": group.budget.map { Paise.from(rupees: $0) } ?? NSNull(),
                "extra": Carry.over(Wire.object(extra), server: (cache?.group?["extra"]), known: groupFields),
            ]

            // Everyone with money in the group needs a member row: members, guests, the kitty, people who left.
            var people = Set(group.members)
            for e in expenses { people.formUnion(e.paidAmounts.keys); people.formUnion(e.splits.keys) }
            for s in settlements { people.insert(s.from); people.insert(s.to) }
            if group.hasKitty { people.insert(store.kittyID(groupID)) }
            people.remove("me")
            var members: [String: JSON] = [:]
            for personID in people {
                let person = store.people[personID]
                let isKitty = store.isKitty(personID)
                // A name the server takes: no hidden characters, a letter or a number, 60 at most (GP11).
                let name = AppStore.memberName(person?.name ?? (isKitty ? "Kitty" : "Someone")) ?? "Someone"
                var row: JSON = [
                    "name": name,
                    "role": isKitty ? "kitty" : (person?.isGuest == true ? "guest" : "member"),
                    "extra": Wire.object(MemberExtra(personId: personID, initials: person?.initials, gender: person?.gender)),
                ]
                // Only a UPI ID the server would take: one it turns down would hold up the whole group.
                if let upi = person?.mainUPI, !upi.isEmpty, AppStore.looksLikeUPI(upi) { row["upi"] = upi }
                // Someone you already share a group with, added here from People, is in straight away. A place
                // nobody has joined as never carries an account: it's joined from this group's own invite link.
                if let account = person?.accountID, store.hasJoined(personID, in: groupID) { row["userId"] = account }
                members[personID] = row
            }

            var expenseRows: [String: JSON] = [:]
            for e in expenses {
                var extra = ExpenseExtra()
                // With one payer, the payer row says it (and says it right on versions before `who`).
                extra.paidBy = e.payments.isEmpty ? nil : e.paidBy
                extra.payments = e.payments.map { var p = $0; p.amount = Paise.from(rupees: p.amount); return p }
                extra.extras = Paise.from(rupees: e.extras)
                extra.discount = Paise.from(rupees: e.discount)
                extra.currency = e.currency
                extra.foreignAmount = e.foreignAmount
                extra.reimbursed = e.reimbursed
                extra.refunded = Paise.from(rupees: e.refunded)
                extra.repeatMonthly = e.repeatMonthly
                extra.repeatOf = e.repeatOf
                extra.repeatHeld = e.repeatHeld
                let items = (Wire.object(e.items) as? [JSON] ?? []).map { item -> JSON in
                    var item = item
                    item["price"] = Paise.from(rupees: (item["price"] as? Int) ?? 0)
                    return item
                }
                let server = cache?.expenses[e.id]
                // SY2: a category a newer version saved, read here as Other, goes back as it was unless it was changed.
                let category = Carry.original(e.category.rawValue, server: server?["category"], Carry.category) ?? e.category.rawValue
                expenseRows[e.id] = [
                    "title": String(e.title.prefix(120)), "amount": Paise.from(rupees: e.amount), "category": category,
                    "spentOn": DayCalendar.date(day: e.day, monthsAgo: e.monthsAgo), "method": e.method ?? NSNull(), "note": e.note,
                    "items": items, "extra": Carry.over(Wire.object(extra), server: server?["extra"], known: expenseFields),
                    "receiptKey": e.receiptKey ?? NSNull(),
                    "payers": e.paidAmounts.sorted { $0.key < $1.key }.map { ["person": $0.key, "amount": Paise.from(rupees: $0.value)] },
                    "splits": e.splits.sorted { $0.key < $1.key }.filter { $0.value > 0 }
                        .map { ["person": $0.key, "amount": Paise.from(rupees: $0.value)] },
                ]
            }

            var settlementRows: [String: JSON] = [:]
            for s in settlements {
                let extra = SettlementExtra(kind: s.kind, day: s.day, monthsAgo: s.monthsAgo, bankConfirmed: s.bankConfirmed)
                settlementRows[s.id] = [
                    "from": s.from, "to": s.to, "amount": Paise.from(rupees: s.amount), "note": s.note,
                    "extra": Carry.over(MonthStamp.stamp(Wire.object(extra)), server: cache?.settlements[s.id]?["extra"], known: settlementFields,
                                        fallbacks: ["kind": Carry.settlementKind]),
                ]
            }
            out[groupID] = GroupWire(group: groupRow, members: members, expenses: expenseRows, settlements: settlementRows)
        }
        return out
    }

    /// A new group's expenses and settle-ups as the server takes them with its create (SW1), people by their member ids.
    /// One naming someone without an id is left for the row-by-row sends after it.
    private static func history(_ wire: GroupWire, members ids: [String: String]) -> (expenses: [JSON], settlements: [JSON]) {
        var expenses: [JSON] = []
        for (id, row) in wire.expenses.sorted(by: { $0.key < $1.key }) {
            guard var body = SharedPeople.outgoing(row, members: ids) else { continue }
            body["id"] = id
            expenses.append(body)
        }
        var settlements: [JSON] = []
        for (id, row) in wire.settlements.sorted(by: { $0.key < $1.key }) {
            guard let from = row["from"] as? String, let to = row["to"] as? String, let fromMember = ids[from], let toMember = ids[to] else { continue }
            var body = row
            body["from"] = nil
            body["to"] = nil
            body["id"] = id
            body["fromMember"] = fromMember
            body["toMember"] = toMember
            settlements.append(body)
        }
        return (expenses, settlements)
    }

    /// The member ids a new group was last sent with, until the server has it: a retry after a lost reply is then the
    /// same request.
    @ObservationIgnored private var unsentMemberIDs: [String: [String: String]] = [:]

    private func saveGroups() async -> Int {
        var failures = 0
        let wires = groupWires()
        groupGone = false
        lastWires = wires
        groupLoop: for (groupID, wire) in wires.sorted(by: { $0.key < $1.key }) {
            var sent: SentGroup
            if let existing = sentGroups[groupID] {
                sent = existing
                let fingerprint = Wire.fingerprint(wire.group)
                if fingerprint != sent.group {
                    switch await saveSettings(groupID, wire.group) {
                    case .sent: sent.group = fingerprint
                    case .failed(let error): failures += fail("group \(groupID)", error)
                    }
                }
                if groupGone {
                    holdGone(groupID, wire, sent)
                    continue groupLoop
                }
            } else {
                // A new group, made with everyone already in it.
                let mine = memberIDs[groupID]?["me"] ?? unsentMemberIDs[groupID]?["me"] ?? UUID().uuidString.lowercased()
                var ids: [String: String] = ["me": mine]
                var body = wire.group
                body["id"] = groupID
                body["myMemberId"] = mine
                body["myExtra"] = Wire.object(MemberExtra(creator: true))
                body["members"] = wire.members.map { personID, row -> JSON in
                    var row = row
                    let id = memberIDs[groupID]?[personID] ?? unsentMemberIDs[groupID]?[personID] ?? UUID().uuidString.lowercased()
                    ids[personID] = id
                    row["id"] = id
                    return row
                }
                body = SharedPeople.outgoing(group: body, members: ids)
                // Kept before sending, so a retry sends the same people (and the same request) after a lost reply.
                unsentMemberIDs[groupID] = ids
                // A group made with history in it (a Splitwise import, SW1) takes it in the same request, so a few hundred
                // rows on mobile data go in whole or not at all, instead of one request each.
                let history = Self.history(wire, members: ids)
                if !history.expenses.isEmpty || !history.settlements.isEmpty {
                    body["expenses"] = history.expenses
                    body["settlements"] = history.settlements
                }
                do {
                    let reply: JSON
                    do {
                        reply = try await write("POST", "/v1/groups", body)
                    } catch where Self.turnedDown(error) && body["expenses"] != nil {
                        // One row in it was turned down (or the server is older): the group alone, and the rows one by
                        // one below, so only the bad one is left out and said.
                        Log.sync.notice("New group with its history turned down, sending it row by row: \(Self.summary(error), privacy: .public)")
                        body["expenses"] = nil
                        body["settlements"] = nil
                        reply = try await write("POST", "/v1/groups", body)
                    }
                    // Already made by an earlier copy of this request: the people as the server has them.
                    if let mine = reply["myMemberId"] as? String { ids["me"] = mine }
                    for member in reply["members"] as? [JSON] ?? [] {
                        if let id = member["id"] as? String, let person = (member["extra"] as? JSON)?["personId"] as? String, ids[person] != nil {
                            ids[person] = id
                        }
                    }
                    memberIDs[groupID] = ids
                    unsentMemberIDs[groupID] = nil
                    sent = SentGroup(group: Wire.fingerprint(wire.group), members: wire.members.mapValues(Wire.fingerprint))
                    // What went in with it. A server that doesn't take history says nothing here, and the rows go one by one.
                    let imported = reply["imported"] as? JSON
                    for id in imported?["expenses"] as? [String] ?? [] {
                        guard let row = wire.expenses[id] else { continue }
                        sent.expenses[id] = Wire.fingerprint(row)
                        expenseVersions[id] = 1
                    }
                    for id in imported?["settlements"] as? [String] ?? [] {
                        guard let row = wire.settlements[id] else { continue }
                        sent.settlements[id] = Wire.fingerprint(row)
                    }
                } catch {
                    // SV4: the reload that follows takes the group away; what was typed in it waits as drafts (a group
                    // its owner deleted is held instead, GE14).
                    if Self.turnedDown(error), (error as? APIError)?.code != "group_gone" {
                        for expense in store.groupExpenses where expense.groupID == groupID {
                            store.keepDraft(expense, reason: Self.describe(error), isEdit: false)
                        }
                    }
                    failures += fail("new group \(groupID)", error)
                    if groupGone { holdGone(groupID, wire, SentGroup()) }
                    continue
                }
            }

            // People: add anyone new, update anyone whose details changed.
            for (personID, row) in wire.members.sorted(by: { $0.key < $1.key }) {
                let fingerprint = Wire.fingerprint(row)
                if let memberID = memberIDs[groupID]?[personID] {
                    guard sent.members[personID] != fingerprint else { continue }
                    do {
                        var patch = row
                        // A role is only sent to make a one-off guest a member; the server ignores it otherwise.
                        if (row["role"] as? String) != "member" { patch["role"] = nil }
                        try await write("PATCH", "/v1/groups/\(groupID)/members/\(memberID)", patch)
                    } catch let error as APIError where error.status == 403 {
                        // People with the app edit their own details.
                    } catch {
                        failures += fail("member \(personID)", error)
                        continue
                    }
                    sent.members[personID] = fingerprint
                } else {
                    let memberID = UUID().uuidString.lowercased()
                    var body = row
                    body["id"] = memberID
                    do {
                        let reply = try await write("POST", "/v1/groups/\(groupID)/members", body)
                        // Already in (they opened the link meanwhile): the row they have.
                        memberIDs[groupID, default: [:]][personID] = (reply["member"] as? JSON)?["id"] as? String ?? memberID
                        sent.members[personID] = fingerprint
                    } catch { failures += fail("add member \(personID)", error) }
                }
                if groupGone { break }
            }
            if groupGone {
                holdGone(groupID, wire, sent)
                continue groupLoop
            }

            // Expenses: new, edited, deleted.
            for (id, row) in wire.expenses.sorted(by: { $0.key < $1.key }) {
                let fingerprint = Wire.fingerprint(row)
                guard sent.expenses[id] != fingerprint else { continue }
                guard var body = SharedPeople.outgoing(row, members: memberIDs[groupID] ?? [:]) else { failures += 1; continue }
                do {
                    let reply: JSON
                    if sent.expenses[id] == nil {
                        body["id"] = id
                        reply = try await write("POST", "/v1/groups/\(groupID)/expenses", body)
                    } else {
                        // Someone else may have changed it meanwhile: then it's turned down, and the reload shows theirs.
                        if let version = expenseVersions[id] { body["baseVersion"] = version }
                        reply = try await write("PATCH", "/v1/groups/\(groupID)/expenses/\(id)", body)
                    }
                    if let version = (reply["expense"] as? JSON)?["version"] as? Int { expenseVersions[id] = version }
                    if (reply["expense"] as? JSON)?["deleted"] as? Bool == true {
                        // The server already has this id, deleted: someone removed it (this month's copy of a
                        // repeating expense, say) before this iPhone's add arrived. It stays deleted here too.
                        store.deletedGroupExpenseIDs.insert(id)
                        store.dropGroupExpense(id)
                        continue
                    }
                    sent.expenses[id] = fingerprint
                } catch {
                    // SV4: turned down (someone in it left, the amount): the reload puts back the server's copy, and what
                    // was typed waits as a draft with the reason, never thrown away. A group its owner deleted is held
                    // instead (GE14, below), for 30 days in case it's brought back.
                    if Self.turnedDown(error), (error as? APIError)?.code != "group_gone",
                       let expense = store.groupExpenses.first(where: { $0.id == id }) {
                        store.keepDraft(expense, reason: Self.describe(error), isEdit: sent.expenses[id] != nil)
                    }
                    failures += fail("expense \(id)", error)
                }
                if groupGone {
                    holdGone(groupID, wire, sent)
                    continue groupLoop
                }
            }
            for id in sent.expenses.keys where wire.expenses[id] == nil {
                do {
                    try await write("DELETE", "/v1/groups/\(groupID)/expenses/\(id)")
                    sent.expenses[id] = nil
                } catch { failures += fail("delete expense \(id)", error) }
            }

            // Settle-ups can't be edited, only added and removed; their details (confirmed by bank) can change.
            for (id, row) in wire.settlements.sorted(by: { $0.key < $1.key }) {
                guard let sentPrint = sent.settlements[id], sentPrint != Wire.fingerprint(row), let extra = row["extra"] else { continue }
                do {
                    try await write("PATCH", "/v1/groups/\(groupID)/settlements/\(id)", ["extra": extra])
                    sent.settlements[id] = Wire.fingerprint(row)
                } catch { failures += fail("settle-up details \(id)", error) }
            }
            let members = memberIDs[groupID] ?? [:]
            func settleBody(_ id: String, _ row: JSON) -> JSON? {
                guard let from = row["from"] as? String, let to = row["to"] as? String,
                      let fromMember = members[from], let toMember = members[to] else { return nil }
                var body = row
                body["from"] = nil
                body["to"] = nil
                body["id"] = id
                body["fromMember"] = fromMember
                body["toMember"] = toMember
                return body
            }
            let unsentSettles = Set(wire.settlements.keys.filter { sent.settlements[$0] == nil })
            for (id, row) in wire.settlements.sorted(by: { $0.key < $1.key }) where sent.settlements[id] == nil {
                // "Paid on behalf" is two settle-ups that go up in one request (GE9): the second half goes with the first.
                if let note = row["note"] as? String, note.hasPrefix("pair:"), unsentSettles.contains(String(note.dropFirst(5))) { continue }
                guard var body = settleBody(id, row) else {
                    failures += 1
                    continue
                }
                let half = wire.settlements.first { $0.value["note"] as? String == "pair:\(id)" && unsentSettles.contains($0.key) }
                if let half, let pair = settleBody(half.key, half.value) { body["pair"] = pair }
                do {
                    let reply = try await write("POST", "/v1/groups/\(groupID)/settlements", body)
                    sent.settlements[id] = Wire.fingerprint(row)
                    // A server from before pairs leaves the second half out: then it goes on its own next time.
                    if let half, body["pair"] != nil, reply["pair"] is JSON { sent.settlements[half.key] = Wire.fingerprint(half.value) }
                } catch { failures += fail("settle-up \(id)", error) }
                if groupGone {
                    holdGone(groupID, wire, sent)
                    continue groupLoop
                }
            }
            for id in sent.settlements.keys where wire.settlements[id] == nil {
                do {
                    try await write("DELETE", "/v1/groups/\(groupID)/settlements/\(id)")
                    sent.settlements[id] = nil
                } catch { failures += fail("delete settle-up \(id)", error) }
            }

            // Someone taken out who has been in an expense or a settle-up still needs their row (the money is
            // theirs), so they're still in `wire.members`: the server is told they left all the same.
            let inGroup = Set(store.groups[groupID]?.members ?? [])
            for (personID, row) in wire.members.sorted(by: { $0.key < $1.key })
            where (row["role"] as? String) == "member" && !inGroup.contains(personID) {
                guard let memberID = memberIDs[groupID]?[personID],
                      let onServer = groupCache[groupID]?.members[memberID], onServer["leftAt"] is NSNull else { continue }
                do {
                    try await write("DELETE", "/v1/groups/\(groupID)/members/\(memberID)")
                    groupCache[groupID]?.members[memberID]?["leftAt"] = ISO8601DateFormatter().string(from: Date())
                } catch { failures += fail("remove member \(personID)", error) }
            }

            // People taken out of the group (the app only allows it once they're settled).
            for personID in sent.members.keys where wire.members[personID] == nil {
                if let memberID = memberIDs[groupID]?[personID] {
                    do {
                        try await write("DELETE", "/v1/groups/\(groupID)/members/\(memberID)")
                    } catch {
                        failures += fail("remove member \(personID)", error)
                        continue
                    }
                }
                sent.members[personID] = nil
            }
            sentGroups[groupID] = sent
        }

        // Groups deleted here. Only the owner can delete; anyone else leaves.
        for groupID in sentGroups.keys where wires[groupID] == nil {
            do {
                try await write("DELETE", "/v1/groups/\(groupID)")
            } catch let error as APIError where error.code == "group_gone" {
                // Its owner deleted it already.
            } catch let error as APIError where error.status == 403 {
                do { try await write("POST", "/v1/groups/\(groupID)/leave") } catch let error as APIError where error.code == "group_gone" {
                    // Deleted by its owner meanwhile: nothing left to leave.
                } catch {
                    failures += fail("leave group \(groupID)", error)
                    continue
                }
            } catch {
                failures += fail("delete group \(groupID)", error)
                continue
            }
            sentGroups[groupID] = nil
            memberIDs[groupID] = nil
        }
        return failures
    }

    // MARK: - A group deleted with changes unsent (GE14)

    /// Its owner deleted the group while this iPhone still had changes for it: the expenses and settle-ups the
    /// server hasn't got are kept for 30 days, in case the owner brings it back, and the group goes from here.
    private func holdGone(_ groupID: String, _ wire: GroupWire, _ sent: SentGroup) {
        groupGone = false
        let expenseIDs = Set(wire.expenses.filter { sent.expenses[$0.key] != Wire.fingerprint($0.value) }.keys)
        let settleIDs = Set(wire.settlements.keys.filter { sent.settlements[$0] == nil })
        let expenses = store.groupExpenses.filter { $0.groupID == groupID && expenseIDs.contains($0.id) }
        let settlements = store.settlements.filter { $0.groupID == groupID && settleIDs.contains($0.id) }
        let name = store.groups[groupID]?.name ?? "A group"
        if !expenses.isEmpty || !settlements.isEmpty {
            var ids: Set<String> = []
            for e in expenses { ids.formUnion(e.paidAmounts.keys); ids.formUnion(e.splits.keys) }
            for s in settlements { ids.insert(s.from); ids.insert(s.to) }
            ids.remove("me")
            let people: [Person] = ids.sorted().compactMap { store.people[$0] }
            heldGroups[groupID] = ["name": name, "heldAt": Date().timeIntervalSince1970, "anchor": DayCalendar.anchor,
                                   "expenses": Wire.object(expenses), "settlements": Wire.object(settlements), "people": Wire.object(people)]
            let count = expenses.count + settlements.count
            store.showToast("\(name) was deleted by its owner. Your \(count) unsent change\(count == 1 ? " is" : "s are") kept on this iPhone for 30 days, in case it's brought back.")
        } else {
            store.showToast("\(name) was deleted by its owner")
        }
        sentGroups[groupID] = nil
        memberIDs[groupID] = nil
        store.groups[groupID] = nil
        store.groupOrder.removeAll { $0 == groupID }
        store.groupExpenses.removeAll { $0.groupID == groupID }
        store.settlements.removeAll { $0.groupID == groupID }
        if store.selectedGroupID == groupID { store.selectedGroupID = store.groupOrder.first }
    }

    /// After a load: held changes older than 30 days go; those for a group that's back are put in it, to be sent.
    /// Only what was held is added (expenses replace their own older copy): anything others did since stays.
    private func restoreHeldGroups() {
        let now: Double = Date().timeIntervalSince1970
        heldGroups = heldGroups.filter { now - ($0.value["heldAt"] as? Double ?? 0) < 30 * 86_400 }
        var back: [String] = []
        for (id, held) in heldGroups.sorted(by: { $0.key < $1.key }) where store.groups[id] != nil {
            let none: [JSON] = []
            let passed: Int = max(0, DayCalendar.anchor - (held["anchor"] as? Int ?? DayCalendar.anchor))
            let expenses = (try? Wire.decode([GroupExpense].self, from: held["expenses"] ?? none)) ?? []
            let settlements = (try? Wire.decode([Settlement].self, from: held["settlements"] ?? none)) ?? []
            let people = (try? Wire.decode([Person].self, from: held["people"] ?? none)) ?? []
            for person in people where person.id != "me" && store.people[person.id] == nil { store.people[person.id] = person }
            for var expense in expenses {
                expense.monthsAgo += passed
                if let index = store.groupExpenses.firstIndex(where: { $0.id == expense.id }) {
                    store.groupExpenses[index] = expense
                } else {
                    store.groupExpenses.insert(expense, at: 0)
                }
            }
            for var settlement in settlements where !store.settlements.contains(where: { $0.id == settlement.id }) {
                settlement.monthsAgo += passed
                store.settlements.append(settlement)
            }
            heldGroups[id] = nil
            back.append(store.groups[id]?.name ?? "A group")
        }
        if !back.isEmpty { store.showToast("\(back.joined(separator: ", ")) is back. Your changes in it are being sent.") }
    }

    private enum SettingsOutcome { case sent, failed(Error) }

    /// SY7: a group's settings go with the version this iPhone last saw. Changed meanwhile by someone else, the two
    /// changes are put together key by key (the extra details too: who was there which day, the order, the default
    /// split) against the copy both started from (`RecordMerge`), and sent again on the server's version. The reload
    /// after the save shows the result.
    private func saveSettings(_ groupID: String, _ row: JSON) async -> SettingsOutcome {
        let members = memberIDs[groupID] ?? [:]
        var body = SharedPeople.outgoing(group: row, members: members)
        if let version = groupCache[groupID]?.group?["version"] as? Int { body["baseVersion"] = version }
        do {
            keepSettings(groupID, try await write("PATCH", "/v1/groups/\(groupID)", body))
            return .sent
        } catch let error as APIError where error.status == 409 && error.code == "conflict" {
            guard let server = error.details?["server"] as? JSON, let version = server["version"] as? Int,
                  let merged = RecordMerge.merge(base: groupCache[groupID]?.group.map { localSettings(groupID, $0) },
                                                 mine: row, theirs: localSettings(groupID, server)) as? JSON else { return .failed(error) }
            var again = SharedPeople.outgoing(group: merged, members: members)
            again["baseVersion"] = version
            do {
                keepSettings(groupID, try await write("PATCH", "/v1/groups/\(groupID)", again))
                Log.sync.notice("Merged the settings of group \(groupID, privacy: .public) with someone else's change")
                mergedFromElsewhere = true
                return .sent
            } catch {
                return .failed(error)
            }
        } catch {
            return .failed(error)
        }
    }

    /// The group's row as the server has it after a change to its settings: the copy (and version) the next change
    /// starts from.
    private func keepSettings(_ groupID: String, _ reply: JSON) {
        guard let saved = reply["group"] as? JSON, groupCache[groupID] != nil else { return }
        var row = groupCache[groupID]?.group ?? [:]
        for (key, value) in saved { row[key] = value }
        groupCache[groupID]?.group = row
    }

    /// A group's row from the server in the shape `groupWires` makes, with everyone as they're known here.
    private func localSettings(_ groupID: String, _ row: JSON) -> JSON {
        var known: [String: String] = [:]
        for person in store.people.values.sorted(by: { $0.id < $1.id }) where person.id != "me" {
            if let user = person.accountID, known[user] == nil { known[user] = person.id }
        }
        let shared = SharedPeople(members: Array((groupCache[groupID]?.members ?? [:]).values), myMemberID: memberIDs[groupID]?["me"],
                                  myUserID: api.userID, kittyID: store.kittyID(groupID), known: known)
        var extra = Wire.object(shared.groupExtra(row)) as? JSON ?? [:]
        let fields = Carry.fields("groupExtra", GroupExtra())
        for (key, value) in row["extra"] as? JSON ?? [:] where extra[key] == nil && !fields.contains(key) { extra[key] = value }
        var out: JSON = ["extra": extra, "budget": row["budget"] ?? NSNull()]
        for key in ["name", "colorIndex", "tripMode", "simplifyDebts", "defaultSplit", "countInSpending", "hasKitty"] {
            out[key] = row[key] ?? NSNull()
        }
        return out
    }

    /// Counts a failed write. Lost on the way (offline, server down): it goes again with the next save.
    /// Turned down by the server (a 4xx, say "settle up first"): sending it again won't help, so its
    /// reason is shown and the save ends with a reload that puts back the server's copy.
    private func fail(_ what: String, _ error: Error) -> Int {
        Log.sync.error("\(what, privacy: .public) failed: \(Self.summary(error), privacy: .public)")
        if let error = error as? APIError, Diagnostics.worthReporting(status: error.status) { failedStatus = error.status; failedRequestID = error.requestID }
        // The owner deleted the group: what's unsent is kept (`holdGone`), not shown as a refusal.
        if (error as? APIError)?.code == "group_gone" {
            groupGone = true
            return 0
        }
        guard Self.turnedDown(error) else {
            offline = true
            return 1
        }
        if !rejected { store.showToast(Self.describe(error)) }
        rejected = true
        return 0
    }

    private static func turnedDown(_ error: Error) -> Bool {
        guard let error = error as? APIError else { return false }
        // The first copy of this write is still running on the server: it goes again with the next save.
        if error.code == "still_saving" { return false }
        return (400..<500).contains(error.status) && ![401, 408, 429].contains(error.status)
    }

    // MARK: - Helpers

    static func initials(_ name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first).map { String($0).uppercased() }
        return letters.isEmpty ? "?" : letters.joined()
    }

    /// "+919876543210" → "+91 98765 43210".
    /// Where each member's UPI ID came from (UP5), by person: their own app, this phone, or someone else in the group
    /// by name. Rows from a server without it, or with no UPI ID, say nothing.
    static func upiSources(_ rows: [JSON], personFor: [String: String], me: String?) -> [String: UPISource] {
        var names: [String: String] = [:]
        for row in rows { if let user = row["userId"] as? String { names[user] = row["name"] as? String } }
        var out: [String: UPISource] = [:]
        for row in rows {
            guard let id = row["id"] as? String, let person = personFor[id], let upi = row["upi"] as? String, !upi.isEmpty,
                  let by = row["upiSetBy"] as? String else { continue }
            let who: UPISource.Who = by == row["userId"] as? String ? .themselves : by == me ? .you : .someone(names[by] ?? "someone in the group")
            out[person] = UPISource(upi: upi, who: who, at: (row["upiSetAt"] as? String).flatMap(serverDate))
        }
        return out
    }

    /// A timestamp from the server, like "2026-11-15T09:30:12.345Z".
    static func serverDate(_ text: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    static func displayPhone(_ phone: String?) -> String? {
        guard let phone, phone.hasPrefix("+91"), phone.count == 13 else { return phone }
        let digits = phone.dropFirst(3)
        return "+91 \(digits.prefix(5)) \(digits.suffix(5))"
    }
}
