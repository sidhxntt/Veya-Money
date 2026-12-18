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
    /// The oldest version the server allows, when it sets one ("1.2").
    private(set) var minimum: String?
    /// "Check again" on the update screen is asking the server.
    private(set) var checking = false
    private(set) var appStoreURL: URL?
    /// Wren's answers from the server (the phone's own still work when this is off).
    private(set) var wren = true
    /// Making and opening group invites.
    private(set) var invites = true

    /// This build's version, e.g. "1.0".
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    /// Returns whether the server answered.
    @discardableResult
    func load() async -> Bool {
        guard let reply = try? await APIClient.shared.send("GET", "/v1/app/config") else { return false }
        let minimum = reply["minimumVersion"] as? String
        self.minimum = minimum
        // Kept for the Shortcuts actions, which run without asking the server (OP3).
        UserDefaults.standard.set(minimum, forKey: Self.minimumKey)
        let required = minimum.map { Self.isOlder(Self.version, than: $0) } ?? false
        // Fades between the update screen and the app when it changes.
        if required != updateRequired {
            withAnimation(.easeInOut(duration: 0.4)) { updateRequired = required }
        }
        appStoreURL = (reply["appStoreUrl"] as? String).flatMap(URL.init(string:))
        let features = reply["features"] as? JSON ?? [:]
        wren = features["wren"] as? Bool ?? true
        invites = features["invites"] as? Bool ?? true
        Self.keepGuides(reply["guides"] as? JSON ?? [:])
        // The SMS reader's word lists from the server (null: the app's own), kept for offline (P9).
        AlertWords.keep(reply["parserWords"])
        await Self.followEpoch(reply["dataEpoch"] as? String)
        return true
    }

    static let minimumKey = "appConfig.minimumVersion"
    static let epochKey = "appConfig.dataEpoch"

    /// Below the oldest version the server allows, as it last said (kept on this iPhone): a bank SMS handed over in
    /// the background then waits instead of being logged and sent (OP3).
    static var tooOld: Bool {
        guard let minimum = UserDefaults.standard.string(forKey: minimumKey) else { return false }
        return isOlder(version, than: minimum)
    }

    /// The server's data epoch changes after its database is restored from a backup (OP6): what this iPhone pulled
    /// may hold rows the restore took back, so it drops it and fetches everything again. The first one heard is only
    /// noted.
    static func followEpoch(_ epoch: String?, fetch: @MainActor () async -> Void = { await SyncEngine.shared.fetchEverything() }) async {
        let defaults = UserDefaults.standard
        let known = defaults.string(forKey: epochKey)
        guard let epoch, epoch != known else { return }
        defaults.set(epoch, forKey: epochKey)
        guard known != nil else { return }
        Log.sync.notice("The server's data was restored: fetching everything again")
        await fetch()
    }

    /// "Check again" on the update screen: asks the server, for long enough that the light on the arrow
    /// reads as a check. Returns whether the server answered.
    func checkAgain() async -> Bool {
        guard !checking else { return false }
        checking = true
        defer { checking = false }
        let started = Date()
        let reached = await load()
        let left = 0.9 - Date().timeIntervalSince(started)
        if left > 0 { try? await Task.sleep(for: .seconds(left)) }
        return reached
    }

    /// The server's changes to the Shortcuts setup guides (`SetupGuide.sharedLink`, `shortcutName`, `note`), kept
    /// for offline.
    /// A link of null becomes "": the ready-made shortcut is switched off.
    static func keepGuides(_ guides: JSON) {
        var kept: [String: [String: Any]] = [:]
        for (guide, value) in guides {
            guard let fields = value as? JSON else { continue }
            var entry: [String: Any] = [:]
            if fields.keys.contains("link") { entry["link"] = fields["link"] as? String ?? "" }
            if let newest = fields["maxIOS"] as? Int { entry["maxIOS"] = newest }
            if let note = fields["note"] as? String { entry["note"] = note }
            if let name = fields["name"] as? String { entry["name"] = name }
            kept[guide] = entry
        }
        UserDefaults.standard.set(kept, forKey: SetupGuide.remoteKey)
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

/// Shown instead of the app when this version is too old to keep working with the backend. The lock
/// screen's look: Till's black under the glyph smoke, the name at the top, an up-arrow in the board's dots
/// (it bobs; while checking, a light runs up it), what's needed, then the white pill and "Check again".
struct UpdateRequiredView: View {
    private var config = AppConfig.shared
    @Environment(\.openURL) private var openURL
    /// What the last "Check again" found, under the arrow.
    @State private var note: String?

    var body: some View {
        ZStack(alignment: .top) {
            GlyphSmoke(tone: .white, ink: .white.opacity(0.32), ground: Till.ground, shade: 0) { Color.clear }
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                Text("Veya Money")
                    .font(Almanac.font(19, .bold))
                    .tracking(-0.57)
                    .frame(height: 44)
                    .padding(.top, 6)
                    .accessibilityAddTraits(.isHeader)

                Spacer(minLength: 12)

                VStack(spacing: 16) {
                    UpdateArrowDots(checking: config.checking)
                        .accessibilityHidden(true)
                    Text(note ?? versionLine)
                        .font(Almanac.font(13, .semibold))
                        .opacity(0.6)
                        .multilineTextAlignment(.center)
                        .contentTransition(.opacity)
                }
                .frame(maxWidth: .infinity)

                Spacer(minLength: 12)

                VStack(alignment: .leading, spacing: 0) {
                    Text("Time to update.")
                        .font(Almanac.font(37, .bold))
                        .tracking(-0.028 * 37)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("This version is too old to keep your money in sync. Everything you\u{2019}ve logged is safe.")
                        .font(Almanac.font(16, .medium))
                        .lineSpacing(5)
                        .opacity(0.82)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 14)
                }
                .padding(.horizontal, 4)

                Button {
                    // The server's App Store link, or the App Store app itself until there is one.
                    openURL(config.appStoreURL ?? URL(string: "itms-apps://apps.apple.com")!)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "apple.logo").font(.system(size: 17, weight: .semibold))
                        Text("Update in the App Store")
                    }
                    .font(Almanac.font(17, .semibold))
                    .foregroundStyle(Till.ground)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(Capsule().fill(.white))
                }
                .buttonStyle(TillPress(scale: 0.97))
                .padding(.top, 28)

                Button {
                    Task { @MainActor in
                        let reached = await config.checkAgain()
                        // If the minimum came down, the app opens and this screen goes; otherwise say so.
                        withAnimation(.easeInOut(duration: 0.25)) {
                            note = reached ? "Still needs \(config.minimum ?? "a newer version") \u{00B7} checked just now"
                                           : "Couldn\u{2019}t reach Veya Money. Try again in a moment."
                        }
                    }
                } label: {
                    Text(config.checking ? "Checking\u{2026}" : "Check again")
                        .font(Almanac.font(14, .semibold))
                        .opacity(0.8)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .contentTransition(.opacity)
                }
                .disabled(config.checking)
                .padding(.top, 4)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.bottom, 6)
        }
        .preferredColorScheme(.dark)
        .animation(.easeInOut(duration: 0.25), value: config.checking)
    }

    /// "You have 1.0 · needs 1.2".
    private var versionLine: String {
        "You have \(AppConfig.version)" + (config.minimum.map { " \u{00B7} needs \($0)" } ?? "")
    }
}

/// An up-arrow on the board's dot grid: a dim dot wherever one could be, the arrow lit. It bobs gently;
/// while checking, a light runs up it row by row. Still under Reduce Motion.
private struct UpdateArrowDots: View {
    var checking: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let columns = 13
    private static let rows = 12
    private static let step: CGFloat = 13
    private static let radius: CGFloat = 4.6
    /// The arrow as (column, row): a head six rows tall, then a shaft five dots wide.
    private static let cells: [(Int, Int)] = {
        var out: [(Int, Int)] = []
        for row in 0..<Self.rows {
            for column in 0..<Self.columns where (row < 6 && abs(column - 6) <= row) || (row >= 6 && (4...8).contains(column)) {
                out.append((column, row))
            }
        }
        return out
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let bob = checking || reduceMotion ? 0 : sin(t * 1.6) * 3
            // The lit row, climbing from the bottom of the shaft past the tip.
            let scan: Double? = checking && !reduceMotion
                ? Double(Self.rows) - (t * 14).truncatingRemainder(dividingBy: Double(Self.rows + 2))
                : nil
            Canvas { ctx, size in
                let s = Self.step
                let ox = size.width / 2 - CGFloat(Self.columns - 1) / 2 * s
                let oy = Self.radius + 4
                func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color) {
                    ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(color))
                }
                for row in -1...Self.rows {
                    for column in 0..<Self.columns {
                        dot(ox + CGFloat(column) * s, oy + CGFloat(row) * s, 1.3, .white.opacity(0.07))
                    }
                }
                for (column, row) in Self.cells {
                    let shade = scan.map { abs(Double(row) - $0) < 1.3 ? 1.0 : 0.3 } ?? 1.0
                    dot(ox + CGFloat(column) * s, oy + CGFloat(row) * s + bob, Self.radius, Color(hex: 0xF4F4F2).opacity(shade))
                }
            }
        }
        .frame(width: CGFloat(Self.columns - 1) * Self.step + Self.radius * 2 + 2,
               height: CGFloat(Self.rows + 1) * Self.step + Self.radius * 2 + 8)
    }
}
