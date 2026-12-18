import Foundation

/// The server's copy of your account as last pulled, kept on this iPhone, so the app opens with your data
/// when it can't reach the server. Personal changes not sent yet ride along (`pending`) and go up when
/// you're back online. One file per account in Application Support: protected until the phone is first
/// unlocked, left out of iCloud backups, and deleted when you sign out.
enum OfflineCache {
    private static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Sync", directoryHint: .isDirectory)
    }

    private static func file(for userID: String) -> URL {
        folder.appending(path: "account-\(userID).json")
    }

    static func read(userID: String) -> JSON? {
        guard let data = try? Data(contentsOf: file(for: userID)) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? JSON
    }

    /// True once it's on disk.
    @discardableResult
    static func write(_ snapshot: JSON, userID: String) -> Bool {
        guard JSONSerialization.isValidJSONObject(snapshot),
              let data = try? JSONSerialization.data(withJSONObject: snapshot) else { return false }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var url = file(for: userID)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
            return true
        } catch {
            Log.sync.error("Couldn't keep the offline copy: \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)")
            return false
        }
    }

    /// One account's copy.
    static func remove(userID: String) {
        try? FileManager.default.removeItem(at: file(for: userID))
    }

    /// Every account's copy (sign-out, account deleted).
    static func clear() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Every copy but this account's: the server ended its session, and what it hadn't sent waits here for
    /// when it signs in again. Also called once an account has loaded, so nobody else's copy is left behind.
    static func clear(keeping userID: String) {
        let keep = file(for: userID).lastPathComponent
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where name != keep {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }
}
