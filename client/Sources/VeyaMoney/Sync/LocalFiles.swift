import Foundation

/// SV9: the iPhone's storage is full, so a file couldn't be written (the offline copy, the waiting SMS, a receipt
/// photo). Said once while the app runs, when the error is that and nothing else.
@MainActor
enum StorageFull {
    private static var told = false

    /// Whether an error from writing a file means there's no room left.
    nonisolated static func isFull(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain, ns.code == NSFileWriteOutOfSpaceError { return true }
        if ns.domain == NSPOSIXErrorDomain, ns.code == Int(ENOSPC) || ns.code == Int(EDQUOT) { return true }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? Error { return isFull(underlying) }
        return false
    }

    /// From any thread: tells the person, once, when `error` is a full iPhone.
    nonisolated static func check(_ error: Error) {
        guard isFull(error) else { return }
        Task { @MainActor in noticed() }
    }

    static func noticed(store: AppStore? = nil) {
        guard !told else { return }
        told = true
        Log.sync.error("The iPhone is full: a file couldn't be written")
        (store ?? AppStore.shared).tell("Your iPhone is full",
                                        "Veya Money couldn\u{2019}t save to this iPhone. What you add still goes to your account while you\u{2019}re online, but free up some space in Settings › General › iPhone Storage so it\u{2019}s kept here too.")
    }

    /// For tests: say it again.
    static func reset() { told = false }
}

/// SV3: a receipt photo waiting to be uploaded, kept in a file of its own (by the id of its payment or expense) until
/// the key the upload gave it is saved with the record. A photo lives only in memory otherwise, so a slow network,
/// a reload or iOS ending the app before the upload would lose it. Left out of backups, deleted at sign-out.
enum ReceiptFiles {
    private static var folder: URL {
        URL.applicationSupportDirectory.appending(path: "Receipts", directoryHint: .isDirectory)
    }

    /// Ids are the app's own (UUIDs): anything else isn't kept, rather than turned into an odd file name.
    private static func file(_ id: String) -> URL? {
        guard !id.isEmpty, id.count <= 100, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return nil }
        return folder.appending(path: id)
    }

    /// True once it's on disk.
    @discardableResult
    static func keep(_ photo: Data, for id: String) -> Bool {
        guard var url = file(id) else { return false }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try photo.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
            return true
        } catch {
            Log.sync.error("Couldn't keep a receipt photo for later: \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)")
            StorageFull.check(error)
            return false
        }
    }

    static func read(_ id: String) -> Data? {
        file(id).flatMap { try? Data(contentsOf: $0) }
    }

    static func remove(_ id: String) {
        if let url = file(id) { try? FileManager.default.removeItem(at: url) }
    }

    /// The ids with a photo waiting.
    static var ids: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    static func clear() {
        try? FileManager.default.removeItem(at: folder)
    }
}
