import Foundation

/// What starts afresh with each month. Bills and EMIs are unpaid again, incomes are still to come, a skipped entry
/// is back, "saved this month" is empty, subscriptions renew this month, and cash in hand carries over.
///
/// Those records hold a plain answer ("paid"), which is only true of one month. Each one syncs with the month it
/// speaks for (`forMonth`, "2026-12"; the same idea as `MonthStamp`), and a load in a later month starts it over.
/// Records from before `forMonth` speak for the month the server last stored them.
/// The server reads it too, for the 9 am reminders (`server/src/worker/reminders.ts`).
@MainActor
enum MonthRoll {
    static let key = "forMonth"
    /// The records that speak for one month (`settings` for the cash the month started with).
    static let entities: Set<String> = ["bill", "emi", "income", "recurring", "savings", "subscription", "settings"]

    /// Adds the month a record speaks for: the one the store is counting from.
    static func stamp(_ data: Any, entity: String) -> Any {
        guard entities.contains(entity), var row = data as? JSON else { return data }
        row[key] = DayCalendar.monthText(DayCalendar.anchor)
        return row
    }

    /// How many months ago a record spoke for. 0: it's about this month.
    static func passed(_ data: Any, savedIn: Int?) -> Int {
        let month = ((data as? JSON)?[key] as? String).flatMap { DayCalendar.month(from: $0) } ?? savedIn
        return month.map { max(0, DayCalendar.anchor - $0) } ?? 0
    }

    /// Unpaid and not skipped again. A quarterly, yearly or one-off bill from before they had a month (due every month
    /// then) counts from the month it was saved in.
    static func bill(_ bill: Bill, passed: Int) -> Bill {
        var bill = bill
        if bill.every != .monthly, bill.fromMonth == nil { bill.fromMonth = Bill.monthText(DayCalendar.anchor - passed) }
        if passed > 0 {
            bill.paid = false
            bill.skipped = nil
        }
        return bill
    }

    /// A one-off bill that was paid in an earlier month is over: it isn't loaded, and its record is deleted.
    static func billEnded(_ bill: Bill, passed: Int) -> Bool { passed > 0 && bill.paid && bill.every == .once }

    /// One that's fully paid off stays paid: there's nothing left to come out.
    static func emi(_ emi: EMI, passed: Int) -> EMI {
        var emi = emi
        if passed > 0, emi.monthsLeft > 0 { emi.paidThisMonth = false }
        if passed > 0 { emi.skipped = nil }
        return emi
    }

    /// Nil for a "Just this month" income once its month is over.
    static func income(_ income: Income, passed: Int) -> Income? {
        guard passed > 0 else { return income }
        guard income.frequency != .once else { return nil }
        var income = income
        income.receivedThisMonth = false
        return income
    }

    static func recurring(_ entry: Recurring, passed: Int) -> Recurring {
        var entry = entry
        if passed > 0 { entry.skipped = false }
        return entry
    }

    /// Nil once the month is over: what went into a goal stays on the goal itself.
    static func saving(_ entry: SavingsEntry, passed: Int) -> SavingsEntry? { passed > 0 ? nil : entry }

    /// "5 Dec" becomes "5 Jan" once January starts. One already set to next month's date stays. A yearly one keeps its
    /// month: it renews in December every year.
    static func subscription(_ sub: Subscription, passed: Int) -> Subscription {
        guard sub.yearly != true else { return sub }
        let parts = sub.renews.split(separator: " ")
        guard parts.count == 2, let day = Int(parts[0]), let named = Planner.monthNames.firstIndex(of: String(parts[1])) else { return sub }
        let saved = DayCalendar.anchor - passed
        // They renew monthly, so the date is in the month it was saved in or the one after; any other has passed.
        let ahead = (named - saved % 12 + 12) % 12
        let renews = ahead <= 1 ? saved + ahead : saved - 1
        guard renews < DayCalendar.anchor else { return sub }
        var sub = sub
        sub.renews = "\(day) \(Planner.monthNames[DayCalendar.anchor % 12])"
        return sub
    }
}

extension AppStore {
    /// Cash that came in less what went out in a month: ATM withdrawals and cash received, minus cash payments and
    /// cash paid into the bank.
    func cashFlow(monthsAgo: Int) -> Int {
        var cash = 0
        for t in txns where t.monthsAgo == monthsAgo && t.status == .logged {
            if t.kind == .atm { cash += t.total }
            if t.kind == .income && t.source == "Cash" { cash += t.total }
            if t.kind == .expense && t.source == "Cash" { cash -= t.total }
            if t.kind == .transfer && t.cashDeposit == true { cash -= t.total }
        }
        return cash
    }

    /// The cash this month started with, from what an earlier month started with: each month's leftover carries on.
    func cashCarriedOver(_ start: Int, months passed: Int) -> Int {
        guard passed > 0 else { return start }
        return (1...passed).reversed().reduce(start) { max(0, $0 + cashFlow(monthsAgo: $1)) }
    }
}
