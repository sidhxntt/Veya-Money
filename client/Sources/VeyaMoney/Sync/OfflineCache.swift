import Foundation
import os

/// The server's copy of your account as last pulled, kept on this iPhone, so the app opens with your data
/// when it can't reach the server. Personal changes not sent yet ride along (`pending`) and go up when
/// you're back online. Files per account in Application Support: protected until the phone is first
/// unlocked, left out of iCloud backups, and deleted when you sign out.
///
/// SV10: the big parts (`records`, `groups`) each have a file of their own, written only when they changed (a
/// pull), so a save with thousands of payments rewrites only the small file with what's waiting to go up. Writes
/// are turned into JSON and put on disk off the main thread, one at a time and in order; a read or a write that
/// has to be on disk before carrying on (`wait`) waits for the ones before it. A copy kept as one file by an
/// earlier version still reads.
enum OfflineCache {
    /// The parts kept in files of their own, by the key they fill in the copy.
    static let parts = ["records", "groups"]

    private static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Sync", directoryHint: .isDirectory)
    }

    private static func file(for userID: String, part: String? = nil) -> URL {
        folder.appending(path: part.map { "account-\(userID)-\($0).json" } ?? "account-\(userID).json")
    }

    /// Every write and read of the copy, in order.
    private static let queue = DispatchQueue(label: "in.veyastudio.veyamoney.offline-copy", qos: .utility)
    /// A write that didn't get to disk since this was last asked (`takeFailure`): then every part is written again.
    private static let failed = OSAllocatedUnfairLock(initialState: false)

    /// Whether a write failed since this was last asked.
    static func takeFailure() -> Bool {
        failed.withLock { value in
            defer { value = false }
            return value
        }
    }

    /// A copy on its way to disk. Plain JSON values that nothing changes once handed over.
    private struct Job: @unchecked Sendable {
        var main: JSON
        var parts: [String: JSON]
    }

    static func read(userID: String) -> JSON? {
        queue.sync { readNow(userID) }
    }

    private static func readNow(_ userID: String) -> JSON? {
        guard var main = readFile(file(for: userID)) else { return nil }
        for part in parts where main[part] == nil {
            for (key, value) in readFile(file(for: userID, part: part)) ?? [:] { main[key] = value }
        }
        return main
    }

    private static func readFile(_ url: URL) -> JSON? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? JSON
    }

    /// Writes the copy: `main` (everything small), and each of `parts` that changed, to its own file. With `wait`,
    /// returns once it's on disk, true if it all got there; without, it's written in the background and this
    /// returns true straight away.
    @discardableResult
    static func write(_ main: JSON, parts: [String: JSON] = [:], userID: String, wait: Bool = true) -> Bool {
        let job = Job(main: main, parts: parts)
        guard wait else {
            queue.async { _ = writeNow(job, userID: userID) }
            return true
        }
        return queue.sync { writeNow(job, userID: userID) }
    }

    private static func writeNow(_ job: Job, userID: String) -> Bool {
        var ok = true
        for (part, value) in job.parts.sorted(by: { $0.key < $1.key }) {
            ok = put(value, at: file(for: userID, part: part)) && ok
        }
        ok = put(job.main, at: file(for: userID)) && ok
        if !ok { failed.withLock { $0 = true } }
        return ok
    }

    private static func put(_ value: JSON, at file: URL) -> Bool {
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value) else { return false }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var url = file
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
            return true
        } catch {
            Log.sync.error("Couldn't keep the offline copy: \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)")
            StorageFull.check(error)
            return false
        }
    }

    /// One account's copy.
    static func remove(userID: String) {
        queue.sync {
            for url in [file(for: userID)] + parts.map({ file(for: userID, part: $0) }) { try? FileManager.default.removeItem(at: url) }
        }
    }

    /// Every account's copy (sign-out, account deleted).
    static func clear() {
        queue.sync { _ = try? FileManager.default.removeItem(at: folder) }
    }

    /// Every copy but this account's: the server ended its session, and what it hadn't sent waits here for
    /// when it signs in again. Also called once an account has loaded, so nobody else's copy is left behind.
    static func clear(keeping userID: String, wait: Bool = true) {
        let clear: @Sendable () -> Void = {
            let keep = Set(([file(for: userID)] + parts.map { file(for: userID, part: $0) }).map(\.lastPathComponent))
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            for name in names where !keep.contains(name) {
                try? FileManager.default.removeItem(at: folder.appending(path: name))
            }
        }
        if wait { queue.sync(execute: clear) } else { queue.async(execute: clear) }
    }

    /// When a part's file was last written, for tests.
    static func modified(userID: String, part: String? = nil) -> Date? {
        queue.sync {
            (try? FileManager.default.attributesOfItem(atPath: file(for: userID, part: part).path))?[.modificationDate] as? Date
        }
    }
}
