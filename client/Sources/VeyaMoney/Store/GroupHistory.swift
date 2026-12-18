import Foundation

/// A group's history from the server (R6): who added, edited, deleted or brought back what. And restoring a deleted
/// expense or group within 30 days (R5). The server keeps every change; these read it.
struct GroupEventLine: Identifiable, Hashable, Sendable {
    let id: String
    let text: String
    let date: Date?
    let expenseID: String?
}

/// An expense or settle-up deleted in the last 30 days, or a group you deleted.
struct DeletedItem: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let amount: Int
    let deletedAt: Date?
    /// A settle-up (GE8), brought back by its own route.
    var settleUp = false
}

extension AppStore {
    /// One line for an event, as the group's history shows it. Nil for ones nobody needs to read.
    nonisolated static func eventLine(kind: String, payload: [String: Any], actor: String, amount: (Int) -> String) -> String? {
        let title = payload["title"] as? String ?? "an expense"
        let money = (payload["amount"] as? NSNumber).map { " · " + amount(Paise.rupees($0)) } ?? ""
        switch kind {
        case "expense.added": return "\(actor) added \(title)\(money)"
        case "expense.edited": return "\(actor) edited \(title)\(money)"
        case "expense.deleted": return "\(actor) deleted \(title)"
        case "expense.restored": return "\(actor) brought back \(title)"
        case "settlement.added":
            let from = payload["from"] as? String ?? "Someone"
            let to = payload["to"] as? String ?? "someone"
            return "\(actor) recorded \(from) paying \(to)\(money)"
        case "settlement.deleted": return "\(actor) undid a settle-up"
        case "settlement.restored": return "\(actor) brought back a settle-up\(money)"
        case "member.added": return "\(actor) added \(payload["name"] as? String ?? "someone")"
        case "member.joined": return "\(payload["name"] as? String ?? actor) joined"
        case "member.left": return "\(actor) took someone out of the group"
        case "group.created": return "\(actor) made the group"
        case "group.updated": return "\(actor) changed the group's settings"
        case "group.restored": return "\(actor) brought the group back"
        default: return nil
        }
    }
}

extension SyncEngine {
    /// The group's history, newest first; one expense's when `expenseID` is given.
    func groupHistory(_ groupID: String, expenseID: String? = nil) async throws -> [GroupEventLine] {
        let path = "/v1/groups/\(groupID)/activity?limit=100" + (expenseID.map { "&expenseId=\($0)" } ?? "")
        let reply = try await APIClient.shared.send("GET", path)
        let mine = myMemberID(in: groupID)
        return (reply["events"] as? [JSON] ?? []).compactMap { event in
            guard let id = event["id"] as? String, let kind = event["kind"] as? String else { return nil }
            let payload = event["payload"] as? JSON ?? [:]
            let member = event["actorMemberId"] as? String
            let actor = member != nil && member == mine ? "You" : event["actorName"] as? String ?? "Someone"
            guard let text = AppStore.eventLine(kind: kind, payload: payload, actor: actor, amount: AppStore.shared.inr) else { return nil }
            return GroupEventLine(id: id, text: text, date: (event["createdAt"] as? String).flatMap(Self.serverDate),
                                  expenseID: payload["expenseId"] as? String)
        }
    }

    /// Expenses and settle-ups (GE8) deleted from the group in the last 30 days, newest first.
    func deletedExpenses(_ groupID: String) async throws -> [DeletedItem] {
        let reply = try await APIClient.shared.send("GET", "/v1/groups/\(groupID)/deleted")
        let settles: [DeletedItem] = (reply["settlements"] as? [JSON] ?? []).compactMap { row in
            guard let id = row["id"] as? String else { return nil }
            let from = row["from"] as? String ?? "Someone", to = row["to"] as? String ?? "someone"
            return DeletedItem(id: id, title: "\(from) paid \(to)", amount: Paise.rupees(row["amount"]),
                               deletedAt: (row["deletedAt"] as? String).flatMap(Self.serverDate), settleUp: true)
        }
        return (Self.deletedItems(reply["expenses"]) + settles).sorted { ($0.deletedAt ?? .distantPast) > ($1.deletedAt ?? .distantPast) }
    }

    /// Brings a settle-up back (with the other half of a "paid on behalf"), then reloads (GE8).
    func restoreSettlement(_ groupID: String, _ settlementID: String) async throws {
        try await APIClient.shared.send("POST", "/v1/groups/\(groupID)/settlements/\(settlementID)/restore")
        await refresh()
    }

    /// Groups you made and deleted in the last 30 days.
    func deletedGroups() async throws -> [DeletedItem] {
        let reply = try await APIClient.shared.send("GET", "/v1/groups/deleted")
        return Self.deletedItems(reply["groups"])
    }

    /// Brings an expense back, then reloads so it's in the group again.
    func restoreExpense(_ groupID: String, _ expenseID: String) async throws {
        try await APIClient.shared.send("POST", "/v1/groups/\(groupID)/expenses/\(expenseID)/restore")
        await refresh()
    }

    /// Deletes for good every group you made and deleted: Recently deleted, emptied.
    func purgeDeletedGroups() async throws {
        try await APIClient.shared.send("DELETE", "/v1/groups/deleted")
    }

    func restoreGroup(_ groupID: String) async throws {
        try await APIClient.shared.send("POST", "/v1/groups/\(groupID)/restore")
        await refresh()
    }

    static func deletedItems(_ value: Any?) -> [DeletedItem] {
        (value as? [JSON] ?? []).compactMap { row in
            guard let id = row["id"] as? String else { return nil }
            return DeletedItem(id: id, title: row["title"] as? String ?? row["name"] as? String ?? "Untitled",
                               amount: Paise.rupees(row["amount"] ?? row["total"]),
                               deletedAt: (row["deletedAt"] as? String).flatMap(serverDate))
        }
    }
}
