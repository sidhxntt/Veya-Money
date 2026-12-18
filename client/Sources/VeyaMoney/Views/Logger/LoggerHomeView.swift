import Inject
import SwiftUI

/// The Logger home, as Till: this month's spending as a line you scrub (Ledger's chart), three lenses on it,
/// slide to log a payment, then the shortcuts and every payment below.
struct LoggerHomeView: View {
    @ObserveInjection private var inject
    @Environment(AppStore.self) private var store
    @State private var searchOpen = false
    @State private var search = ""
    @State private var lens: TillLens = .all
    @State private var lensTick = 0

    var body: some View {
        @Bindable var store = store
        GeometryReader { geo in
            let width = max(0, geo.size.width - 32)
            // The first screen ends just above the floating tab bar (64 pt tall, 8 pt off the bottom),
            // with the slider sitting right on top of it. The chart takes whatever height is left.
            let firstScreen = max(560, geo.size.height - 86)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        // Landing on Home, the screen builds itself top to bottom.
                        topBar
                            .tabLanding(0)
                        hero
                            .tabLanding(1)
                            .padding(.top, 16)
                        // The month as a line, edge to edge, with its ranges under it.
                        TillLedger(lens: lens, planLimit: planLimit)
                            // The floor is low enough that with both extra lines showing (To review, and the
                            // note under safe to spend) the slider still clears the tab bar on a 6.3-inch phone.
                            .frame(minHeight: 150, maxHeight: 398)
                            .tabLanding(2)
                            .padding(.top, 18)
                        lenses(width: width)
                            .tabLanding(3)
                            .padding(.top, 16)
                        // On a tall phone the chart stops at its full height and the slider still sits on the tab bar.
                        Spacer(minLength: 0)
                        pay
                            .tabLanding(4)
                            .padding(.top, 20)
                    }
                    .frame(height: firstScreen, alignment: .top)
                    below(filter: $store.loggerFilter)
                        .tabLanding(5)
                }
                .background(alignment: .top) {
                    // A faint lift in the ground behind the chart.
                    EllipticalGradient(colors: [Till.lift, Till.ground], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                        .frame(width: 840, height: 600)
                        .offset(y: 30)
                        .allowsHitTesting(false)
                }
            }
            .scrollIndicators(.hidden)
            // Scrolled content fades out under the status bar instead of running into the clock.
            .overlay(alignment: .top) {
                // Solid all the way down the status bar, then a short fade: at 85% the rows still showed through
                // the clock.
                let solid: Double = Double(geo.safeAreaInsets.top) / Double(geo.safeAreaInsets.top + 14)
                LinearGradient(stops: [.init(color: Till.ground, location: 0), .init(color: Till.ground, location: solid),
                                       .init(color: Till.ground.opacity(0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: geo.safeAreaInsets.top + 14)
                    .offset(y: -geo.safeAreaInsets.top)
                    .allowsHitTesting(false)
            }
            // The ground under the floating tab bar, as on Goals & plans: nothing scrolls behind the bar.
            .overlay(alignment: .bottom) {
                VStack(spacing: 0) {
                    LinearGradient(colors: [Till.ground.opacity(0), Till.ground], startPoint: .top, endPoint: .bottom)
                        .frame(height: 10)
                    Till.ground.frame(height: 72 + geo.safeAreaInsets.bottom)
                }
                .offset(y: geo.safeAreaInsets.bottom)
                .allowsHitTesting(false)
            }
        }
        .background(Till.ground.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .environment(\.till, true)
        .sensoryFeedback(.selection, trigger: lensTick)
        .enableInjection()
    }

    // MARK: Data

    /// The money plan's spending buckets for the month, or 0 without a plan.
    private var planLimit: Int {
        guard let plan = store.plan, store.monthlyIncome > 0 else { return 0 }
        return plan.buckets.filter { !$0.isSavings }.reduce(0) { $0 + store.target($1) }
    }

    private func pick(_ next: TillLens) {
        lens = next == .all || lens != next ? next : .all
        lensTick += 1
    }

    // MARK: Top

    private var topBar: some View {
        let s = store.settings
        // "Live" only once something has come through on this iPhone: the app can't see Shortcuts.
        let state = AutoLogState(s, seen: CaptureLog.shared.seen)
        // Worked once, nothing lately: maybe an iOS update switched the automation off.
        let quiet = !CaptureLog.shared.quiet(s).isEmpty
        return HStack(spacing: 10) {
            // The tab's heading, lined up with the figure under it.
            TabHeading(title: "Home", leading: 8)
                .fixedSize()

            Spacer(minLength: 8)

            Button {
                store.push(.settingsAutoLogging)
            } label: {
                livePill(state, quiet: quiet)
                    .frame(height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TillPress())
            .accessibilityLabel(quiet ? "Auto-logging has gone quiet. Check it"
                                : state == .live ? "Payments log themselves. Auto-logging settings"
                                : state == .setUp ? "Set up auto-logging" : "Auto-logging is off. Settings")

            // Your memoji (or initials if you haven't picked one) opens Profile, where Wren lives.
            Button {
                store.push(.profile)
            } label: {
                // Bigger than the row's 44 pt, without pushing the header down.
                Avatar(text: s.initials, swatch: store.swatch(person: "me"), size: 58, gender: s.gender)
                    .padding(.vertical, -7)
            }
            .buttonStyle(TillPress())
            .accessibilityLabel("Open profile")
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    /// Auto-logging at a glance: a white "Set up" pill until something has come through, then a live dot; an
    /// amber "Quiet" when it worked before but nothing has come through lately.
    @ViewBuilder
    private func livePill(_ state: AutoLogState, quiet: Bool) -> some View {
        switch state {
        case .live where quiet:
            HStack(spacing: 7) {
                Circle().fill(Theme.amber).frame(width: 7, height: 7)
                Text("Quiet")
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.amber)
            .padding(.horizontal, 4)
        case .setUp:
            HStack(spacing: 5) {
                Text("Set up")
                Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold))
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Till.ground)
            .padding(.horizontal, 13)
            .frame(height: 30)
            .background(Capsule().fill(Till.ink))
        case .live, .paused:
            HStack(spacing: 7) {
                TillPulseDot(on: state == .live)
                Text(state == .live ? "Live" : "Paused")
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Till.ink2)
            .padding(.horizontal, 4)
        }
    }

    private var hero: some View {
        let spend = store.totalSpend
        let limit = planLimit
        let days = "\(store.daysLeft) day\(store.daysLeft == 1 ? "" : "s") left"
        return VStack(alignment: .leading, spacing: 0) {
            Text("Spent in \(store.monthName)")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Till.ink2)
            HStack(alignment: .center, spacing: 3) {
                // the same weight as the Goals & plans total: not bold
                TillMoney(text: store.inr(spend), size: 66, value: Double(spend), weight: .medium)
                    .layoutPriority(1)
                // A small arrow beside the total: the month's insights. Drawn 30 pt wide, pressable over 44.
                Button {
                    store.push(.monthInsights)
                } label: {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Till.ink2)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Till.tile))
                        .overlay(Circle().strokeBorder(.white.opacity(0.07), lineWidth: 0.5))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(TillPress(scale: 0.9))
                .accessibilityLabel("\(store.monthName) insights")
                .accessibilityHint("Opens this month's insights")
                Spacer(minLength: 0)
            }
            .padding(.top, 2)
            Group {
                if limit > 0 {
                    let pct = Int((Double(spend) / Double(limit) * 100).rounded())
                    Text("\(Text("\(pct)%").foregroundStyle(pct > 100 ? Till.bad : Till.ink).fontWeight(.semibold)) of your \(store.inr(limit)) plan · \(days)")
                } else {
                    Text("Your share only · \(days)")
                }
            }
            .font(.system(size: 14, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(Till.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 6)
            // Caught payments aren't in the total until you decide on them: say how much is waiting.
            let waiting = store.reviewSpend
            if waiting.count > 0 {
                Button {
                    store.push(.review)
                } label: {
                    // No count here: To review can also hold money in and other months' rows, which this amount
                    // leaves out, so a count beside it never matched the "4 new" on the tile below.
                    Text("Not in this total yet: \(store.inr(waiting.amount)) waiting in To review")
                        .font(.system(size: 13, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Till.ink2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentShape(Rectangle())
                }
                .buttonStyle(TillPress())
                .padding(.top, 4)
                .accessibilityHint("Opens To review")
            }
        }
        .padding(.horizontal, 24)
    }

    // MARK: Lenses

    private func lenses(width: CGFloat) -> some View {
        let unit = max(0, (width - 16) / 3.24)
        let month = store.txns.filter { $0.monthsAgo == 0 && store.isCounted($0) }
        // Repeats are counted over the month.
        let repeats = month.filter { $0.recurringID != nil || $0.billID != nil }
        // Money in is counted over the last seven days, like This week.
        let incoming = store.weekIncome
        let cameIn = incoming.reduce(0) { $0 + $1.total }
        // The last seven days against the seven before, as This week counts them. (The month is the big figure above.)
        let days = store.weekOrdinals
        let week = store.spend(inOrdinals: days)
        let weekBefore = store.spend(inOrdinals: days.map { $0 - 7 })
        let change: Int? = weekBefore > 0 ? Int((Double(week - weekBefore) / Double(weekBefore) * 100).rounded()) : nil
        let repeatTotal = repeats.reduce(0) { $0 + $1.share }
        return HStack(spacing: 8) {
            // "Last 7 days", as the screen it opens is called: it's the seven days up to today, not the calendar week.
            TillLensTile(title: "Last 7 days", mark: .none, value: store.inr(week), amount: Double(week),
                         detail: change.map { $0 == 0 ? "Same as before" : $0 < 0 ? "↓ \(-$0)% vs before" : "↑ \($0)% vs before" } ?? "Your share",
                         detailColor: change.map { $0 <= 0 ? Till.good : Till.bad } ?? Till.ink2,
                         selected: lens == .all, outlined: true, width: unit * 1.14) {
                // Already showing everything: open the week.
                if lens == .all { store.push(.weeklySummary) } else { pick(.all) }
            }
            .accessibilityHint(lens == .all ? "Opens the last 7 days" : "Shows every payment")
            TillLensTile(title: "Money in", mark: .arrowIn, value: store.inr(cameIn), amount: Double(cameIn),
                         detail: incoming.isEmpty ? "None this week" : "Last 7 days",
                         selected: lens == .moneyIn, width: unit * 1.1) { pick(.moneyIn) }
            .accessibilityHint(lens == .moneyIn ? "Shows spending again" : "Draws the line from money in")
            TillLensTile(title: "Repeats", mark: .tone, value: "\(repeats.count)", amount: Double(repeats.count),
                         detail: repeats.isEmpty ? "None yet" : "\(store.inr(repeatTotal)) fixed",
                         selected: lens == .repeats, width: unit) { pick(.repeats) }
        }
        .padding(.horizontal, 16)
    }

    // MARK: Slide to log

    private var pay: some View {
        let hasPlan = planLimit > 0
        let today = store.spendByDay(monthsAgo: 0)[store.today] ?? 0
        let amount = hasPlan ? store.safePerDay : today
        let next = dueCorner
        return VStack(spacing: 14) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(hasPlan ? "Safe to spend today" : "Spent today")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Till.ink2)
                    TillMoney(text: store.inr(amount), size: 22, value: Double(amount))
                }
                Spacer(minLength: 12)
                Button {
                    store.push(.bills)
                } label: {
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(next?.title ?? "No bills due")
                            .font(.system(size: 13.5, weight: .semibold))
                            .tracking(-0.07)
                            .foregroundStyle(Till.ink)
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(next?.detail ?? "Rest of \(store.monthName)")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(next?.overdue == true ? Till.bad : Till.ink2)
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(TillPress())
                .accessibilityHint("Opens Bills")
            }
            .padding(.horizontal, 8)

            // Over the plan, review rows counted, money friends owe you: said under it, never taken from it.
            if hasPlan, let note = store.safeToSpendNote {
                Text(note)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(store.overspent > 0 ? Till.bad : Till.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
            }

            TillSlide(title: "Slide to log a payment", doneText: "Opening a new payment") {
                store.push(.addExpense)
            }
        }
        .padding(.horizontal, 16)
    }

    private func dueLabel(_ day: Int) -> String {
        day == store.today ? "Due today" : day == store.today + 1 ? "Due tomorrow" : "Due \(day) \(store.monthShort)"
    }

    /// The corner beside safe to spend: anything overdue comes first (a bill or an EMI, counted as spending or
    /// not), then whichever bill or EMI is due soonest. It used to look at bills ahead only, so an EMI due sooner
    /// and every overdue bill went unsaid on Home.
    private var dueCorner: (title: String, detail: String, overdue: Bool)? {
        struct Due {
            let name: String
            let amount: Int
            let day: Int
            /// "14 Dec", or the month it was first due for a one-off left over from an earlier month.
            let when: String
            let overdue: Bool
        }
        var items: [Due] = []
        for bill in store.billsOwed {
            let earlier: Int? = bill.every == .once ? bill.startMonth.flatMap { $0 < store.monthIndex ? $0 : nil } : nil
            let when: String = earlier.map { "\(bill.due) \(store.monthLabel($0))" } ?? "\(bill.due) \(store.monthShort)"
            items.append(Due(name: bill.name, amount: bill.amount, day: bill.due, when: when, overdue: store.isOverdue(bill)))
        }
        for emi in store.planner.emis where emi.isOwed {
            items.append(Due(name: "\(emi.name) EMI", amount: emi.amount, day: emi.day, when: "\(emi.day) \(store.monthShort)",
                             overdue: emi.isOverdue(today: store.today)))
        }
        let late: [Due] = items.filter { $0.overdue }
        if late.count == 1, let one = late.first {
            return ("\(one.name) · \(store.inr(one.amount))", "Overdue since \(one.when)", true)
        }
        if let oldest = late.min(by: { $0.day < $1.day }) {
            let total: Int = late.reduce(0) { $0 + $1.amount }
            return ("\(late.count) overdue · \(store.inr(total))", "Oldest was due \(oldest.when)", true)
        }
        guard let soonest = items.filter({ !$0.overdue && $0.day >= store.today }).min(by: { $0.day < $1.day }) else { return nil }
        return ("\(soonest.name) · \(store.inr(soonest.amount))", dueLabel(soonest.day), false)
    }

    // MARK: Below the chart

    private func below(filter: Binding<LoggerFilter>) -> some View {
        let reviewCount = store.reviewCount
        let week = store.billsOwed.filter { $0.due >= store.today && $0.due <= store.today + 6 }
        let emis = store.planner.emis.filter { !$0.paidThisMonth && $0.day >= store.today && $0.day <= store.today + 6 }
        let billsDue = week.reduce(0) { $0 + $1.amount } + emis.reduce(0) { $0 + $1.amount }
        let nextDue = (week.map(\.due) + emis.map(\.day)).min()
        // Anything whose day has gone by unpaid is said on the tile too: "this week" only looks ahead.
        let overdue: Int = store.billsOwed.filter { store.isOverdue($0) }.count
            + store.planner.emis.filter { $0.isOverdue(today: store.today) }.count
        let nextDay: String? = nextDue.map { "\($0) \(store.monthShort)" }
        let billsValue: String
        let billsDetail: String
        if billsDue > 0 {
            billsValue = store.inr(billsDue)
            if overdue > 0 {
                billsDetail = "\(overdue) overdue · next \(nextDay ?? "this week")"
            } else {
                billsDetail = nextDay.map { "Next on \($0)" } ?? "Due this week"
            }
        } else {
            billsValue = overdue > 0 ? "\(overdue) overdue" : "All paid"
            billsDetail = overdue > 0 ? "Nothing else due this week" : "Nothing due this week"
        }
        let past = store.pastLoggedMonths.count
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                TillInfoTile(symbol: "tray.full.fill", title: "To review", value: reviewCount > 0 ? "\(reviewCount) new" : "All clear",
                             amount: Double(reviewCount), detail: reviewCount > 0 ? "Mark personal or split" : "New payments land here",
                             dot: reviewCount > 0, cover: 1) { // Ember
                    store.push(.review)
                }
                TillInfoTile(symbol: "doc.text.fill", title: "Bills this week", value: billsValue,
                             amount: Double(billsDue), detail: billsDetail,
                             cover: 3) { // Meadow
                    store.push(.bills)
                }
            }

            VStack(spacing: 0) {
                TillRow(symbol: "chart.line.uptrend.xyaxis", title: "Month insights", detail: "Pace, budgets and habits") {
                    store.push(.monthInsights)
                }
                TillRowDivider()
                TillRow(symbol: "calendar", title: "Past months",
                        detail: past == 0 ? "Nothing before \(store.monthName) yet" : "\(past) month\(past == 1 ? "" : "s") logged") {
                    store.push(.loggerMonths)
                }
                if !store.groupOrder.isEmpty {
                    TillRowDivider()
                    TillRow(symbol: "rectangle.stack", title: "Groups", detail: groupsDetail) {
                        store.switchTab(.groups)
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Till.tile))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.07), lineWidth: 0.5))
            .padding(.top, 8)

            Text("Every payment")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Till.ink2)
                .padding(.top, 30)
                .padding(.leading, 8)

            HStack(spacing: 6) {
                FilterScroller(selection: filter)
                Button {
                    withAnimation(.snappy) {
                        searchOpen.toggle()
                        search = ""
                    }
                } label: {
                    Image(systemName: searchOpen ? "xmark" : "magnifyingglass")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Till.ink)
                        .frame(width: 42, height: 42)
                        .background(Circle().fill(Till.tile))
                        .overlay(Circle().strokeBorder(.white.opacity(0.07), lineWidth: 0.5))
                }
                .buttonStyle(TillPress())
                .accessibilityLabel(searchOpen ? "Close search" : "Search transactions")
            }
            .padding(.top, 10)

            if searchOpen {
                TextField("", text: $search, prompt: Text("Search merchant or person").foregroundStyle(Till.ink3))
                    .font(.system(size: 15))
                    .foregroundStyle(Till.ink)
                    .tint(Till.toneColor)
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Till.tile))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 1))
                    .padding(.top, 10)
                    .transition(.opacity)
            }

            LazyVStack(alignment: .leading, spacing: 0) {
                if store.loggerFilter == .recurring {
                    RecurringHeader()
                        .padding(.top, 14)
                }
                if sections.isEmpty {
                    emptyState
                        .padding(.top, 14)
                }
                ForEach(sections, id: \.day) { section in
                    Text(section.day.uppercased())
                        .font(.system(size: 12, weight: .semibold))
                        .tracking(0.5)
                        .foregroundStyle(Till.ink3)
                        .padding(.top, 18)
                        .padding(.bottom, 2)
                        .padding(.leading, 4)
                    ForEach(section.items) { txn in
                        TxnRow(txn: txn)
                            .padding(.horizontal, 4)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 40)
        .padding(.bottom, 130)
    }

    private var groupsDetail: String {
        // The same figure and words as the Groups tab opens on: what you're owed less what you owe.
        let net = store.groupsNet
        if net > 0 { return "You're owed \(store.inr(net)) overall" }
        if net < 0 { return "You owe \(store.inr(-net)) overall" }
        return store.totalOwedToMe > 0 ? "All square overall" : "All settled up"
    }

    @ViewBuilder
    private var emptyState: some View {
        let query = search.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            let searchAll: (title: String, action: () -> Void)? = store.loggerFilter == .all ? nil
                : (title: "Search all", action: { withAnimation(.snappy) { store.loggerFilter = .all } })
            TillEmptyCard(
                title: "No matches for \"\(query)\"",
                message: store.loggerFilter == .all
                    ? "Nothing in any month matches. Search by merchant, person, category or note, or try a shorter word."
                    : "Nothing in \(store.loggerFilter.rawValue) matches. Try All, or a shorter word.",
                primary: ("Clear search", { withAnimation(.snappy) { search = "" } }),
                secondary: searchAll)
        } else {
            LoggerEmptyState(filter: store.loggerFilter)
        }
    }

    private struct DaySection {
        var day: String
        var items: [Txn]
    }

    private var sections: [DaySection] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let searching = !query.isEmpty
        let filtered = store.txns
            // Searching looks through every month; otherwise the list is this month only.
            .filter { $0.status == .logged && (searching || $0.monthsAgo == 0) }
            .filter { t in
                switch store.loggerFilter {
                case .all: return true
                case .personal: return t.groupID == nil && !t.kind.isMoneyIn && t.kind != .paidBack
                case .shared: return t.groupID != nil
                case .moneyIn: return t.kind.isMoneyIn
                // Anything set to repeat, plus bill and EMI payments.
                case .recurring: return t.recurringID != nil || t.billID != nil
                }
            }
            .filter { !searching || store.searchMatches($0, query) }
            .sorted { $0.monthsAgo == $1.monthsAgo ? $0.sortKey > $1.sortKey : $0.monthsAgo < $1.monthsAgo }
        var out: [DaySection] = []
        for t in filtered {
            let label = store.dayLabel(t.day, monthsAgo: t.monthsAgo)
            if let index = out.firstIndex(where: { $0.day == label }) {
                out[index].items.append(t)
            } else {
                out.append(DaySection(day: label, items: [t]))
            }
        }
        return out
    }
}

extension AppStore {
    /// Search: every word you type has to start a word somewhere in the row's name, the person,
    /// the group, the category, where it came from or the note; a number matches the amount.
    /// So "ra" finds Rahul, Rapido and Rent, but not "withdrawal".
    func searchMatches(_ t: Txn, _ query: String) -> Bool {
        var fields = [t.title, t.category.label, t.source, t.note]
        if let personID = t.personID { fields.append(name(personID)) }
        if let groupID = t.groupID, let group = groups[groupID] { fields.append(group.name) }
        if let type = t.incomeType, t.kind == .income { fields.append(type.label) }
        switch t.kind {
        case .income: fields.append("money in income")
        case .refund: fields.append("refund")
        case .transfer: fields.append("transfer")
        case .atm: fields.append("atm cash")
        case .received: fields.append("paid back settle")
        case .paidBack: fields.append("paid back settle")
        case .expense: break
        }
        let words = fields.joined(separator: " ").lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
        let amounts = [t.total, t.share].map(String.init)
        return query.lowercased().split(separator: " ").allSatisfy { term in
            let term = String(term).filter { $0.isLetter || $0.isNumber }
            guard !term.isEmpty else { return true }
            if term.allSatisfy(\.isNumber) { return amounts.contains { $0.hasPrefix(term) } || words.contains { $0.hasPrefix(term) } }
            return words.contains { $0.hasPrefix(term) }
        }
    }
}

// MARK: - Shortcut tiles and rows

/// "To review" and "Bills this week" (and a goal's tiles), in the lens tiles' style.
struct TillInfoTile: View {
    let symbol: String
    let title: String
    let value: String
    var amount: Double = 0
    let detail: String
    var dot = false
    /// One of the group covers (`Almanac.paints`) as wet paint behind it; nil for the plain tile.
    var cover: Int? = nil
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let quiet = cover == nil ? Till.ink2 : Color.white.opacity(0.82)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                    Text(title).font(.system(size: 12, weight: .semibold))
                    if dot {
                        Circle().fill(Till.toneColor).frame(width: 6, height: 6)
                    }
                }
                .foregroundStyle(quiet)
                Spacer(minLength: 8)
                TillMoney(text: value, size: 23, value: amount)
                Text(detail)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(quiet)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
            .background {
                if let cover {
                    AlmanacTintFill(group: cover).clipShape(shape)
                } else {
                    shape.fill(Till.tile)
                }
            }
            .overlay(shape.strokeBorder(.white.opacity(0.07), lineWidth: 0.5))
            .contentShape(shape)
        }
        .buttonStyle(TillPress())
    }
}

struct TillRow: View {
    let symbol: String
    let title: String
    let detail: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Till.ink)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(.white.opacity(0.08)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .tracking(-0.15)
                        .foregroundStyle(Till.ink)
                    Text(detail)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Till.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Till.ink3)
            }
            .padding(.horizontal, 14)
            .frame(height: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(TillPress(scale: 0.98))
    }
}

struct TillRowDivider: View {
    var body: some View {
        Rectangle()
            .fill(.white.opacity(0.06))
            .frame(height: 0.5)
            .padding(.leading, 62)
    }
}

/// A white pill for the main action, a glass one for the other.
private struct TillCapsuleStyle: ButtonStyle {
    var filled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(filled ? Till.ground : Till.ink)
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(Capsule().fill(filled ? Till.ink : .white.opacity(0.08)))
            .overlay(Capsule().strokeBorder(.white.opacity(filled ? 0 : 0.1), lineWidth: 0.5))
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(Till.spring, value: configuration.isPressed)
    }
}

/// An empty list, said plainly, with what to do about it.
private struct TillEmptyCard: View {
    let title: String
    let message: String
    var primary: (title: String, action: () -> Void)? = nil
    var secondary: (title: String, action: () -> Void)? = nil
    var extra: AnyView? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .tracking(-0.17)
                    .foregroundStyle(Till.ink)
                Text(message)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Till.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if primary != nil || secondary != nil {
                HStack(spacing: 8) {
                    if let primary { Button(primary.title, action: primary.action).buttonStyle(TillCapsuleStyle(filled: true)) }
                    if let secondary { Button(secondary.title, action: secondary.action).buttonStyle(TillCapsuleStyle(filled: false)) }
                }
            }
            if let extra { extra }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Till.tile))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.07), lineWidth: 0.5))
    }
}

// MARK: - Recurring tab header

/// Above the Recurring tab's list: how many repeat, what they add up to, and a link to what's still to come.
private struct RecurringHeader: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let rows = store.txns.filter { $0.monthsAgo == 0 && $0.status == .logged && ($0.recurringID != nil || $0.billID != nil) }
        let out = rows.filter { !$0.kind.isMoneyIn }.reduce(0) { $0 + ($1.groupID != nil ? $1.share : $1.total) }
        let upcoming = store.recurringThisMonth.filter { !$0.done && !$0.moneyIn }
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        Button {
            store.push(.bills)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Till.toneColor))
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(store.inr(out)) repeating this month")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Till.ink)
                    Text(upcoming.isEmpty ? "Nothing else due this month"
                         : "\(upcoming.count) still to come · \(store.inr(upcoming.reduce(0) { $0 + $1.amount }))")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Till.ink2)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Till.ink3)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(shape.fill(Till.tile))
            .overlay(shape.strokeBorder(.white.opacity(0.07), lineWidth: 0.5))
            .contentShape(shape)
        }
        .buttonStyle(TillPress(scale: 0.98))
        .accessibilityHint("Opens Bills, with everything that repeats")
    }
}

// MARK: - Filter tabs

/// The list's tabs in one scrolling track, each pill as wide as its name, so they never squash.
private struct FilterScroller: View {
    @Binding var selection: LoggerFilter
    /// One thumb shared by every option, so a switch slides it across instead of fading.
    @Namespace private var thumb

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(LoggerFilter.allCases, id: \.self) { option in
                        let selected = option == selection
                        Button {
                            withAnimation(.snappy) {
                                selection = option
                                proxy.scrollTo(option, anchor: .center)
                            }
                        } label: {
                            Text(option.rawValue)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(selected ? Till.ground : Till.ink2)
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 16)
                                .frame(height: 34)
                                .background { if selected { Capsule().fill(Till.ink).matchedGeometryEffect(id: "thumb", in: thumb) } }
                        }
                        .buttonStyle(.plain)
                        .id(option)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(4)
            }
            .background(Capsule().fill(Till.tile))
            .overlay(Capsule().strokeBorder(.white.opacity(0.07), lineWidth: 0.5))
            .clipShape(Capsule())
            .onAppear { proxy.scrollTo(selection, anchor: .center) }
        }
    }
}

// MARK: - Empty state

/// What the list shows before anything's been logged, for each filter.
private struct LoggerEmptyState: View {
    @Environment(AppStore.self) private var store
    let filter: LoggerFilter

    var body: some View {
        switch filter {
        case .all, .personal:
            TillEmptyCard(
                title: filter == .all ? "Nothing logged yet" : "No personal spending yet",
                message: filter == .all
                    ? "Payments land here by themselves as they happen, and draw the line up. You can add one by hand too."
                    : "Anything you pay for just yourself shows up here, sorted into categories.",
                primary: ("Add a payment", { store.push(.addExpense) }),
                secondary: ("Paste an alert", { store.logClipboardAlert() }),
                extra: AnyView(sources))
        case .shared:
            TillEmptyCard(
                title: "Nothing shared yet",
                message: "Split a bill with friends and your share shows up here, next to your own spending. Only your part counts.",
                primary: ("Go to Groups", { store.switchTab(.groups) }),
                secondary: ("New group", { store.push(.newGroup) }))
        case .moneyIn:
            TillEmptyCard(
                title: "No money in yet",
                message: "Salary, refunds and friends paying you back land here, so you see what came in.",
                primary: ("Log money in", { store.push(.addIncome) }),
                secondary: ("Paste an alert", { store.logClipboardAlert() }))
        case .recurring:
            TillEmptyCard(
                title: "Nothing repeats yet",
                message: "Rent, a maid's salary or the milkman. Set it once and it logs itself every month.",
                primary: ("Set up a repeat", { store.push(.recurring) }))
        }
    }

    /// How payments log themselves, and whether it's on and has come through yet.
    private var sources: some View {
        let on = store.settings.smsCapture
        let working = AutoLogState.Way.sms.delivered(CaptureLog.shared.seen)
        return Button {
            store.push(.settingsAutoLogging)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "message.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(on ? .white : Till.ink2)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(on ? Till.toneColor : .white.opacity(0.08)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Logs itself from bank SMS").font(.system(size: 14, weight: .semibold)).foregroundStyle(Till.ink)
                    Text(!on ? "Off" : working ? "Working" : "Nothing yet")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(on && working ? Till.good : Till.ink2)
                }
                Spacer(minLength: 8)
                Text("Set up").font(.system(size: 13, weight: .semibold)).foregroundStyle(Till.toneColor)
            }
            .padding(.top, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(TillPress(scale: 0.98))
        .accessibilityLabel("Logs itself from bank SMS. Set up")
    }
}
