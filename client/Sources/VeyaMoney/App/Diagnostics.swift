import Foundation
import Sentry

/// Crash reports with Sentry: crashes, app hangs and a few failures the app reports itself, and nothing
/// else. No tracing or profiling, no session replay, screenshots or view hierarchy, no default PII. The
/// user is the account id only. Breadcrumbs and events are scrubbed before they leave the phone
/// (`scrub(_:)`): no message text, no request bodies or query strings, no extra data.
///
/// Off until the `SENTRY_DSN` build setting (project.yml) is set. Debug and simulator builds stay off
/// unless `SENTRY_DEBUG_ENABLED` is YES too.
enum Diagnostics {
    // MARK: Start

    /// Whether to start Sentry at all. Pure, for the tests.
    static func shouldStart(dsn: String?, isDebug: Bool, isSimulator: Bool, debugEnabled: Bool) -> Bool {
        guard let dsn, !dsn.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        return (!isDebug && !isSimulator) || debugEnabled
    }

    /// Starts Sentry if this build has a DSN. Call first thing at launch. Not main-actor: the filters it
    /// installs run on Sentry's own threads.
    static func start(bundle: Bundle = .main) {
        let dsn = (bundle.object(forInfoDictionaryKey: "SentryDSN") as? String)?.trimmingCharacters(in: .whitespaces)
        let debugEnabled = ["yes", "true", "1"].contains((bundle.object(forInfoDictionaryKey: "SentryDebugEnabled") as? String ?? "").lowercased())
        #if DEBUG
        let isDebug = true
        #else
        let isDebug = false
        #endif
        #if targetEnvironment(simulator)
        let isSimulator = true
        #else
        let isSimulator = false
        #endif
        guard shouldStart(dsn: dsn, isDebug: isDebug, isSimulator: isSimulator, debugEnabled: debugEnabled), let dsn else {
            Log.app.info("Crash reports off (no SENTRY_DSN, or a debug/simulator build)")
            return
        }
        let info = bundle.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "0"
        let build = info["CFBundleVersion"] as? String ?? "0"

        SentrySDK.start { options in
            options.dsn = dsn
            options.releaseName = "\(bundle.bundleIdentifier ?? "in.veyastudio.veyamoney")@\(version)+\(build)"
            options.dist = build
            options.environment = isDebug ? "debug" : "production"

            // Crashes and errors only.
            options.sendDefaultPii = false
            options.tracesSampleRate = 0
            options.enableAutoPerformanceTracing = false
            options.enableNetworkTracking = false
            options.enableFileIOTracing = false
            options.enableCoreDataTracing = false
            options.enableUIViewControllerTracing = false
            options.enableUserInteractionTracing = false
            options.enablePreWarmedAppStartTracing = false
            options.enableAutoSessionTracking = false
            options.enableCaptureFailedRequests = false  // the app reports the failures that matter itself
            options.enableLogs = false
            options.enableMetricKit = false
            options.attachScreenshot = false
            options.attachViewHierarchy = false
            options.reportAccessibilityIdentifier = false
            options.sessionReplay.sessionSampleRate = 0
            options.sessionReplay.onErrorSampleRate = 0
            options.maxBreadcrumbs = 50

            options.beforeBreadcrumb = filter(breadcrumb:)
            options.beforeSend = filter(event:)
        }
        Log.app.info("Crash reports on (\(isDebug ? "debug" : "production", privacy: .public))")
    }

    /// Sentry's `beforeBreadcrumb`: `scrub(_:)` applied to the real breadcrumb.
    private static func filter(breadcrumb crumb: Breadcrumb) -> Breadcrumb? {
        guard let kept = scrub(Crumb(category: crumb.category, type: crumb.type, message: crumb.message, data: crumb.data)) else {
            return nil
        }
        crumb.message = kept.message
        crumb.data = kept.data
        return crumb
    }

    /// Sentry's `beforeSend`: no message, extra, request or server name; device, OS and app contexts only;
    /// the user as an id alone; breadcrumbs scrubbed again (a crash report carries ones kept on disk).
    private static func filter(event: Event) -> Event? {
        let parts = scrub(EventParts(message: event.message?.formatted, extra: event.extra, context: event.context,
                                     serverName: event.serverName))
        event.message = nil
        event.extra = parts.extra
        event.context = parts.context
        event.serverName = parts.serverName
        event.request = nil
        event.user = event.user?.userId.map { User(userId: $0) }
        event.breadcrumbs = event.breadcrumbs?.compactMap(filter(breadcrumb:))
        return event
    }

    // MARK: User

    /// The signed-in account, by id only; nil after sign-out.
    static func setUser(_ id: String?) {
        guard SentrySDK.isEnabled else { return }
        SentrySDK.setUser(id.map { User(userId: $0) })
    }

    // MARK: Reporting

    /// Reports a failure that isn't a crash, with no payload: what failed (`area`/`phase`), the HTTP status,
    /// and how it came in (`channel`: sms, email, screenshot). Nothing about the payment or the person.
    static func report(area: String, phase: String, status: Int? = nil, channel: String? = nil, requestID: String? = nil) {
        guard SentrySDK.isEnabled else { return }
        let error = NSError(domain: "in.veyastudio.veyamoney.\(area)", code: status ?? 0)
        SentrySDK.capture(error: error) { scope in
            scope.setTag(value: area, key: "area")
            scope.setTag(value: phase, key: "phase")
            if let status { scope.setTag(value: String(status), key: "http.status") }
            if let channel { scope.setTag(value: channel, key: "channel") }
            // The backend tags its events and logs with the same id: search `request_id:<id>` in either.
            if let requestID { scope.setTag(value: requestID, key: "request_id") }
        }
    }

    /// Whether a failed request is worth a report: the server failing (5xx), or turning down what the app
    /// sent as malformed. Offline (no status), sign-in, not found, conflicts and rate limits are expected.
    static func worthReporting(status: Int) -> Bool {
        status >= 500 || [400, 413, 415, 422].contains(status)
    }

    // MARK: Scrubbing

    /// A breadcrumb's parts, outside Sentry's class, so the scrubbing is testable.
    struct Crumb {
        var category: String
        var type: String?
        var message: String?
        var data: [String: Any]?
    }

    /// The breadcrumbs kept: requests, screens, app and device state. Taps (`touch`, they carry view titles),
    /// console lines and anything else with free text are dropped.
    static let keptCategories: Set<String> = ["http", "navigation", "app.lifecycle", "ui.lifecycle", "started"]
    /// The data kept on any breadcrumb. For `http`: method, status and the URL without its query.
    static let keptData: Set<String> = ["url", "method", "status_code", "reason", "screen", "action", "state",
                                        "connectivity", "orientation", "level", "charging", "plugged"]

    /// Returns the breadcrumb as it may be sent, or nil to drop it. Never keeps a message, a request or response
    /// body, a query string or a fragment.
    static func scrub(_ crumb: Crumb) -> Crumb? {
        guard keptCategories.contains(crumb.category) || crumb.category.hasPrefix("device.") else { return nil }
        var out = crumb
        out.message = nil
        if let data = crumb.data {
            var kept: [String: Any] = [:]
            for (key, value) in data where keptData.contains(key) {
                kept[key] = key == "url" ? (value as? String).map(bareURL) : value
            }
            out.data = kept.isEmpty ? nil : kept
        }
        return out
    }

    /// A URL without its query string or fragment (and so without codes, cursors or anything typed).
    static func bareURL(_ url: String) -> String {
        String(url.prefix { $0 != "?" && $0 != "#" })
    }

    /// An event's free-form parts, outside Sentry's class, so the scrubbing is testable.
    struct EventParts {
        var message: String?
        var extra: [String: Any]?
        var context: [String: [String: Any]]?
        var serverName: String?
    }

    /// The contexts kept: the device, its OS and the app. Everything else (and all `extra`) is dropped.
    static let keptContexts: Set<String> = ["device", "os", "app"]

    static func scrub(_ event: EventParts) -> EventParts {
        let context = event.context?.filter { keptContexts.contains($0.key) }
        return EventParts(message: nil, extra: nil, context: context?.isEmpty == false ? context : nil, serverName: nil)
    }
}
