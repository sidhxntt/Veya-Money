import SwiftUI

/// Single source of truth for the app. SyncEngine fills it from the backend on launch and saves
/// changes back, so a split in the Logger instantly updates group balances, budgets and Wren.
@Observable
@MainActor
final class AppStore {
    /// The one store. The app and the Shortcuts actions (bank SMS, alert emails, screenshots,
    /// quick log) share it, so a payment logged from an automation shows up straight away.
    static let shared = AppStore()

    // MARK: Calendar

    /// This month, "November", from the phone's clock.
    var monthName: String { monthFullName(ago: 0) }
    /// This month, "Nov".
    var monthShort: String { shortMonthName(ago: 0) }
    /// Today's day of the month. Reading it also watches `dayTick`, so a screen that shows "Due today", the days
    /// left or a "Today" heading draws again when the day turns.
    var today: Int {
        _ = dayTick
        return Calendar.india.component(.day, from: Date())
    }
    /// Counts the days that have turned while the app was open. Nothing else changes at an ordinary midnight, so
    /// without it Home kept yesterday's "Due today" and "14 days left" until something else redrew it.
    private(set) var dayTick = 0
    /// The day turned (India's midnight), or the clock was changed.
    func dayTurned() { dayTick &+= 1 }
    /// When your account was made, from the server.
    var memberSince: Date?

    // MARK: Data

    var people: [String: Person] = [:]
    var groups: [String: FinGroup] = [:]
    /// Group → the people in it whose place nobody has joined as, though they have the app (they joined another
    /// group). Joining is per group: each place is joined from that group's own link. From the server, on load.
    var notJoinedIn: [String: Set<String>] = [:]
    /// Group → person → where their UPI ID in that group came from (UP5). From the server, on load.
    var upiSources: [String: [String: UPISource]] = [:]
    var groupOrder: [String] = []
    var groupExpenses: [GroupExpense] = []
    /// Group expenses the server has as deleted (from the last load). A repeating expense's copy among them was
    /// taken out by someone for that month, so it isn't added again (`runGroupRepeats`).
    @ObservationIgnored var deletedGroupExpenseIDs: Set<String> = []
    var settlements: [Settlement] = []
    /// Group expenses the server turned down, kept on this iPhone with the reason until they're saved or let go (SV4).
    var groupDrafts: [GroupDraft] = []
    var txns: [Txn] = []
    var bills: [Bill] = []
    var subscriptions: [Subscription] = []
    var budgets: [Category: Int] = [:]
    var lent: [LentItem] = []
    var goals: [Goal] = []
    var rules: [Rule] = []
    /// Salary, rent and anything else that repeats; logged automatically on its day.
    var recurring: [Recurring] = []
    /// What each account last said its balance was, by `OwnAccount.id` ("hdfc-0937"), or by bank ("hdfc") when
    /// the alerts named no digits. Credit cards keep their limits on the card instead (`OwnAccount.card`).
    var balances: [String: AccountBalance] = [:]
    /// Cash in your wallet when the month started; ATM withdrawals add to it, cash spending takes from it.
    var cashAtMonthStart = 0
    var settings = AppSettings()
    /// Income, the money plan, EMIs and savings for Goals & plans (see MoneyPlan.swift).
    var planner = PlannerState()
    var accountIncluded: [AccountKey: Bool] = [:]
    /// Your accounts and cards (bank, last digits, kind), learnt from your own bank alerts.
    var accountDigits: OwnAccounts = []
    var reminded: Set<String> = []
    /// "Looks recurring" suggestions you said no to, by merchant.
    var dismissedRecurring: Set<String> = []
    /// Someone else's group expenses whose row you deleted from Home: your share isn't logged for them again (GE1).
    var unloggedShares: Set<String> = []
    /// Wallets, FASTags and prepaid cards whose top-ups count as spending (their own payments then don't), by
    /// `ParsedAlert.wallet` name. The rest: a top-up moves your money, and what's paid from it is the spending.
    var walletsSpentOnTopUp: Set<String> = []
    /// Account digits you said aren't yours when asked ("Is ••5555 yours?"), so it isn't asked again.
    var notOwnDigits: Set<String> = []
    /// Names and UPI IDs that are someone from your groups paying from another account (a parent's, a spouse's, a
    /// new UPI ID), learnt when you said so in review (`assignPerson`): `Ledger.aliasKey` → person id.
    var personAliases: [String: String] = [:]
    /// Hashes of alerts whose rows you deleted, and when, so the same alert pasted or sent again doesn't bring
    /// them back. Kept on this iPhone and synced with your settings, so another iPhone doesn't log it again.
    var deletedAlerts = AppStore.savedDeletedAlerts()
    var chat: [ChatMessage] = []
    /// Answers you kept from Wren (the tray on its bottom bar).
    var aiKept: [ChatMessage] = []

    // MARK: Kept figures (DerivedCache.swift): dropped as soon as what they're worked out from changes

    @ObservationIgnored var derivedSpend: [Int: [SpendEntry]] = [:]
    @ObservationIgnored var derivedSpendArmed = false
    @ObservationIgnored var derivedNets: [String: [String: Int]] = [:]
    @ObservationIgnored var derivedDebts: [String: [Debt]] = [:]
    @ObservationIgnored var derivedGroupsArmed = false

    // MARK: UI state

    var tab: AppTab = .logger
    /// Direction of the last tab switch, so the tab push slides the right way.
    var tabForward = true
    var planPath: [Route] = []
    var loggerPath: [Route] = []
    var groupsPath: [Route] = []
    var sheet: AppSheet?
    /// One-shot: the next new-goal form opens straight onto its goal ideas deck.
    var openGoalIdeas = false
    var confirm: ConfirmRequest?
    var selectedGroupID: String?
    var planMain: PlanMain = .plan
    var moneyPlanTab: MoneyPlanTab = .plan
    var planSection: PlanSection = .bills
    var planDay: Int?
    var loggerFilter: LoggerFilter = .all
    var groupTab: GroupTab = .activity

    /// Empty until SyncEngine loads your data.
    init() {}

    /// Forgets everything held in memory. Used when signing out; the server keeps your data.
    func clearAll() {
        people = [:]
        groups = [:]
        notJoinedIn = [:]
        upiSources = [:]
        groupOrder = []
        groupExpenses = []
        settlements = []
        groupDrafts = []
        selectedGroupID = nil
        txns = []
        bills = []
        subscriptions = []
        budgets = [:]
        lent = []
        goals = []
        rules = []
        recurring = []
        balances = [:]
        cashAtMonthStart = 0
        accountIncluded = [:]
        accountDigits = [:]
        memberSince = nil
        reminded = []
        dismissedRecurring = []
        unloggedShares = []
        walletsSpentOnTopUp = []
        notOwnDigits = []
        personAliases = [:]
        // They sync with the account now: the next one to sign in brings its own.
        keepDeletedAlerts([:])
        planner = PlannerState()
        settings = AppSettings()
        resetChat()
    }

    // MARK: - Formatting

    /// A figure as the app shows it: hidden (₹ ••••) while Hide amounts is on (Settings › Privacy).
    func inr(_ amount: Int) -> String {
        if settings.hideAmounts { return "₹ ••••" }
        return inrShown(amount)
    }

    /// The real figure, even with Hide amounts on: for what you send someone (a balance card, a reminder).
    func inrShown(_ amount: Int) -> String {
        let formatter = Formatters.amount(indian: settings.indianFormat, paise: settings.showPaise)
        let value = formatter.string(from: NSNumber(value: abs(amount))) ?? String(abs(amount))
        return "₹" + value
    }

    func dayLabel(_ day: Int) -> String {
        if day == today { return "Today" }
        if day == today - 1 { return "Yesterday" }
        return "\(day) \(monthShort)"
    }

    /// "Today", "Yesterday" or "12 Nov" this month; "28 Oct" for earlier months.
    func dayLabel(_ day: Int, monthsAgo: Int) -> String {
        monthsAgo == 0 ? dayLabel(day) : "\(day) \(shortMonthName(ago: monthsAgo))"
    }

    /// "October 2026".
    func monthTitle(ago monthsAgo: Int) -> String {
        Formatters.date("MMMM yyyy").string(from: date(day: 1, monthsAgo: monthsAgo))
    }

    /// "October", without the year.
    func monthFullName(ago monthsAgo: Int) -> String {
        Formatters.date("MMMM").string(from: date(day: 1, monthsAgo: monthsAgo))
    }

    // MARK: Dates across months

    /// This year, and this month counted from 0 (January). Dates in the app are a day of the month
    /// plus how many months back, counted from today.
    /// Both come from the month the store was loaded in (`DayCalendar.anchor`), the one every `monthsAgo` counts
    /// back from, not from the clock: over a month end the two can differ for a moment, and a row must never be
    /// labelled with a month it isn't stored in. The sync engine moves the anchor on when the month turns.
    private var calendarYear: Int { DayCalendar.anchor / 12 }
    private var calendarMonthIndex: Int { DayCalendar.anchor % 12 }
    private let monthSymbols = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// Short month name, `monthsAgo` months before the current one.
    func shortMonthName(ago monthsAgo: Int) -> String {
        monthSymbols[((calendarMonthIndex - monthsAgo) % 12 + 12) % 12]
    }

    /// Days since 1 Jan of this year, so dates from different months sort and subtract correctly.
    func ordinal(day: Int, monthsAgo: Int = 0) -> Int {
        let calendar = Calendar.india
        guard let start = calendar.date(from: DateComponents(year: calendarYear, month: 1, day: 1)),
              let month = calendar.date(byAdding: .month, value: calendarMonthIndex - monthsAgo, to: start),
              let date = calendar.date(byAdding: .day, value: day - 1, to: month) else { return day - 30 * monthsAgo }
        return calendar.dateComponents([.day], from: start, to: date).day ?? day
    }

    func ordinal(_ expense: GroupExpense) -> Int { ordinal(day: expense.day, monthsAgo: expense.monthsAgo) }

    var todayOrdinal: Int { ordinal(day: today) }

    /// "12 Nov" for an ordinal from `ordinal(day:monthsAgo:)`.
    func shortDate(_ ordinal: Int) -> String {
        let calendar = Calendar.india
        guard let start = calendar.date(from: DateComponents(year: calendarYear, month: 1, day: 1)),
              let date = calendar.date(byAdding: .day, value: ordinal, to: start) else { return "" }
        let parts = calendar.dateComponents([.month, .day], from: date)
        return "\(parts.day ?? 1) \(monthSymbols[((parts.month ?? 1) - 1 + 12) % 12])"
    }

    /// The start of today, for date pickers.
    var todayDate: Date {
        Calendar.india.startOfDay(for: Date())
    }

    /// The real date for an ordinal from `ordinal(day:monthsAgo:)`.
    func date(ordinal: Int) -> Date {
        let calendar = Calendar.india
        guard let start = calendar.date(from: DateComponents(year: calendarYear, month: 1, day: 1)) else { return todayDate }
        return calendar.date(byAdding: .day, value: ordinal, to: start) ?? todayDate
    }

    /// The ordinal for a real date (days since 1 Jan of this year).
    func ordinal(of date: Date) -> Int {
        let calendar = Calendar.india
        guard let start = calendar.date(from: DateComponents(year: calendarYear, month: 1, day: 1)) else { return 0 }
        return calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: date)).day ?? 0
    }

    /// The real date for a day-of-month some months back, for date pickers.
    func date(day: Int, monthsAgo: Int) -> Date {
        Calendar.india.date(from: DateComponents(year: calendarYear, month: calendarMonthIndex + 1 - monthsAgo, day: day)) ?? todayDate
    }

    /// A picked date as the app's day-of-month plus how many months back it is.
    func dayAndMonthsAgo(_ date: Date) -> (day: Int, monthsAgo: Int) {
        let parts = Calendar.india.dateComponents([.year, .month, .day], from: date)
        let monthsAgo = (calendarYear - (parts.year ?? calendarYear)) * 12 + (calendarMonthIndex + 1 - (parts.month ?? calendarMonthIndex + 1))
        return (parts.day ?? today, max(0, monthsAgo))
    }

    /// "Today", "Yesterday" or "12 Nov" for an ordinal.
    func dateLabel(_ ordinal: Int) -> String {
        if ordinal == todayOrdinal { return "Today" }
        if ordinal == todayOrdinal - 1 { return "Yesterday" }
        return shortDate(ordinal)
    }

    /// "Thu" for a day of this month.
    func weekday(_ day: Int) -> String {
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return names[Calendar.india.component(.weekday, from: date(day: day, monthsAgo: 0)) - 1]
    }

    /// "8:15 pm", or "20:15" on a phone set to the 24-hour clock (IN5): a minute of the day in India time, through
    /// the system's formatter rather than a hand-built string.
    func timeLabel(_ minute: Int) -> String {
        Self.clockTime(minute)
    }

    nonisolated static func clockTime(_ minute: Int, locale: Locale = .autoupdatingCurrent) -> String {
        let clamped = min(max(minute, 0), 24 * 60 - 1)
        let midnight = Calendar.india.startOfDay(for: Date(timeIntervalSince1970: 0))
        let time = midnight.addingTimeInterval(TimeInterval(clamped * 60))
        return time.formatted(Date.FormatStyle(time: .shortened, locale: locale, calendar: .india, timeZone: IndiaTime.zone))
    }

    // MARK: - People & groups

    var me: Person {
        Person(id: "me", name: settings.name, initials: settings.initials, upi: settings.upi, gender: settings.gender)
    }

    func name(_ personID: String) -> String {
        personID == "me" ? "You" : (people[personID]?.name ?? personID)
    }

    func initials(_ personID: String) -> String {
        personID == "me" ? settings.initials : (people[personID]?.initials ?? "?")
    }

    /// The UPI ID to pay someone on: the first of theirs, when they have several.
    func upi(_ personID: String) -> String {
        personID == "me" ? settings.mainUPI : (people[personID]?.mainUPI ?? "")
    }

    /// Your age this year, worked out from your birth year. Nil if you haven't said.
    var age: Int? { age(in: settings) }

    /// Sets your age (stored as a birth year, so it keeps up with the calendar). Nil clears it.
    func setAge(_ age: Int?) { settings.birthYear = birthYear(age: age) }

    /// The age a set of settings gives (e.g. Edit profile's unsaved draft).
    func age(in settings: AppSettings) -> Int? { settings.birthYear.map { calendarYear - $0 } }

    /// The birth year that makes you this age this year.
    func birthYear(age: Int?) -> Int? {
        age.map { calendarYear - min(max($0, LifeStage.ages.lowerBound), LifeStage.ages.upperBound) }
    }

    var lifeStage: LifeStage? { age.map(LifeStage.init(age:)) }

    func gender(_ personID: String) -> Gender {
        personID == "me" ? settings.gender : (people[personID]?.gender ?? .unspecified)
    }

    func swatch(person personID: String) -> Swatch {
        let keys = ["me"] + people.keys.filter { $0 != "me" }.sorted()
        let index = keys.firstIndex(of: personID) ?? 0
        return Theme.personPalette[index % Theme.personPalette.count]
    }

    /// Signs out and sends the person back through onboarding. Their data stays on the server.
    func logOut() {
        SyncEngine.shared.signOut()
        CaptureLog.shared.cancelAllNudges()
        clearAll()
        goTab(.logger)
        AppLock.shared.follow(false)
        AlertPrints.clear()
        AppleCredential.userID = nil
        GoogleCredential.refreshToken = nil
        // An invite opened but not answered was for whoever was signed in then.
        PendingInvite.code = nil
        UserDefaults.standard.set(false, forKey: onboardingDoneKey)
    }

    /// Log out from Profile: sends anything not saved yet, ends this session on the server and stops push
    /// to this iPhone, then clears the phone. (`logOut` alone is for a session the server already ended.)
    func logOutHere() {
        Task { @MainActor in
            await SyncEngine.shared.endSession()
            logOut()
        }
    }

    /// SV6: Log out in Profile. Tries to save first; anything still not saved (no connection) is counted, and the
    /// question says how many changes logging out would lose.
    func askToLogOut() {
        Task { @MainActor in
            let sync = SyncEngine.shared
            if sync.unsentCount() > 0 { await sync.saveNow() }
            let unsent = sync.unsentCount()
            guard unsent > 0 else {
                ask("Log out?", "Everything you've logged stays in your account. Sign in again to see it.", action: "Log out") {
                    self.logOutHere()
                }
                return
            }
            let what = unsent == 1 ? "1 change hasn\u{2019}t" : "\(unsent) changes haven\u{2019}t"
            ask("\(what) been saved", "They\u{2019}re only on this iPhone, and logging out deletes them. Connect to the internet and they\u{2019}ll be saved to your account on their own.",
                action: "Log out anyway") {
                self.logOutHere()
            }
        }
    }

    /// Deletes the account on the server (everything logged, planned and shared), then logs out.
    func deleteAccount() {
        Task { @MainActor in _ = await deleteAccountNow() }
    }

    /// A delete was sent in this run, so a 401 on the next try means the first one went through (AC7).
    private static var deleteTried = false

    /// The same, for a button that waits on it: true once it's gone (and logging out has started), false if the
    /// server said no (a toast says why).
    func deleteAccountNow() async -> Bool {
        let triedBefore = Self.deleteTried
        Self.deleteTried = true
        do {
            try await APIClient.shared.send("DELETE", "/v1/me")
        } catch let error as APIError where error.isUnauthorized && triedBefore {
            // AC7: an earlier try reached the server but its answer was lost; the account is gone, and its session with it.
            Log.auth.notice("Delete answered 401 after an earlier try: the account is already gone")
        } catch {
            showToast(SyncEngine.describe(error))
            return false
        }
        // Long enough to read "Account deleted" on the button, then out.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            showToast("Account and data deleted")
            logOut()
        }
        return true
    }

    /// Prepare the slide direction, then switch tabs with a push.
    func switchTab(_ newTab: AppTab) {
        guard newTab != tab || !currentPath.isEmpty else { return }
        let from = Theme.tabOrder.firstIndex(of: tab) ?? 0
        let to = Theme.tabOrder.firstIndex(of: newTab) ?? 0
        tabForward = to >= from
        // Let one frame render with the new direction so both screens slide the same way.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(20))
            withAnimation(.smooth(duration: 0.45)) { self.goTab(newTab) }
        }
    }

    var orderedGroups: [FinGroup] { groupOrder.compactMap { groups[$0] } }

    var contacts: [Person] {
        people.values.filter { $0.id != "me" && !$0.isGuest }.sorted { $0.name < $1.name }
    }

    /// The people with Veya Money you've been in a group with: who a new group suggests.
    var knownPeople: [Person] { contacts.filter { $0.accountID != nil } }

    /// Your groups this person is in now, in the order of the Groups tab.
    func sharedGroups(with person: String) -> [FinGroup] { orderedGroups.filter { $0.members.contains(person) } }

    // MARK: - Money model

    /// Net balance per member: positive = gets money back.
    func nets(_ groupID: String) -> [String: Int] {
        trackGroupInputs()
        if let kept = derivedNets[groupID] { return kept }
        let net = workOutNets(groupID)
        derivedNets[groupID] = net
        return net
    }

    private func workOutNets(_ groupID: String) -> [String: Int] {
        guard let group = groups[groupID] else { return [:] }
        var net: [String: Int] = [:]
        for member in group.members { net[member] = 0 }
        for expense in groupExpenses where expense.groupID == groupID {
            for (person, paid) in expense.paidAmounts { net[person, default: 0] += paid }
            for (person, part) in expense.splits { net[person, default: 0] -= part }
        }
        for s in settlements where s.groupID == groupID {
            net[s.from, default: 0] += s.amount
            net[s.to, default: 0] -= s.amount
        }
        return net
    }

    func myNet(_ groupID: String) -> Int { nets(groupID)["me"] ?? 0 }

    /// Who pays whom. With "simplify debts" on, balances are combined to need fewer payments.
    /// Pass `simplified` to work it out one way or the other regardless of the group's setting.
    func debts(_ groupID: String, simplified: Bool? = nil) -> [Debt] {
        trackGroupInputs()
        let key = groupID + (simplified.map { $0 ? "|simplified" : "|plain" } ?? "")
        if let kept = derivedDebts[key] { return kept }
        let out = workOutDebts(groupID, simplified: simplified)
        derivedDebts[key] = out
        return out
    }

    private func workOutDebts(_ groupID: String, simplified: Bool?) -> [Debt] {
        guard let group = groups[groupID] else { return [] }
        if simplified ?? group.simplifyDebts {
            let net = nets(groupID)
            // Biggest first, ties by id: dictionaries come out in a different order every time, and
            // without the tie-break equal balances were paired differently on each call, so who owes
            // whom (and how much) changed from one frame to the next.
            let order: ((id: String, amount: Int), (id: String, amount: Int)) -> Bool = {
                $0.amount != $1.amount ? $0.amount > $1.amount : $0.id < $1.id
            }
            var creditors = net.filter { $0.value > 0 }.map { (id: $0.key, amount: $0.value) }.sorted(by: order)
            var debtors = net.filter { $0.value < 0 }.map { (id: $0.key, amount: -$0.value) }.sorted(by: order)
            var out: [Debt] = []
            var i = 0, j = 0
            while i < debtors.count && j < creditors.count {
                let amount = min(debtors[i].amount, creditors[j].amount)
                if amount > 0 { out.append(Debt(from: debtors[i].id, to: creditors[j].id, amount: amount)) }
                debtors[i].amount -= amount
                creditors[j].amount -= amount
                if debtors[i].amount == 0 { i += 1 }
                if creditors[j].amount == 0 { j += 1 }
            }
            return out
        }
        var owe: [String: Int] = [:]
        func add(_ a: String, _ b: String, _ value: Int) { owe["\(a)|\(b)", default: 0] += value }
        for expense in groupExpenses where expense.groupID == groupID {
            // Each person's share is owed to the payers in proportion to what they paid, in whole rupees that add
            // up to the share, rounded the way the server does it (GE4).
            let paid = expense.paidAmounts
            for (person, part) in expense.splits {
                for (payer, amount) in Self.apportion(part, among: paid) where payer != person { add(person, payer, amount) }
            }
        }
        for s in settlements where s.groupID == groupID { add(s.from, s.to, -s.amount) }
        var seen: Set<String> = []
        var out: [Debt] = []
        for key in owe.keys.sorted() {
            let parts = key.split(separator: "|").map(String.init)
            guard parts.count == 2 else { continue }
            let pairKey = parts.sorted().joined(separator: "|")
            if seen.contains(pairKey) { continue }
            seen.insert(pairKey)
            let x = (owe["\(parts[0])|\(parts[1])"] ?? 0) - (owe["\(parts[1])|\(parts[0])"] ?? 0)
            if x > 0 { out.append(Debt(from: parts[0], to: parts[1], amount: x)) }
            if x < 0 { out.append(Debt(from: parts[1], to: parts[0], amount: -x)) }
        }
        return out
    }

    func myDebts(_ groupID: String) -> [Debt] {
        debts(groupID).filter { $0.from == "me" || $0.to == "me" }
    }

    /// When each of your open debts in a group started: the day the balance between you two last
    /// tipped the current way. Simplified debts can link people who never paid for each other, so
    /// those fall back to the other person's oldest expense since their last settle-up.
    func debtAges(_ groupID: String) -> [(debt: Debt, since: Int)] {
        let expenses = groupExpenses.filter { $0.groupID == groupID }.sorted { ordinal($0) < ordinal($1) }
        let paid = settlements.filter { $0.groupID == groupID }
        return myDebts(groupID).map { debt in
            let other = debt.from == "me" ? debt.to : debt.from
            let theyOwe = debt.to == "me"
            // What `other` owes you, change by change, oldest first.
            var events: [(day: Int, change: Int)] = []
            for e in expenses {
                let paid = e.paidAmounts
                let total = Double(max(1, paid.values.reduce(0, +)))
                if let mine = paid["me"], let part = e.splits[other] { events.append((ordinal(e), Int(Double(part) * Double(mine) / total))) }
                if let theirs = paid[other], let part = e.splits["me"] { events.append((ordinal(e), -Int(Double(part) * Double(theirs) / total))) }
            }
            for s in paid {
                if s.from == other && s.to == "me" { events.append((ordinal(day: s.day, monthsAgo: s.monthsAgo), -s.amount)) }
                if s.from == "me" && s.to == other { events.append((ordinal(day: s.day, monthsAgo: s.monthsAgo), s.amount)) }
            }
            events.sort { $0.day < $1.day }
            var balance = 0
            var since: Int?
            for event in events {
                let wasOpen = theyOwe ? balance > 0 : balance < 0
                balance += event.change
                let isOpen = theyOwe ? balance > 0 : balance < 0
                if isOpen && !wasOpen { since = event.day }
                if !isOpen { since = nil }
            }
            if let since { return (debt, since) }
            let lastSettle = paid.filter { $0.from == other || $0.to == other }.map { ordinal(day: $0.day, monthsAgo: $0.monthsAgo) }.max() ?? Int.min
            let first = expenses.first { ordinal($0) >= lastSettle && ($0.paidAmounts[other] != nil || $0.splits[other] != nil) }
            return (debt, first.map { ordinal($0) } ?? todayOrdinal)
        }
    }

    /// Your share of this group's spending this month, and everything you spent this month.
    func monthShare(group groupID: String) -> (group: Int, total: Int) {
        let mine = txns.filter { $0.groupID == groupID && $0.monthsAgo == 0 && isCounted($0) }.reduce(0) { $0 + $1.share }
        return (mine, totalSpend)
    }

    var totalOwedToMe: Int {
        groupOrder.reduce(0) { sum, id in sum + debts(id).filter { $0.to == "me" }.reduce(0) { $0 + $1.amount } }
    }

    var totalIOwe: Int {
        groupOrder.reduce(0) { sum, id in sum + debts(id).filter { $0.from == "me" }.reduce(0) { $0 + $1.amount } }
    }

    /// What you're owed across every group once what you owe is taken off (below zero: you owe). The figure the
    /// Groups tab opens on. Home, safe to spend and your financial picture say this one too, so "you're owed"
    /// is the same amount on every screen.
    var groupsNet: Int { totalOwedToMe - totalIOwe }

    /// Equal parts; leftover paise go to `favoring` first (the payer), then down the list.
    func splitEqually(_ amount: Int, among members: [String], favoring first: String? = nil) -> [String: Int] {
        guard !members.isEmpty else { return [:] }
        let base = amount / members.count
        var remainder = amount - base * members.count
        var out: [String: Int] = [:]
        let ordered = first.flatMap { members.contains($0) ? [$0] + members.filter { $0 != first } : nil } ?? members
        for member in ordered {
            out[member] = base + (remainder > 0 ? 1 : 0)
            if remainder > 0 { remainder -= 1 }
        }
        return out
    }

    // MARK: - Spending

    func isCounted(_ t: Txn) -> Bool {
        guard t.status == .logged, t.kind == .expense, !t.notSpending else { return false }
        if let groupID = t.groupID, groups[groupID]?.countInSpending == false { return false }
        return accountCounts(t)
    }

    /// This month's spending by category.
    var categorySpend: [Category: Int] { spendByCategory(monthsAgo: 0) }

    /// One piece of a month's spending: your share of a counted payment (or of one of its parts), or a
    /// refund coming back off the category it was bought in.
    struct SpendEntry {
        let txn: Txn
        let category: Category
        let amount: Int
    }

    /// A month's spending, entry by entry. Every spending figure in the app (the Logger total, the
    /// ledger, the plan's buckets, insights, stats and Wren) is added up from these, so they agree.
    func spendEntries(monthsAgo: Int) -> [SpendEntry] {
        trackSpendInputs()
        if let kept = derivedSpend[monthsAgo] { return kept }
        let entries = workOutSpendEntries(monthsAgo: monthsAgo)
        derivedSpend[monthsAgo] = entries
        return entries
    }

    private func workOutSpendEntries(monthsAgo: Int) -> [SpendEntry] {
        var out: [SpendEntry] = []
        for t in txns where t.monthsAgo == monthsAgo {
            if isCounted(t) {
                if t.parts.isEmpty {
                    out.append(SpendEntry(txn: t, category: t.category, amount: t.share))
                } else {
                    // A payment split into parts counts against each part's category.
                    for part in t.parts { out.append(SpendEntry(txn: t, category: part.category, amount: part.amount)) }
                }
            } else if t.kind == .refund, t.status == .logged, accountCounts(t) {
                out.append(SpendEntry(txn: t, category: t.category, amount: -t.total))
            }
        }
        // I22: cash from an ATM counts as spent when it's taken out, under Other. What you then log as spent in cash
        // is that money getting its category: it comes off the withdrawals (oldest first) instead of counting again.
        var labelled = txns.filter { $0.monthsAgo == monthsAgo && $0.source == "Cash" && isCounted($0) }.reduce(0) { $0 + $1.share }
        for t in txns.filter({ $0.monthsAgo == monthsAgo && $0.kind == .atm && $0.status == .logged && accountCounts($0) })
            .sorted(by: { $0.sortKey < $1.sortKey }) {
            let taken = min(labelled, t.total)
            labelled -= taken
            if t.total > taken { out.append(SpendEntry(txn: t, category: .other, amount: t.total - taken)) }
        }
        return out
    }

    func spendByCategory(monthsAgo: Int) -> [Category: Int] {
        var out: [Category: Int] = [:]
        for entry in spendEntries(monthsAgo: monthsAgo) { out[entry.category, default: 0] += entry.amount }
        // A refund never takes a category below zero.
        return out.filter { $0.value > 0 }
    }

    func monthTotal(ago monthsAgo: Int) -> Int {
        spendByCategory(monthsAgo: monthsAgo).values.reduce(0, +)
    }

    /// Logged rows (spending and settle-ups) for one month, newest first.
    func loggedTxns(monthsAgo: Int) -> [Txn] {
        txns.filter { $0.status == .logged && $0.monthsAgo == monthsAgo }.sorted { $0.sortKey > $1.sortKey }
    }

    /// Earlier months with anything logged, newest first. Months with nothing in them are skipped.
    var pastLoggedMonths: [Int] {
        Set(txns.filter { $0.status == .logged && $0.monthsAgo > 0 }.map(\.monthsAgo)).sorted()
    }

    var totalSpend: Int { categorySpend.values.reduce(0, +) }

    var reviewTxns: [Txn] {
        txns.filter { $0.waitingForReview && !$0.heldQuietly() }.sorted { $0.sortKey > $1.sortKey }
    }

    /// Everything the To review deck holds: payments and rows waiting, and money in waiting to be confirmed. Home's
    /// tile, Auto-logging and the deck's own heading all show this count.
    var reviewCount: Int { reviewTxns.count + planner.pendingIncome.count }

    /// This month's payments still waiting in To review: not in the month's total until you decide.
    var reviewSpend: (count: Int, amount: Int) {
        let waiting = txns.filter { $0.status == .review && $0.kind == .expense && $0.monthsAgo == 0 && accountCounts($0) && !$0.heldQuietly() }
        return (waiting.count, waiting.reduce(0) { $0 + $1.total })
    }

    // MARK: - Navigation

    var currentPath: [Route] {
        switch tab {
        case .plan: return planPath
        case .logger: return loggerPath
        case .groups: return groupsPath
        }
    }

    func push(_ route: Route) {
        switch tab {
        case .plan: planPath.append(route)
        case .logger: loggerPath.append(route)
        case .groups: groupsPath.append(route)
        }
    }

    func pop() {
        switch tab {
        case .plan: if !planPath.isEmpty { planPath.removeLast() }
        case .logger: if !loggerPath.isEmpty { loggerPath.removeLast() }
        case .groups: if !groupsPath.isEmpty { groupsPath.removeLast() }
        }
    }

    func goTab(_ newTab: AppTab) {
        sheet = nil
        tab = newTab
        planPath = []
        loggerPath = []
        groupsPath = []
    }

    func openPlan(section: PlanSection? = nil, goals: Bool = false) {
        // Bills, EMIs, subscriptions and money lent are in the Logger now.
        if !goals, let section, section != .budgets {
            openBills()
            return
        }
        goTab(.plan)
        if goals {
            planMain = .goals
        } else {
            // Budgets live in the Plan segment; bills, subscriptions and lent money in Bills.
            planMain = section == .budgets ? .plan : section == nil ? planMain : .bills
            if let section { planSection = section }
            planDay = nil
        }
    }

    /// The Logger's Bills screen.
    func openBills() {
        if tab != .logger { goTab(.logger) }
        if loggerPath.last != .bills { loggerPath.append(.bills) }
    }

    var confirmPresented: Bool {
        get { confirm != nil }
        set { if !newValue { confirm = nil } }
    }

    func ask(_ title: String, _ message: String, action label: String, _ action: @escaping @MainActor () -> Void) {
        sheet = nil
        confirm = ConfirmRequest(title: title, message: message, actionLabel: label, action: action)
    }

    /// The same with a second answer, for a question that isn't yes or no.
    func ask(_ title: String, _ message: String, action label: String, _ action: @escaping @MainActor () -> Void,
             or otherLabel: String, _ other: @escaping @MainActor () -> Void) {
        sheet = nil
        confirm = ConfirmRequest(title: title, message: message, actionLabel: label, action: action, otherLabel: otherLabel, other: other)
    }

    /// Something to read, with one button that closes it.
    func tell(_ title: String, _ message: String, button label: String = "Got it") {
        sheet = nil
        confirm = ConfirmRequest(title: title, message: message, actionLabel: label, action: {}, readOnly: true)
    }

    /// A toast at the top of the screen (see `Toasts`). Its colour comes from the words unless given.
    func showToast(_ message: String, tone: Toast.Tone? = nil) {
        guard !Self.holdingToasts else { return }
        Toasts.shared.say(message, tone: tone)
    }

    /// While several pasted alerts are logged together, each one's own toast and notification wait for one summary.
    static var holdingToasts = false

    // MARK: - IDs

    /// A new id. UUIDs, because ids are kept on the server (group rows need real UUIDs) and must
    /// never repeat across launches or devices. The prefix is kept at call sites for readability only.
    func nextID(_ prefix: String) -> String {
        UUID().uuidString.lowercased()
    }

    /// The time now, in minutes after midnight, for something logged now.
    func tick() -> Int {
        let parts = Calendar.india.dateComponents([.hour, .minute], from: Date())
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    // MARK: - Logger actions

    func txn(_ id: String) -> Txn? { txns.first { $0.id == id } }

    func updateTxn(_ id: String, _ change: (inout Txn) -> Void) {
        guard let index = txns.firstIndex(where: { $0.id == id }) else { return }
        change(&txns[index])
    }

    func setCategory(_ id: String, _ category: Category) {
        let before = txn(id)
        watchingBudgets {
            updateTxn(id) { $0.category = category }
            if let expenseID = txn(id)?.groupExpenseID, let i = groupExpenses.firstIndex(where: { $0.id == expenseID }) {
                groupExpenses[i].category = category
            }
        }
        // Picked in To review for a caught payment: the next one from there gets it on its own.
        if let before, before.waitingForReview, before.kind == .expense, before.fromAlert, before.category != category {
            rememberCategory(category, for: before)
        }
    }

    /// Saves a category picked for a caught payment as a rule for that merchant (or updates the rule that
    /// names it). A payment the bank called just "Payment" is remembered by its UPI ID or account.
    func rememberCategory(_ category: Category, for t: Txn) {
        let key = payeeKey(of: t)
        // A payee you named keeps the category on its name.
        if let key, let index = rules.firstIndex(where: { key.fits($0) }) {
            rules[index].category = category
            showToast("\(rules[index].name ?? t.title) will be \(category.label) from now on")
            return
        }
        // What the SMS said about the other side is kept on the row (P2); the SMS itself may be gone.
        let counterparty = t.counterparty ?? t.rawText.flatMap { AlertParser.parse($0)?.counterparty } ?? ""
        // A UPI ID that names no one is remembered by the ID, not the "UPI ••3210" it's shown as.
        let opaque: Bool
        if case .upi? = key { opaque = true } else { opaque = false }
        let match = Ledger.isGeneric(t.title) || opaque ? counterparty : t.title
        guard MerchantNames.key(match).count >= 3 else { return }
        // Paid to a UPI ID: the rule is that payee's, not everyone with the same name (H9).
        let upi = Self.upiKey(counterparty)
        if let index = rules.firstIndex(where: { rule in
            if let upi { return rule.upi == upi }
            return rule.upi == nil && MerchantNames.key(rule.match) == MerchantNames.key(match)
        }) {
            rules[index].category = category
            rules[index].enabled = true
        } else {
            // First, so it wins over a broader rule that also matches.
            var rule = Rule(id: nextID("ru"), match: match, category: category, groupID: nil, enabled: true)
            rule.upi = upi
            rules.insert(rule, at: 0)
        }
        showToast("\(Ledger.isGeneric(t.title) ? match : t.title) will be \(category.label) from now on")
    }

    func keepPersonal(_ id: String, quiet: Bool = false) {
        // Asked "Is ••5555 yours?" and kept as a payment: not asked about those digits again.
        if let t = txn(id), t.reviewAsk == .ownAccount, let digits = t.otherDigits { notOwnDigits.insert(digits) }
        watchingBudgets {
            updateTxn(id) { $0.status = .logged; $0.share = $0.total; $0.doubtful = nil; $0.ask = nil; $0.toReview = nil }
        }
        if !quiet { showToast("Logged as personal") }
    }

    func keepAllPersonal() {
        // Spending only; money in waiting for review needs its own answer.
        // Not one that may be made up: each of those needs its own look.
        let count = reviewTxns.filter { $0.kind == .expense && !$0.inDoubt }.count
        guard count > 0 else { showToast("Nothing to review"); return }
        watchingBudgets {
            for i in txns.indices where txns[i].waitingForReview && txns[i].kind == .expense && !txns[i].inDoubt {
                if txns[i].status == .review { txns[i].share = txns[i].total }
                txns[i].status = .logged
                txns[i].toReview = nil
            }
        }
        showToast("\(count) payment\(count == 1 ? "" : "s") logged as personal")
    }

    func splitTxn(_ id: String, with groupID: String) {
        guard let t = txn(id), let group = groups[groupID] else { return }
        // On a trip, only the people there that day share it (this month's dates: a trip keeps days, not months).
        let there = t.monthsAgo == 0 ? group.members.filter { isPresent($0, in: groupID, on: t.day) } : group.members
        let splits = splitEqually(t.total, among: there.isEmpty ? group.members : there)
        let expenseID = nextID("e")
        groupExpenses.insert(GroupExpense(id: expenseID, groupID: groupID, title: t.title, amount: t.total, paidBy: "me",
                                          splits: splits, day: t.day, category: t.category, monthsAgo: t.monthsAgo), at: 0)
        updateTxn(id) {
            $0.status = .logged
            $0.toReview = nil
            $0.groupID = groupID
            $0.share = splits["me"] ?? 0
            $0.groupExpenseID = expenseID
        }
        sheet = nil
        showToast("Split with \(group.name) · your share \(inr(splits["me"] ?? 0))")
    }

    func deleteTxn(_ id: String) {
        if let expenseID = txn(id)?.groupExpenseID {
            // An expense someone else added stays in the group: only your payment comes off it.
            let someoneElses = groupExpenses.first { $0.id == expenseID }?.addedByOther == true
            if !someoneElses { groupExpenses.removeAll { $0.id == expenseID } }
            // Not logged again on the next load (GE1).
            if someoneElses { unloggedShares.insert(expenseID) }
        }
        // This month's row of a recurring entry: deleting it means "not this month". Without the skip, the next
        // load would log it again under the same id.
        if let t = txn(id), t.monthsAgo == 0, let recurringID = t.recurringID,
           let index = recurring.firstIndex(where: { $0.id == recurringID }) {
            recurring[index].skipped = true
            markRecurringHandled(index)
        }
        if let t = txn(id) { forgetAlerts(of: t) }
        txns.removeAll { $0.id == id }
        planner.savings.removeAll { $0.id == "tx-\(id)" }
        showToast("Transaction deleted")
    }

    /// Swiped away in To review: not logged, and its alert won't bring it back. Undo puts it back in the deck.
    func ignoreReview(_ id: String) {
        guard let index = txns.firstIndex(where: { $0.id == id }) else { return }
        let t = txns[index]
        let before = deletedAlerts
        forgetAlerts(of: t)
        txns.remove(at: index)
        Toasts.shared.show(Toast(
            id: "ignored", tone: .done, title: "Ignored", body: "\(t.title) \(inr(t.total)) won\u{2019}t be logged.", action: "Undo",
            perform: { [weak self] in
                guard let self, self.txn(id) == nil else { return }
                self.keepDeletedAlerts(before)
                self.txns.insert(t, at: min(index, self.txns.count))
            },
            then: ("Put back", "It\u{2019}s in To review again.")))
    }

    /// Empties To review (P7). Payments already counted stay logged as they are; the rest (money in, messages that
    /// may not be real, money the balance check offered) is removed and won't come back from the same SMS.
    /// Undo puts everything back as it was.
    func clearReviewInbox() {
        let before = txns
        let deletedBefore = deletedAlerts
        let waiting = txns.filter(\.waitingForReview)
        guard !waiting.isEmpty else { showToast("Nothing to review"); return }
        for t in waiting where t.status == .review { forgetAlerts(of: t) }
        txns.removeAll { $0.status == .review }
        for i in txns.indices where txns[i].toReview == true { txns[i].toReview = nil }
        let kept = waiting.filter { $0.status != .review }.count
        let removed = waiting.count - kept
        let body = [kept > 0 ? "\(kept) kept as logged" : nil, removed > 0 ? "\(removed) removed" : nil].compactMap { $0 }.joined(separator: ", ")
        Toasts.shared.show(Toast(
            id: "inbox-cleared", tone: .done, title: "Review inbox cleared", body: body + ".", action: "Undo",
            perform: { [weak self] in
                guard let self else { return }
                self.keepDeletedAlerts(deletedBefore)
                // Only what clearing changed comes back; anything logged since stays.
                let ids = Set(waiting.map(\.id))
                let restored = before.filter { ids.contains($0.id) }
                self.txns.removeAll { ids.contains($0.id) }
                self.txns.insert(contentsOf: restored, at: 0)
            },
            then: ("Put back", "Your review inbox is as it was.")))
    }

    static let deletedAlertsKey = "deletedAlerts"
    /// How many deleted alerts are remembered, and for how long: an alert older than that isn't sent again.
    nonisolated static let deletedAlertsLimit = 500
    nonisolated static let deletedAlertsDays = 120

    /// Remembers the alerts behind a row you removed, so they don't log it again.
    func forgetAlerts(of t: Txn) {
        let hashes = [t.rawText.map(Txn.alertHash) ?? t.rawHash, t.pairedHash].compactMap { $0 }
        guard !hashes.isEmpty else { return }
        let now = Date()
        var deleted = deletedAlerts
        for hash in hashes { deleted[hash] = now }
        keepDeletedAlerts(deleted)
    }

    /// Sets the deleted alerts (this iPhone's and, after a load, the synced ones), capped, and keeps them here.
    func keepDeletedAlerts(_ deleted: [String: Date]) {
        deletedAlerts = Self.capped(deleted)
        UserDefaults.standard.set(deletedAlerts, forKey: Self.deletedAlertsKey)
    }

    /// The latest `deletedAlertsLimit` deleted alerts from the last `deletedAlertsDays` days.
    nonisolated static func capped(_ deleted: [String: Date], now: Date = Date()) -> [String: Date] {
        let oldest = now.addingTimeInterval(-Double(deletedAlertsDays) * 86_400)
        let recent = deleted.filter { $0.value >= oldest }
        guard recent.count > deletedAlertsLimit else { return recent }
        let kept = recent.sorted { ($0.value, $0.key) > ($1.value, $1.key) }.prefix(deletedAlertsLimit)
        return Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
    }

    /// What this iPhone kept. Older versions kept a plain list of hashes: those count from now.
    static func savedDeletedAlerts() -> [String: Date] {
        let defaults = UserDefaults.standard
        if let saved = defaults.dictionary(forKey: deletedAlertsKey) as? [String: Date] { return saved }
        let now = Date()
        return Dictionary((defaults.stringArray(forKey: deletedAlertsKey) ?? []).map { ($0, now) }) { first, _ in first }
    }

    /// The first switched-on rule for a payment: by its name, or by the UPI ID or account the alert gave
    /// when the bank only says "Payment".
    func ruleFor(_ title: String, counterparty: String = "") -> Rule? {
        let upi = Self.upiKey(counterparty)
        // A rule learnt from this very UPI ID first; one learnt from another UPI ID is another payee with the
        // same name, so it doesn't apply to a payment that names a UPI ID (H9).
        if let upi, let own = rules.first(where: { $0.enabled && $0.upi == upi && $0.gateway == nil && $0.digits == nil }) { return own }
        return rules.first { rule in
            // A payee rule matched by gateway or account and amount (`PayeeKey`) isn't a name to match.
            guard rule.enabled, rule.gateway == nil, rule.digits == nil, rule.upi == nil || upi == nil else { return false }
            return MerchantNames.ruleMatches(rule.match, title)
                || (!counterparty.isEmpty && MerchantNames.ruleMatches(rule.match, counterparty))
        }
    }

    /// A counterparty's UPI ID, lowercased, when it is one.
    nonisolated static func upiKey(_ counterparty: String) -> String? {
        let trimmed = counterparty.trimmingCharacters(in: .whitespaces).lowercased()
        return AlertParser.upiIDs(in: trimmed).first == trimmed && !trimmed.isEmpty ? trimmed : nil
    }

    // MARK: - Group actions

    /// Simple form, used by the Logger and the item split screen.
    @discardableResult
    func addGroupExpense(groupID: String, title: String, amount: Int, paidBy: String, splits: [String: Int],
                         category: Category, source: String, day: Int? = nil, monthsAgo: Int = 0,
                         note: String = "", method: String? = nil, receipt: Data? = nil) -> String {
        var draft = ExpenseDraft(title: title, amount: amount, paidBy: paidBy, splits: splits, category: category)
        draft.day = day ?? today
        draft.monthsAgo = monthsAgo
        draft.note = note
        draft.method = method
        draft.receipt = receipt
        return addGroupExpense(groupID: groupID, draft: draft, source: source)
    }

    @discardableResult
    func addGroupExpense(groupID: String, draft: ExpenseDraft, source: String) -> String {
        let id = nextID("e")
        var expense = GroupExpense(id: id, groupID: groupID, title: draft.title, amount: draft.amount, paidBy: draft.paidBy,
                                   splits: draft.splits, day: draft.day ?? today, category: draft.category)
        draft.apply(to: &expense)
        groupExpenses.insert(expense, at: 0)
        watchingBudgets { syncTxn(for: expense, source: source) }
        return id
    }

    /// Saves changes to an existing expense and keeps its Logger row in step.
    func updateGroupExpense(_ id: String, draft: ExpenseDraft) {
        guard let index = groupExpenses.firstIndex(where: { $0.id == id }) else { return }
        var expense = groupExpenses[index]
        expense.title = draft.title
        expense.amount = draft.amount
        expense.paidBy = draft.paidBy
        expense.splits = draft.splits
        expense.category = draft.category
        expense.day = draft.day ?? expense.day
        draft.apply(to: &expense)
        groupExpenses[index] = expense
        watchingBudgets { syncTxn(for: expense, source: "Manual") }
        showToast("Saved changes to \(expense.title)")
    }

    /// Keeps the Logger row for a group expense matching it: your share, how you paid, whether it counts.
    /// The Logger only holds this month, so older expenses only affect the group.
    func syncTxn(for expense: GroupExpense, source: String) {
        let mine = expense.splits["me"] ?? 0
        let iPaid = (expense.paidAmounts["me"] ?? 0) > 0
        let myMethod = expense.payments.first { $0.person == "me" }?.method ?? expense.method
        let involved = iPaid || mine > 0
        if let index = txns.firstIndex(where: { $0.groupExpenseID == expense.id }) {
            guard involved else { txns.remove(at: index); return }
            txns[index].title = expense.title
            txns[index].total = expense.amount
            txns[index].share = mine
            txns[index].category = expense.category
            txns[index].day = expense.day
            txns[index].monthsAgo = expense.monthsAgo
            txns[index].notSpending = expense.reimbursed
            if iPaid, let myMethod { txns[index].source = myMethod }
        } else if involved {
            txns.insert(Txn(id: nextID("t"), title: expense.title, total: expense.amount, share: mine, category: expense.category,
                            source: iPaid ? (myMethod ?? source) : "Group", day: expense.day, minute: tick(),
                            groupID: expense.groupID, groupExpenseID: expense.id, notSpending: expense.reimbursed,
                            monthsAgo: expense.monthsAgo), at: 0)
        }
    }

    /// A group expense the server says is deleted (someone took it out before this iPhone's copy of it was
    /// saved): it goes here too, without a word, along with the row the app made for it in Home.
    func dropGroupExpense(_ id: String) {
        groupExpenses.removeAll { $0.id == id }
        for index in txns.indices.reversed() where txns[index].groupExpenseID == id {
            if txns[index].source == "Group" {
                txns.remove(at: index)
            } else {
                txns[index].groupID = nil
                txns[index].groupExpenseID = nil
                txns[index].share = txns[index].total
            }
        }
    }

    /// Deleting a group expense removes rows you typed in, but a payment the Logger picked up from
    /// your bank goes back to being a personal payment instead of disappearing.
    func deleteGroupExpense(_ id: String) {
        groupExpenses.removeAll { $0.id == id }
        for index in txns.indices.reversed() where txns[index].groupExpenseID == id {
            let source = txns[index].source
            // A Wallet tap an older version logged ("Apple Pay") was caught, not typed: it stays, like a bank's.
            if source == "Group" || (AccountKey.forSource(source) == .cash && !AccountKey.legacySources.contains(source)) {
                txns.remove(at: index)
            } else {
                txns[index].groupID = nil
                txns[index].groupExpenseID = nil
                txns[index].share = txns[index].total
            }
        }
        showToast("Expense deleted")
    }

    func setGroupExpenseCategory(_ id: String, _ category: Category) {
        if let i = groupExpenses.firstIndex(where: { $0.id == id }) { groupExpenses[i].category = category }
        for i in txns.indices where txns[i].groupExpenseID == id { txns[i].category = category }
    }

    /// Money back from the shop: comes off the total, and every share shrinks in proportion. With several payers,
    /// `to` is who got the money back (GE6): it comes off what they paid. Without one, every payment shrinks too.
    /// The whole amount back is deleting the expense, which the refund sheet offers instead.
    func refund(_ expenseID: String, amount: Int, to receiver: String? = nil) {
        guard let index = groupExpenses.firstIndex(where: { $0.id == expenseID }) else { return }
        var expense = groupExpenses[index]
        let refund = min(amount, expense.amount)
        guard refund > 0, refund < expense.amount else { return }
        let remaining = expense.amount - refund
        expense.splits = scaled(expense.splits, to: remaining)
        if let receiver, !expense.payments.isEmpty, (expense.paidAmounts[receiver] ?? 0) >= refund {
            // Their payments, last first, give the money back until it's covered.
            var left = refund
            for i in expense.payments.indices.reversed() where expense.payments[i].person == receiver && left > 0 {
                let back = min(left, expense.payments[i].amount)
                expense.payments[i].amount -= back
                left -= back
            }
            expense.payments.removeAll { $0.amount == 0 }
            if let biggest = expense.payers.first { expense.paidBy = biggest }
        } else if !expense.payments.isEmpty {
            let parts = scaled(Dictionary(uniqueKeysWithValues: expense.payments.map { ($0.id, $0.amount) }), to: remaining)
            for i in expense.payments.indices { expense.payments[i].amount = parts[expense.payments[i].id] ?? 0 }
        }
        if let foreign = expense.foreignAmount, expense.amount > 0 {
            expense.foreignAmount = foreign * Double(remaining) / Double(expense.amount)
        }
        expense.amount = remaining
        expense.refunded += refund
        groupExpenses[index] = expense
        syncTxn(for: expense, source: "Manual")
        showToast("\(inr(refund)) refund recorded on \(expense.title)")
    }

    /// Shrinks or grows parts so they add up to `total`, keeping their proportions.
    private func scaled(_ parts: [String: Int], to total: Int) -> [String: Int] {
        let sum = parts.values.reduce(0, +)
        guard sum > 0 else { return parts }
        var out = parts.mapValues { Int((Double($0) * Double(total) / Double(sum)).rounded(.down)) }
        var left = total - out.values.reduce(0, +)
        for key in parts.keys.sorted(by: { (parts[$0] ?? 0) > (parts[$1] ?? 0) }) where left > 0 {
            out[key, default: 0] += 1
            left -= 1
        }
        return out
    }

    /// Another expense in the group with the same amount within a day, which may be the same bill twice.
    func possibleDuplicate(groupID: String, amount: Int, ordinal day: Int, excluding id: String? = nil) -> GroupExpense? {
        guard amount > 0 else { return nil }
        return groupExpenses.first {
            $0.groupID == groupID && $0.id != id && $0.amount == amount && abs(ordinal($0) - day) <= 1
        }
    }

    /// Records money moving between two people. Only movements you're part of go in your Logger.
    @discardableResult
    /// `on`: when the money moved (day, months ago, minute), for a settle-up made from a payment reviewed later (P8).
    /// Nil: now.
    func recordSettlement(groupID: String, from: String, to: String, amount: Int, method: String,
                          kind: SettlementKind = .settle, note: String = "", quiet: Bool = false,
                          on when: (day: Int, monthsAgo: Int, minute: Int)? = nil) -> String {
        let id = nextID("s")
        let day = when?.day ?? today, monthsAgo = when?.monthsAgo ?? 0
        settlements.append(Settlement(id: id, groupID: groupID, from: from, to: to, amount: amount, day: day, monthsAgo: monthsAgo,
                                      kind: kind, note: note))
        if from == "me" || to == "me" {
            let other = from == "me" ? to : from
            let title: String
            switch kind {
            case .loan: title = from == "me" ? "Loan to \(name(other))" : "Loan from \(name(other))"
            case .kitty: title = "Group kitty"
            case .onBehalf, .settle: title = name(other)
            }
            txns.insert(Txn(id: nextID("t"), title: title, total: amount, share: 0, category: .other, source: method,
                            day: day, minute: when?.minute ?? tick(), groupID: groupID, kind: from == "me" ? .paidBack : .received,
                            personID: other, settlementID: id, monthsAgo: monthsAgo), at: 0)
        }
        if !quiet {
            switch kind {
            case .loan: showToast("Recorded: \(name(from)) lent \(name(to)) \(inr(amount))")
            case .kitty: showToast("\(inr(amount)) added to the kitty")
            case .settle, .onBehalf:
                showToast(from == "me" ? "Recorded: you paid \(name(to)) \(inr(amount))"
                          : to == "me" ? "Recorded: \(name(from)) paid you \(inr(amount))"
                          : "Recorded: \(name(from)) paid \(name(to)) \(inr(amount))")
            }
        }
        return id
    }

    /// Undo a settle-up, loan or kitty top-up. Paid-on-behalf entries come out as a pair.
    func deleteSettlement(_ id: String) {
        let pairNote = "pair:\(id)"
        let partner = settlements.first { $0.id == id }?.note.replacingOccurrences(of: "pair:", with: "")
        let ids = Set(settlements.filter { $0.id == id || $0.note == pairNote || $0.id == partner }.map(\.id))
        settlements.removeAll { ids.contains($0.id) }
        txns.removeAll { $0.settlementID.map(ids.contains) ?? false }
        showToast("Removed. Balances are back to how they were.")
    }

    /// You pay `creditor` what `debtor` owed them: their debt clears and `debtor` now owes you instead.
    func payOnBehalf(groupID: String, debtor: String, creditor: String, amount: Int, method: String) {
        let first = recordSettlement(groupID: groupID, from: debtor, to: creditor, amount: amount, method: method,
                                     kind: .onBehalf, note: "Paid by \(settings.name)", quiet: true)
        settlements.append(Settlement(id: nextID("s"), groupID: groupID, from: "me", to: debtor, amount: amount, day: today,
                                      kind: .onBehalf, note: "pair:\(first)"))
        txns.insert(Txn(id: nextID("t"), title: "\(name(creditor)) for \(name(debtor))", total: amount, share: 0, category: .other,
                        source: method, day: today, minute: tick(), groupID: groupID, kind: .paidBack,
                        personID: creditor, settlementID: first), at: 0)
        showToast("You paid \(name(creditor)) for \(name(debtor)). \(name(debtor)) now owes you \(inr(amount)).")
    }

    func lend(groupID: String, from lender: String, to borrower: String, amount: Int, method: String) {
        recordSettlement(groupID: groupID, from: lender, to: borrower, amount: amount, method: method, kind: .loan, note: "Loan")
    }

    // MARK: Kitty

    func kittyID(_ groupID: String) -> String { "kitty-\(groupID)" }

    func setKitty(_ on: Bool, for groupID: String) {
        let id = kittyID(groupID)
        if on && people[id] == nil {
            people[id] = Person(id: id, name: "Kitty", initials: "₹", upi: "", isGuest: true)
        }
        guard !on else {
            updateGroup(groupID) { $0.hasKitty = true }
            showToast("Kitty on: add money to it, then pick Kitty as the payer")
            return
        }
        let left = kittyBalance(groupID)
        guard left >= 1 else {
            updateGroup(groupID) { $0.hasKitty = false }
            showToast("Kitty off")
            return
        }
        // Money is still in the pot: give it back before switching off, so nothing is left hanging.
        ask("Turn off the kitty?",
            "It still has \(inr(left)). That goes back to the people who put money in, and the kitty leaves your balances.",
            action: "Give it back") {
            self.emptyKitty(groupID)
            self.updateGroup(groupID) { $0.hasKitty = false }
            self.showToast("\(self.inr(left)) given back. Kitty off.")
        }
    }

    /// Pays what's left in the kitty back to each person: what they put in, minus their share of
    /// what the kitty paid for. Recorded as payouts, so the history stays and the kitty ends at zero.
    func emptyKitty(_ groupID: String) {
        let kitty = kittyID(groupID)
        let left = kittyBalance(groupID)
        guard left >= 1 else { return }
        var claim: [String: Double] = [:]
        for s in settlements where s.groupID == groupID {
            if s.to == kitty { claim[s.from, default: 0] += Double(s.amount) }
            if s.from == kitty { claim[s.to, default: 0] -= Double(s.amount) }
        }
        for e in groupExpenses where e.groupID == groupID {
            guard let fromKitty = e.paidAmounts[kitty], e.amount > 0 else { continue }
            let fraction = Double(fromKitty) / Double(e.amount)
            for (person, part) in e.splits { claim[person, default: 0] -= Double(part) * fraction }
        }
        let positive = claim.filter { $0.value > 0 }
        let total = positive.values.reduce(0, +)
        guard total > 0 else { return }
        // Shares of what's left, in whole rupees that add up exactly.
        var payouts = positive.mapValues { Int((Double(left) * $0 / total).rounded(.down)) }
        var remainder = left - payouts.values.reduce(0, +)
        for person in positive.keys.sorted(by: { (positive[$0] ?? 0) > (positive[$1] ?? 0) }) where remainder > 0 {
            payouts[person, default: 0] += 1
            remainder -= 1
        }
        for (person, amount) in payouts where amount > 0 {
            recordSettlement(groupID: groupID, from: kitty, to: person, amount: amount, method: "Kitty",
                             kind: .kitty, note: "Kitty payout", quiet: true)
        }
    }

    /// Money still in the pot: everything put in, minus everything it paid for.
    func kittyBalance(_ groupID: String) -> Int { -(nets(groupID)[kittyID(groupID)] ?? 0) }

    func addToKitty(groupID: String, from person: String, amount: Int, method: String) {
        recordSettlement(groupID: groupID, from: person, to: kittyID(groupID), amount: amount, method: method, kind: .kitty)
    }

    // MARK: Guests and who was there

    /// Someone outside your contacts, for one expense. They show up in balances like anyone else.
    func addGuest(named name: String) -> String {
        let id = nextID("guest")
        let initials = name.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined().uppercased()
        people[id] = Person(id: id, name: name, initials: initials.isEmpty ? "?" : initials, upi: "", isGuest: true)
        return id
    }

    /// Members plus any guests and the kitty that have money in this group.
    func participants(_ groupID: String) -> [String] {
        guard let group = groups[groupID] else { return [] }
        var out = group.members
        let involved = groupExpenses.filter { $0.groupID == groupID }.flatMap { Array($0.paidAmounts.keys) + Array($0.splits.keys) }
            + settlements.filter { $0.groupID == groupID }.flatMap { [$0.from, $0.to] }
        for id in involved where !out.contains(id) { out.append(id) }
        let kitty = kittyID(groupID)
        if group.hasKitty && !out.contains(kitty) { out.append(kitty) }
        // A switched-off kitty with nothing in it doesn't belong in balances any more.
        if !group.hasKitty && abs(nets(groupID)[kitty] ?? 0) < 1 { out.removeAll { $0 == kitty } }
        return out
    }

    func isKitty(_ personID: String) -> Bool { personID.hasPrefix("kitty-") }

    /// Whether a member was around on a given day of a trip (always true outside trips or without dates).
    func isPresent(_ member: String, in groupID: String, on day: Int) -> Bool {
        guard let group = groups[groupID], group.tripMode, let range = group.presence[member] else { return true }
        return range.contains(day)
    }

    func setPresence(_ member: String, in groupID: String, _ range: DayRange?) {
        updateGroup(groupID) { $0.presence[member] = range }
    }

    // MARK: Across groups

    /// What you and each person owe each other, summed over every group.
    func balancesAcrossGroups() -> [PersonBalance] {
        var map: [String: PersonBalance] = [:]
        for groupID in groupOrder {
            for debt in myDebts(groupID) {
                let other = debt.from == "me" ? debt.to : debt.from
                guard !isKitty(other) else { continue }
                let signed = debt.to == "me" ? debt.amount : -debt.amount
                map[other, default: PersonBalance(person: other)].net += signed
                map[other, default: PersonBalance(person: other)].groups.append(.init(groupID: groupID, amount: signed))
            }
        }
        return map.values.sorted { abs($0.net) > abs($1.net) }
    }

    /// Clears every balance with one person in every group, as one net payment.
    func settleEverything(with person: String, method: String) {
        for groupID in groupOrder {
            for debt in myDebts(groupID) where debt.from == person || debt.to == person {
                recordSettlement(groupID: groupID, from: debt.from, to: debt.to, amount: debt.amount, method: method, quiet: true)
            }
        }
        showToast("All square with \(name(person)) across every group")
    }

    func remind(groupID: String, personID: String, amount: Int) {
        remind(personID: personID, owed: [(groupID: groupID, amount: amount)])
    }

    /// A reminder to one person for what they owe you, in one group or several, in one message: the share
    /// sheet opens with it written (WhatsApp, Messages…), with your UPI ID to pay. Marked reminded once sent.
    func remind(personID: String, owed: [(groupID: String, amount: Int)]) {
        guard !owed.isEmpty else { return }
        let first = name(personID).split(separator: " ").first.map(String.init) ?? name(personID)
        let total = owed.reduce(0) { $0 + $1.amount }
        let groupName = { (id: String) in self.groups[id]?.name ?? "our group" }
        var lines: [String]
        if owed.count == 1 {
            lines = ["Hi \(first), a reminder: you owe me \(inrShown(total)) for \(groupName(owed[0].groupID))."]
        } else {
            lines = ["Hi \(first), a reminder: you owe me \(inrShown(total)) across \(owed.count) groups."]
            lines += owed.map { "\u{2022} \(groupName($0.groupID)): \(inrShown($0.amount))" }
        }
        if !settings.upi.isEmpty { lines.append("Pay me on UPI: \(settings.upi)") }
        let message: [String] = lines
        let groupIDs: [String] = owed.map(\.groupID)
        // A group they haven't joined comes with their own invite link to it: one link per group, as each joins only
        // its own. Without one (offline, invites paused) the reminder still goes.
        let toJoin: [String] = people[personID]?.isGuest == true || !AppConfig.shared.invites
            ? [] : groupIDs.filter { !hasJoined(personID, in: $0) }
        if toJoin.isEmpty {
            sendReminder(message, links: [], to: personID, for: groupIDs)
        } else {
            Task { @MainActor in
                var links: [(group: String, link: String)] = []
                for groupID in toJoin {
                    if let link = try? await SyncEngine.shared.personalInviteLink(group: groupID, person: personID) {
                        links.append((self.groups[groupID]?.name ?? "our group", link))
                    }
                }
                self.sendReminder(message, links: links, to: personID, for: groupIDs)
            }
        }
    }

    private func sendReminder(_ lines: [String], links: [(group: String, link: String)], to personID: String, for groupIDs: [String]) {
        var out = lines
        if links.count == 1 {
            let which = groupIDs.count == 1 ? "" : " to \(links[0].group)"
            out.append("See what it\u{2019}s for in Veya Money (this link\(which) is just for you): \(links[0].link)")
        } else if !links.isEmpty {
            out.append("See what it\u{2019}s for in Veya Money. These links are just for you, one for each group:")
            out += links.map { "\u{2022} \($0.group): \($0.link)" }
        }
        ShareOut.text(out.joined(separator: "\n")) { [weak self] sent in
            guard let self, sent else { return }
            for groupID in groupIDs { self.reminded.insert(groupID + personID) }
        }
    }

    func isReminded(groupID: String, personID: String) -> Bool { reminded.contains(groupID + personID) }

    func updateGroup(_ id: String, _ change: (inout FinGroup) -> Void) {
        guard var group = groups[id] else { return }
        change(&group)
        groups[id] = group
    }

    @discardableResult
    func createGroup(name: String, colorIndex: Int, members: [String], tripMode: Bool, budget: Int? = nil,
                     simplify: Bool = true, defaultSplit: SplitDefault = .equal) -> String {
        let id = nextID("g")
        groups[id] = FinGroup(id: id, name: name, colorIndex: colorIndex, members: ["me"] + members, tripMode: tripMode,
                              simplifyDebts: simplify, meta: tripMode ? "Trip" : "New group", budget: budget,
                              defaultSplit: defaultSplit)
        groupOrder.append(id)
        selectedGroupID = id
        showToast("\(name) created")
        return id
    }

    func addMember(_ personID: String, to groupID: String) {
        // The server's limit, said here rather than as a refused save (GP10).
        if let group = groups[groupID], !group.members.contains(personID), groupIsFull(groupID) {
            showToast("\(group.name) has \(Self.maxGroupMembers) people, the most a group can have")
            return
        }
        updateGroup(groupID) { if !$0.members.contains(personID) { $0.members.append(personID) } }
        showToast("\(name(personID)) added to \(groups[groupID]?.name ?? "the group")")
    }

    /// Whether a group holds as many people as it can: everyone in it, plus the kitty's place when it has one.
    func groupIsFull(_ groupID: String) -> Bool {
        guard let group = groups[groupID] else { return false }
        return group.members.count + (group.hasKitty ? 1 : 0) >= Self.maxGroupMembers
    }

    /// Takes someone out of a group. The settings screen only allows it once they're settled.
    func removeMember(_ personID: String, from groupID: String) {
        guard personID != "me" else { return }
        updateGroup(groupID) { $0.members.removeAll { $0 == personID } }
        showToast("\(name(personID)) removed from \(groups[groupID]?.name ?? "the group")")
    }

    func deleteGroup(_ id: String) {
        let leaving = groups[id]?.leaveOnly == true
        let groupName = groups[id]?.name ?? "the group"
        groups[id] = nil
        groupOrder.removeAll { $0 == id }
        groupExpenses.removeAll { $0.groupID == id }
        settlements.removeAll { $0.groupID == id }
        for i in txns.indices where txns[i].groupID == id {
            txns[i].groupID = nil
            txns[i].groupExpenseID = nil
        }
        selectedGroupID = groupOrder.first
        goTab(.groups)
        showToast(leaving ? "You left \(groupName)" : "Group deleted")
    }

    // MARK: - Plan actions

    func toggleBillPaid(_ id: String) {
        guard let index = bills.firstIndex(where: { $0.id == id }) else { return }
        let bill = bills[index]
        bills[index].paid.toggle()
        if !bill.paid {
            txns.insert(Txn(id: nextID("t"), title: bill.name, total: bill.amount, share: bill.amount, category: bill.category,
                            source: "Manual", day: today, minute: tick(), billID: id, notSpending: bill.notSpending,
                            excludeReason: bill.notSpending ? "Bill payment" : nil), at: 0)
            showToast("\(bill.name) marked paid" + (bill.notSpending ? " · not counted as spending" : " · added to Home"))
        } else {
            // This month's payment only: earlier months' stay in the history.
            txns.removeAll { $0.billID == id && $0.monthsAgo == 0 }
            showToast("\(bill.name) marked unpaid")
        }
    }

    func updateBill(_ id: String, _ change: (inout Bill) -> Void) {
        guard let index = bills.firstIndex(where: { $0.id == id }) else { return }
        change(&bills[index])
    }

    func deleteBill(_ id: String) {
        bills.removeAll { $0.id == id }
        showToast("Bill deleted")
    }

    /// `every` other than monthly counts from `from` (a month index; this month when nil).
    func addBill(name: String, amount: Int, due: Int, every: BillEvery = .monthly, from: Int? = nil) {
        bills.append(Bill(id: nextID("b"), name: name, amount: amount, due: due, paid: false, source: "Added by you",
                          repeats: every.rawValue, category: .bills,
                          fromMonth: every == .monthly ? nil : Bill.monthText(from ?? monthIndex)))
        showToast("\(name) added")
    }

    /// A yearly one renews in the month `month` (a month index; this month when nil) every year.
    func addSubscription(name: String, amount: Int, renewsDay: Int, yearly: Bool = false, month: Int? = nil) {
        let named = yearly ? Planner.monthNames[(month ?? monthIndex) % 12] : monthShort
        subscriptions.append(Subscription(id: nextID("u"), name: name, amount: amount, renews: "\(renewsDay) \(named)", groupID: nil,
                                          yearly: yearly ? true : nil))
        showToast("\(name) added")
    }

    /// Billed through Apple or Google ("apple", "google"), or directly (nil): see `storeBilledSubscription`.
    func setSubscriptionBilledVia(_ id: String, _ via: String?) {
        guard let index = subscriptions.firstIndex(where: { $0.id == id }) else { return }
        subscriptions[index].billedVia = via
        showToast(via == nil ? "\(subscriptions[index].name) is billed directly"
                  : "\(subscriptions[index].name) is billed through \(via == "apple" ? "Apple" : "Google Play")")
    }

    func setSubscriptionGroup(_ id: String, groupID: String?) {
        guard let index = subscriptions.firstIndex(where: { $0.id == id }) else { return }
        subscriptions[index].groupID = groupID
        sheet = nil
        if let groupID, let group = groups[groupID] {
            showToast("\(subscriptions[index].name) split with \(group.name) every month")
        } else {
            showToast("\(subscriptions[index].name) is personal again")
        }
    }

    func subscriptionShare(_ sub: Subscription) -> Int {
        guard let groupID = sub.groupID, let group = groups[groupID], !group.members.isEmpty else { return sub.amount }
        return Int((Double(sub.amount) / Double(group.members.count)).rounded())
    }

    /// A category budget is a limit inside its plan bucket, so it's kept to what the bucket has left for it (S16).
    func setBudget(_ category: Category, limit: Int) {
        if let room = budgetRoom(for: category), limit > room {
            guard room > 0 else {
                showToast("\(bucketName(of: category)) has nothing left for a \(category.label) budget. Lower another one first.")
                return
            }
            budgets[category] = room
            showToast("\(category.label) budget set to \(inr(room)), all that's left in \(bucketName(of: category))")
            return
        }
        budgets[category] = limit
        showToast("\(category.label) budget set to \(inr(limit))")
    }

    func removeBudget(_ category: Category) {
        budgets[category] = nil
        showToast("\(category.label) budget removed")
    }

    func addLent(name: String, amount: Int, direction: LentDirection) {
        lent.append(LentItem(id: nextID("l"), name: name, amount: amount, direction: direction,
                             note: (direction == .lent ? "Lent" : "Borrowed") + " today"))
        showToast("Saved")
    }

    func lentAction(_ id: String) {
        guard let index = lent.firstIndex(where: { $0.id == id }) else { return }
        let item = lent[index]
        if item.direction == .lent && !item.reminded {
            // The share sheet opens with the reminder written (WhatsApp, Messages…); marked reminded once sent.
            let first = item.name.split(separator: " ").first.map(String.init) ?? item.name
            var lines = ["Hi \(first), a reminder about the \(inrShown(item.amount)) I lent you."]
            if !settings.upi.isEmpty { lines.append("Pay me on UPI: \(settings.upi)") }
            ShareOut.text(lines.joined(separator: "\n")) { [weak self] sent in
                guard let self, sent, let index = self.lent.firstIndex(where: { $0.id == id }) else { return }
                self.lent[index].reminded = true
            }
        } else {
            lent[index].done = true
            showToast(item.direction == .lent ? "Marked as received" : "Marked as paid back")
        }
    }

    func addGoal(name: String, target: Int, groupID: String?) {
        goals.append(Goal(id: nextID("go"), name: name, target: target, saved: 0, groupID: groupID, contributions: []))
        showToast("\(name) created")
    }

    // MARK: - Rules

    func addRule(match: String, category: Category, groupID: String?, autoConfirm: Bool = false) {
        let rule = Rule(id: nextID("ru"), match: match, category: category, groupID: groupID, enabled: true, autoConfirm: autoConfirm)
        rules.append(rule)
        var applied = 0
        for i in txns.indices where txns[i].waitingForReview && MerchantNames.ruleMatches(match, txns[i].title) {
            txns[i].category = category
            if let groupID { txns[i].suggestedGroupID = groupID }
            applied += 1
        }
        // Skip review also clears what was already waiting for it.
        let kept: Int = applySkipReview(rule)
        showToast("Rule saved" + (kept > 0 ? " · \(kept) payment\(kept == 1 ? "" : "s") in review logged"
                                  : applied > 0 ? " · applied to \(applied) payment\(applied == 1 ? "" : "s") in review" : ""))
    }

    /// A rule set to skip review also clears what's already waiting: its matching payments in To review are logged
    /// as personal, as they would have been had the rule been there when they came. Without this the rule read
    /// "no review" while a payment it names sat in To review. Personal rules only: a split still asks, since who
    /// was there can differ; and never a row that's in doubt or has a question of its own. Returns how many it logged.
    @discardableResult
    func applySkipReview(_ rule: Rule) -> Int {
        guard rule.enabled, rule.autoConfirm, rule.groupID == nil, rule.gateway == nil, rule.digits == nil else { return 0 }
        let ids: [String] = txns.filter {
            $0.waitingForReview && $0.kind == .expense && !$0.inDoubt && $0.ask == nil && MerchantNames.ruleMatches(rule.match, $0.title)
        }.map(\.id)
        for id in ids { keepPersonal(id, quiet: true) }
        return ids.count
    }

    var includedAccountCount: Int {
        shownSourceKeys.filter { accountIncluded[$0, default: true] }.count
    }

}

// MARK: - Group expense drafts

/// Everything Add expense collects, saved in one go (new or edited).
struct ExpenseDraft {
    var title: String
    var amount: Int
    var paidBy: String
    var splits: [String: Int]
    var category: Category
    var day: Int?
    var monthsAgo: Int = 0
    var note: String = ""
    var method: String?
    var receipt: Data?
    var payments: [ExpensePayment] = []
    var items: [ExpenseItem] = []
    var extras: Int = 0
    var discount: Int = 0
    var currency: String?
    var foreignAmount: Double?
    var reimbursed: Bool = false

    init(title: String, amount: Int, paidBy: String, splits: [String: Int], category: Category) {
        self.title = title
        self.amount = amount
        self.paidBy = paidBy
        self.splits = splits
        self.category = category
    }

    func apply(to expense: inout GroupExpense) {
        expense.monthsAgo = monthsAgo
        expense.note = note
        expense.method = method
        // A new or removed photo needs uploading (or dropping); an untouched one keeps its upload.
        if receipt != expense.receipt {
            expense.receipt = receipt
            expense.receiptKey = nil
        }
        // A single payment by the main payer is just `paidBy`.
        expense.payments = payments.count == 1 && payments[0].person == paidBy && payments[0].label.isEmpty ? [] : payments
        expense.items = items
        expense.extras = extras
        expense.discount = discount
        expense.currency = currency
        expense.foreignAmount = foreignAmount
        expense.reimbursed = reimbursed
    }
}

/// You and one person, summed across every group.
struct PersonBalance: Identifiable {
    struct Part: Hashable {
        let groupID: String
        let amount: Int
    }

    let person: String
    /// Positive: they owe you. Negative: you owe them.
    var net = 0
    var groups: [Part] = []
    var id: String { person }
}
