import Foundation
import Testing
@testable import VeyaMoney

/// Crash reports and logs (`App/Diagnostics.swift`, `App/Log.swift`): Sentry only starts with a DSN, and
/// nothing that could hold an amount, a name or message text leaves the phone in a breadcrumb or event.
struct DiagnosticsTests {
    // MARK: Starting

    @Test func noDSNMeansNotStarted() {
        #expect(!Diagnostics.shouldStart(dsn: nil, isDebug: false, isSimulator: false, debugEnabled: false))
        #expect(!Diagnostics.shouldStart(dsn: "", isDebug: false, isSimulator: false, debugEnabled: true))
        #expect(!Diagnostics.shouldStart(dsn: "  ", isDebug: false, isSimulator: false, debugEnabled: true))
    }

    @Test func releaseOnADeviceStarts() {
        #expect(Diagnostics.shouldStart(dsn: "https://key@o1.ingest.sentry.io/1", isDebug: false, isSimulator: false, debugEnabled: false))
    }

    @Test func debugAndSimulatorBuildsStayOffUnlessAskedFor() {
        let dsn = "https://key@o1.ingest.sentry.io/1"
        #expect(!Diagnostics.shouldStart(dsn: dsn, isDebug: true, isSimulator: false, debugEnabled: false))
        #expect(!Diagnostics.shouldStart(dsn: dsn, isDebug: false, isSimulator: true, debugEnabled: false))
        #expect(Diagnostics.shouldStart(dsn: dsn, isDebug: true, isSimulator: true, debugEnabled: true))
    }

    /// This test run is a debug simulator build without SENTRY_DEBUG_ENABLED, so it never starts Sentry,
    /// whatever the DSN.
    @Test func thisBuildHasNoCrashReporting() {
        let dsn = Bundle.main.object(forInfoDictionaryKey: "SentryDSN") as? String
        let enabled = Bundle.main.object(forInfoDictionaryKey: "SentryDebugEnabled") as? String ?? ""
        #expect(!Diagnostics.shouldStart(dsn: dsn, isDebug: true, isSimulator: true, debugEnabled: ["yes", "true", "1"].contains(enabled.lowercased())))
    }

    // MARK: Breadcrumbs

    @Test func httpBreadcrumbLosesQueryBodyAndMessage() throws {
        let crumb = Diagnostics.Crumb(category: "http", type: "http", message: "Paid ₹450 to Swiggy", data: [
            "url": "https://api.veyamoney.in/v1/invites/AB12CD?since=42&upi=ravi@okicici#frag",
            "method": "GET", "status_code": 500, "reason": "internal server error",
            "http.query": "since=42&upi=ravi@okicici", "http.fragment": "frag",
            "request_body_size": 120, "response_body_size": 900, "body": "{\"amount\":450}",
        ])
        let kept = try #require(Diagnostics.scrub(crumb))
        #expect(kept.message == nil)
        let data = try #require(kept.data)
        #expect(data["url"] as? String == "https://api.veyamoney.in/v1/invites/AB12CD")
        #expect(data["method"] as? String == "GET")
        #expect(data["status_code"] as? Int == 500)
        for key in ["http.query", "http.fragment", "request_body_size", "response_body_size", "body"] {
            #expect(data[key] == nil, "\(key) should be dropped")
        }
    }

    @Test func consoleTapsAndManualBreadcrumbsAreDropped() {
        for category in ["console", "touch", "ui.tap", "default", "sms", "manual"] {
            #expect(Diagnostics.scrub(.init(category: category, message: "Rs.450 debited from A/c XX0937")) == nil,
                    "\(category) should be dropped")
        }
    }

    @Test func screenBreadcrumbKeepsOnlyTheScreen() throws {
        let crumb = Diagnostics.Crumb(category: "navigation", type: "navigation", message: "Trip with Priya",
                                      data: ["screen": "GroupDetailView", "title": "Trip with Priya"])
        let kept = try #require(Diagnostics.scrub(crumb))
        #expect(kept.message == nil)
        #expect(kept.data?["screen"] as? String == "GroupDetailView")
        #expect(kept.data?["title"] == nil)
    }

    @Test func deviceBreadcrumbsAreKept() throws {
        let kept = try #require(Diagnostics.scrub(.init(category: "device.orientation", data: ["position": "portrait"])))
        #expect(kept.data == nil)
    }

    @Test func bareURLDropsQueryAndFragment() {
        #expect(Diagnostics.bareURL("https://x.in/v1/sync/pull?since=4&limit=1000") == "https://x.in/v1/sync/pull")
        #expect(Diagnostics.bareURL("https://x.in/a#b") == "https://x.in/a")
        #expect(Diagnostics.bareURL("https://x.in/a") == "https://x.in/a")
    }

    // MARK: Events

    @Test func eventLosesMessageExtraAndOtherContexts() {
        let event = Diagnostics.EventParts(
            message: "Couldn't save ₹1,200 for Ravi",
            extra: ["sms": "Rs.450 debited", "amount": 450],
            context: ["device": ["model": "iPhone18,1"], "os": ["version": "26.0"], "app": ["app_version": "1.0"],
                      "culture": ["timezone": "Asia/Kolkata"], "payment": ["merchant": "Swiggy"]],
            serverName: "Ravi's iPhone")
        let scrubbed = Diagnostics.scrub(event)
        #expect(scrubbed.message == nil)
        #expect(scrubbed.extra == nil)
        #expect(scrubbed.serverName == nil)
        #expect(Set(scrubbed.context?.keys.map { $0 } ?? []) == ["device", "os", "app"])
    }

    @Test func onlyServerFaultsAndMalformedWritesAreReported() {
        #expect(Diagnostics.worthReporting(status: 500))
        #expect(Diagnostics.worthReporting(status: 503))
        #expect(Diagnostics.worthReporting(status: 422))
        for status in [0, 401, 403, 404, 409, 429] {
            #expect(!Diagnostics.worthReporting(status: status), "\(status) is expected, not a report")
        }
    }

    // MARK: Logs

    @Test func routesHideIdsCodesAndQueries() {
        #expect(Log.route("/v1/sync/pull?since=42&limit=1000") == "/v1/sync/pull")
        #expect(Log.route("/v1/groups/2f1c9a7e-55aa-4c1b-9d3e-0a1b2c3d4e5f/invites") == "/v1/groups/:id/invites")
        #expect(Log.route("/v1/invites/abcdef/accept") == "/v1/invites/:id/accept")
        #expect(Log.route("/v1/uploads/url?key=receipts/abc.jpg") == "/v1/uploads/url")
        #expect(Log.route("/v1/me") == "/v1/me")
    }
}
