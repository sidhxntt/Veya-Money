import Foundation
import Testing
@testable import VeyaMoney

/// The Logger home's Money in tile, and the Pocket's amount in dots (`HANDOFF-HOME-TWEAKS.md`).
@MainActor
struct HomeTweaksTests {
    private func row(_ store: AppStore, _ amount: Int, kind: TxnKind, monthsAgo: Int = 0) {
        var t = Txn(id: UUID().uuidString, title: "Row", total: amount, share: amount, category: .other, source: "Manual",
                    day: store.today, minute: 600, status: .logged, monthsAgo: monthsAgo)
        t.kind = kind
        if kind == .income { t.incomeType = .salary }
        store.txns.append(t)
    }

    /// Money in on the home tile: income in the last seven days. Not refunds, not spending, not last month's pay.
    @Test func moneyInTileCountsTheLastSevenDays() {
        let store = AppStore()
        store.txns = []
        row(store, 50_000, kind: .income)
        row(store, 20_000, kind: .income, monthsAgo: 1)
        row(store, 900, kind: .refund)
        row(store, 700, kind: .expense)
        #expect(store.weekIncome.count == 1)
        #expect(store.weekIncome.reduce(0) { $0 + $1.total } == 50_000)
        // The same rule as the month's money in.
        #expect(store.moneyIn(monthsAgo: 0) == 50_000)
    }

    /// The dots always know which text they are laid out for, so a drawing can tell when they haven't caught up
    /// and draw the text itself instead of an empty board.
    @Test func dotAmountKnowsWhatItShows() {
        let field = DotField()
        #expect(field.key == "")
        #expect(field.key != DotField.key("₹900", shift: 0))
        field.reset("₹900")
        #expect(field.key == DotField.key("₹900", shift: 0))
        #expect(!field.dots.isEmpty)
        #expect(field.dots.count == DotField.layout("₹900").count)
        field.settle("₹1,200", at: Date(), still: true)
        #expect(field.key == DotField.key("₹1,200", shift: 0))
        field.sweep()
        #expect(field.dots.count == DotField.layout("₹1,200").count)
        // At rest, every dot is lit.
        #expect(field.dots.allSatisfy { $0.state(at: .distantFuture).opacity == 1 })
    }
}
