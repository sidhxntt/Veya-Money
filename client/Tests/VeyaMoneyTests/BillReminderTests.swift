import Foundation
import Testing
@testable import VeyaMoney

/// The bill and EMI reminders the phone schedules itself: 9 am on the due day and 3 days before, for what
/// isn't paid, over the next 40 days.
struct BillReminderTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return c
    }
    private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }
    private func bill(_ id: String, due: Int, paid: Bool = false) -> Bill {
        Bill(id: id, name: "Rent", amount: 25_000, due: due, paid: paid, source: "Added by you", repeats: "Monthly", category: .bills)
    }
    private func reminders(_ bills: [Bill], _ emis: [EMI] = [], now: Date) -> [Notifications.BillReminder] {
        Notifications.billReminders(bills: bills, emis: emis, now: now, calendar: calendar, amount: { "₹\($0)" })
    }

    @Test func dueDayAndThreeDaysBeforeAtNine() {
        let list = reminders([bill("b1", due: 20)], now: at(2026, 12, 3))
        // 17 and 20 December, then 17 and 20 January? January 17 is 45 days out: past the 40.
        #expect(list.map(\.fire) == [at(2026, 12, 17, 9), at(2026, 12, 20, 9)])
        #expect(list.map(\.title) == ["Rent is due in 3 days", "Rent is due today"])
        #expect(list[0].body == "₹25000 · tap to mark it paid")
        #expect(Set(list.map(\.id)).count == list.count)
    }

    @Test func paidThisMonthSkipsToNextMonth() {
        let list = reminders([bill("b1", due: 5, paid: true)], now: at(2026, 12, 1))
        #expect(list.map(\.fire) == [at(2027, 1, 2, 9), at(2027, 1, 5, 9)])
    }

    @Test func alreadyPastTodayIsLeftOut() {
        // 3 December, 12 noon: the 9 am "due today" has gone; next month's are there.
        let list = reminders([bill("b1", due: 3)], now: at(2026, 12, 3))
        #expect(list.first?.fire == at(2026, 12, 31, 9))
        #expect(!list.contains { $0.fire < at(2026, 12, 3) })
    }

    @Test func the31stFallsOnTheLastDayOfAShortMonth() {
        let list = reminders([bill("b1", due: 31)], now: at(2027, 2, 1))
        #expect(list.contains { $0.fire == at(2027, 2, 28, 9) && $0.title.hasSuffix("today") })
    }

    @Test func emisStopWhenTheyArePaidOff() {
        let last = EMI(id: "e1", name: "Phone", amount: 2_000, day: 10, monthsLeft: 1)
        let done = EMI(id: "e2", name: "Bike", amount: 3_000, day: 10, monthsLeft: 0, paidThisMonth: true)
        let list = reminders([], [last, done], now: at(2026, 12, 1))
        // The last instalment this month, nothing after it, nothing for the one paid off.
        #expect(list.map(\.title) == ["Phone EMI is due in 3 days", "Phone EMI is due today"])
    }

    @Test func neverMoreThanFortyPending() {
        let many = (1...28).map { bill("b\($0)", due: $0) }
        #expect(reminders(many, now: at(2026, 12, 1)).count == 40)
    }
}
