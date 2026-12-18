import Foundation
import Testing
@testable import VeyaMoney

/// Wren on Past months and on the financial picture, as on every other insight screen, and the picture in what Wren
/// is told on every question.
@MainActor
struct WrenInsightTests {
    private func row(_ amount: Int, ago: Int, kind: TxnKind = .expense, category: VeyaMoney.Category = .food) -> Txn {
        var t = Txn(id: UUID().uuidString, title: kind == .income ? "Salary" : "Swiggy", total: amount, share: amount,
                    category: category, source: "Cash", day: 5, minute: 600, status: .logged, monthsAgo: ago)
        t.kind = kind
        return t
    }

    private func store() -> AppStore {
        let store = AppStore()
        store.deletedAlerts = [:]
        for ago in 1...3 {
            store.txns.append(row(50_000, ago: ago, kind: .income, category: .other))
            store.txns.append(row(ago == 1 ? 30_000 : 15_000, ago: ago))
            store.txns.append(row(ago == 1 ? 9_000 : 1_000, ago: ago, category: .travel))
        }
        return store
    }

    @Test func pastMonthsPagesHaveWren() throws {
        let store = store()
        let months = [1, 2, 3]
        let overview = try #require(store.pastMonthsTopic(months))
        #expect(overview.take.contains("above your usual month"))
        #expect(overview.facts.contains(store.monthTitle(ago: 1)))
        let categories = try #require(store.pastCategoriesTopic(months))
        #expect(categories.take.hasPrefix("Food moved most: up"))
        let cash = try #require(store.pastCashFlowTopic(months))
        #expect(cash.take == "You kept something every one of these months.")
        // One month alone has nothing to compare.
        #expect(store.pastMonthsTopic([1]) == nil)
    }

    @Test func everyPicturePartHasWrenAndWrenKnowsThePicture() throws {
        let store = store()
        let overview = try #require(store.pictureTopic("overview"))
        #expect(overview.facts.contains("Net worth"))
        #expect(store.pictureTopic("monthly") != nil)
        #expect(store.pictureTopic("have") != nil)
        // Nothing owed: no card for it.
        #expect(store.pictureTopic("owe") == nil)
        let context = store.pictureContext
        #expect(context["netWorth"] != nil)
        #expect(context["incomeMonthly"] as? Int == 50_000)
        // Wren can offer the picture as a screen.
        #expect(AIAction(server: "openPicture") == .openPicture)
        #expect(AIAction.openPicture.serverName == "openPicture")
    }
}
