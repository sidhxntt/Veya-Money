import AuthenticationServices
import Foundation
import Security
import UIKit

/// AC5: someone who signed in with Apple can stop it from iOS Settings ("Stop using Apple ID" for the app). Apple
/// keeps saying so for that person's id, so the app asks each time it opens and signs out once it's been revoked.
@MainActor
enum AppleCredential {
    private static let key = "appleUserID"

    /// Apple's id for the person signed in with Apple on this iPhone; nil when they signed in another way.
    static var userID: String? {
        get { UserDefaults.standard.string(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// What to do with Apple's answer: only a revoked sign-in signs out. "Not found" can mean the iPhone's Apple
    /// Account changed or can't be reached just now, and a sign-out the person didn't ask for costs more than it saves.
    nonisolated static func signsOut(_ state: ASAuthorizationAppleIDProvider.CredentialState) -> Bool {
        state == .revoked
    }

    /// Asks Apple once (on opening and on coming back to the app). Signs out when the sign-in was revoked.
    static func check() async {
        guard let userID, APIClient.shared.isSignedIn else { return }
        let state: ASAuthorizationAppleIDProvider.CredentialState = await withCheckedContinuation { done in
            ASAuthorizationAppleIDProvider().getCredentialState(forUserID: userID) { state, _ in done.resume(returning: state) }
        }
        guard signsOut(state), self.userID == userID else { return }
        Log.auth.notice("Sign in with Apple was revoked for this app: signing out")
        revoked()
    }

    /// iOS says it as it happens, too, while the app is open.
    static func revoked() {
        guard userID != nil, APIClient.shared.isSignedIn else { return }
        AppStore.shared.logOutHere()
        AppStore.shared.showToast("Sign in with Apple was turned off for Veya Money, so you\u{2019}re signed out.")
    }
}

/// AC5 for Google: someone who signed in with Google can remove the app's access in their Google Account. On
/// opening, the app asks Google whether its access still stands, and signs out only when Google says it's gone.
@MainActor
enum GoogleCredential {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "in.veyastudio.veyamoney",
         kSecAttrAccount as String: "google-refresh"]
    }

    /// Google's refresh token from signing in with Google on this iPhone (Keychain, this device only).
    static var refreshToken: String? {
        get {
            var lookup = query
            lookup[kSecReturnData as String] = true
            lookup[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: AnyObject?
            guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        }
        set {
            SecItemDelete(query as CFDictionary)
            guard let newValue, !newValue.isEmpty else { return }
            var item = query
            item[kSecValueData as String] = Data(newValue.utf8)
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    static func check() async {
        guard let token = refreshToken, APIClient.shared.isSignedIn else { return }
        guard await GoogleSignIn.checkGrant(refreshToken: token) == .revoked, refreshToken == token else { return }
        Log.auth.notice("Google access was removed for this app: signing out")
        AppStore.shared.logOutHere()
        AppStore.shared.showToast("Veya Money\u{2019}s access to your Google Account was removed, so you\u{2019}re signed out.")
    }
}

/// DT6: a phone whose date was set wrong by hand puts each payment on the wrong day. After a load, its clock is
/// compared with the server's, and a gap of more than a day is pointed out once per launch.
@MainActor
enum ClockWarning {
    private static var said = false

    static func checkAfterLoad() {
        guard !said, let offset = APIClient.shared.clockOffset, abs(offset) > ClockCheck.tolerance,
              UIApplication.shared.applicationState == .active else { return }
        said = true
        Log.sync.notice("The phone's clock is \(Int(offset / 3600), privacy: .public) h from the server's")
        AppStore.shared.tell("Your iPhone\u{2019}s date looks wrong", message(offset: offset))
    }

    nonisolated static func message(offset: TimeInterval) -> String {
        let days = max(1, Int((abs(offset) / 86_400).rounded()))
        let way = offset > 0 ? "ahead" : "behind"
        return "It\u{2019}s about \(days) day\(days == 1 ? "" : "s") \(way) of the real date, so payments would be logged on the wrong day. "
            + "Turn on Set Automatically in Settings \u{203A} General \u{203A} Date & Time."
    }
}
