import SwiftUI

/// What the backend says about this version of the app (`GET /v1/app/config`, no sign-in needed): whether
/// it's still allowed, where to get a newer one, and which features are switched on. Read at launch and
/// on coming back to the app; until it answers, everything is on.
@MainActor
@Observable
final class AppConfig {
    static let shared = AppConfig()

    /// Older than the server's minimum: the app shows "Update Veya Money" instead of anything else.
    private(set) var updateRequired = false
    private(set) var appStoreURL: URL?
    /// Wren's answers from the server (the phone's own still work when this is off).
    private(set) var wren = true
    /// Making and opening group invites.
    private(set) var invites = true

    /// This build's version, e.g. "1.0".
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    func load() async {
        guard let reply = try? await APIClient.shared.send("GET", "/v1/app/config") else { return }
        let minimum = reply["minimumVersion"] as? String
        updateRequired = minimum.map { Self.isOlder(Self.version, than: $0) } ?? false
        appStoreURL = (reply["appStoreUrl"] as? String).flatMap(URL.init(string:))
        let features = reply["features"] as? JSON ?? [:]
        wren = features["wren"] as? Bool ?? true
        invites = features["invites"] as? Bool ?? true
    }

    /// "1.2" < "1.10" < "2": compared number by number, missing parts count as 0.
    static func isOlder(_ version: String, than minimum: String) -> Bool {
        let a = version.split(separator: ".").map { Int($0) ?? 0 }
        let b = minimum.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x < y }
        }
        return false
    }
}

/// Shown instead of the app when this version is too old to keep working with the backend.
struct UpdateRequiredView: View {
    private var config = AppConfig.shared
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            Till.ground.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                Text("Veya Money").font(Almanac.font(19, .bold)).tracking(-0.57).foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("Time to update")
                    .font(Almanac.font(37, .bold))
                    .tracking(-0.028 * 37)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                Text("This version of Veya Money is too old to keep your money in sync. Update to the latest one to carry on. Everything you've logged is safe.")
                    .font(Almanac.font(16, .medium))
                    .lineSpacing(5)
                    .foregroundStyle(.white.opacity(0.82))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 14)
                if let url = config.appStoreURL {
                    Button { openURL(url) } label: {
                        Text("Update in the App Store")
                            .font(Almanac.font(17, .semibold))
                            .foregroundStyle(Till.ground)
                            .frame(maxWidth: .infinity)
                            .frame(height: 56)
                            .background(Capsule().fill(.white))
                    }
                    .buttonStyle(TillPress(scale: 0.97))
                    .padding(.top, 28)
                } else {
                    Text("Open the App Store and update Veya Money.")
                        .font(Almanac.font(15, .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                        .padding(.top, 20)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .preferredColorScheme(.dark)
    }
}
