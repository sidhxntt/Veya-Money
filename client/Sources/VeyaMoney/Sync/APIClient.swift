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

    var errorDescription: String? { message }
    var isUnauthorized: Bool { status == 401 }
}

/// Talks to the Veya Money backend (see server/README.md). Holds the signed-in session.
@MainActor
final class APIClient {
    static let shared = APIClient()

    /// "27.1" (major.minor; the patch says nothing about Shortcuts).
    static let iosVersion: String = {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion)"
    }()

    /// From the `VeyaMoneyAPIURL` Info.plist key: localhost for the simulator, the Mac's LAN IP for a phone.
    let baseURL: URL
    private var session: Session?
    private var refreshing: Task<Void, Error>?

    struct Session: Codable {
        var accessToken: String
        var refreshToken: String
        var userID: String
    }

    init() {
        let configured = (Bundle.main.object(forInfoDictionaryKey: "VeyaMoneyAPIURL") as? String) ?? ""
        baseURL = URL(string: configured.isEmpty ? "http://localhost:3000" : configured) ?? URL(string: "http://localhost:3000")!
        session = SessionStore.load()
    }

    var isSignedIn: Bool { session != nil }
    var userID: String? { session?.userID }

    // MARK: Requests

    /// Sends a request and returns the JSON body. Signs the request and refreshes an expired session once.
    /// A write sent again with the same `idempotencyKey` (after a dropped connection) gets the first
    /// answer back instead of happening twice.
    @discardableResult
    /// `renewing: false` gives up on a 401 instead of renewing the session: for calls from an automation running
    /// in the background, which iOS can suspend halfway through a renewal (see `CaptureLog.flush`).
    func send(_ method: String, _ path: String, _ body: Any? = nil, idempotencyKey: String? = nil,
              renewing: Bool = true) async throws -> JSON {
        let token = session?.accessToken
        do {
            return try await perform(method, path, body, idempotencyKey: idempotencyKey)
        } catch let error as APIError where renewing && error.isUnauthorized && session != nil && !path.hasPrefix("/v1/auth/") {
            Log.auth.info("401 on \(Log.route(path), privacy: .public): refreshing the session")
            try await refresh(replacing: token)
            return try await perform(method, path, body, idempotencyKey: idempotencyKey)
        }
    }

    private func perform(_ method: String, _ path: String, _ body: Any?, idempotencyKey: String? = nil) async throws -> JSON {
        guard let url = URL(string: path, relativeTo: baseURL) else {
            throw APIError(status: 0, code: "bad_url", message: "Couldn't reach the server")
        }
        // Never from or into URLCache: it's personal data, and a cached copy could be stale.
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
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
            throw APIError(status: status, code: code, message: message, requestID: requestID)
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
        // The account id is an opaque UUID: fine to show in Console, and the only thing crash reports know.
        Log.auth.debug("Session for account \(user, privacy: .public)")
        Diagnostics.setUser(user)
    }
}

/// Keeps the session in the Keychain so it survives relaunches.
private enum SessionStore {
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

    static func save(_ session: APIClient.Session?) {
        SecItemDelete(query as CFDictionary)
        guard let session, let data = try? JSONEncoder().encode(session) else { return }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }
}
