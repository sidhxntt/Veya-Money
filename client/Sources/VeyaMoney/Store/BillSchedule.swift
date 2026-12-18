import Foundation

/// How often a bill comes round (`Bill.repeats`, as the bill screen shows it).
enum BillEvery: String, CaseIterable, Hashable, Sendable {
    case monthly = "Monthly"
    case quarterly = "Quarterly"
    case yearly = "Yearly"
    case once = "Once"

    /// Months between two due months; nil for a one-off.
    var step: Int? {
        switch self {
        case .monthly: return 1
        case .quarterly: return 3
        case .yearly: return 12
        case .once: return nil
        }
    }
}

/// Which months a bill is due in, and whether it's still owed: a quarterly, yearly or one-off bill is due only in
/// its own months (`fromMonth` is one of them), and a bill whose day has passed unpaid stays owed (overdue) until
/// it's paid or skipped for the month. The server's 9 am reminders read the same fields
/// (`server/src/worker/reminders.ts`).
extension Bill {
    var every: BillEvery { BillEvery(rawValue: repeats) ?? .monthly }

    /// A month index (year × 12 + month − 1) from "2026-12".
    static func monthIndex(_ text: String) -> Int? {
        let parts = text.split(separator: "-").prefix(2).compactMap { Int($0) }
        return parts.count == 2 && (1...12).contains(parts[1]) ? parts[0] * 12 + parts[1] - 1 : nil
    }

    static func monthText(_ index: Int) -> String { String(format: "%04d-%02d", index / 12, index % 12 + 1) }

    /// The due month it counts from. Nil when none was picked (bills from before): due every month, as then.
    var startMonth: Int? { fromMonth.flatMap(Self.monthIndex) }

    /// Due in this month (a month index).
    func isDue(inMonth month: Int) -> Bool {
        guard let start = startMonth else { return true }
        guard let step = every.step else { return month == start }
        return ((month - start) % step + step) % step == 0
    }

    /// Still to pay in this month: due in it (or a one-off from an earlier month that was never paid), not paid
    /// and not skipped. Its day may have passed: then it's overdue.
    func isOwed(inMonth month: Int) -> Bool {
        guard !paid, skipped != true else { return false }
        if every == .once, let start = startMonth { return start <= month }
        return isDue(inMonth: month)
    }

    /// Owed and its day has passed (`today` is the day of the month, `month` this month's index).
    func isOverdue(inMonth month: Int, today: Int) -> Bool {
        guard isOwed(inMonth: month) else { return false }
        if every == .once, let start = startMonth, start < month { return true }
        return due < today
    }

    /// The next month it's due in, from this one on.
    func nextDue(from month: Int) -> Int? {
        guard let start = startMonth else { return month }
        guard every.step != nil else { return start >= month ? start : nil }
        return (month..<(month + 12)).first { isDue(inMonth: $0) }
    }
}

extension EMI {
    /// This month's instalment is still to pay: not paid, not skipped, and the loan isn't finished.
    var isOwed: Bool { !paidThisMonth && skipped != true && monthsLeft > 0 }
    func isOverdue(today: Int) -> Bool { isOwed && day < today }
}

extension AppStore {
    /// This month as a month index (year × 12 + month − 1), as the store counts it.
    var monthIndex: Int { DayCalendar.anchor }

    func isOwed(_ bill: Bill) -> Bool { bill.isOwed(inMonth: monthIndex) }
    func isOverdue(_ bill: Bill) -> Bool { bill.isOverdue(inMonth: monthIndex, today: today) }

    /// Bills to show as still to pay: owed this month, overdue first, then by day.
    var billsOwed: [Bill] {
        bills.filter { isOwed($0) }.sorted { (isOverdue($0) ? 0 : 1, $0.due) < (isOverdue($1) ? 0 : 1, $1.due) }
    }

    /// Quarterly, yearly and one-off bills that aren't due this month.
    var billsLater: [Bill] {
        bills.filter { !$0.paid && $0.skipped != true && !$0.isOwed(inMonth: monthIndex) && $0.nextDue(from: monthIndex) != nil }
            .sorted { ($0.nextDue(from: monthIndex) ?? .max, $0.due) < ($1.nextDue(from: monthIndex) ?? .max, $1.due) }
    }

    /// "Mar 2027" for a month index.
    func monthLabel(_ index: Int) -> String {
        let name = Planner.monthNames[index % 12]
        return index / 12 == monthIndex / 12 ? name : "\(name) \(index / 12)"
    }

    /// The line under a bill in the lists: overdue, its day this month, or the month it's next due.
    func billLine(_ bill: Bill) -> (text: String, overdue: Bool) {
        let kind = bill.every == .monthly ? "" : "\(bill.every.rawValue) · "
        if isOverdue(bill) {
            if bill.every == .once, let start = bill.startMonth, start < monthIndex {
                return ("Overdue since \(bill.due) \(monthLabel(start))", true)
            }
            let late = today - bill.due
            return ("Overdue · was due \(bill.due) \(monthShort), \(late) day\(late == 1 ? "" : "s") ago", true)
        }
        if isOwed(bill) { return (kind + "\(weekday(bill.due)), \(bill.due) \(monthShort)", false) }
        if bill.paid { return (kind + "Paid this month", false) }
        if let next = bill.nextDue(from: monthIndex) { return (kind + "Next due \(bill.due) \(monthLabel(next))", false) }
        return (kind + "Done", false)
    }

    func emiLine(_ emi: EMI) -> String {
        if emi.paidThisMonth { return "Paid this month · \(emi.monthsLeft) left" }
        if emi.skipped == true { return "Skipped this month · \(emi.monthsLeft) left" }
        if emi.isOverdue(today: today) {
            let late = today - emi.day
            return "Overdue · was due \(emi.day) \(monthShort), \(late) day\(late == 1 ? "" : "s") ago · \(emi.monthsLeft) left"
        }
        return "\(weekday(emi.day)), \(emi.day) \(monthShort) · \(emi.monthsLeft) left · about \(inr(emi.leftToPay)) to go"
    }

    /// A loan's note, with "overdue" added when the note names a due date ("due 30 Nov") that has gone by. A loan
    /// keeps no date of its own, so this reads the one written in its note; a note without one is shown as it is.
    func lentLine(_ item: LentItem) -> (text: String, overdue: Bool) {
        guard !item.done,
              let found = item.note.range(of: #"due \d{1,2} [A-Za-z]{3}"#, options: [.regularExpression, .caseInsensitive]) else {
            return (item.note, false)
        }
        let parts = item.note[found].split(separator: " ")
        guard parts.count == 3, let day = Int(parts[1]),
              let month = Planner.monthNames.firstIndex(where: { $0.lowercased() == parts[2].lowercased() }) else {
            return (item.note, false)
        }
        // Months back from this one, 0 to 11. More than six back is read as a month still ahead (next year's).
        let back: Int = (DayCalendar.anchor % 12 - month + 12) % 12
        let passed: Bool = back == 0 ? day < today : back <= 6
        return passed ? (item.note + " · overdue", true) : (item.note, false)
    }

    /// "Monthly · renews 5 Dec", or "Yearly · renews 5 Mar · about ₹54 a month".
    func subscriptionLine(_ sub: Subscription) -> String {
        guard sub.yearly == true else {
            // Its day this month has gone by: say what happened and when it's next, not "renews" with a past date.
            if let day = renewalDay(sub), day < today {
                let next = "\(day) \(shortMonthName(ago: -1))"
                return subscriptionPaidThisMonth(sub) ? "Monthly · renewed \(sub.renews) · next \(next)"
                    : "Monthly · due \(sub.renews), not seen yet · next \(next)"
            }
            return "Monthly · renews \(sub.renews)"
        }
        return "Yearly · renews \(sub.renews) · about \(inr(sub.amount / 12)) a month"
    }

    // MARK: Skipping a month

    /// Not paying it this month (a bill you pay some other way, or that didn't come): it stops counting as due and
    /// reminding until next time.
    func skipBill(_ id: String, _ skip: Bool = true) {
        guard let index = bills.firstIndex(where: { $0.id == id }) else { return }
        bills[index].skipped = skip ? true : nil
        showToast(skip ? "\(bills[index].name) skipped this month" : "\(bills[index].name) is due again")
    }

    func skipEMI(_ id: String, _ skip: Bool = true) {
        guard let index = planner.emis.firstIndex(where: { $0.id == id }) else { return }
        planner.emis[index].skipped = skip ? true : nil
        showToast(skip ? "\(planner.emis[index].name) EMI skipped this month" : "\(planner.emis[index].name) EMI is due again")
    }

    /// Changes how often a bill repeats. One that isn't monthly counts from the month of its next due date.
    func setBillRepeats(_ id: String, _ every: BillEvery, from month: Int? = nil) {
        guard let index = bills.firstIndex(where: { $0.id == id }) else { return }
        bills[index].repeats = every.rawValue
        if every == .monthly {
            bills[index].fromMonth = nil
        } else {
            bills[index].fromMonth = Bill.monthText(month ?? bills[index].startMonth ?? monthIndex)
        }
    }
}
