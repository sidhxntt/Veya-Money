import Foundation
import Testing
@testable import VeyaMoney

/// One group read on three phones: Asha made it, Bilal joined as the contact she'd added, Chitra joined as someone
/// new. Everyone has to see the same people paying and owing the same money, each with their own row as "me".
@MainActor
struct SharedGroupTests {
    private let asha = "u-asha", bilal = "u-bilal", chitra = "u-chitra"

    /// `legacy`: the maker's row as versions before `creator` wrote it.
    private func members(legacy: Bool = false) -> [JSON] {
        let maker: JSON = legacy ? ["personId": "me"] : ["creator": true]
        return [
            row("m-asha", asha, "Asha", "owner", extra: maker),
            row("m-bilal", bilal, "Bilal", extra: ["personId": "c-bilal", "initials": "B"]),
            row("m-chitra", chitra, "Chitra"),
            row("m-kitty", nil, "Kitty", "kitty", extra: ["personId": "kitty-g"]),
        ]
    }

    private func row(_ id: String, _ user: String?, _ name: String, _ role: String = "member", left: String? = nil, extra: JSON = [:]) -> JSON {
        var row: JSON = ["id": id, "name": name, "role": role, "extra": extra]
        row["userId"] = user.map { $0 as Any } ?? NSNull()
        row["leftAt"] = left.map { $0 as Any } ?? NSNull()
        return row
    }

    private func phone(_ user: String, _ member: String, legacy: Bool = false, known: [String: String] = [:]) -> SharedPeople {
        SharedPeople(members: members(legacy: legacy), myMemberID: member, myUserID: user, kittyID: "kitty-g", known: known)
    }

    /// Rs 900 for dinner, split three ways, as the server sends it.
    private func dinner(payers: [(String, Int)], extra: JSON, items: [JSON] = [], by user: String) -> JSON {
        var row: JSON = ["id": "e", "title": "Dinner", "amount": 90_000, "category": "Food", "spentOn": "2026-12-10", "method": "UPI", "note": ""]
        row["createdBy"] = user
        row["extra"] = extra
        row["items"] = items
        row["payers"] = payers.map { flow("memberId", $0.0, $0.1) }
        row["splits"] = ["m-asha", "m-bilal", "m-chitra"].map { flow("memberId", $0, 30_000) }
        return row
    }

    private func flow(_ key: String, _ who: String, _ amount: Int) -> JSON {
        var flow: JSON = ["amount": amount]
        flow[key] = who
        return flow
    }

    private func payment(_ id: String, _ person: String, _ amount: Int, _ method: String, label: String = "") -> JSON {
        var payment: JSON = ["id": id, "person": person, "method": method, "label": label]
        payment["amount"] = amount
        return payment
    }

    private func fullExtra(_ changes: JSON) -> JSON {
        var extra = Wire.object(ExpenseExtra()) as? JSON ?? [:]
        for (key, value) in changes { extra[key] = value }
        return extra
    }

    @Test(arguments: [true, false]) func everyoneIsTheirOwnMe(legacy: Bool) {
        let a = phone(asha, "m-asha", legacy: legacy), b = phone(bilal, "m-bilal", legacy: legacy), c = phone(chitra, "m-chitra", legacy: legacy)
        #expect(a.personFor == ["m-asha": "me", "m-bilal": "c-bilal", "m-chitra": chitra, "m-kitty": "kitty-g"])
        #expect(b.personFor == ["m-asha": asha, "m-bilal": "me", "m-chitra": chitra, "m-kitty": "kitty-g"])
        #expect(c.personFor == ["m-asha": asha, "m-bilal": "c-bilal", "m-chitra": "me", "m-kitty": "kitty-g"])
        // What each phone calls "me" is written to its own row.
        #expect([a, b, c].map { $0.memberFor["me"] } == ["m-asha", "m-bilal", "m-chitra"])
    }

    /// The same account is the same person in every group, whatever this group's rows call them.
    @Test func everyAccountIsTheFriendYouAlreadyHave() {
        #expect(phone(bilal, "m-bilal", known: [asha: "c-asha"]).personFor["m-asha"] == "c-asha")
        #expect(phone(chitra, "m-chitra", known: [bilal: "my-bilal"]).personFor["m-bilal"] == "my-bilal")
    }

    /// The bug: `paidBy: "me"` read as whoever was looking.
    @Test func anOlderExpenseIsPaidByItsWriter() {
        let row = dinner(payers: [("m-asha", 90_000)], extra: fullExtra(["paidBy": "me"]), by: asha)
        let seen = phone(bilal, "m-bilal", legacy: true).expense(row, id: "e", groupID: "g")
        #expect(seen.paidBy == asha)
        #expect(seen.paidAmounts == [asha: 900])
        #expect(seen.splits == [asha: 300, "me": 300, chitra: 300])
        #expect(phone(asha, "m-asha", legacy: true).expense(row, id: "e", groupID: "g").paidAmounts == ["me": 900])
    }

    /// Edited by someone else on an older version, so "me" is the editor: the payer rows decide.
    @Test func thePayerRowsWinOverNames() {
        let row = dinner(payers: [("m-chitra", 90_000)], extra: fullExtra(["paidBy": "me"]), by: asha)
        #expect(phone(bilal, "m-bilal", legacy: true).expense(row, id: "e", groupID: "g").paidAmounts == [chitra: 900])
        let extra = fullExtra(["paidBy": "me", "payments": [payment("p", "me", 90_000, "Cash")]])
        let paid = dinner(payers: [("m-chitra", 60_000), ("m-asha", 30_000)], extra: extra, by: asha)
        #expect(phone(bilal, "m-bilal", legacy: true).expense(paid, id: "e", groupID: "g").paidAmounts == [chitra: 600, asha: 300])
    }

    /// Written on Bilal's phone, read on the other two: payments by method and items name the right people.
    @Test func anExpenseRoundTripsBetweenPhones() throws {
        let b = phone(bilal, "m-bilal"), a = phone(asha, "m-asha"), c = phone(chitra, "m-chitra")
        let payments = [payment("p1", "me", 60_000, "UPI", label: "Deposit"), payment("p2", asha, 30_000, "Cash")]
        var dosa: JSON = ["id": "i", "name": "Dosa", "price": 90_000]
        dosa["people"] = ["me", asha, chitra]
        var wire: JSON = [:]
        wire["extra"] = fullExtra(["paidBy": "me", "payments": payments])
        wire["items"] = [dosa]
        wire["payers"] = [flow("person", "me", 60_000), flow("person", asha, 30_000)]
        wire["splits"] = ["me", asha, chitra].map { flow("person", $0, 30_000) }
        let sent = try #require(SharedPeople.outgoing(wire, members: b.memberFor))
        var row = dinner(payers: [], extra: sent["extra"] as? JSON ?? [:], items: sent["items"] as? [JSON] ?? [], by: bilal)
        row["payers"] = sent["payers"]
        row["splits"] = sent["splits"]

        let onAsha = a.expense(row, id: "e", groupID: "g")
        #expect(onAsha.paidBy == "c-bilal")
        #expect(onAsha.paidAmounts == ["c-bilal": 600, "me": 300])
        #expect(onAsha.payments.map(\.label) == ["Deposit", ""])
        #expect(onAsha.items.first?.people == ["c-bilal", "me", chitra])
        let onChitra = c.expense(row, id: "e", groupID: "g")
        #expect(onChitra.paidAmounts == ["c-bilal": 600, asha: 300])
        #expect(onChitra.items.first?.people == ["c-bilal", asha, "me"])
        let back = b.expense(row, id: "e", groupID: "g")
        #expect(back.paidBy == "me")
        #expect(back.items.first?.people == ["me", asha, chitra])
    }

    @Test func someoneWithNoRowYetWaits() {
        #expect(SharedPeople.outgoing(["payers": [flow("person", "new", 1)]], members: ["me": "m"]) == nil)
    }

    @Test func whoWasThereWhenFollowsThePerson() throws {
        var details: JSON = ["meta": "Trip"]
        details["memberOrder"] = ["me", "c-bilal"]
        details["presence"] = ["me": ["from": 1, "to": 3]]
        let mine: JSON = ["extra": details]
        // Before `who`: the maker's phone wrote it.
        #expect(phone(bilal, "m-bilal", legacy: true).groupExtra(mine).presence == [asha: DayRange(from: 1, to: 3)])
        // Bilal's phone writes it, Asha's reads it.
        let sent = SharedPeople.outgoing(group: mine, members: phone(bilal, "m-bilal").memberFor)
        let read = phone(asha, "m-asha").groupExtra(sent)
        #expect(read.presence == ["c-bilal": DayRange(from: 1, to: 3)])
        #expect(read.meta == "Trip")
    }

    @Test func leavingAndComingBackIsStillYou() {
        var rows = members()
        rows.append(row("m-aaa-old", bilal, "Bilal", left: "2026-11-01T00:00:00Z", extra: ["personId": "c-bilal"]))
        let b = SharedPeople(members: rows, myMemberID: "m-bilal", myUserID: bilal, kittyID: "kitty-g")
        #expect(b.personFor["m-aaa-old"] == "me")
        #expect(b.memberFor["me"] == "m-bilal")
        // On Asha's phone the two rows stay apart, so neither share is lost.
        let a = SharedPeople(members: rows, myMemberID: "m-asha", myUserID: asha, kittyID: "kitty-g")
        #expect(a.personFor["m-bilal"] == "c-bilal")
        #expect(a.personFor["m-aaa-old"] == "m-aaa-old")
    }
}
