import Foundation
import Observation

/// Keeps AppStore and the backend in step.
///
/// On launch it signs in, pulls everything (personal records from /v1/sync, shared groups from
/// /v1/groups) and fills the store. After that it watches the store: a moment after anything changes it
/// works out what differs from what the server last saw and sends just that. The store's actions don't
/// know the server exists.
@MainActor
@Observable
final class SyncEngine {
    static let shared = SyncEngine()

    enum Phase: Equatable {
        case signedOut, loading, ready
        case failed(String)
    }

    private(set) var phase: Phase = .signedOut

    /// The demo account the backend seeds (`make up` / `make seed`). Outside production the server
    /// accepts its OTP_DEV_CODE for any number, so the prototype's sign-in buttons use this.
    static let demoPhone = "+919876543210"
    static let devCode = "123456"

    @ObservationIgnored private let api = APIClient.shared
    @ObservationIgnored private var store: AppStore { AppStore.shared }

    /// What the server has, as fingerprints, so a save only sends what changed.
    @ObservationIgnored private var sentRecords: [String: Data] = [:]
    @ObservationIgnored private var sentMe: Data?
    @ObservationIgnored private var sentGroups: [String: SentGroup] = [:]
    /// Each group's member row id for each person in it ("me" is you).
    @ObservationIgnored private var memberIDs: [String: [String: String]] = [:]

    @ObservationIgnored private var watching = false
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var saving = false
    @ObservationIgnored private var saveAgain = false
    @ObservationIgnored private var warned = false

    private struct SentGroup {
        var group = Data()
        var members: [String: Data] = [:]
        var expenses: [String: Data] = [:]
        var settlements: [String: Data] = [:]
    }

    // MARK: - Start

    /// Signs in if needed, then loads. Safe to call again (pull to refresh, retry).
    func start() async {
        guard phase != .loading else { return }
        phase = .loading
        do {
            if !api.isSignedIn { try await api.signIn(phone: Self.demoPhone, code: Self.devCode) }
            do {
                try await load()
            } catch let error as APIError where error.isUnauthorized {
                // The saved session is no longer valid (database reset, signed out elsewhere).
                api.signOut()
                try await api.signIn(phone: Self.demoPhone, code: Self.devCode)
                try await load()
            }
            phase = .ready
            watch()
        } catch {
            phase = .failed(Self.describe(error))
        }
    }

    /// Picks up what changed elsewhere (other devices, people in your groups). Saves first, so nothing
    /// made here in the last moment is lost when the store is refilled.
    func refresh() async {
        guard phase == .ready else { return }
        saveTask?.cancel()
        await save()
        await start()
    }

    /// Prototype sign-in for onboarding: signs in to the demo account and loads its data.
    func signIn() async -> Bool {
        if !api.isSignedIn {
            do { try await api.signIn(phone: Self.demoPhone, code: Self.devCode) } catch {
                phase = .failed(Self.describe(error))
                return false
            }
        }
        await start()
        return phase == .ready
    }

    /// Stops saving and forgets the session. Call before clearing the store, or the clear would be saved.
    func signOut() {
        phase = .signedOut
        saveTask?.cancel()
        sentRecords = [:]
        sentMe = nil
        sentGroups = [:]
        memberIDs = [:]
        api.signOut()
    }

    static func describe(_ error: Error) -> String {
        if let error = error as? APIError { return error.message }
        if (error as? URLError) != nil { return "Can't reach the server. Is the backend running?" }
        return error.localizedDescription
    }

    // MARK: - Load

    private func load() async throws {
        let meReply = try await api.send("GET", "/v1/me")
        let records = try await pullRecords()
        let groupList = try await api.send("GET", "/v1/groups")
        var groupRows: [(summary: JSON, changes: JSON)] = []
        for summary in groupList["groups"] as? [JSON] ?? [] {
            guard let id = summary["id"] as? String else { continue }
            groupRows.append((summary, try await api.send("GET", "/v1/groups/\(id)/changes?since=0")))
        }

        // Personal records, by entity.
        var byEntity: [String: [(id: String, data: Any)]] = [:]
        for change in records where (change["deleted"] as? Bool) != true {
            guard let entity = change["entity"] as? String, let id = change["id"] as? String, let data = change["data"] else { continue }
            byEntity[entity, default: []].append((id, Paise.fromServer(data)))
        }
        func list<T: Decodable>(_ entity: String, _ type: T.Type) -> [T] {
            let rows = (byEntity[entity] ?? []).sorted {
                (($0.data as? JSON)?["_order"] as? Int ?? .max, $0.id) < (($1.data as? JSON)?["_order"] as? Int ?? .max, $1.id)
            }
            return rows.compactMap { row in
                do { return try Wire.decode(type, from: row.data) } catch {
                    print("[sync] skipped \(entity)/\(row.id): \(error)")
                    return nil
                }
            }
        }
        func single(_ entity: String) -> Any? { byEntity[entity]?.first { $0.id == "me" }?.data }

        let store = self.store
        var settings = (single("settings").flatMap { try? Wire.decode(AppSettings.self, from: $0) }) ?? AppSettings()
        let extras = (single("settings").flatMap { try? Wire.decode(SettingsExtras.self, from: $0) }) ?? SettingsExtras()
        if let user = meReply["user"] as? JSON {
            settings.name = user["name"] as? String ?? settings.name
            settings.upi = user["upi"] as? String ?? ""
            settings.phone = Self.displayPhone(user["phone"] as? String) ?? settings.phone
            settings.gender = (user["gender"] as? String).flatMap(Gender.init(rawValue:)) ?? .unspecified
            settings.birthYear = user["birthYear"] as? Int
            store.memberSince = (user["createdAt"] as? String).flatMap(Self.serverDate)
        }
        store.settings = settings

        var people: [String: Person] = ["me": store.me]
        for person in list("person", Person.self) { people[person.id] = person }

        store.txns = list("txn", Txn.self).sorted { ($0.monthsAgo, -$0.sortKey) < ($1.monthsAgo, -$1.sortKey) }
        store.bills = list("bill", Bill.self)
        store.subscriptions = list("subscription", Subscription.self)
        store.lent = list("lent", LentItem.self)
        store.goals = list("goal", Goal.self)
        store.rules = list("rule", Rule.self)
        store.recurring = list("recurring", Recurring.self)
        var budgets: [Category: Int] = [:]
        for row in byEntity["budget"] ?? [] {
            guard let data = row.data as? JSON, let category = (data["category"] as? String).flatMap(Category.init(rawValue:)) else { continue }
            budgets[category] = data["limit"] as? Int ?? 0
        }
        store.budgets = budgets
        store.balances = extras.balances
        store.cashAtMonthStart = extras.cashAtMonthStart
        store.accountIncluded = extras.accountIncluded
        store.accountDigits = extras.accountDigits
        store.reminded = extras.reminded
        store.dismissedRecurring = extras.dismissedRecurring

        var planner = PlannerState()
        planner.incomes = list("income", Income.self)
        planner.emis = list("emi", EMI.self)
        planner.savings = list("savings", SavingsEntry.self)
        if let doc = single("plan").flatMap({ try? Wire.decode(PlanDoc.self, from: $0) }) { doc.apply(to: &planner) }
        store.planner = planner

        // Groups.
        var groups: [String: FinGroup] = [:]
        var expenses: [GroupExpense] = []
        var settlements: [Settlement] = []
        memberIDs = [:]
        for (summary, changes) in groupRows {
            guard let row = changes["group"] as? JSON, let groupID = row["id"] as? String, (row["deleted"] as? Bool) != true else { continue }
            let myMemberID = summary["myMemberId"] as? String
            var personFor: [String: String] = [:]   // member id → person id
            var current: [String] = []
            for member in changes["members"] as? [JSON] ?? [] {
                guard let memberID = member["id"] as? String else { continue }
                let role = member["role"] as? String ?? "member"
                let extra = (member["extra"]).flatMap { try? Wire.decode(MemberExtra.self, from: $0) } ?? MemberExtra()
                let personID: String
                if memberID == myMemberID {
                    personID = "me"
                } else if role == "kitty" {
                    personID = store.kittyID(groupID)
                    people[personID] = Person(id: personID, name: "Kitty", initials: "₹", upi: "", isGuest: true)
                } else {
                    personID = extra.personId ?? memberID
                    if people[personID] == nil {
                        let name = member["name"] as? String ?? "Someone"
                        people[personID] = Person(id: personID, name: name, initials: extra.initials ?? Self.initials(name),
                                                  upi: member["upi"] as? String ?? "", gender: extra.gender ?? .unspecified,
                                                  isGuest: role == "guest")
                    }
                }
                personFor[memberID] = personID
                memberIDs[groupID, default: [:]][personID] = memberID
                if member["leftAt"] is NSNull, role != "guest", role != "kitty" { current.append(personID) }
            }
            let extra = (row["extra"]).flatMap { try? Wire.decode(GroupExtra.self, from: $0) } ?? GroupExtra()
            let ordered = extra.memberOrder.filter(current.contains) + current.filter { !extra.memberOrder.contains($0) }
            let members = ["me"] + ordered.filter { $0 != "me" }
            groups[groupID] = FinGroup(
                id: groupID, name: row["name"] as? String ?? "Group", colorIndex: row["colorIndex"] as? Int ?? 0, members: members,
                tripMode: row["tripMode"] as? Bool ?? false, simplifyDebts: row["simplifyDebts"] as? Bool ?? true, meta: extra.meta,
                budget: (row["budget"] as? NSNumber).map { Paise.rupees($0) },
                defaultSplit: (row["defaultSplit"] as? String).flatMap(SplitDefault.init(rawValue:)) ?? .equal,
                countInSpending: row["countInSpending"] as? Bool ?? true, hasKitty: row["hasKitty"] as? Bool ?? false,
                presence: extra.presence)

            for e in changes["expenses"] as? [JSON] ?? [] where (e["deleted"] as? Bool) != true {
                guard let id = e["id"] as? String else { continue }
                if let expense = Self.expense(e, id: id, groupID: groupID, person: { personFor[$0] ?? $0 }) { expenses.append(expense) }
            }
            for s in changes["settlements"] as? [JSON] ?? [] where (s["deleted"] as? Bool) != true {
                guard let id = s["id"] as? String, let from = s["fromMember"] as? String, let to = s["toMember"] as? String else { continue }
                let extra = (s["extra"]).flatMap { try? Wire.decode(SettlementExtra.self, from: $0) } ?? SettlementExtra()
                settlements.append(Settlement(id: id, groupID: groupID, from: personFor[from] ?? from, to: personFor[to] ?? to,
                                              amount: Paise.rupees(s["amount"]), day: extra.day, monthsAgo: extra.monthsAgo,
                                              kind: extra.kind, note: s["note"] as? String ?? ""))
            }
        }
        store.people = people
        store.groups = groups
        store.groupOrder = extras.groupOrder.filter { groups[$0] != nil } + groups.keys.filter { !extras.groupOrder.contains($0) }.sorted()
        store.groupExpenses = expenses.sorted { ($0.monthsAgo, -$0.day) < ($1.monthsAgo, -$1.day) }
        store.settlements = settlements
        if store.selectedGroupID.map({ groups[$0] == nil }) ?? true { store.selectedGroupID = store.groupOrder.first }

        // What the server has now is exactly what was just loaded.
        sentRecords = personalRecords().mapValues { Wire.fingerprint($0.data) }
        sentMe = Wire.fingerprint(meDoc())
        sentGroups = groupWires().mapValues { wire in
            SentGroup(group: Wire.fingerprint(wire.group), members: wire.members.mapValues(Wire.fingerprint),
                      expenses: wire.expenses.mapValues(Wire.fingerprint), settlements: wire.settlements.mapValues(Wire.fingerprint))
        }
        store.resetChat()
        store.runRecurring(quiet: true)
    }

    private func pullRecords() async throws -> [JSON] {
        var since = 0
        var out: [JSON] = []
        while true {
            let page = try await api.send("GET", "/v1/sync/pull?since=\(since)&limit=1000")
            out += page["changes"] as? [JSON] ?? []
            since = page["cursor"] as? Int ?? since
            if (page["hasMore"] as? Bool) != true { return out }
        }
    }

    private static func expense(_ e: JSON, id: String, groupID: String, person: (String) -> String) -> GroupExpense? {
        let extra = (e["extra"]).flatMap { try? Wire.decode(ExpenseExtra.self, from: $0) } ?? ExpenseExtra()
        var splits: [String: Int] = [:]
        for s in e["splits"] as? [JSON] ?? [] {
            guard let member = s["memberId"] as? String else { continue }
            splits[person(member)] = Paise.rupees(s["amount"])
        }
        let payers = (e["payers"] as? [JSON] ?? []).compactMap { p -> (String, Int)? in
            guard let member = p["memberId"] as? String else { return nil }
            return (person(member), Paise.rupees(p["amount"]))
        }
        let date = DayCalendar.parse(e["spentOn"] as? String ?? "")
        let items = (e["items"] as? [JSON] ?? []).map { item -> JSON in
            var item = item
            item["price"] = Paise.rupees(item["price"])
            return item
        }
        var expense = GroupExpense(
            id: id, groupID: groupID, title: e["title"] as? String ?? "", amount: Paise.rupees(e["amount"]),
            paidBy: extra.paidBy ?? payers.max { $0.1 < $1.1 }?.0 ?? "me", splits: splits, day: date.day,
            category: (e["category"] as? String).flatMap(Category.init(rawValue:)) ?? .other, monthsAgo: date.monthsAgo)
        expense.note = e["note"] as? String ?? ""
        expense.method = e["method"] as? String
        expense.payments = extra.payments.map { var p = $0; p.amount /= 100; return p }
        expense.items = (try? Wire.decode([ExpenseItem].self, from: items)) ?? []
        expense.extras = extra.extras / 100
        expense.discount = extra.discount / 100
        expense.currency = extra.currency
        expense.foreignAmount = extra.foreignAmount
        expense.reimbursed = extra.reimbursed
        expense.refunded = extra.refunded / 100
        return expense
    }

    // MARK: - Watch

    /// Re-arms on every change, so it hears each one; saves are debounced.
    private func watch() {
        guard !watching else { return }
        watching = true
        observe()
    }

    private func observe() {
        let store = self.store
        withObservationTracking {
            _ = store.people; _ = store.groups; _ = store.groupOrder; _ = store.groupExpenses; _ = store.settlements
            _ = store.txns; _ = store.bills; _ = store.subscriptions; _ = store.budgets; _ = store.lent; _ = store.goals
            _ = store.rules; _ = store.recurring; _ = store.balances; _ = store.cashAtMonthStart; _ = store.settings
            _ = store.planner; _ = store.accountIncluded; _ = store.accountDigits; _ = store.reminded; _ = store.dismissedRecurring
        } onChange: {
            Task { @MainActor [weak self] in
                self?.scheduleSave()
                self?.observe()
            }
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            await self?.save()
        }
    }

    /// Sends everything that changed since the last save. One at a time; a change mid-save queues another.
    func save() async {
        guard phase == .ready else { return }
        if saving { saveAgain = true; return }
        saving = true
        var failures = 0
        failures += await saveMe()
        failures += await saveRecords()
        failures += await saveGroups()
        saving = false
        if failures > 0, !warned {
            warned = true
            store.showToast("Couldn't save some changes. They'll go with the next one.")
        } else if failures == 0 {
            warned = false
        }
        if saveAgain {
            saveAgain = false
            await save()
        }
    }

    // MARK: - Personal records

    /// Every personal record as the server stores it, keyed "entity/id". Money in paise.
    private func personalRecords() -> [String: (entity: String, id: String, data: Any)] {
        var out: [String: (entity: String, id: String, data: Any)] = [:]
        func put(_ entity: String, _ id: String, _ object: Any, order: Int? = nil) {
            var data = Paise.toServer(object)
            if let order, var dict = data as? JSON { dict["_order"] = order; data = dict }
            out["\(entity)/\(id)"] = (entity, id, data)
        }
        func putAll<T: Encodable & Identifiable>(_ entity: String, _ items: [T]) where T.ID == String {
            for (index, item) in items.enumerated() { put(entity, item.id, Wire.object(item), order: index) }
        }
        for txn in store.txns {
            var copy = txn
            copy.receipt = nil  // Photos go through /v1/uploads, not the record.
            put("txn", txn.id, Wire.object(copy))
        }
        putAll("bill", store.bills)
        putAll("subscription", store.subscriptions)
        putAll("lent", store.lent)
        putAll("goal", store.goals)
        putAll("rule", store.rules)
        putAll("recurring", store.recurring)
        putAll("income", store.planner.incomes)
        putAll("emi", store.planner.emis)
        putAll("savings", store.planner.savings)
        for person in store.people.values where person.id != "me" && !person.isGuest {
            put("person", person.id, Wire.object(person))
        }
        for (category, limit) in store.budgets {
            put("budget", category.rawValue, ["category": category.rawValue, "limit": limit])
        }
        put("plan", "me", Wire.object(PlanDoc(store.planner)))

        var extras = SettingsExtras()
        extras.balances = store.balances
        extras.cashAtMonthStart = store.cashAtMonthStart
        extras.accountIncluded = store.accountIncluded
        extras.accountDigits = store.accountDigits
        extras.reminded = store.reminded
        extras.dismissedRecurring = store.dismissedRecurring
        extras.groupOrder = store.groupOrder
        // One flat object: the server's push worker reads notifyBills / notifyGroups straight off it.
        var settings = Wire.object(store.settings) as? JSON ?? [:]
        for (key, value) in Wire.object(extras) as? JSON ?? [:] { settings[key] = value }
        put("settings", "me", settings)
        return out
    }

    private func saveRecords() async -> Int {
        let current = personalRecords()
        var changes: [(key: String, body: JSON, fingerprint: Data?)] = []
        for (key, record) in current {
            let fingerprint = Wire.fingerprint(record.data)
            if sentRecords[key] != fingerprint {
                changes.append((key, ["entity": record.entity, "id": record.id, "op": "upsert", "data": record.data], fingerprint))
            }
        }
        for key in sentRecords.keys where current[key] == nil {
            let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
            changes.append((key, ["entity": parts[0], "id": parts[1], "op": "delete"], nil))
        }
        guard !changes.isEmpty else { return 0 }
        var failures = 0
        for start in stride(from: 0, to: changes.count, by: 500) {
            let batch = Array(changes[start..<min(start + 500, changes.count)])
            do {
                try await api.send("POST", "/v1/sync/push", ["changes": batch.map(\.body)])
                for change in batch { sentRecords[change.key] = change.fingerprint }
            } catch {
                print("[sync] push failed: \(Self.describe(error))")
                failures += 1
            }
        }
        return failures
    }

    // MARK: - You

    private func meDoc() -> JSON {
        let s = store.settings
        return ["name": s.name, "upi": s.upi, "gender": s.gender.rawValue, "birthYear": s.birthYear ?? NSNull()]
    }

    private func saveMe() async -> Int {
        let doc = meDoc()
        let fingerprint = Wire.fingerprint(doc)
        guard fingerprint != sentMe else { return 0 }
        let s = store.settings
        var body: JSON = ["gender": s.gender.rawValue, "birthYear": s.birthYear ?? NSNull()]
        if !s.name.trimmingCharacters(in: .whitespaces).isEmpty { body["name"] = s.name }
        if s.upi.isEmpty { body["upi"] = NSNull() } else if s.upi.range(of: #"^[\w.\-]{2,}@[a-zA-Z]{2,}$"#, options: .regularExpression) != nil {
            body["upi"] = s.upi
        }
        do {
            try await api.send("PATCH", "/v1/me", body)
            sentMe = fingerprint
            return 0
        } catch {
            print("[sync] profile failed: \(Self.describe(error))")
            return 1
        }
    }

    // MARK: - Groups

    /// A group as the server stores it. People are app ids here; member row ids are filled in when sending.
    private struct GroupWire {
        var group: JSON
        var members: [String: JSON]
        var expenses: [String: JSON]
        var settlements: [String: JSON]
    }

    private func groupWires() -> [String: GroupWire] {
        var out: [String: GroupWire] = [:]
        for (groupID, group) in store.groups {
            let expenses = store.groupExpenses.filter { $0.groupID == groupID }
            let settlements = store.settlements.filter { $0.groupID == groupID }

            var extra = GroupExtra()
            extra.meta = group.meta
            extra.presence = group.presence
            extra.memberOrder = group.members
            let groupRow: JSON = [
                "name": group.name, "colorIndex": group.colorIndex, "tripMode": group.tripMode, "simplifyDebts": group.simplifyDebts,
                "defaultSplit": group.defaultSplit.rawValue, "countInSpending": group.countInSpending, "hasKitty": group.hasKitty,
                "budget": group.budget.map { Paise.from(rupees: $0) } ?? NSNull(), "extra": Wire.object(extra),
            ]

            // Everyone with money in the group needs a member row: members, guests, the kitty, people who left.
            var people = Set(group.members)
            for e in expenses { people.formUnion(e.paidAmounts.keys); people.formUnion(e.splits.keys) }
            for s in settlements { people.insert(s.from); people.insert(s.to) }
            if group.hasKitty { people.insert(store.kittyID(groupID)) }
            people.remove("me")
            var members: [String: JSON] = [:]
            for personID in people {
                let person = store.people[personID]
                let isKitty = store.isKitty(personID)
                let name = String((person?.name ?? (isKitty ? "Kitty" : "Someone")).prefix(60))
                var row: JSON = [
                    "name": name.isEmpty ? "Someone" : name,
                    "role": isKitty ? "kitty" : (person?.isGuest == true ? "guest" : "member"),
                    "extra": Wire.object(MemberExtra(personId: personID, initials: person?.initials, gender: person?.gender)),
                ]
                if let upi = person?.upi, !upi.isEmpty { row["upi"] = upi }
                members[personID] = row
            }

            var expenseRows: [String: JSON] = [:]
            for e in expenses {
                var extra = ExpenseExtra()
                extra.paidBy = e.paidBy
                extra.payments = e.payments.map { var p = $0; p.amount = Paise.from(rupees: p.amount); return p }
                extra.extras = Paise.from(rupees: e.extras)
                extra.discount = Paise.from(rupees: e.discount)
                extra.currency = e.currency
                extra.foreignAmount = e.foreignAmount
                extra.reimbursed = e.reimbursed
                extra.refunded = Paise.from(rupees: e.refunded)
                let items = (Wire.object(e.items) as? [JSON] ?? []).map { item -> JSON in
                    var item = item
                    item["price"] = Paise.from(rupees: (item["price"] as? Int) ?? 0)
                    return item
                }
                expenseRows[e.id] = [
                    "title": String(e.title.prefix(120)), "amount": Paise.from(rupees: e.amount), "category": e.category.rawValue,
                    "spentOn": DayCalendar.date(day: e.day, monthsAgo: e.monthsAgo), "method": e.method ?? NSNull(), "note": e.note,
                    "items": items, "extra": Wire.object(extra),
                    "payers": e.paidAmounts.sorted { $0.key < $1.key }.map { ["person": $0.key, "amount": Paise.from(rupees: $0.value)] },
                    "splits": e.splits.sorted { $0.key < $1.key }.filter { $0.value > 0 }
                        .map { ["person": $0.key, "amount": Paise.from(rupees: $0.value)] },
                ]
            }

            var settlementRows: [String: JSON] = [:]
            for s in settlements {
                let extra = SettlementExtra(kind: s.kind, day: s.day, monthsAgo: s.monthsAgo)
                settlementRows[s.id] = [
                    "from": s.from, "to": s.to, "amount": Paise.from(rupees: s.amount), "note": s.note, "extra": Wire.object(extra),
                ]
            }
            out[groupID] = GroupWire(group: groupRow, members: members, expenses: expenseRows, settlements: settlementRows)
        }
        return out
    }

    private func saveGroups() async -> Int {
        var failures = 0
        let wires = groupWires()
        for (groupID, wire) in wires.sorted(by: { $0.key < $1.key }) {
            var sent: SentGroup
            if let existing = sentGroups[groupID] {
                sent = existing
                let fingerprint = Wire.fingerprint(wire.group)
                if fingerprint != sent.group {
                    do {
                        try await api.send("PATCH", "/v1/groups/\(groupID)", wire.group)
                        sent.group = fingerprint
                    } catch { failures += fail("group \(groupID)", error) }
                }
            } else {
                // A new group, made with everyone already in it.
                let mine = memberIDs[groupID]?["me"] ?? UUID().uuidString.lowercased()
                var ids: [String: String] = ["me": mine]
                var body = wire.group
                body["id"] = groupID
                body["myMemberId"] = mine
                body["myExtra"] = Wire.object(MemberExtra(personId: "me"))
                body["members"] = wire.members.map { personID, row -> JSON in
                    var row = row
                    let id = memberIDs[groupID]?[personID] ?? UUID().uuidString.lowercased()
                    ids[personID] = id
                    row["id"] = id
                    return row
                }
                do {
                    try await api.send("POST", "/v1/groups", body)
                    memberIDs[groupID] = ids
                    sent = SentGroup(group: Wire.fingerprint(wire.group), members: wire.members.mapValues(Wire.fingerprint))
                } catch {
                    failures += fail("new group \(groupID)", error)
                    continue
                }
            }

            // People: add anyone new, update anyone whose details changed.
            for (personID, row) in wire.members.sorted(by: { $0.key < $1.key }) {
                let fingerprint = Wire.fingerprint(row)
                if let memberID = memberIDs[groupID]?[personID] {
                    guard sent.members[personID] != fingerprint else { continue }
                    do {
                        var patch = row
                        patch["role"] = nil
                        try await api.send("PATCH", "/v1/groups/\(groupID)/members/\(memberID)", patch)
                    } catch let error as APIError where error.status == 403 {
                        // People with the app edit their own details.
                    } catch {
                        failures += fail("member \(personID)", error)
                        continue
                    }
                    sent.members[personID] = fingerprint
                } else {
                    let memberID = UUID().uuidString.lowercased()
                    var body = row
                    body["id"] = memberID
                    do {
                        try await api.send("POST", "/v1/groups/\(groupID)/members", body)
                        memberIDs[groupID, default: [:]][personID] = memberID
                        sent.members[personID] = fingerprint
                    } catch { failures += fail("add member \(personID)", error) }
                }
            }

            // Expenses: new, edited, deleted.
            for (id, row) in wire.expenses.sorted(by: { $0.key < $1.key }) {
                let fingerprint = Wire.fingerprint(row)
                guard sent.expenses[id] != fingerprint else { continue }
                guard var body = resolve(row, in: groupID) else { failures += 1; continue }
                do {
                    if sent.expenses[id] == nil {
                        body["id"] = id
                        try await api.send("POST", "/v1/groups/\(groupID)/expenses", body)
                    } else {
                        try await api.send("PATCH", "/v1/groups/\(groupID)/expenses/\(id)", body)
                    }
                    sent.expenses[id] = fingerprint
                } catch { failures += fail("expense \(id)", error) }
            }
            for id in sent.expenses.keys where wire.expenses[id] == nil {
                do {
                    try await api.send("DELETE", "/v1/groups/\(groupID)/expenses/\(id)")
                    sent.expenses[id] = nil
                } catch { failures += fail("delete expense \(id)", error) }
            }

            // Settle-ups can't be edited, only added and removed.
            for (id, row) in wire.settlements.sorted(by: { $0.key < $1.key }) where sent.settlements[id] == nil {
                guard let from = row["from"] as? String, let to = row["to"] as? String,
                      let fromMember = memberIDs[groupID]?[from == "me" ? "me" : from], let toMember = memberIDs[groupID]?[to] else {
                    failures += 1
                    continue
                }
                var body = row
                body["from"] = nil
                body["to"] = nil
                body["id"] = id
                body["fromMember"] = fromMember
                body["toMember"] = toMember
                do {
                    try await api.send("POST", "/v1/groups/\(groupID)/settlements", body)
                    sent.settlements[id] = Wire.fingerprint(row)
                } catch { failures += fail("settle-up \(id)", error) }
            }
            for id in sent.settlements.keys where wire.settlements[id] == nil {
                do {
                    try await api.send("DELETE", "/v1/groups/\(groupID)/settlements/\(id)")
                    sent.settlements[id] = nil
                } catch { failures += fail("delete settle-up \(id)", error) }
            }

            // People taken out of the group (the app only allows it once they're settled).
            for personID in sent.members.keys where wire.members[personID] == nil {
                if let memberID = memberIDs[groupID]?[personID] {
                    do {
                        try await api.send("DELETE", "/v1/groups/\(groupID)/members/\(memberID)")
                    } catch { _ = fail("remove member \(personID)", error) }
                }
                sent.members[personID] = nil
            }
            sentGroups[groupID] = sent
        }

        // Groups deleted here. Only the owner can delete; anyone else leaves.
        for groupID in sentGroups.keys where wires[groupID] == nil {
            do {
                try await api.send("DELETE", "/v1/groups/\(groupID)")
            } catch let error as APIError where error.status == 403 {
                _ = try? await api.send("POST", "/v1/groups/\(groupID)/leave")
            } catch {
                failures += fail("delete group \(groupID)", error)
                continue
            }
            sentGroups[groupID] = nil
            memberIDs[groupID] = nil
        }
        return failures
    }

    /// Swaps app person ids for this group's member row ids in an expense.
    private func resolve(_ row: JSON, in groupID: String) -> JSON? {
        var body = row
        for key in ["payers", "splits"] {
            var flows: [JSON] = []
            for flow in row[key] as? [JSON] ?? [] {
                guard let person = flow["person"] as? String, let member = memberIDs[groupID]?[person] else { return nil }
                flows.append(["memberId": member, "amount": flow["amount"] ?? 0])
            }
            body[key] = flows
        }
        return body
    }

    private func fail(_ what: String, _ error: Error) -> Int {
        print("[sync] \(what) failed: \(Self.describe(error))")
        return 1
    }

    // MARK: - Helpers

    static func initials(_ name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first).map { String($0).uppercased() }
        return letters.isEmpty ? "?" : letters.joined()
    }

    /// "+919876543210" → "+91 98765 43210".
    /// A timestamp from the server, like "2026-11-15T09:30:12.345Z".
    static func serverDate(_ text: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }

    static func displayPhone(_ phone: String?) -> String? {
        guard let phone, phone.hasPrefix("+91"), phone.count == 13 else { return phone }
        let digits = phone.dropFirst(3)
        return "+91 \(digits.prefix(5)) \(digits.suffix(5))"
    }
}
