import AuthenticationServices
import CryptoKit
import Foundation
import UIKit

/// Sign in with Google, without Google's SDK: Google's own sign-in page in the system sheet (OAuth with
/// PKCE for an iOS client), then its code is swapped for an ID token the backend checks. The token
/// carries a one-time nonce made here, so it can't be replayed.
///
/// Needs the iOS OAuth client id from Google Cloud Console in the `GOOGLE_CLIENT_ID` build setting
/// (project.yml), and the same id in the backend's `GOOGLE_CLIENT_IDS`.
@MainActor
final class GoogleSignIn: NSObject {
    struct Result {
        var idToken: String
        var nonce: String
        /// Google's refresh token for this app, to ask later whether the access still stands (AC5). Kept on this
        /// iPhone only; it never goes to our server.
        var refreshToken: String? = nil
    }

    /// The iOS client id ("1234-abc.apps.googleusercontent.com"), or nil while it isn't set.
    static var clientID: String? {
        let id = (Bundle.main.object(forInfoDictionaryKey: "GoogleClientID") as? String ?? "").trimmingCharacters(in: .whitespaces)
        return id.isEmpty ? nil : id
    }

    private var session: ASWebAuthenticationSession?

    /// Shows Google's sign-in. Throws `CancellationError` if it's closed.
    func run() async throws -> Result {
        guard let clientID = Self.clientID else { throw GoogleSignInError.notSetUp }
        // Google's redirect for an iOS client is its id backwards: com.googleusercontent.apps.1234-abc
        let scheme = clientID.split(separator: ".").reversed().joined(separator: ".")
        let redirect = "\(scheme):/oauth2redirect"
        let verifier = Self.random(48)
        let nonce = Self.random(24)
        let state = Self.random(16)
        var request = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        request.queryItems = [
            .init(name: "client_id", value: clientID),
            .init(name: "redirect_uri", value: redirect),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: "openid email profile"),
            .init(name: "code_challenge", value: Data(SHA256.hash(data: Data(verifier.utf8))).base64URL),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "nonce", value: nonce),
            .init(name: "state", value: state),
            .init(name: "prompt", value: "select_account"),
            .init(name: "access_type", value: "offline"),
        ]

        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            // @Sendable: it only resumes the continuation, so it runs safely whichever queue calls it.
            let session = ASWebAuthenticationSession(url: request.url!, callbackURLScheme: scheme) { @Sendable url, error in
                if let url {
                    continuation.resume(returning: url)
                } else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
                    Log.auth.info("Google sign-in closed")
                    continuation.resume(throwing: CancellationError())
                } else {
                    Log.auth.error("Google sign-in sheet failed (\((error as NSError?)?.code ?? 0, privacy: .public))")
                    continuation.resume(throwing: GoogleSignInError.failed)
                }
            }
            session.presentationContextProvider = self
            self.session = session
            session.start()
        }
        session = nil

        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard items.first(where: { $0.name == "state" })?.value == state,
              let code = items.first(where: { $0.name == "code" })?.value else {
            Log.auth.error("Google sign-in came back without a code, or with the wrong state")
            throw GoogleSignInError.failed
        }

        // The code for an ID token. An iOS client has no secret: the PKCE verifier proves it's us.
        var exchange = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        exchange.httpMethod = "POST"
        exchange.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [
            .init(name: "code", value: code), .init(name: "client_id", value: clientID), .init(name: "redirect_uri", value: redirect),
            .init(name: "grant_type", value: "authorization_code"), .init(name: "code_verifier", value: verifier),
        ]
        exchange.httpBody = form.percentEncodedQuery?.data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: exchange)
        guard let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let idToken = reply["id_token"] as? String else {
            Log.auth.error("Google's token exchange failed (HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0, privacy: .public))")
            throw GoogleSignInError.failed
        }
        return Result(idToken: idToken, nonce: nonce, refreshToken: reply["refresh_token"] as? String)
    }

    /// What Google says about a refresh token (AC5), from its token endpoint.
    enum Grant: Equatable { case granted, revoked, unknown }

    /// Only a definite "invalid_grant" (access removed, the password changed, the token revoked) is `revoked`. A
    /// network error, a server error or anything unclear is `unknown`, and nothing happens.
    nonisolated static func grant(status: Int, body: Data) -> Grant {
        if (200..<300).contains(status) { return .granted }
        let reply = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        if (status == 400 || status == 401), reply?["error"] as? String == "invalid_grant" { return .revoked }
        return .unknown
    }

    /// Asks Google whether this app's access still stands, by renewing the refresh token (what Google's SDK does in
    /// `restorePreviousSignIn`). The new access token is thrown away.
    static func checkGrant(refreshToken: String) async -> Grant {
        guard let clientID else { return .unknown }
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [.init(name: "client_id", value: clientID), .init(name: "grant_type", value: "refresh_token"),
                           .init(name: "refresh_token", value: refreshToken)]
        request.httpBody = form.percentEncodedQuery?.data(using: .utf8)
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return .unknown }
        return grant(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: data)
    }

    private static func random(_ bytes: Int) -> String {
        var data = Data(count: bytes)
        _ = data.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, bytes, $0.baseAddress!) }
        return data.base64URL
    }
}

extension GoogleSignIn: ASWebAuthenticationPresentationContextProviding {
    // The session asks on the main thread. nonisolated + assumeIsolated compiles whether or not the SDK
    // marks this protocol main-actor.
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
        }
    }
}

enum GoogleSignInError: LocalizedError {
    case notSetUp, failed

    var errorDescription: String? {
        switch self {
        case .notSetUp: return "Google sign-in isn\u{2019}t set up in this build yet. Use Apple for now."
        case .failed: return "Google sign-in didn\u{2019}t work. Try again."
        }
    }
}

private extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
