import Foundation
import Security
import UIKit

typealias JSON = [String: Any]

/// An error the API sent back. `message` is written to be shown to the user as-is.
struct APIError: LocalizedError {
    var status: Int
    var code: String
    var message: String
    /// The request's id (`X-Request-Id`), the same one the backend logs and tags its Sentry events with.
    var requestID: String? = nil
    /// The error's `details`, when the server sent any: what a merge would move (AC6), the server's copy for a
    /// conflict (SY7). Kept as bytes: an error has to be Sendable.
    var detailsData: Data? = nil
    var details: JSON? { detailsData.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? JSON } }

    var errorDescription: String? { message }
    var isUnauthorized: Bool { status == 401 }
}

extension APIError {
    /// With the server's `details` as JSON (kept as bytes, `detailsData`).
    init(status: Int, code: String, message: String, requestID: String? = nil, details: JSON?) {
        self.init(status: status, code: code, message: message, requestID: requestID,
                  detailsData: details.flatMap { try? JSONSerialization.data(withJSONObject: $0) })
    }
}

/// Talks to the Veya Money backend (see server/README.md). Holds the signed-in session.
@MainActor
final class APIClient {
    static let shared: APIClient = {
        // AC2: the Keychain outlives deleting the app. A session found by a fresh install is the last install's.
        SessionStore.forgetAfterReinstall(protectedDataAvailable: UIApplication.shared.isProtectedDataAvailable)
        return APIClient()
    }()

    /// "27.1" (major.minor; the patch says nothing about Shortcuts).
    static let iosVersion: String = {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion)"
    }()

    /// From the `VeyaMoneyAPIURL` Info.plist key: localhost for the simulator, the Mac's LAN IP for a phone.
    let baseURL: URL
    private var session: Session?
    private var refreshing: Task<Void, Error>?
    /// Reads the saved session from the Keychain, and says whether the phone's protected data can be read.
    private let loadSession: () -> Session?
    private let protectedDataAvailable: () -> Bool
    /// Whether the app is running in the background (an automation started it), where it never renews.
    private let inBackground: () -> Bool
    /// The Keychain was read while the phone's data could be read, so "no session" there means signed out.
    private var readWhileUnlocked: Bool

    struct Session: Codable {
        var accessToken: String
        var refreshToken: String
        var userID: String
    }

    init(loadSession: @escaping () -> Session? = SessionStore.load,
         protectedDataAvailable: @escaping () -> Bool = { UIApplication.shared.isProtectedDataAvailable },
         inBackground: @escaping () -> Bool = { UIApplication.shared.applicationState == .background }) {
        let configured = (Bundle.main.object(forInfoDictionaryKey: "VeyaMoneyAPIURL") as? String) ?? ""
        baseURL = URL(string: configured.isEmpty ? "http://localhost:3000" : configured) ?? URL(string: "http://localhost:3000")!
        self.loadSession = loadSession
        self.protectedDataAvailable = protectedDataAvailable
        self.inBackground = inBackground
        readWhileUnlocked = protectedDataAvailable()
        session = loadSession()
    }

    /// An automation that runs after a restart, before the first unlock, starts the app while the Keychain
    /// can't be read: it would look signed out for as long as it stays in memory. Read it again once it can.
    private func reloadIfLocked() {
        guard session == nil, !readWhileUnlocked, protectedDataAvailable() else { return }
        readWhileUnlocked = true
        session = loadSession()
        if session != nil { Log.auth.info("Session read after the first unlock") }
    }

    /// The phone's clock less the server's (from the last reply's `Date` header), in seconds. DT6.
    private(set) var clockOffset: TimeInterval?

    var isSignedIn: Bool {
        reloadIfLocked()
        return session != nil
    }
    var userID: String? {
        reloadIfLocked()
        return session?.userID
    }

    /// The account last signed in on this iPhone, kept after signing out (LP6): a bank SMS that arrives while
    /// signed out waits for that account and is dropped if a different one signs in.
    static let lastAccountKey = "lastAccountID"
    var lastAccountID: String? { userID ?? UserDefaults.standard.string(forKey: Self.lastAccountKey) }

    /// Whether a 401 may renew the session. Never from the background: iOS can suspend the app between the
    /// server issuing new tokens and the app keeping them, and the next renewal then reads as a stolen
    /// token and signs out every device. The change waits for the app to open.
    nonisolated static func mayRenew(asked: Bool, inBackground: Bool) -> Bool { asked && !inBackground }

    // MARK: Requests

    /// Sends a request and returns the JSON body. Signs the request and refreshes an expired session once.
    /// A write sent again with the same `idempotencyKey` (after a dropped connection) gets the first
    /// answer back instead of happening twice.
    @discardableResult
    /// `renewing: false` gives up on a 401 instead of renewing the session: for calls from an automation running
    /// in the background, which iOS can suspend halfway through a renewal (see `CaptureLog.flush`).
    /// `timeout`: how long a quiet connection is waited on (Wren's answers take longer than the rest).
    func send(_ method: String, _ path: String, _ body: Any? = nil, idempotencyKey: String? = nil,
              renewing: Bool = true, timeout: TimeInterval = 20) async throws -> JSON {
        reloadIfLocked()
        let token = session?.accessToken
        do {
            return try await perform(method, path, body, idempotencyKey: idempotencyKey, timeout: timeout)
        } catch let error as APIError where error.isUnauthorized && session != nil && !path.hasPrefix("/v1/auth/") {
            guard Self.mayRenew(asked: renewing, inBackground: inBackground()) else {
                // Not signed out: the session is only due for renewal, which waits for the app to open. Reads as
                // no connection, so the change stays on this iPhone and goes up then.
                Log.auth.info("401 on \(Log.route(path), privacy: .public) in the background: renewing when the app opens")
                throw URLError(.userAuthenticationRequired)
            }
            Log.auth.info("401 on \(Log.route(path), privacy: .public): refreshing the session")
            try await refresh(replacing: token)
            return try await perform(method, path, body, idempotencyKey: idempotencyKey, timeout: timeout)
        }
    }

    private func perform(_ method: String, _ path: String, _ body: Any?, idempotencyKey: String? = nil,
                         timeout: TimeInterval = 20) async throws -> JSON {
        guard let url = URL(string: path, relativeTo: baseURL) else {
            throw APIError(status: 0, code: "bad_url", message: "Couldn't reach the server")
        }
        // Never from or into URLCache: it's personal data, and a cached copy could be stale.
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let token = session?.accessToken {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let idempotencyKey { request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key") }
        // Counted by iOS version, so an iOS update that stops Shortcuts automations shows up in Grafana.
        request.setValue(Self.iosVersion, forHTTPHeaderField: "X-iOS-Version")
        request.setValue(AppConfig.version, forHTTPHeaderField: "X-App-Version")
        // Our own id for the request: the backend keeps it, so a failure can be matched to its log line and
        // Sentry event even when no reply came back.
        let sentID = UUID().uuidString.lowercased()
        request.setValue(sentID, forHTTPHeaderField: "X-Request-Id")
        // Logged by route ("/v1/groups/:id"), never with the body, query or token.
        let route = Log.route(path)
        let started = ContinuousClock.now
        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            let code = (error as? URLError)?.code.rawValue ?? 0
            Log.network.notice("\(method, privacy: .public) \(route, privacy: .public) didn't get through (URLError \(code, privacy: .public)) after \(Log.ms(since: started), privacy: .public) ms, request \(sentID, privacy: .public)")
            throw error
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let requestID = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "X-Request-Id") ?? sentID
        if let server = ClockCheck.serverDate(from: (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Date")) {
            clockOffset = Date().timeIntervalSince(server)
        }
        let object = (try? JSONSerialization.jsonObject(with: data)) as? JSON ?? [:]
        guard (200..<300).contains(status) else {
            let error = object["error"] as? JSON
            let code = error?["code"] as? String ?? "http_\(status)"
            // The server's code ("settle_first") is a fixed word; its message can name people, so it isn't logged.
            if status >= 500 {
                Log.network.error("\(method, privacy: .public) \(route, privacy: .public) → \(status, privacy: .public) \(code, privacy: .public) in \(Log.ms(since: started), privacy: .public) ms, request \(requestID, privacy: .public)")
            } else {
                Log.network.notice("\(method, privacy: .public) \(route, privacy: .public) → \(status, privacy: .public) \(code, privacy: .public) in \(Log.ms(since: started), privacy: .public) ms, request \(requestID, privacy: .public)")
            }
            var message = error?["message"] as? String ?? "Something went wrong (\(status))"
            // A server fault: add the request's reference, so a report can be matched to the backend's logs.
            if status >= 500 {
                message += " (ref \(requestID.prefix(8)))"
            }
            throw APIError(status: status, code: code, message: message, requestID: requestID,
                           detailsData: (error?["details"] as? JSON).flatMap { try? JSONSerialization.data(withJSONObject: $0) })
        }
        Log.network.debug("\(method, privacy: .public) \(route, privacy: .public) → \(status, privacy: .public) in \(Log.ms(since: started), privacy: .public) ms, request \(requestID, privacy: .public)")
        return object
    }

    // MARK: Session

    #if DEBUG
    /// Development only: signs in to the demo account the backend seeds, through `/v1/auth/dev`. The
    /// backend has that route only outside production. Returns whether the account is new.
    func signInToDemo() async throws -> Bool {
        let reply = try await perform("POST", "/v1/auth/dev", ["deviceName": UIDevice.current.name])
        try begin(reply)
        Log.auth.info("Signed in to the demo account (new account: \(reply["isNew"] as? Bool ?? false, privacy: .public))")
        return reply["isNew"] as? Bool ?? false
    }
    #endif

    /// Signs in with what Sign in with Apple returned. Returns whether the account is new.
    func signIn(apple: AppleSignIn.Result) async throws -> Bool {
        var body: JSON = ["identityToken": apple.identityToken, "nonce": apple.nonce, "deviceName": UIDevice.current.name]
        if let code = apple.authorizationCode { body["authorizationCode"] = code }
        if let name = apple.name, !name.isEmpty { body["name"] = name }
        let reply = try await perform("POST", "/v1/auth/apple", body)
        try begin(reply)
        Log.auth.info("Signed in with Apple (new account: \(reply["isNew"] as? Bool ?? false, privacy: .public))")
        return reply["isNew"] as? Bool ?? false
    }

    /// Signs in with what Google returned. Returns whether the account is new.
    func signIn(google: GoogleSignIn.Result) async throws -> Bool {
        let reply = try await perform("POST", "/v1/auth/google",
                                      ["idToken": google.idToken, "nonce": google.nonce, "deviceName": UIDevice.current.name])
        try begin(reply)
        Log.auth.info("Signed in with Google (new account: \(reply["isNew"] as? Bool ?? false, privacy: .public))")
        return reply["isNew"] as? Bool ?? false
    }

    func signOut() {
        if session != nil { Log.auth.info("Signed out on this iPhone") }
        session = nil
        SessionStore.save(nil)
        Diagnostics.setUser(nil)
    }

    /// One refresh at a time. Requests that got a 401 together share it, and one whose token was already
    /// replaced just retries: the server takes a second refresh with the same token for a stolen one and
    /// signs out every device.
    private func refresh(replacing staleToken: String?) async throws {
        if let refreshing { return try await refreshing.value }
        guard session?.accessToken == staleToken else { return }
        let task = Task { try await renew() }
        refreshing = task
        defer { refreshing = nil }
        try await task.value
    }

    private func renew() async throws {
        guard let refreshToken = session?.refreshToken, let userID = session?.userID else { return }
        do {
            let reply = try await perform("POST", "/v1/auth/refresh", ["refreshToken": refreshToken])
            try begin(reply, userID: userID)
            Log.auth.info("Session refreshed")
        } catch let error as APIError where error.isUnauthorized {
            // The refresh token was revoked or expired: start over. A dropped connection keeps the session.
            Log.auth.notice("Refresh turned down (\(error.code, privacy: .public)): signing out")
            signOut()
            throw error
        } catch {
            Log.auth.notice("Refresh didn't get through; keeping the session")
            throw error
        }
    }

    private func begin(_ reply: JSON, userID: String? = nil) throws {
        guard let access = reply["accessToken"] as? String, let refresh = reply["refreshToken"] as? String,
              let user = userID ?? ((reply["user"] as? JSON)?["id"] as? String) else {
            throw APIError(status: 0, code: "bad_session", message: "Couldn't sign in")
        }
        session = Session(accessToken: access, refreshToken: refresh, userID: user)
        SessionStore.save(session)
        UserDefaults.standard.set(user, forKey: Self.lastAccountKey)
        // The account id is an opaque UUID: fine to show in Console, and the only thing crash reports know.
        Log.auth.debug("Session for account \(user, privacy: .public)")
        Diagnostics.setUser(user)
    }
}

/// Keeps the session in the Keychain so it survives relaunches.
enum SessionStore {
    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "in.veyastudio.veyamoney",
            kSecAttrAccount as String: "session",
        ]
    }

    static func load() -> APIClient.Session? {
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(APIClient.Session.self, from: data)
    }

    /// Set once this install has started: UserDefaults go with the app when it's deleted, the Keychain doesn't.
    static let installedKey = "installSeen"

    /// AC2: on the first launch after the app is installed, forgets a session left in the Keychain by an earlier
    /// install, so a reinstalled app asks to sign in. An update from a version before this check has used the app
    /// already (`didOnboard` is set either way), so it stays signed in. Only while the phone's data can be read:
    /// before the first unlock UserDefaults read as empty. True when a session was forgotten.
    @discardableResult
    static func forgetAfterReinstall(protectedDataAvailable: Bool, defaults: UserDefaults = .standard,
                                     forget: () -> Void = { save(nil) }) -> Bool {
        guard protectedDataAvailable, !defaults.bool(forKey: installedKey) else { return false }
        defaults.set(true, forKey: installedKey)
        guard defaults.object(forKey: onboardingDoneKey) == nil else { return false }
        forget()
        Log.auth.info("First launch of this install: any saved session is forgotten")
        return true
    }

    static func save(_ session: APIClient.Session?) {
        SecItemDelete(query as CFDictionary)
        guard let session, let data = try? JSONEncoder().encode(session) else { return }
        var item = query
        item[kSecValueData as String] = data
        // This iPhone only: a session copied to a new phone (Quick Start, a backup) would be one refresh token on
        // two phones, and the second to renew it reads as a stolen token.
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }
}
