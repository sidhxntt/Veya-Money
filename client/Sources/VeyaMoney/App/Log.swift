import Foundation
import os

/// The app's log, in Apple's unified logging: Console.app → the iPhone → filter
/// `subsystem:in.veyastudio.veyamoney` (or `log stream --predicate 'subsystem == "in.veyastudio.veyamoney"'`
/// for the simulator). README › "Reading the app's logs".
///
/// What's logged is kinds, counts, row ids, HTTP status, durations and the server's request ids. Never
/// amounts, names, merchants, message text, UPI IDs, tokens or emails: those stay out of the log entirely.
/// Interpolations are private unless marked `.public`, so anything unexpected shows as <private>.
enum Log {
    private static let subsystem = "in.veyastudio.veyamoney"

    /// Loading and saving the account (SyncEngine).
    static let sync = Logger(subsystem: subsystem, category: "sync")
    /// Sign-in, sign-out and session refresh.
    static let auth = Logger(subsystem: subsystem, category: "auth")
    /// Payments Shortcuts hands over (bank SMS, alert emails, screenshots) and the queue that keeps them.
    static let capture = Logger(subsystem: subsystem, category: "capture")
    /// Push registration.
    static let push = Logger(subsystem: subsystem, category: "push")
    /// Every request to the backend: route, status, time, request id.
    static let network = Logger(subsystem: subsystem, category: "network")
    /// Wren's questions to the server.
    static let wren = Logger(subsystem: subsystem, category: "wren")
    /// Start-up (crash reporting on or off).
    static let app = Logger(subsystem: subsystem, category: "app")

    /// A path as a route, safe to log: no query, and ids and invite codes replaced, so
    /// "/v1/groups/2f1c…/invites" logs as "/v1/groups/:id/invites".
    static func route(_ path: String) -> String {
        let bare = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        var previous = ""
        let parts = bare.split(separator: "/", omittingEmptySubsequences: false).map { part -> String in
            let text = String(part)
            defer { previous = text }
            if text.isEmpty || text == "v1" { return text }
            if previous == "invites" { return ":id" }
            return text.allSatisfy({ $0.isASCII && $0.isLowercase }) ? text : ":id"
        }
        return parts.joined(separator: "/")
    }

    /// Milliseconds since `start`, for "took N ms".
    static func ms(since start: ContinuousClock.Instant) -> Int {
        let elapsed = ContinuousClock.now - start
        return Int(elapsed.components.seconds * 1000) + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
    }
}
