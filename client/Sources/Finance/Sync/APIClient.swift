import Foundation
import Security
import UIKit

typealias JSON = [String: Any]

/// An error the API sent back. `message` is written to be shown to the user as-is.
struct APIError: LocalizedError {
    var status: Int
    var code: String
    var message: String

    var errorDescription: String? { message }
    var isUnauthorized: Bool { status == 401 }
}

/// Talks to the Finance backend (see backend/README.md). Holds the signed-in session.
@MainActor
final class APIClient {
    static let shared = APIClient()

    /// From the `FinanceAPIURL` Info.plist key: localhost for the simulator, the Mac's LAN IP for a phone.
    let baseURL: URL
    private var session: Session?

    struct Session: Codable {
        var accessToken: String
        var refreshToken: String
        var userID: String
    }

    init() {
        let configured = (Bundle.main.object(forInfoDictionaryKey: "FinanceAPIURL") as? String) ?? ""
        baseURL = URL(string: configured.isEmpty ? "http://localhost:3000" : configured) ?? URL(string: "http://localhost:3000")!
        session = SessionStore.load()
    }

    var isSignedIn: Bool { session != nil }
    var userID: String? { session?.userID }

    // MARK: Requests

    /// Sends a request and returns the JSON body. Signs the request and refreshes an expired session once.
    @discardableResult
    func send(_ method: String, _ path: String, _ body: Any? = nil) async throws -> JSON {
        do {
            return try await perform(method, path, body)
        } catch let error as APIError where error.isUnauthorized && session != nil && !path.hasPrefix("/v1/auth/") {
            try await refresh()
            return try await perform(method, path, body)
        }
    }

    private func perform(_ method: String, _ path: String, _ body: Any?) async throws -> JSON {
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
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let object = (try? JSONSerialization.jsonObject(with: data)) as? JSON ?? [:]
        guard (200..<300).contains(status) else {
            let error = object["error"] as? JSON
            throw APIError(status: status, code: error?["code"] as? String ?? "http_\(status)",
                           message: error?["message"] as? String ?? "Something went wrong (\(status))")
        }
        return object
    }

    // MARK: Session

    /// Phone sign-in. Outside production the backend accepts its `OTP_DEV_CODE` for any number.
    func signIn(phone: String, code: String) async throws {
        try await perform("POST", "/v1/auth/otp/request", ["phone": phone])
        let reply = try await perform("POST", "/v1/auth/otp/verify",
                                      ["phone": phone, "code": code, "deviceName": UIDevice.current.name])
        try begin(reply)
    }

    func signOut() {
        session = nil
        SessionStore.save(nil)
    }

    private func refresh() async throws {
        guard let refreshToken = session?.refreshToken, let userID = session?.userID else { return }
        do {
            let reply = try await perform("POST", "/v1/auth/refresh", ["refreshToken": refreshToken])
            try begin(reply, userID: userID)
        } catch {
            // The refresh token was revoked or expired: start over.
            signOut()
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
    }
}

/// Keeps the session in the Keychain so it survives relaunches.
private enum SessionStore {
    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.invytt.finance",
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
