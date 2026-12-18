import AuthenticationServices
import CryptoKit
import Foundation

/// Sign in with Apple. Apple's identity token carries the SHA-256 of a one-time nonce made here; the
/// backend checks it against the raw nonce, so a token can't be replayed from somewhere else.
@MainActor
final class AppleSignIn: NSObject {
    struct Result {
        var identityToken: String
        var authorizationCode: String?
        /// The raw nonce (the request carried its hash).
        var nonce: String
        /// Apple only shares the name the first time someone signs in to the app.
        var name: String?
        /// Apple's id for this person in this app, to ask Apple later whether the sign-in still stands (AC5).
        var user: String = ""
    }

    private var continuation: CheckedContinuation<Result, Error>?
    private var nonce = ""

    /// Shows Apple's sheet. Throws `CancellationError` if it's closed.
    func run() async throws -> Result {
        nonce = Self.randomNonce()
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            controller.performRequests()
        }
    }

    private func finish(_ result: Swift.Result<Result, Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }

    private static func randomNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}

extension AppleSignIn: ASAuthorizationControllerDelegate {
    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let token = credential.identityToken.flatMap({ String(data: $0, encoding: .utf8) }) else {
            Log.auth.error("Apple returned no identity token")
            finish(.failure(AppleSignInError()))
            return
        }
        let name = credential.fullName.map { PersonNameComponentsFormatter().string(from: $0) }
        finish(.success(Result(identityToken: token, authorizationCode: credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) },
                               nonce: nonce, name: name, user: credential.user)))
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        if (error as? ASAuthorizationError)?.code == .canceled {
            Log.auth.info("Sign in with Apple closed")
            finish(.failure(CancellationError()))
        } else {
            let code = (error as NSError).code
            Log.auth.error("Sign in with Apple failed (\((error as NSError).domain, privacy: .public) \(code, privacy: .public))")
            finish(.failure(AppleSignInError()))
        }
    }
}

/// Apple's sheet failed (no Apple Account on the device, or the build isn't set up for it).
struct AppleSignInError: LocalizedError {
    var errorDescription: String? { "Sign in with Apple didn\u{2019}t work. Try again, or use your phone number." }
}
