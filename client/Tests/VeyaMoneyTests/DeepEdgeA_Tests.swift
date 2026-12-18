import Foundation
import Testing
@testable import VeyaMoney

/// "Veya Money: deeper edge cases", third round: sync, saving and offline. The ids in each name are its rows.
@MainActor
struct DeepEdgeATests {
    private func txn(_ id: String, title: String = "Coffee", total: Int = 250, category: VeyaMoney.Category = .food) -> Txn {
        Txn(id: id, title: title, total: total, share: total, category: category, source: "Manual", day: 3, minute: 600)
    }

    // MARK: SY2, SY1

    /// SY2: a category or kind a newer version saved reads as Other (or a transfer, never counted) instead of making
    /// the payment unreadable, and goes back as it was when it's saved unchanged.
    @Test func sy2UnknownCategoryAndKindReadAsOtherAndKeepTheOriginal() throws {
        var row = Wire.object(txn("t1")) as? [String: Any] ?? [:]
        row["category"] = "Pets"
        row["kind"] = "crypto"
        row["incomeType"] = "Royalties"
        let read = try Wire.decode(Txn.self, from: row)
        #expect(read.category == .other)
        #expect(read.kind == .transfer)
        #expect(read.incomeType == .other)

        let mine = Wire.object(read)
        let fields = Carry.fields("test-txn", read)
        let sent = try #require(Carry.over(mine, server: row, known: fields, fallbacks: Carry.fallbacks["txn"] ?? [:]) as? [String: Any])
        #expect(sent["category"] as? String == "Pets")
        #expect(sent["kind"] as? String == "crypto")
        #expect(sent["incomeType"] as? String == "Royalties")

        // Changed here to a category this version knows: that's what goes.
        var changed = read
        changed.category = .food
        let resent = try #require(Carry.over(Wire.object(changed), server: row, known: fields, fallbacks: Carry.fallbacks["txn"] ?? [:]) as? [String: Any])
        #expect(resent["category"] as? String == "Food")
        // A settle-up's kind too.
        let settled = try Wire.decode(SettlementExtra.self, from: ["kind": "gift", "day": 4, "monthsAgo": 0])
        #expect(settled.kind == .settle)
        #expect(settled.day == 4)
    }

    /// SY1: a field a newer version added rides along; a field this version knows and has cleared isn't brought back.
    @Test func sy1UnknownFieldsAreCarriedKnownOnesAreNot() throws {
        var linked = txn("t2")
        linked.groupID = "g1"
        let server = Paise.toServer(Wire.object(linked)) as? [String: Any] ?? [:]
        var withNew = server
        withNew["tipPercent"] = 10
        withNew["merchantLogo"] = ["url": "x"]
        var mine = linked
        mine.groupID = nil
        let fields = Carry.fields("test-txn", mine)
        let sent = try #require(Carry.over(Paise.toServer(Wire.object(mine)), server: withNew, known: fields) as? [String: Any])
        #expect(sent["tipPercent"] as? Int == 10)
        #expect((sent["merchantLogo"] as? [String: Any])?["url"] as? String == "x")
        #expect(sent["groupID"] == nil)
        // Group extras too.
        let extra = try #require(Carry.over(Wire.object(GroupExtra()), server: ["meta": "old", "theme": "sea"],
                                            known: Carry.fields("test-groupExtra", GroupExtra())) as? [String: Any])
        #expect(extra["theme"] as? String == "sea")
        #expect(extra["meta"] as? String == "")
    }

    // MARK: SY6

    /// SY6: lists that are sets are joined, with each side's removals; a balance both phones changed keeps the newer.
    @Test func sy6SetsJoinAndTheNewerBalanceWins() throws {
        let base: [String: Any] = ["reminded": ["a", "b"], "accountBalances": ["hdfc-1": ["amount": 100, "day": 1, "monthsAgo": 0, "date": "2026-12-01T10:00:00Z"]]]
        let mine: [String: Any] = ["reminded": ["a", "b", "c"], "accountBalances": ["hdfc-1": ["amount": 300, "day": 3, "monthsAgo": 0, "date": "2026-12-03T10:00:00Z"]]]
        let theirs: [String: Any] = ["reminded": ["b", "d"], "accountBalances": ["hdfc-1": ["amount": 900, "day": 2, "monthsAgo": 0, "date": "2026-12-05T08:00:00Z"]]]
        let merged = try #require(RecordMerge.merge(base: base, mine: mine, theirs: theirs) as? [String: Any])
        // "a" taken out on the other phone; "c" and "d" added on one each.
        #expect(merged["reminded"] as? [String] == ["b", "c", "d"])
        let balance = try #require((merged["accountBalances"] as? [String: Any])?["hdfc-1"] as? [String: Any])
        #expect(balance["amount"] as? Int == 900)
        #expect(balance["day"] as? Int == 2)
        // Numbers are not a set: taken whole, as before.
        let numbers = RecordMerge.merge(base: ["split": [50, 50]], mine: ["split": [60, 40]], theirs: ["split": [70, 30]]) as? [String: Any]
        #expect(numbers?["split"] as? [Int] == [60, 40])
    }

    // MARK: SV9

    @Test func sv9FullStorageIsRecognisedAndTheSMSIsHeldInMemory() throws {
        #expect(StorageFull.isFull(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)))
        #expect(StorageFull.isFull(NSError(domain: NSCocoaErrorDomain, code: 512, userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))])))
        #expect(!StorageFull.isFull(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)))

        // Said once.
        let store = AppStore()
        StorageFull.reset()
        StorageFull.noticed(store: store)
        #expect(store.confirm?.title == "Your iPhone is full")
        store.confirm = nil
        StorageFull.noticed(store: store)
        #expect(store.confirm == nil)
        StorageFull.reset()

        // A queue whose file can't be written (a plain file where its folder should be): the SMS is still there to log.
        let blocker = URL.temporaryDirectory.appending(path: "blocked-\(UUID().uuidString)")
        try Data("x".utf8).write(to: blocker)
        defer { try? FileManager.default.removeItem(at: blocker) }
        let queue = CaptureQueue(file: blocker.appending(path: "pending.json"))
        let item = PendingCapture(kind: .alert(text: "Rs 450.00 debited from HDFC Bank A/c XX0937 to VPA swiggy@icici", fromEmail: false))
        #expect(!queue.add(item))
        #expect(queue.items.map(\.id) == [item.id])
        let store2 = AppStore()
        store2.deletedAlerts = [:]
        let logged = queue.logWaiting(in: store2) { true }
        #expect(logged.removed)
        #expect(store2.txns.count == 1)
        #expect(queue.items.isEmpty)
    }

    // MARK: SV3

    @Test func sv3ReceiptPhotoWaitsInAFile() {
        let id = UUID().uuidString.lowercased()
        let photo = Data([0xFF, 0xD8, 0xFF, 0x01, 0x02])
        #expect(ReceiptFiles.keep(photo, for: id))
        #expect(ReceiptFiles.read(id) == photo)
        #expect(ReceiptFiles.ids.contains(id))
        ReceiptFiles.remove(id)
        #expect(ReceiptFiles.read(id) == nil)
        // An id that isn't the app's own is never turned into a path.
        #expect(!ReceiptFiles.keep(photo, for: "../escape"))
    }

    // MARK: SV4

    /// SV4: a turned-down expense waits as a draft with its reason; saving it again puts it back in the group (the
    /// same id, so the Logger row for your share stays one), and discarding a new one takes that row with it.
    @Test func sv4DraftsKeepWhatWasTyped() throws {
        let store = AppStore()
        store.groups["g1"] = FinGroup(id: "g1", name: "Goa", colorIndex: 0, members: ["me", "p1"], tripMode: false, simplifyDebts: true, meta: "")
        let id = store.addGroupExpense(groupID: "g1", title: "Dinner", amount: 1_200, paidBy: "me", splits: ["me": 600, "p1": 600],
                                       category: .food, source: "Manual")
        let expense = try #require(store.groupExpenses.first { $0.id == id })
        store.keepDraft(expense, reason: "Someone in this expense is not in the group", isEdit: false)
        // The reload after the refusal takes it out of the group.
        store.groupExpenses.removeAll { $0.id == id }
        #expect(store.drafts(in: "g1").first?.reason == "Someone in this expense is not in the group")

        var edited = ExpenseDraft(title: "Dinner at Thalassa", amount: 1_200, paidBy: "me", splits: ["me": 1_200], category: .food)
        edited.day = expense.day
        store.saveDraft(id, draft: edited)
        #expect(store.groupDrafts.isEmpty)
        #expect(store.groupExpenses.first { $0.id == id }?.title == "Dinner at Thalassa")
        #expect(store.txns.filter { $0.groupExpenseID == id }.count == 1)

        // Turned down again, and let go this time: the Logger row goes too.
        store.keepDraft(try #require(store.groupExpenses.first { $0.id == id }), reason: "Too big", isEdit: false)
        store.groupExpenses.removeAll { $0.id == id }
        store.discardDraft(id)
        #expect(store.groupDrafts.isEmpty)
        #expect(store.txns.allSatisfy { $0.groupExpenseID != id })
    }

    // MARK: SV10

    /// SV10: the copy keeps its big parts in files of their own; one written by an earlier version as one file reads.
    @Test func sv10CopyInPartsAndTheOldSingleFile() throws {
        let userID = "test-\(UUID().uuidString)"
        defer { OfflineCache.remove(userID: userID) }
        #expect(OfflineCache.write(["me": ["id": userID], "pending": [String: Any]()],
                                   parts: ["records": ["records": ["txn/a": ["id": "a"]], "cursor": 7], "groups": ["groups": ["g": ["cursor": 2]]]],
                                   userID: userID))
        let read = try #require(OfflineCache.read(userID: userID))
        #expect(read["cursor"] as? Int == 7)
        #expect((read["records"] as? [String: Any])?["txn/a"] != nil)
        #expect((read["groups"] as? [String: Any])?["g"] != nil)
        let recordsWritten = try #require(OfflineCache.modified(userID: userID, part: "records"))
        // Only the small file again.
        #expect(OfflineCache.write(["me": ["id": userID], "pending": ["txn/b": ["op": "delete"]]], userID: userID, wait: false))
        #expect((OfflineCache.read(userID: userID)?["pending"] as? [String: Any])?["txn/b"] != nil)
        #expect(OfflineCache.modified(userID: userID, part: "records") == recordsWritten)
        #expect(OfflineCache.read(userID: userID)?["cursor"] as? Int == 7)

        // The single file an earlier version kept.
        let old = "test-\(UUID().uuidString)"
        defer { OfflineCache.remove(userID: old) }
        #expect(OfflineCache.write(["me": ["id": old], "records": ["txn/z": ["id": "z"]], "cursor": 3, "groups": [String: Any]()], userID: old))
        #expect(OfflineCache.read(userID: old)?["cursor"] as? Int == 3)
    }
}

// MARK: - Through a save, in the suite that owns the stub server (it runs one test at a time)

extension CaptureSafetyTests {
    typealias Seen = Box<[(method: String, path: String, body: [String: Any])]>

    /// Records every request and answers with `answer`.
    nonisolated private static func recording(_ seen: Seen, _ answer: @escaping (String, String, [String: Any]) -> (Int, String))
        -> (URLRequest) -> (Int, String) {
        { request in
            let method = request.httpMethod ?? "GET"
            let path = request.url?.path ?? ""
            let body = requestBody(request)
            seen.value.append((method, path, body))
            return answer(method, path, body)
        }
    }

    nonisolated private static func requestBody(_ request: URLRequest) -> [String: Any] {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 65_536)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read <= 0 { break }
                data.append(buffer, count: read)
            }
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    /// A copy on this iPhone with these records (server form) and, if given, one group you own.
    private func engine(records: [String: Any] = [:], group: (id: String, me: String, version: Int, extra: [String: Any])? = nil,
                        net: Int = 0) -> (SyncEngine, AppStore, String) {
        let userID = "test-\(UUID().uuidString)"
        var groups: [String: Any] = [:]
        var summaries: [Any] = []
        if let group {
            groups[group.id] = [
                "group": ["id": group.id, "name": "Goa", "colorIndex": 0, "tripMode": false, "simplifyDebts": true, "defaultSplit": "Equally",
                          "countInSpending": true, "hasKitty": false, "budget": NSNull(), "extra": group.extra, "deleted": false,
                          "version": group.version] as [String: Any],
                "members": [group.me: ["id": group.me, "name": "Asha", "userId": userID, "role": "owner", "extra": [String: Any](),
                                       "leftAt": NSNull()] as [String: Any]],
                "expenses": [String: Any](), "settlements": [String: Any](), "cursor": 1,
            ] as [String: Any]
            summaries = [["id": group.id, "myMemberId": group.me, "myNet": net, "name": "Goa"]]
        }
        _ = OfflineCache.write(["me": ["id": userID, "name": "Asha"], "records": records, "cursor": 0, "groupSummaries": summaries,
                                "people": [Any](), "groups": groups, "fullPullAt": 0, "pending": [String: Any]()], userID: userID)
        let session = APIClient.Session(accessToken: "a", refreshToken: "refresh-token-0123456789", userID: userID)
        let api = APIClient(loadSession: { session }, protectedDataAvailable: { true }, inBackground: { true })
        let store = AppStore()
        store.deletedAlerts = [:]
        return (SyncEngine(api: api, store: store), store, userID)
    }

    private static func txnRecord(_ id: String, title: String = "Coffee", total: Int = 250, extra: [String: Any] = [:]) -> [String: Any] {
        var data = Paise.toServer(Wire.object(Txn(id: id, title: title, total: total, share: total, category: .food, source: "Manual",
                                                  day: 3, minute: 600))) as? [String: Any] ?? [:]
        data["inMonth"] = DayCalendar.monthText(DayCalendar.anchor)
        for (key, value) in extra { data[key] = value }
        return ["entity": "txn", "id": id, "data": data, "deleted": false, "version": 1, "updatedAt": "2026-12-18T10:00:00Z"]
    }

    /// SY1, SY2 through a save: what a newer version saved on a payment goes back with this version's change.
    @Test func sy1sy2CarriedThroughASave() async throws {
        let seen = Seen([])
        StubServer.catchAll = true
        StubServer.reply = Self.recording(seen) { _, _, _ in (200, "{}") }
        URLProtocol.registerClass(StubServer.self)
        defer { URLProtocol.unregisterClass(StubServer.self); StubServer.reset() }

        let (sync, store, userID) = engine(records: ["txn/t1": Self.txnRecord("t1", extra: ["category": "Pets", "kind": "crypto", "tipPercent": 10])])
        defer { OfflineCache.remove(userID: userID) }
        #expect(await sync.ensureLoaded(inBackground: true))
        let row = try #require(store.txn("t1"))
        #expect(row.category == .other)
        store.updateTxn("t1") { $0.title = "Coffee with Ravi" }
        await sync.save()
        let pushed = seen.value.filter { $0.path == "/v1/sync/push" }.flatMap { $0.body["changes"] as? [[String: Any]] ?? [] }
        let sent = try #require(pushed.first { $0["id"] as? String == "t1" }?["data"] as? [String: Any])
        #expect(sent["title"] as? String == "Coffee with Ravi")
        #expect(sent["category"] as? String == "Pets")
        #expect(sent["kind"] as? String == "crypto")
        #expect(sent["tipPercent"] as? Int == 10)
    }

    /// SV7: a push the server finds too large (413) goes again in halves, not one record at a time.
    @Test func sv7TooLargeHalvesTheBatch() async throws {
        let seen = Seen([])
        StubServer.catchAll = true
        StubServer.reply = Self.recording(seen) { _, path, body in
            guard path == "/v1/sync/push" else { return (200, "{}") }
            let count = (body["changes"] as? [Any])?.count ?? 0
            return count > 80 ? (413, #"{"error":{"code":"too_large","message":"Too much at once"}}"#) : (200, "{}")
        }
        URLProtocol.registerClass(StubServer.self)
        defer { URLProtocol.unregisterClass(StubServer.self); StubServer.reset() }

        let (sync, store, userID) = engine()
        defer { OfflineCache.remove(userID: userID) }
        #expect(await sync.ensureLoaded(inBackground: true))
        for i in 0..<300 {
            store.txns.append(Txn(id: "t\(i)", title: "Row \(i)", total: 100 + i, share: 100 + i, category: .food, source: "Manual", day: 2, minute: i))
        }
        await sync.save()
        let pushes = seen.value.filter { $0.path == "/v1/sync/push" }.map { ($0.body["changes"] as? [[String: Any]] ?? []) }
        let landed = Set(pushes.filter { $0.count <= 80 }.flatMap { $0 }.compactMap { $0["id"] as? String })
        #expect((0..<300).allSatisfy { landed.contains("t\($0)") })
        #expect(pushes.allSatisfy { $0.count > 1 })
        #expect(pushes.count < 12)
        #expect(sync.unsentCount() == 0)
    }

    /// SV10: 5,000 payments. A save after one change sends one record and rewrites only the small file of the copy,
    /// and keeping the copy holds up the main thread only briefly (the JSON is made in the background).
    @Test func sv10FiveThousandRowsWriteOnlyWhatChanged() async throws {
        let seen = Seen([])
        StubServer.catchAll = true
        StubServer.reply = Self.recording(seen) { _, _, _ in (200, "{}") }
        URLProtocol.registerClass(StubServer.self)
        defer { URLProtocol.unregisterClass(StubServer.self); StubServer.reset() }

        var records: [String: Any] = [:]
        for i in 0..<5_000 { records["txn/r\(i)"] = Self.txnRecord("r\(i)", title: "Payment \(i)", total: 100 + i) }
        let (sync, store, userID) = engine(records: records)
        defer { OfflineCache.remove(userID: userID) }
        let clock = ContinuousClock()
        let opened = await clock.measure { #expect(await sync.ensureLoaded(inBackground: true)) }
        #expect(store.txns.count == 5_000)
        #expect(sync.keepOfflineCopy())
        let recordsWritten = try #require(OfflineCache.modified(userID: userID, part: "records"))

        store.updateTxn("r42") { $0.title = "Lunch" }
        let saved = await clock.measure { await sync.save() }
        let kept = clock.measure { _ = sync.keepOfflineCopy(wait: false) }
        _ = OfflineCache.read(userID: userID)  // waits for the background write
        let pushed = seen.value.filter { $0.path == "/v1/sync/push" }.flatMap { $0.body["changes"] as? [[String: Any]] ?? [] }
        #expect(pushed.compactMap { $0["id"] as? String } == ["r42"])
        #expect(OfflineCache.modified(userID: userID, part: "records") == recordsWritten)
        print("SV10 with 5,000 rows: opened on the copy in \(opened), a save of one change in \(saved), the copy on the main thread in \(kept)")
        #expect(kept < .seconds(3))
        #expect(saved < .seconds(20))
    }

    /// SV4: a group expense the server turns down waits as a draft with the server's reason.
    @Test func sv4TurnedDownExpenseBecomesADraft() async throws {
        let seen = Seen([])
        StubServer.catchAll = true
        StubServer.reply = Self.recording(seen) { method, path, _ in
            if method == "POST", path.hasSuffix("/expenses") {
                return (400, #"{"error":{"code":"bad_request","message":"Someone in this expense is not in the group"}}"#)
            }
            return (200, "{}")
        }
        URLProtocol.registerClass(StubServer.self)
        defer { URLProtocol.unregisterClass(StubServer.self); StubServer.reset() }

        let groupID = UUID().uuidString.lowercased()
        let (sync, store, userID) = engine(group: (groupID, UUID().uuidString.lowercased(), 1, [:]))
        defer { OfflineCache.remove(userID: userID) }
        #expect(await sync.ensureLoaded(inBackground: true))
        #expect(store.groups[groupID] != nil)
        let id = store.addGroupExpense(groupID: groupID, title: "Dinner", amount: 1_200, paidBy: "me", splits: ["me": 1_200],
                                       category: .food, source: "Manual")
        await sync.save()
        let draft = try #require(store.groupDrafts.first)
        #expect(draft.id == id)
        #expect(draft.reason == "Someone in this expense is not in the group")
        #expect(draft.expense.title == "Dinner")
        #expect(!draft.isEdit)
        // It's counted as not saved (SV6), and kept in the copy on this iPhone.
        #expect(sync.unsentCount() >= 1)
        _ = sync.keepOfflineCopy()
        #expect((OfflineCache.read(userID: userID)?["drafts"] as? [Any])?.count == 1)
    }

    /// SY7: two people change the group's settings at once. The change goes with its version; the server's conflict
    /// is merged key by key and sent again on the server's version.
    @Test func sy7SettingsConflictIsMergedByKey() async throws {
        let seen = Seen([])
        let groupID = UUID().uuidString.lowercased()
        let me = UUID().uuidString.lowercased()
        let patches = Box(0)
        StubServer.catchAll = true
        StubServer.reply = Self.recording(seen) { method, path, _ in
            guard method == "PATCH", path == "/v1/groups/\(groupID)" else { return (200, "{}") }
            patches.value += 1
            if patches.value == 1 {
                // Someone else set the default split to 60/40 meanwhile, and a newer version added "theme".
                let server = #"{"id":"\#(groupID)","name":"Goa","colorIndex":0,"tripMode":false,"simplifyDebts":true,"defaultSplit":"%","countInSpending":true,"hasKitty":false,"budget":null,"extra":{"meta":"","presence":{},"memberOrder":["me"],"defaults":{"me":60},"who":{"me":"\#(me)"},"theme":"sea"},"deleted":false,"version":2}"#
                return (409, #"{"error":{"code":"conflict","message":"Someone else changed this group's settings","details":{"server":\#(server)}}}"#)
            }
            return (200, #"{"group":{"id":"\#(groupID)","version":3}}"#)
        }
        URLProtocol.registerClass(StubServer.self)
        defer { URLProtocol.unregisterClass(StubServer.self); StubServer.reset() }

        let (sync, store, userID) = engine(group: (groupID, me, 1, ["meta": "", "presence": [String: Any](), "memberOrder": ["me"], "who": ["me": me]]))
        defer { OfflineCache.remove(userID: userID) }
        #expect(await sync.ensureLoaded(inBackground: true))
        store.groups[groupID]?.meta = "Beach week"
        await sync.save()
        let sent = seen.value.filter { $0.method == "PATCH" && $0.path == "/v1/groups/\(groupID)" }.map(\.body)
        #expect(sent.count == 2)
        #expect(sent.first?["baseVersion"] as? Int == 1)
        let again = try #require(sent.last)
        #expect(again["baseVersion"] as? Int == 2)
        #expect(again["defaultSplit"] as? String == "%")
        let extra = try #require(again["extra"] as? [String: Any])
        #expect(extra["meta"] as? String == "Beach week")
        #expect(extra["theme"] as? String == "sea")
        #expect((extra["defaults"] as? [String: Any])?["me"] as? Int == 60)
    }

    /// SY8, SY5: a load says which group you were taken out of; and a group whose balance for you differs from the
    /// server's is loaded again in full, once.
    @Test func sy8sy5GoneGroupsAndBalancesThatDiffer() async throws {
        let seen = Seen([])
        let removed = UUID().uuidString.lowercased()
        let kept = UUID().uuidString.lowercased()
        let me = UUID().uuidString.lowercased()
        StubServer.catchAll = true
        StubServer.reply = Self.recording(seen) { method, path, _ in
            switch (method, path) {
            case ("GET", "/v1/me"): return (200, #"{"user":{"name":"Asha"}}"#)
            case ("GET", "/v1/sync/pull"): return (200, #"{"changes":[],"cursor":0,"hasMore":false}"#)
            case ("GET", "/v1/groups"):
                return (200, #"{"groups":[{"id":"\#(kept)","myMemberId":"\#(me)","myNet":50000,"name":"Flat"}]}"#)
            case ("POST", "/v1/groups/changes"):
                let group = #"{"group":{"id":"\#(kept)","name":"Flat","colorIndex":0,"tripMode":false,"simplifyDebts":true,"defaultSplit":"equal","countInSpending":true,"hasKitty":false,"budget":null,"extra":{},"deleted":false,"version":1},"members":[{"id":"\#(me)","name":"Asha","userId":null,"role":"owner","extra":{},"leftAt":null}],"expenses":[],"settlements":[],"cursor":5}"#
                return (200, #"{"groups":{"\#(kept)":\#(group)},"gone":{"\#(removed)":{"name":"Goa","reason":"removed"}}}"#)
            default: return (200, "{}")
            }
        }
        URLProtocol.registerClass(StubServer.self)
        defer { URLProtocol.unregisterClass(StubServer.self); StubServer.reset() }

        let (sync, store, userID) = engine(group: (removed, UUID().uuidString.lowercased(), 1, [:]))
        defer { OfflineCache.remove(userID: userID) }
        #expect(await sync.ensureLoaded(inBackground: true))
        #expect(store.groups[removed] != nil)
        await sync.start()
        // SY8: asked about the group it had, and told.
        let asked = seen.value.filter { $0.path == "/v1/groups/changes" }.map { $0.body["since"] as? [String: Any] ?? [:] }
        #expect(asked.first?[removed] != nil)
        #expect(store.groups[removed] == nil)
        #expect(store.confirm?.title == "No longer in a group")
        #expect(store.confirm?.message.contains("You were taken out of Goa.") == true)
        // SY5: ₹500 on the server, nothing here: loaded again from the start, and only once.
        #expect(asked.count == 2)
        #expect(asked.last?[kept] as? Int == 0)
    }
}
