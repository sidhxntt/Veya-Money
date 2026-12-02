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
        return Result(idToken: idToken, nonce: nonce)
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
