import Foundation
import Testing
@testable import VeyaMoney

/// People who aren't on the app: added to a group by name as full members, matched by their invite link and never
/// by how their name is spelled (`Store/GroupPeople.swift`).
@MainActor
struct GroupPeopleTests {
    private func makeStore() -> AppStore {
        let store = AppStore()
        store.txns = []
        store.goals = []
        store.people = [:]
        store.groups = [:]
        store.notJoinedIn = [:]
        store.groupOrder = []
        store.groupExpenses = []
        store.settlements = []
        return store
    }

    private func group(_ store: AppStore, _ name: String) -> String {
        store.createGroup(name: name, colorIndex: 1, members: [], tripMode: false)
    }

    @Test func someoneAddedByNameIsAFullMemberWhoHasNotJoined() {
        let store = makeStore()
        let goa = group(store, "Goa trip")
        let id = store.addByName("  arnav   kumar ", to: goa)
        #expect(store.people[id]?.name == "arnav kumar")
        #expect(store.people[id]?.isGuest == false)
        #expect(store.people[id]?.accountID == nil)
        #expect(store.groups[goa]?.members == ["me", id])
        #expect(!store.hasJoined(id, in: goa))
        #expect(!store.hasApp(id))
        #expect(store.hasJoined("me", in: goa))
        // Found again by name whatever the case or spacing; a different name isn't them.
        #expect(store.contact(named: "ARNAV  Kumar")?.id == id)
        #expect(store.contact(named: "Arnav") == nil)
        #expect(store.contact(named: "arnav kumar", excluding: [id]) == nil)
        #expect(store.contact(named: "   ") == nil)
    }

    /// "Same Rahul?" answered yes: one person, in both groups, with one place in People.
    @Test func theSamePersonIsReusedAcrossGroups() {
        let store = makeStore()
        let goa = group(store, "Goa trip")
        let flat = group(store, "Flat")
        let rahul = store.addByName("Rahul", to: goa)
        #expect(store.addByName("rahul", as: rahul, to: flat) == rahul)
        #expect(store.people.count == 1)
        #expect(store.groups[flat]?.members.contains(rahul) == true)
        // Answered no: someone else of the same name.
        let other = store.addByName("Rahul", to: flat)
        #expect(other != rahul)
        #expect(store.people.count == 2)
        // Adding to a group they're already in changes nothing.
        store.addByName("Rahul", as: rahul, to: goa)
        #expect(store.groups[goa]?.members == ["me", rahul])
    }

    /// Joining is per group: the same person added by name to two groups, who joined one from its link, is still
    /// only a name in the other until they open that group's link.
    @Test func joiningOneGroupJoinsNoOther() {
        let store = makeStore()
        let goa = group(store, "Goa trip")
        let flat = group(store, "Flat")
        let arnav = store.addByName("Arnavv", to: goa)
        store.addByName("Arnavv", as: arnav, to: flat)
        #expect(!store.hasJoined(arnav, in: goa))
        #expect(!store.hasJoined(arnav, in: flat))

        // As a load reads it once they've used Goa trip's link: their account, and no one in their place in Flat.
        store.people[arnav]?.accountID = "account"
        store.notJoinedIn = [flat: [arnav]]
        #expect(store.hasApp(arnav))
        #expect(store.hasJoined(arnav, in: goa))
        #expect(!store.hasJoined(arnav, in: flat))
        // One person, so once in People.
        #expect(store.knownPeople.map(\.id) == [arnav])

        // Flat's own link, and they're in there too.
        store.notJoinedIn = [:]
        #expect(store.hasJoined(arnav, in: flat))
    }

    /// People is only people with the app: someone added by name isn't there until they've joined.
    @Test func someoneAddedByNameIsNotInPeopleUntilTheyJoin() {
        let store = makeStore()
        let goa = group(store, "Goa trip")
        let rahul = store.addByName("Rahul", to: goa)
        #expect(store.knownPeople.isEmpty)
        store.people[rahul]?.accountID = "account"
        #expect(store.knownPeople.map(\.id) == [rahul])
    }

    @Test func aUPIIDCanBeKeptForSomeoneWhoHasNotJoined() {
        let store = makeStore()
        let id = store.addByName("Dad", to: group(store, "Home"))
        #expect(store.setUPI(" dad@okhdfc ", for: id))
        #expect(store.people[id]?.upi == "dad@okhdfc")
        #expect(!store.setUPI("not a upi id", for: id))
        #expect(store.people[id]?.upi == "dad@okhdfc")
        #expect(store.setUPI("", for: id))
        #expect(store.people[id]?.upi == "")
        // People with the app set their own.
        store.people[id]?.accountID = "account"
        #expect(!store.setUPI("x@ybl", for: id))
        #expect(!store.setUPI("x@ybl", for: "me"))
    }

    /// The same name typed as a guest on two expenses becomes one member with one balance.
    @Test func oneOffGuestsOfTheSameNameBecomeOneMember() {
        let store = makeStore()
        let goa = group(store, "Goa trip")
        let first = store.addGuest(named: "Dad")
        let second = store.addGuest(named: "dad")
        store.groupExpenses = [
            GroupExpense(id: "e1", groupID: goa, title: "Cab", amount: 600, paidBy: first, splits: ["me": 300, first: 300], day: 1, category: .travel),
            GroupExpense(id: "e2", groupID: goa, title: "Lunch", amount: 400, paidBy: "me", splits: ["me": 200, second: 200], day: 2, category: .food),
        ]
        store.settlements = [Settlement(id: "s1", groupID: goa, from: second, to: "me", amount: 100, day: 3)]

        let found = store.guestsToMerge(goa)
        #expect(found.count == 1)
        #expect(Set(found[0].ids) == [first, second])
        store.makeMember(guests: found[0].ids, in: goa)

        let keep = found[0].ids[0]
        let gone = found[0].ids[1]
        #expect(store.people[keep]?.isGuest == false)
        #expect(store.people[gone] == nil)
        #expect(store.groups[goa]?.members.contains(keep) == true)
        let touched = store.groupExpenses.flatMap { Array($0.splits.keys) + Array($0.paidAmounts.keys) } + store.settlements.flatMap { [$0.from, $0.to] }
        #expect(!touched.contains(gone))
        #expect(store.groupExpenses.reduce(0) { $0 + ($1.splits[keep] ?? 0) } == 500)
        #expect(store.groupExpenses.reduce(0) { $0 + ($1.paidAmounts[keep] ?? 0) } == 600)
        #expect(store.settlements.first?.from == keep)
        #expect(store.guestsToMerge(goa).isEmpty)
    }

    @Test func anInviteCodeIsReadFromACodeOrALink() {
        #expect(AppStore.inviteCode(from: "ABCD2345") == "ABCD2345")
        #expect(AppStore.inviteCode(from: " abcd2345\n") == "ABCD2345")
        #expect(AppStore.inviteCode(from: "https://links.example.com/invite/abcd2345") == "ABCD2345")
        #expect(AppStore.inviteCode(from: "veyamoney://invite/ABCD2345") == "ABCD2345")
        #expect(AppStore.inviteCode(from: "hi") == nil)
        #expect(AppStore.inviteCode(from: "") == nil)
    }
}
