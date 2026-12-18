import Foundation

/// Who's who in one shared group, on this iPhone.
///
/// Everyone in a group reads the same rows, but the app names people its own way: "me" is whoever holds the phone,
/// and contacts have ids of their own on each phone. The group's member rows are the names everyone shares, so
/// anything a phone writes that names a person goes with `who` (its name for them → their member row), and reading
/// it goes back through here. Rows from before `who` have only the writer's names: their "me" is the person who
/// made the row, never whoever is reading it.
struct SharedPeople {
    /// The member rows: the ones still in the group first, then by id, so every load reads them the same way.
    let rows: [JSON]
    /// Member row → the person here ("me" is you).
    private(set) var personFor: [String: String] = [:]
    /// Person here → the member row to write them as.
    private(set) var memberFor: [String: String] = [:]
    /// A contact's id on the phone that added them → their member row.
    private var contacts: [String: String] = [:]
    /// Account → its member row.
    private var memberOfUser: [String: String] = [:]
    /// The row of whoever made the group.
    private var maker: String?
    /// The account reading this, to tell its own expenses from other people's.
    private let myUserID: String?

    /// `known`: who each account is on this iPhone, so the same friend is one person in every group.
    init(members: [JSON], myMemberID: String?, myUserID: String?, kittyID: String, known: [String: String] = [:]) {
        rows = members.filter { $0["id"] is String }.sorted { Self.rank($0) < Self.rank($1) }
        self.myUserID = myUserID
        var owner: String?
        for row in rows {
            guard let memberID = row["id"] as? String else { continue }
            let extra = row["extra"].flatMap { try? Wire.decode(MemberExtra.self, from: $0) } ?? MemberExtra()
            let userID = row["userId"] as? String
            let madeGroup = extra.creator == true || extra.personId == "me"
            let contact = extra.personId == "me" ? nil : extra.personId

            let person: String
            if memberID == myMemberID || (userID != nil && userID == myUserID) {
                person = "me"
            } else if row["role"] as? String == "kitty" {
                person = kittyID
            } else {
                // Their account says who they are everywhere; without one, the contact they were added as.
                let wanted = userID.flatMap { known[$0] } ?? contact ?? userID ?? memberID
                // Two rows can't be one person here: the second goes by its own row.
                person = memberFor[wanted] == nil ? wanted : memberID
            }
            personFor[memberID] = person
            // You left and came back: your old row still reads as you, but only the current one is written to.
            if memberID == myMemberID || memberFor[person] == nil { memberFor[person] = memberID }
            if let contact, contacts[contact] == nil { contacts[contact] = memberID }
            if let userID, memberOfUser[userID] == nil { memberOfUser[userID] = memberID }
            if madeGroup, maker == nil { maker = memberID }
            if row["role"] as? String == "owner", owner == nil { owner = memberID }
        }
        maker = maker ?? owner
    }

    private static func rank(_ row: JSON) -> (Int, String) {
        (row["leftAt"] is String ? 1 : 0, row["id"] as? String ?? "")
    }

    /// The person here that a shared row calls `id`. `who` came with the row; `writer` is the account that made it
    /// (nil for the group's own row: whoever made the group). Nil when nobody in the group fits.
    func person(_ id: String, who: [String: String]?, writer: String? = nil) -> String? {
        if let member = who?[id], let person = personFor[member] { return person }
        if id == "me" {
            let member = writer == nil ? maker : writer.flatMap { memberOfUser[$0] }
            return member.flatMap { personFor[$0] }
        }
        return personFor[id] ?? contacts[id].flatMap { personFor[$0] } ?? (memberFor[id] == nil ? nil : id)
    }

    /// `who` for the people a row names, from this group's member rows (`memberFor`).
    static func who(_ people: some Sequence<String>, in members: [String: String]) -> [String: String] {
        var out: [String: String] = [:]
        for person in people { if let member = members[person] { out[person] = member } }
        return out
    }

    // MARK: Expenses

    /// An expense as the backend sends it, with everyone in it as they're known here.
    @MainActor
    func expense(_ e: JSON, id: String, groupID: String) -> GroupExpense {
        let extra = e["extra"].flatMap { try? Wire.decode(ExpenseExtra.self, from: $0) } ?? ExpenseExtra()
        let writer = e["createdBy"] as? String ?? ""
        func here(_ person: String) -> String? { self.person(person, who: extra.who, writer: writer) }
        func flows(_ key: String) -> [String: Int] {
            var out: [String: Int] = [:]
            for row in e[key] as? [JSON] ?? [] {
                guard let member = row["memberId"] as? String else { continue }
                out[personFor[member] ?? member, default: 0] += (row["amount"] as? NSNumber)?.intValue ?? 0
            }
            // Whole rupees that add up to the amount, even from an older row with paise in it (GE11).
            return AppStore.wholeRupees(out, total: Paise.rupees(e["amount"]))
        }
        let splits = flows("splits")
        let payers = flows("payers")
        let method = e["method"] as? String

        // Who paid comes from the payer rows, which everyone shares. The payments by method are only kept when
        // they say the same.
        var payments = extra.payments.compactMap { payment -> ExpensePayment? in
            guard let person = here(payment.person) else { return nil }
            var payment = payment
            payment.person = person
            payment.amount /= 100
            return payment
        }
        var paid: [String: Int] = [:]
        for payment in payments { paid[payment.person, default: 0] += payment.amount }
        if paid.filter({ $0.value != 0 }) != payers.filter({ $0.value != 0 }) {
            payments = payers.count < 2 ? [] : payers.sorted { $0.key < $1.key }.map {
                ExpensePayment(id: "\(id)-\($0.key)", person: $0.key, amount: $0.value, method: method ?? "UPI")
            }
        }
        let most = payers.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
        let paidBy = extra.paidBy.flatMap { here($0) }.flatMap { payers[$0] == nil ? nil : $0 } ?? most ?? "me"

        let date = DayCalendar.parse(e["spentOn"] as? String ?? "")
        let items = (e["items"] as? [JSON] ?? []).map { item -> JSON in
            var item = item
            item["price"] = Paise.rupees(item["price"])
            if let people = item["people"] as? [String] { item["people"] = people.compactMap { here($0) } }
            return item
        }
        var expense = GroupExpense(
            id: id, groupID: groupID, title: e["title"] as? String ?? "", amount: Paise.rupees(e["amount"]),
            paidBy: paidBy, splits: splits, day: date.day,
            category: (e["category"] as? String).flatMap(Category.init(rawValue:)) ?? .other, monthsAgo: date.monthsAgo)
        expense.note = e["note"] as? String ?? ""
        expense.method = method
        expense.payments = payments
        expense.items = (try? Wire.decode([ExpenseItem].self, from: items)) ?? []
        expense.extras = extra.extras / 100
        expense.discount = extra.discount / 100
        expense.currency = extra.currency
        expense.foreignAmount = extra.foreignAmount
        expense.reimbursed = extra.reimbursed
        expense.refunded = extra.refunded / 100
        expense.repeatMonthly = extra.repeatMonthly
        expense.repeatOf = extra.repeatOf
        expense.repeatHeld = extra.repeatHeld
        expense.receiptKey = e["receiptKey"] as? String
        if !writer.isEmpty, let mine = myUserID, writer != mine { expense.addedByOther = true }
        expense.addedByName = e["createdByName"] as? String
        return expense
    }

    /// An expense ready to send: its payers and splits by member row, and `who` for the other people it names
    /// (payments by method, who had what). Nil when someone who paid or owes has no member row yet.
    static func outgoing(_ row: JSON, members: [String: String]) -> JSON? {
        var body = row
        for key in ["payers", "splits"] {
            var flows: [JSON] = []
            for flow in row[key] as? [JSON] ?? [] {
                guard let person = flow["person"] as? String, let member = members[person] else { return nil }
                flows.append(["memberId": member, "amount": flow["amount"] ?? 0])
            }
            body[key] = flows
        }
        var extra = row["extra"] as? JSON ?? [:]
        var named = Set((extra["payments"] as? [JSON] ?? []).compactMap { $0["person"] as? String })
        if let paidBy = extra["paidBy"] as? String { named.insert(paidBy) }
        for item in row["items"] as? [JSON] ?? [] { named.formUnion(item["people"] as? [String] ?? []) }
        let who = Self.who(named, in: members)
        if !who.isEmpty { extra["who"] = who }
        body["extra"] = extra
        return body
    }

    // MARK: The group's own details

    /// The order of the cards and who was there when, with everyone as they're known here.
    func groupExtra(_ row: JSON) -> GroupExtra {
        var extra = row["extra"].flatMap { try? Wire.decode(GroupExtra.self, from: $0) } ?? GroupExtra()
        let who = extra.who
        extra.memberOrder = extra.memberOrder.compactMap { self.person($0, who: who) }
        var presence: [String: DayRange] = [:]
        for (id, range) in extra.presence { if let here = self.person(id, who: who) { presence[here] = range } }
        extra.presence = presence
        if let defaults = extra.defaults {
            var here: [String: Int] = [:]
            for (id, value) in defaults { if let person = self.person(id, who: who) { here[person] = value } }
            extra.defaults = here
        }
        extra.who = nil
        return extra
    }

    /// The group's row ready to send: `who` for the people its details name.
    static func outgoing(group row: JSON, members: [String: String]) -> JSON {
        var body = row
        var extra = row["extra"] as? JSON ?? [:]
        let named = (extra["memberOrder"] as? [String] ?? []) + (extra["presence"] as? JSON ?? [:]).keys
            + (extra["defaults"] as? JSON ?? [:]).keys
        let who = Self.who(named, in: members)
        if !who.isEmpty { extra["who"] = who }
        body["extra"] = extra
        return body
    }
}
