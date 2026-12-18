import Foundation
import Testing
@testable import VeyaMoney

/// Group membership, invites and large groups ("Veya Money: deeper edge cases"); the ids in each name are its rows.
@MainActor
struct DeepEdgeC2_Tests {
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

    // MARK: GE12

    @Test func GE12_aLongGroupComesDownPageByPageUntilNoneSaysMore() async throws {
        // A three-year flat share: 1,404 rows, 500 a page, and a small group alongside that's done in one.
        let total = 1_404
        var asked: [[String: Int]] = []
        var got: [String: Int] = [:]
        try await SyncEngine.pagedGroupChanges(["flat": 0, "trip": 7], ask: { cursors in
            asked.append(cursors)
            var replies: [String: [String: Any]] = [:]
            for (id, since) in cursors {
                if id == "trip" { replies[id] = ["expenses": [1, 2], "cursor": 9, "more": false]; continue }
                let end = min(total, since + SyncEngine.groupPage)
                replies[id] = ["expenses": Array(since..<end), "cursor": end, "more": end < total]
            }
            return replies
        }, each: { id, reply in
            got[id, default: 0] += (reply["expenses"] as? [Int])?.count ?? 0
        })
        #expect(got["flat"] == total)
        #expect(got["trip"] == 2)
        #expect(asked == [["flat": 0, "trip": 7], ["flat": 500], ["flat": 1_000]])
    }

    @Test func GE12_aServerWithoutPagesOrACursorThatStallsIsAskedOnce() async throws {
        var calls = 0
        try await SyncEngine.pagedGroupChanges(["a": 0, "b": 40], ask: { _ in
            calls += 1
            // "a" from a server without pages; "b" says more but its cursor didn't move.
            return ["a": ["cursor": 90], "b": ["cursor": 40, "more": true]]
        }, each: { _, _ in })
        #expect(calls == 1)
    }

    // MARK: GP5

    @Test func GP5_theGroupListSaysWhoPutYouInAGroup() {
        let summaries: [[String: Any]] = [
            ["id": "g1", "addedBy": ["userId": "u-asha", "name": "Asha"]],
            ["id": "g2", "addedBy": NSNull()],
            ["id": "g3"],
        ]
        let added = SyncEngine.addedBy(in: summaries)
        #expect(added == ["g1": SyncEngine.AddedBy(userID: "u-asha", name: "Asha")])
    }

    // MARK: GP10, GP11

    @Test func GP10_aGroupStopsAtAHundredAndSaysSo() {
        let store = makeStore()
        let ids = (0..<99).map { store.addPerson(named: "Person \($0)") }
        let flat = store.createGroup(name: "Hostel", colorIndex: 0, members: ids, tripMode: false)
        #expect(store.groupIsFull(flat))
        let late = store.addPerson(named: "Late")
        store.addMember(late, to: flat)
        #expect(store.groups[flat]?.members.contains(late) == false)
        #expect(store.groups[flat]?.members.count == AppStore.maxGroupMembers)
        // One out, one in.
        store.removeMember(ids[0], from: flat)
        store.addMember(late, to: flat)
        #expect(store.groups[flat]?.members.contains(late) == true)
    }

    @Test func GP11_namesAndUPIIDsAreCheckedAsTheServerChecksThem() {
        #expect(AppStore.memberName("  Rahul \n Sharma ") == "Rahul Sharma")
        #expect(AppStore.memberName("Ra\u{0007}hul") == "Rahul")
        #expect(AppStore.memberName("...") == nil)
        #expect(AppStore.memberName("   ") == nil)
        #expect(AppStore.memberName(String(repeating: "a", count: 80))?.count == 60)
        #expect(AppStore.memberName("अर्जुन") == "अर्जुन")
        #expect(AppStore.looksLikeUPI("rahul.s@okicici"))
        #expect(AppStore.looksLikeUPI(""))
        #expect(!AppStore.looksLikeUPI("rahul@12"))
        #expect(!AppStore.looksLikeUPI("r@okaxis"))
        #expect(!AppStore.looksLikeUPI("not a upi"))
    }

    @Test func GP11_aNameWithNothingReadableIsAddedAsSomeone() {
        let store = makeStore()
        let id = store.addPerson(named: "\u{0007}")
        #expect(store.people[id]?.name == "Someone")
    }

    // MARK: GP16

    @Test func GP16_aCodeFromTheInvitePageIsReadHoweverItIsPasted() {
        #expect(AppStore.inviteCode(from: "abcd2345") == "ABCD2345")
        #expect(AppStore.inviteCode(from: "Join us: https://veyamoney.in/invite/ABCD2345 see you") == "ABCD2345")
        #expect(AppStore.inviteCode(from: "hello") == nil)
    }
}
