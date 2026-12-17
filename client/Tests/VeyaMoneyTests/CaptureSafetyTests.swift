import Foundation
import Testing
@testable import VeyaMoney

/// Never lose an SMS (`docs/edge-cases.md`, rows A3, A4, A5, A7 and O1). An automation runs with the app
/// closed, and iOS can stop it at any moment; these check that the SMS is on disk before anything waits, that
/// it leaves the queue only once it's saved, that nothing is read or written before the first unlock, and
/// that a background run never renews the session.
@MainActor
@Suite(.serialized)
struct CaptureSafetyTests {
    private let sms = "Rs.450.00 debited from A/c XX0937 on 02-12-26 to VPA swiggy@icici. Avl Bal Rs 12,000.00 -HDFC Bank"

    private func scratchQueue() -> CaptureQueue {
        CaptureQueue(file: FileManager.default.temporaryDirectory.appending(path: "capture-\(UUID().uuidString)/pending.json"))
    }

    /// A host whose account loading is played by the test.
    private func host(_ queue: CaptureQueue, unlocked: Bool = true, notes: Box<[String]> = Box([]),
                      prepare: @escaping @MainActor () async -> Capture.Readiness,
                      logWaiting: @escaping @MainActor () async -> Void = {}, results: Box<[UUID: String]> = Box([:])) -> Capture.Host {
        Capture.Host(protectedDataAvailable: { unlocked }, queue: queue, prepare: prepare, logWaiting: logWaiting,
                     result: { results.value.removeValue(forKey: $0) }, notify: { title, _ in notes.value.append(title) },
                     inBackground: { true })
    }

    /// A3, O1: weak or no network. The SMS is in the queue before the account starts loading, so an action iOS
    /// cuts short while it waits still has it; and when the load fails it stays there for the next run.
    @Test func a3SMSIsOnDiskBeforeAnythingWaits() async {
        let queue = scratchQueue()
        defer { queue.clear() }
        let notes = Box<[String]>([])
        let queuedWhileLoading = Box(0)
        let line = await Capture.log(.alert(text: sms, fromEmail: false), host: host(queue, notes: notes, prepare: {
            queuedWhileLoading.value = queue.items.count
            return .unavailable
        }))
        #expect(queuedWhileLoading.value == 1)
        #expect(queue.items.count == 1)
        #expect(line.contains("kept on this iPhone"))
        #expect(notes.value == ["A payment is waiting"])
    }

    /// A3: with the account ready, the SMS is logged from the queue and leaves it, and the action gets the line
    /// logging gave.
    @Test func a3LoggedFromTheQueueOnceTheAccountIsReady() async {
        let queue = scratchQueue()
        defer { queue.clear() }
        let store = AppStore()
        let results = Box<[UUID: String]>([:])
        let notes = Box<[String]>([])
        let line = await Capture.log(.alert(text: sms, fromEmail: false), host: host(queue, notes: notes, prepare: { .ready }, logWaiting: {
            let logged = queue.logWaiting(in: store) { true }
            results.value.merge(logged.results) { $1 }
        }, results: results))
        #expect(store.txns.count == 1)
        #expect(store.txns.first?.total == 450)
        #expect(queue.items.isEmpty)
        #expect(!line.isEmpty && line != "Logged.")
        #expect(notes.value.isEmpty)
    }

    /// A4: iOS stops the app after logging but before the account is saved. The SMS is still queued, and the
    /// next run logs it once, even if the first copy did make it into the saved account.
    @Test func a4StoppedBeforeTheSaveLogsOnTheNextRun() {
        let queue = scratchQueue()
        defer { queue.clear() }
        queue.add(PendingCapture(kind: .alert(text: sms, fromEmail: false)))

        let first = AppStore()
        let unsaved = queue.logWaiting(in: first) { false }
        #expect(!unsaved.removed)
        #expect(first.txns.count == 1)
        #expect(queue.items.count == 1)

        // Next run: nothing was saved, so the account is as before; the SMS is logged from the queue.
        let empty = AppStore()
        #expect(queue.logWaiting(in: empty) { true }.removed)
        #expect(empty.txns.count == 1)
        #expect(queue.items.isEmpty)

        // Or the save did reach the disk before iOS stopped it: logging it again from the queue adds nothing.
        queue.add(PendingCapture(kind: .alert(text: sms, fromEmail: false)))
        let saved = AppStore()
        saved.txns = first.txns
        #expect(queue.logWaiting(in: saved) { true }.removed)
        #expect(saved.txns.count == 1)
    }

    /// A5: after a restart, before the first unlock, the action reads and writes nothing (the files and the
    /// Keychain are sealed) and says the payment wasn't logged, instead of treating you as signed out.
    @Test func a5BeforeTheFirstUnlockNothingIsTouched() async {
        let queue = scratchQueue()
        defer { queue.clear() }
        let notes = Box<[String]>([])
        let asked = Box(false)
        let line = await Capture.log(.alert(text: sms, fromEmail: false), host: host(queue, unlocked: false, notes: notes, prepare: {
            asked.value = true
            return .signedOut
        }))
        #expect(!asked.value)
        #expect(queue.items.isEmpty)
        #expect(line == Capture.lockedLine)
        #expect(notes.value == ["A payment wasn\u{2019}t logged"])
    }

    /// A5: the app started before the first unlock reads the session again once the phone is unlocked, rather
    /// than staying signed out for as long as it's in memory.
    @Test func a5SessionIsReadAgainAfterTheFirstUnlock() {
        let locked = Box(true)
        let saved = APIClient.Session(accessToken: "access", refreshToken: "refresh", userID: "u1")
        var reads = 0
        let api = APIClient(loadSession: { reads += 1; return locked.value ? nil : saved },
                            protectedDataAvailable: { !locked.value }, inBackground: { true })
        #expect(!api.isSignedIn)
        locked.value = false
        #expect(api.isSignedIn)
        #expect(api.userID == "u1")
        #expect(reads == 2)

        // Read while unlocked and empty: signed out, and the Keychain isn't asked again on every check.
        var unlockedReads = 0
        let signedOut = APIClient(loadSession: { unlockedReads += 1; return nil }, protectedDataAvailable: { true }, inBackground: { false })
        #expect(!signedOut.isSignedIn)
        #expect(!signedOut.isSignedIn)
        #expect(unlockedReads == 1)
    }

    /// A5: started before the first unlock, the Keychain can't be read and the session only looks gone. Loading
    /// then must not log out, which would delete this iPhone's copy and everything waiting in it.
    @Test func a5LockedPhoneIsNotLoggedOut() async {
        let store = AppStore()
        store.logAlert(sms, via: .sms)
        let api = APIClient(loadSession: { nil }, protectedDataAvailable: { false }, inBackground: { true })
        let sync = SyncEngine(api: api, store: store, protectedDataAvailable: { false })
        await sync.start()
        #expect(store.txns.count == 1)
        #expect(sync.phase == .signedOut)
    }

    /// A3: a queue file that can't be read is moved aside, never written over, so the SMS in it aren't lost.
    @Test func a3UnreadableQueueIsKeptAside() throws {
        let queue = scratchQueue()
        defer { try? FileManager.default.removeItem(at: queue.file.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: queue.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: queue.file)
        queue.add(PendingCapture(kind: .alert(text: sms, fromEmail: false)))
        #expect(queue.items.count == 1)
        let folder = try FileManager.default.contentsOfDirectory(atPath: queue.file.deletingLastPathComponent().path)
        let aside = try #require(folder.first { $0.hasPrefix("unreadable-") })
        let kept = try Data(contentsOf: queue.file.deletingLastPathComponent().appending(path: aside))
        #expect(String(decoding: kept, as: UTF8.self) == "not json")
    }

    /// A7: a background run never renews the session. A 401 there reads as no connection (the change waits on
    /// this iPhone) and the session is kept, so nothing is signed out.
    @Test func a7BackgroundRunNeverRenewsTheSession() async throws {
        #expect(!APIClient.mayRenew(asked: true, inBackground: true))
        #expect(APIClient.mayRenew(asked: true, inBackground: false))
        #expect(!APIClient.mayRenew(asked: false, inBackground: false))

        StubServer.reply = { request in
            StubServer.paths.append(request.url?.path ?? "")
            return (401, #"{"error":{"code":"unauthorized","message":"Token expired"}}"#)
        }
        URLProtocol.registerClass(StubServer.self)
        defer { URLProtocol.unregisterClass(StubServer.self); StubServer.reset() }

        let session = APIClient.Session(accessToken: "expired", refreshToken: "refresh-token-0123456789", userID: "u1")
        let api = APIClient(loadSession: { session }, protectedDataAvailable: { true }, inBackground: { true })
        var thrown: Error?
        do { _ = try await api.send("GET", "/v1/stub-me") } catch { thrown = error }
        #expect((thrown as? URLError)?.code == .userAuthenticationRequired)
        #expect(StubServer.paths == ["/v1/stub-me"])
        #expect(api.isSignedIn)
    }

    /// A3, O1: an automation in the background opens the account on this iPhone's saved copy and logs into it
    /// without asking the server at all, so a weak network can't use up the time iOS gives it.
    @Test func o1BackgroundRunOpensOnTheCopyWithoutTheServer() async {
        StubServer.catchAll = true
        StubServer.reply = { request in
            StubServer.paths.append(request.url?.path ?? "")
            return (503, "{}")
        }
        URLProtocol.registerClass(StubServer.self)
        defer { URLProtocol.unregisterClass(StubServer.self); StubServer.reset() }

        let userID = "test-\(UUID().uuidString)"
        defer { OfflineCache.remove(userID: userID) }
        #expect(OfflineCache.write(["me": ["id": userID, "name": "Asha"], "records": [String: Any](), "cursor": 0,
                                    "groupSummaries": [Any](), "people": [Any](), "groups": [String: Any](),
                                    "fullPullAt": 0, "pending": [String: Any]()], userID: userID))
        let session = APIClient.Session(accessToken: "a", refreshToken: "refresh-token-0123456789", userID: userID)
        let api = APIClient(loadSession: { session }, protectedDataAvailable: { true }, inBackground: { true })
        let store = AppStore()
        let sync = SyncEngine(api: api, store: store)

        #expect(await sync.ensureLoaded(inBackground: true))
        #expect(sync.loaded)
        // Not "ready": opening the app loads from the server. Not "failed" either: nothing went wrong.
        #expect(sync.phase == .onCopy)
        #expect(StubServer.paths.isEmpty)
        store.logAlert(sms, via: .sms)
        #expect(store.txns.count == 1)

        // No copy on this iPhone (a new install): the server has to be asked.
        let fresh = SyncEngine(api: APIClient(loadSession: { .init(accessToken: "a", refreshToken: "r", userID: "none-\(UUID().uuidString)") },
                                              protectedDataAvailable: { true }, inBackground: { true }), store: AppStore())
        #expect(!(await fresh.ensureLoaded(inBackground: true)))
        #expect(!StubServer.paths.isEmpty)
    }
}

/// A value a test's closures can share and change.
final class Box<T> {
    var value: T
    init(_ value: T) { self.value = value }
}

/// Answers every request with what `reply` says, and never touches the network.
final class StubServer: URLProtocol {
    nonisolated(unsafe) static var reply: ((URLRequest) -> (Int, String))?
    nonisolated(unsafe) static var paths: [String] = []
    /// Answers every request, not only the "/stub-" paths a test made up.
    nonisolated(unsafe) static var catchAll = false

    static func reset() {
        reply = nil
        paths = []
        catchAll = false
    }

    override class func canInit(with request: URLRequest) -> Bool {
        reply != nil && (catchAll || request.url?.path.contains("/stub-") == true)
    }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let reply = Self.reply, let url = request.url else { return }
        let (status, body) = reply(request)
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
