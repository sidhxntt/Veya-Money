import SafariServices
import SwiftUI

/// The Terms of Service, Privacy Policy and "Not financial advice", kept on the website (web/src/legal/Legal.tsx)
/// and opened from the sign-in screen and Profile in Safari's in-app view, so there's one copy of the text.
enum LegalPage: String {
    case terms, privacy, disclaimer

    /// https://<APP_LINK_DOMAIN>/legal/terms, /legal/privacy or /legal/disclaimer (the domain comes from project.yml).
    var url: URL? {
        let domain = (Bundle.main.object(forInfoDictionaryKey: "AppLinkDomain") as? String ?? "")
            .trimmingCharacters(in: .whitespaces)
        guard !domain.isEmpty else { return nil }
        return URL(string: "https://\(domain)/legal/\(rawValue)")
    }

    /// Shows the page over whatever is on screen: dark bars, white controls, Safari's own Done button.
    @MainActor func open() {
        guard let url else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard var top = scene?.keyWindow?.rootViewController else { return }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        let safari = SFSafariViewController(url: url)
        safari.preferredBarTintColor = .black
        safari.preferredControlTintColor = .white
        safari.dismissButtonStyle = .done
        safari.overrideUserInterfaceStyle = .dark
        top.present(safari, animated: true)
    }
}
