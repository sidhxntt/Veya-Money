import Inject
import SwiftUI

struct PlanHomeView: View {
    @ObserveInjection private var inject
    @Environment(AppStore.self) private var store
    /// A pot is held on the Knead canvas: the page stays put under the finger.
    @State private var holding = false
    @State private var showPlans = false
    @State private var showRank = false

    var body: some View {
        @Bindable var store = store
        GeometryReader { geo in
            // The first screen is the Knead board, ending just above the floating tab bar.
            let firstScreen = max(640, geo.size.height - 86)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // The tab's heading, like Groups'; the board takes the rest of the first screen.
                    // Landing on Goals & plans, the screen builds itself top to bottom.
                    TabHeading(title: "Goals & plans", font: Knead.font(35, .bold), leading: 20)
                        .frame(height: 44)
                        .tabLanding(0)
                        .padding(.top, 4)
                    Group {
                        if store.plan == nil && store.budgets.isEmpty {
                            emptyBoard(height: firstScreen - 54)
                        } else {
                            KneadBoard(height: firstScreen - 54) { holding = $0 }
                        }
                    }
                    .tabLanding(1, rise: 40)

                    VStack(spacing: 10) {
                        HStack(spacing: 8) {
                            SegmentedPills(options: [(PlanMain.plan, "Plan"), (PlanMain.goals, "Goals")],
                                           selection: $store.planMain, height: 42, fontSize: 15)
                            addButton
                        }
                        summaryLine
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 28)
                    .environment(\.till, true)
                    .tabLanding(2)

                    VStack(alignment: .leading, spacing: 0) {
                        switch store.planMain {
                        case .plan: planContent
                        case .goals: goalsContent
                        case .bills: billsContent
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 130)
                    .environment(\.till, true)
                    .tabLanding(3)
                }
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(holding)
            // Scrolled content stops under the status bar instead of running into the clock, as on Home: solid down
            // the status bar, then a short fade. Without it the board's pots drew over the time.
            .overlay(alignment: .top) {
                let solid: Double = Double(geo.safeAreaInsets.top) / Double(geo.safeAreaInsets.top + 14)
                LinearGradient(stops: [.init(color: Knead.ground, location: 0), .init(color: Knead.ground, location: solid),
                                       .init(color: Knead.ground.opacity(0), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: geo.safeAreaInsets.top + 14)
                    .offset(y: -geo.safeAreaInsets.top)
                    .allowsHitTesting(false)
            }
            // Nothing shows behind the tab bar: the ground runs from just above the bar to the bottom
            // edge, with a short fade, so the rows below the board stay out of sight until scrolled to.
            .overlay(alignment: .bottom) {
                VStack(spacing: 0) {
                    LinearGradient(colors: [Knead.ground.opacity(0), Knead.ground], startPoint: .top, endPoint: .bottom)
                        .frame(height: 10)
                    Knead.ground.frame(height: 72 + geo.safeAreaInsets.bottom)
                }
                .offset(y: geo.safeAreaInsets.bottom)
                .allowsHitTesting(false)
            }
        }
        .background(Knead.ground.ignoresSafeArea())
        // Everything under the board draws in Knead's dark style.
        .environment(\.colorScheme, .dark)
        .toolbar(.hidden, for: .navigationBar)
        .enableInjection()
    }

    /// Each envelope this month: what it holds (with last month's leftover or what it borrowed) and what's left.
    private var envelopesCard: some View {
        let list = store.envelopes()
        let s = store.planner.styleSettings
        return FormCard(title: "Envelopes") {
            if list.isEmpty { emptyText("No envelopes filled yet.") }
            ForEach(list) { envelope in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(envelope.category.label).font(Knead.font(15, .semibold))
                        Spacer()
                        Text(envelope.left <= 0 ? "Empty" : "\(store.inr(envelope.left)) left")
                            .font(Knead.font(13, .semibold)).foregroundStyle(envelope.left <= 0 ? Theme.red : Theme.ink)
                    }
                    let notes: [String] = [
                        envelope.rolledOver > 0 ? "\(store.inr(envelope.rolledOver)) rolled over from \(store.shortMonthName(ago: 1))" : nil,
                        envelope.borrowedFrom.isEmpty ? nil : "Borrowed \(store.inr(envelope.borrowed)) from \(AppStore.list(Array(Set(envelope.borrowedFrom)).map(\.label).sorted()))",
                        envelope.lentTo.isEmpty ? nil : "Lent \(store.inr(-envelope.borrowed)) to \(AppStore.list(Array(Set(envelope.lentTo)).map(\.label).sorted()))",
                    ].compactMap { $0 }
                    Text("\(store.inr(envelope.spent)) of \(store.inr(envelope.limit))" + notes.map { " · " + $0 }.joined())
                        .font(Knead.font(12)).foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 10)
                if envelope.id != list.last?.id { RowDivider() }
            }
            Text(s.whenEmpty == .borrow ? "An empty envelope borrows from the fullest one." : "You're warned at 80% and when one is empty.")
                .font(Knead.font(12)).foregroundStyle(Theme.subtle)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 10)
        }
    }

    /// Each sinking fund: what's put aside, what it's for, and this month's amount to put in.
    private var fundsCard: some View {
        let funds = store.planner.styleSettings.funds.filter(\.on)
        return FormCard(title: "Sinking funds") {
            if funds.isEmpty { emptyText("No funds picked yet.") }
            ForEach(funds) { fund in
                let done = store.fundSetAside(fund)
                let full = store.fundStillNeeded(fund) == 0
                let tied = fund.billID.flatMap { id in
                    id.hasPrefix("sub:") ? store.subscriptions.first { "sub:\($0.id)" == id }?.name : store.bills.first { $0.id == id }?.name
                }
                PlanRow(initial: String(fund.name.prefix(1)), swatch: Theme.subSwatch, title: fund.name,
                        subtitle: "\(store.inr(fund.saved ?? 0)) of \(store.inr(fund.amount)) by \(Planner.monthNames[fund.month - 1])"
                            + (tied.map { " · paying \($0) draws on it" } ?? ""),
                        subtitleColor: Theme.subtle,
                        amount: full ? "Ready" : store.inr(store.fundPerMonth(fund)) + "/mo",
                        button: full || done ? ((full ? "Full" : "Put aside"), SmallButtonStyle.done) : ("Put aside", SmallButtonStyle.dark),
                        open: nil, act: { if !full && !done { withAnimation(.snappy) { store.putAside(fund.id) } } })
            }
        }
    }

    /// Save first, once payday has come: one tap adds the month's amounts to the picked goals.
    private func paydayCard(_ text: String) -> some View {
        FormCard(title: "Payday") {
            VStack(alignment: .leading, spacing: 12) {
                Text(text.replacingOccurrences(of: " Tap to add it.", with: ""))
                    .font(Knead.font(14)).foregroundStyle(Theme.body)
                    .fixedSize(horizontal: false, vertical: true)
                SmallButton(title: "Add to goals", style: .dark, height: 34) { withAnimation(.snappy) { store.saveFirstNow() } }
            }
            .padding(.vertical, 12)
        }
    }

    private var addButton: some View {
        IconCircleButton(systemName: "plus", label: "Add a goal or to your plan") {
            store.push(.planAdd(.goal))
        }
    }

    // MARK: Summary

    private var summaryLine: some View {
        let info = summary
        return HStack {
            Text(info.left).font(Knead.font(12)).foregroundStyle(Theme.subtle)
            Spacer()
            Text(info.right).font(Knead.font(12, .semibold))
            if store.planMain == .bills && store.planDay != nil {
                SmallButton(title: "Show all", style: .outline, height: 26) { store.planDay = nil }
            }
        }
    }

    private var summary: (left: String, right: String) {
        switch store.planMain {
        case .plan:
            guard let plan = store.plan else { return ("No money plan yet", "\(store.inr(store.monthlyIncome)) a month in") }
            let partial = store.partialFirstMonth.map {
                " · first month from \(Calendar.india.component(.day, from: $0)) \(store.monthShort), spending targets scaled"
            } ?? ""
            return ("\(plan.name) of \(store.inr(store.monthlyIncome))" + partial, "\(store.inr(store.savedThisMonth)) saved this month")
        case .goals:
            return ("\(store.goals.count) goal\(store.goals.count == 1 ? "" : "s")", "\(store.inr(store.goals.reduce(0) { $0 + $1.saved })) saved")
        case .bills:
            let left = store.planDay.map { "Due on \(store.weekday($0)), \($0) \(store.monthShort)" } ?? "Bills, EMIs and subscriptions"
            return (left, "\(store.inr(store.stillDue)) still to come")
        }
    }

    // MARK: Plan

    @ViewBuilder
    private var planContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let plan = store.plan {
                if store.paydayPassed && !store.saveFirstDone, let payday = store.paydayMessage, payday.canAdd { paydayCard(payday.body) }
                yourPlanCard
                if let left = store.lastMonthLeftover { MonthEndCard(left: left) }
                incomeCard
                SectionLabel("Buckets · \(plan.buckets.count)").padding(.top, 2)
                BucketsCard(plan: plan)
                if store.planner.style == .envelopes { envelopesCard }
                if store.planner.style == .sinkingFunds { fundsCard }
                MonthReview(plan: plan)
                Button {
                    store.push(.planStyle(store.planner.style))
                } label: {
                    Label("Edit money plan", systemImage: "slider.horizontal.3")
                        .font(Knead.font(15, .semibold))
                        .foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Capsule().fill(Theme.card))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                Button("Turn off money plan") { store.askRemovePlan() }
                    .font(Knead.font(14, .semibold))
                    .foregroundStyle(Till.bad)
                    .frame(maxWidth: .infinity, minHeight: 40)
            } else {
                MoneyPlansEntry()
                if store.planner.incomes.isEmpty {
                    // A plan splits your income, so it helps to have that first.
                    Button { store.sheet = .income(nil) } label: {
                        HStack(spacing: 6) {
                            Text("Add your income first")
                            Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .bold))
                        }
                        .font(Knead.font(14, .semibold))
                        .foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Capsule().fill(Theme.card))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                }
                if !store.planner.incomes.isEmpty { incomeCard }
                budgetsCard
            }
        }
        .padding(.top, 10)
    }

    /// No plan and no budgets: the board is how a plan works, as slabs that pile up (Construct's
    /// pile-up), dealing themselves; under them, the way to pick a plan, where the tick sits on a board.
    private func emptyBoard(height: CGFloat) -> some View {
        let hasIncome = store.monthlyIncome > 0
        return PileUp(
            steps: [
                .init(title: hasIncome ? "Your income is in" : "Add your income",
                      line: hasIncome ? "\(store.inr(store.monthlyIncome)) a month for a plan to share out."
                                      : "Salary, freelance, rent you get. A plan shares it out.",
                      tag: hasIncome ? "Done" : "₹ in", tone: .black, ink: .white, heat: .fire),
                .init(title: "Pick a money plan",
                      line: "50/30/20, envelopes and \(PlanStyle.allCases.count - 2) more. Then put each category in needs, wants or later.",
                      tag: "\(PlanStyle.allCases.count) plans", tone: .black, ink: .white, heat: .gas),
                .init(title: "Pots fill this board", line: "Squeeze them to move money, and see what's safe to spend each day.",
                      tag: "Daily", tone: .black, ink: .white, heat: .violet),
            ],
            label: store.monthName.lowercased(), note: "no money plan yet",
            ground: Knead.ground, ink: Knead.paper, dim: Knead.dim,
            onHold: { holding = $0 })
        .frame(height: height)
        .overlay(alignment: .bottomLeading) {
            Button { showPlans = true } label: {
                HStack(spacing: 6) {
                    Text("Pick a money plan")
                    Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .bold))
                }
                .font(Knead.font(15, .semibold))
                .foregroundStyle(Knead.ground)
                .padding(.horizontal, 20)
                .frame(height: 50)
                .background(Capsule().fill(Knead.paper))
            }
            .buttonStyle(TillPress())
            .padding(.leading, 20)
            .padding(.bottom, 12)
        }
        .moneyPlansDeck(isPresented: $showPlans)
    }

    /// Which kind of plan you're on and what it says right now. Tap to see all plans.
    /// The plan everything on this tab follows, made the loudest thing here (see `MoneyPlanHero`).
    @ViewBuilder
    private var yourPlanCard: some View {
        if let plan = store.plan {
            // A real button, not the whole card: the paint under it feels every touch, and a card-wide
            // button lost its taps to that.
            MoneyPlanHero(style: store.planner.style, plan: plan, title: store.planner.style.name,
                          footnote: "Every budget, bucket and goal here follows it.") {
                Button { store.push(.planAdd(.plan)) } label: {
                    Text("Change plan")
                        .font(Knead.font(13, .bold))
                        .foregroundStyle(Till.ground)
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background(Capsule().fill(Color.white))
                        .contentShape(Capsule())
                }
                .buttonStyle(TillPress())
            }
            .contextMenu {
                Button("Change plan", systemImage: "arrow.triangle.2.circlepath") { store.push(.planAdd(.plan)) }
                Button("Turn off money plan", systemImage: "trash", role: .destructive) { store.askRemovePlan() }
            }
            .accessibilityElement(children: .contain)
        }
    }

    private var incomeCard: some View {
        let incomes = store.planner.incomes
        return VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Income · \(store.inr(store.monthlyIncome)) a month")
            VStack(spacing: 0) {
                ForEach(incomes) { income in
                    IncomeLine(income: income)
                    RowDivider()
                }
                Button { store.sheet = .income(nil) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "plus").font(.system(size: 13, weight: .bold))
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Theme.chip))
                        Text(incomes.isEmpty ? "Add your salary or other income" : "Add income")
                            .font(Knead.font(14, .semibold))
                        Spacer()
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .modifier(SheetCardStyle())
        }
    }

    /// Without a plan, budgets still show, as a card of their own.
    @ViewBuilder
    private var budgetsCard: some View {
        let spend = store.categorySpend
        let categories = Category.allCases.filter { store.budgets[$0] != nil }
        if !categories.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel("Budgets")
                VStack(spacing: 0) {
                    ForEach(categories) { category in
                        BudgetLine(category: category, spent: spend[category] ?? 0, limit: store.budgets[category])
                        if category != categories.last { RowDivider() }
                    }
                }
                .modifier(SheetCardStyle())
            }
        }
    }

    // MARK: Goals

    @ViewBuilder
    private var goalsContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if store.goals.isEmpty {
                GoalIdeasEntry()
            } else {
                if store.emergencyFund == nil {
                    emergencySuggestion
                }
                let ranked = store.rankedGoals
                if ranked.count > 1 {
                    HStack(alignment: .firstTextBaseline) {
                        Text(store.planner.goalsRanked == true ? "In your order: the first is funded first"
                                                               : "Soonest date first: the first is funded first")
                            .font(Knead.font(12)).foregroundStyle(Theme.subtle)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        SmallButton(title: "Reorder", style: .outline, height: 28) { showRank = true }
                    }
                }
                ForEach(ranked) { goal in
                    GoalSheetCard(goal: goal)
                }
                let finished = store.finishedGoals
                if !finished.isEmpty {
                    SectionLabel("Finished · \(finished.count)").padding(.top, 6)
                    VStack(spacing: 0) {
                        ForEach(finished) { goal in
                            Button { store.push(.goal(goal.id)) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.green)
                                        .frame(width: 36, height: 36)
                                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.chip))
                                    Text(goal.name).font(Knead.font(14, .medium)).foregroundStyle(Theme.subtle)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 8)
                                    Text(store.inr(goal.saved)).font(Knead.font(14)).foregroundStyle(Theme.subtle).monospacedDigit()
                                }
                                .frame(minHeight: 50)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Back to goals", systemImage: "arrow.uturn.backward") { store.reopenGoal(goal.id) }
                                Button("Delete goal", systemImage: "trash", role: .destructive) { store.askDeleteGoal(goal.id) }
                            }
                        }
                    }
                    .modifier(SheetCardStyle())
                }
            }
        }
        .padding(.top, 10)
        .drawer(isPresented: $showRank) { GoalRankSheet() }
    }

    private var emergencySuggestion: some View {
        let suggested = store.monthlyNeeds * 6
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return HStack(spacing: 12) {
            Image(systemName: "cross.case.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(hex: 0xFF8A8A))
                .frame(width: 42, height: 42)
                .background(Circle().fill(Color.white.opacity(0.08)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            VStack(alignment: .leading, spacing: 2) {
                Text("Start an emergency fund").font(Knead.font(15, .bold))
                Text(suggested > 0 ? "6 months of needs is about \(store.inr(suggested))" : "For a job loss or a hospital bill")
                    .font(Knead.font(12)).foregroundStyle(Theme.ink.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            SmallButton(title: "Start", style: .dark, height: 32) { store.push(.planAdd(.goal)) }
        }
        .foregroundStyle(Theme.ink)
        .padding(14)
        .background(shape.fill(Color.white.opacity(0.08)))
        .sticker(shape)
    }

    // MARK: Bills, EMIs, subscriptions, lent

    /// Overdue first, then what's due this month, then quarterly, yearly and one-off bills due in a later month.
    private var billList: [Bill] {
        store.planDay.map { day in store.billsOwed.filter { $0.due == day && !store.isOverdue($0) } } ?? (store.billsOwed + store.billsLater)
    }

    private var emiList: [EMI] {
        store.planner.emis.filter { store.planDay == nil || $0.day == store.planDay }.sorted { $0.day < $1.day }
    }

    @ViewBuilder
    private var billsContent: some View {
        let list = billList
        SectionLabel("Bills").padding(.top, 10).padding(.bottom, 2)
        if list.isEmpty { emptyText(store.planDay == nil ? "No upcoming bills." : "No bills that day.") }
        ForEach(list) { bill in
            let line = store.billLine(bill)
            PlanRow(initial: String(bill.name.prefix(1)), swatch: bill.category.swatch, title: bill.name,
                    subtitle: "\(line.text) · \(bill.source)"
                        + (store.planner.investmentBills.contains(bill.id) ? " · counts as saving" : ""),
                    subtitleColor: line.overdue ? Theme.red : store.isOwed(bill) && bill.due <= store.today + 2 ? Theme.warn : Theme.subtle,
                    amount: store.inr(bill.amount), button: ("Mark paid", .dark),
                    open: { store.push(.bill(bill.id)) }, act: { withAnimation(.snappy) { store.markBillPaid(bill.id) } })
        }

        let emis = emiList
        if !emis.isEmpty || store.planDay == nil {
            SectionLabel("EMIs").padding(.top, 14).padding(.bottom, 2)
            if emis.isEmpty { emptyText("No EMIs. Tap + to add a loan you're paying off.") }
            ForEach(emis) { emi in
                PlanRow(initial: String(emi.name.prefix(1)), swatch: Category.bills.swatch, title: "\(emi.name) EMI",
                        subtitle: store.emiLine(emi),
                        subtitleColor: emi.paidThisMonth ? Theme.green : emi.isOverdue(today: store.today) ? Theme.red
                            : emi.isOwed && emi.day <= store.today + 2 ? Theme.warn : Theme.subtle,
                        amount: store.inr(emi.amount),
                        button: emi.paidThisMonth ? ("Paid", SmallButtonStyle.done) : ("Mark paid", SmallButtonStyle.dark),
                        open: { store.sheet = .emi(emi.id) }, act: { withAnimation(.snappy) { store.toggleEMIPaid(emi.id) } })
            }
        }

        if store.planDay == nil {
            SectionLabel("Subscriptions").padding(.top, 14).padding(.bottom, 2)
            if store.subscriptions.isEmpty { emptyText("No subscriptions added yet.") }
            ForEach(store.subscriptions) { sub in
                let group = sub.groupID.flatMap { store.groups[$0] }
                PlanRow(initial: String(sub.name.prefix(1)), swatch: Theme.subSwatch, title: sub.name,
                        subtitle: group.map { "Split with \($0.name) · you pay \(store.inr(store.subscriptionShare(sub)))" } ?? store.subscriptionLine(sub),
                        subtitleColor: group == nil ? Theme.subtle : Theme.green,
                        amount: store.inr(sub.amount), button: group == nil ? ("Split?", SmallButtonStyle.dark) : ("Unsplit", SmallButtonStyle.done),
                        open: nil, act: {
                            if group == nil { store.sheet = .splitSubscription(sub.id) } else { store.setSubscriptionGroup(sub.id, groupID: nil) }
                        })
            }

            SectionLabel("Money lent & borrowed").padding(.top, 14).padding(.bottom, 2)
            if store.lent.isEmpty { emptyText("Nothing lent or borrowed outside groups.") }
            ForEach(store.lent) { item in
                let isLent = item.direction == .lent
                let button: (String, SmallButtonStyle) = item.done ? ("Settled", SmallButtonStyle.done)
                    : isLent ? (item.reminded ? "Mark received" : "Remind", SmallButtonStyle.dark) : ("Mark paid", SmallButtonStyle.dark)
                PlanRow(initial: String(item.name.prefix(1)), swatch: isLent ? Theme.settledSwatch : Theme.owedSwatch,
                        title: isLent ? "\(item.name) owes you" : "You owe \(item.name)",
                        subtitle: item.done ? "Settled" : item.note, subtitleColor: item.done ? Theme.green : Theme.subtle,
                        amount: store.inr(item.amount), button: button, open: nil, act: {
                            if !item.done { store.lentAction(item.id) }
                        })
            }

            let paid = store.bills.filter(\.paid)
            if !paid.isEmpty {
                SectionLabel("Paid this month").padding(.top, 14).padding(.bottom, 4)
                ForEach(paid) { bill in
                    Button { store.push(.bill(bill.id)) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.green)
                                .frame(width: 40, height: 40)
                                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.chip))
                            Text(bill.name).font(Knead.font(14, .medium)).foregroundStyle(Theme.subtle)
                            Spacer()
                            Text(store.inr(bill.amount)).font(Knead.font(14)).foregroundStyle(Theme.subtle)
                        }
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func emptyText(_ text: String) -> some View {
        Text(text)
            .font(Knead.font(14)).foregroundStyle(Theme.subtle)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
    }
}

// MARK: - Bucket section (Plan segment)

/// White rounded card for rows in the sheet.
private struct SheetCardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 16)
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.card))
            .sticker(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// An outlined bar, with a tick showing where spending should be by today.
private struct PaceBar: View {
    var fraction: Double
    var expected: Double?
    var color: Color
    var height: CGFloat = 12

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.chip)
                Capsule().fill(fraction > 1 ? Theme.danger : color)
                    .frame(width: max(fraction > 0 ? height : 0, geo.size.width * min(1, fraction)))
                if let expected, expected > 0, expected < 1 {
                    Rectangle().fill(Theme.ink)
                        .frame(width: 2, height: height + 6)
                        .offset(x: geo.size.width * expected - 1)
                }
            }
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
        }
        .frame(height: height)
    }
}

/// A circle that fills as a goal fills, with the percentage inside.
private struct PlanRing: View {
    var progress: Double
    var size: CGFloat = 48

    var body: some View {
        let done = progress >= 1
        ZStack {
            Circle().fill(Theme.card)
            Circle().stroke(Theme.chip, lineWidth: 6).padding(5)
            Circle()
                .trim(from: 0, to: min(1, progress))
                .stroke(Knead.kind(2).opacity(done ? 1 : 0.85), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(5)
            Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5)
            if done {
                Image(systemName: "checkmark").font(.system(size: size * 0.26, weight: .heavy))
            } else {
                Text("\(Int((min(1, progress) * 100).rounded()))%")
                    .font(Knead.font(size * 0.22, .bold))
                    .monospacedDigit()
            }
        }
        .foregroundStyle(Theme.ink)
        .frame(width: size, height: size)
    }
}

/// A status line in a capsule faintly tinted with what it means (good, careful, over), the icon in that colour.
private struct StatusChip: View {
    var text: String
    var symbol: String
    var tint: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(tint)
            Text(text).font(Knead.font(12, .semibold))
                .foregroundStyle(Till.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(tint.opacity(0.14)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
    }
}

/// One income: what it is, when it lands, and a quick "Got it" while it's still expected.
private struct IncomeLine: View {
    @Environment(AppStore.self) private var store
    let income: Income

    private var type: IncomeType {
        let name = income.name.lowercased()
        if name.contains("salary") { return .salary }
        if name.contains("freelance") || name.contains("upwork") { return .freelance }
        if name.contains("rent") { return .rent }
        if name.contains("interest") { return .interest }
        return .other
    }

    var body: some View {
        let when = income.frequency == .weekly ? "Every week"
            : income.frequency == .fortnightly ? "Every two weeks"
            : income.frequency.landsInSomeMonths ? income.cadence + (income.monthlyAmount == 0 ? " · not this month" : "")
            : income.frequency == .once ? "This month only" : "On the \(Planner.ordinalDay(income.day))"
        HStack(spacing: 12) {
            Button { store.sheet = .income(income.id) } label: {
                HStack(spacing: 12) {
                    IncomeIcon(type: type, size: 38)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(income.name).font(Knead.font(15, .semibold))
                        HStack(spacing: 5) {
                            Circle().fill(income.receivedThisMonth ? Theme.green : Theme.amber).frame(width: 7, height: 7)
                            Text(when + " · " + (income.receivedThisMonth ? "received" : "expected"))
                                .font(Knead.font(12))
                                .foregroundStyle(income.receivedThisMonth ? Theme.green : Theme.subtle)
                        }
                        if income.sender != nil {
                            Text("Logs itself from SMS").font(Knead.font(11)).foregroundStyle(Theme.subtle)
                        }
                    }
                    Spacer(minLength: 4)
                    Text(store.inr(income.amount)).font(Knead.font(15, .bold)).monospacedDigit()
                }
                .foregroundStyle(Theme.ink)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !income.receivedThisMonth {
                SmallButton(title: "Got it", style: .lime, height: 30) {
                    withAnimation(.snappy) { store.setIncomeReceived(income.id, true) }
                }
            }
        }
        .padding(.vertical, 12)
    }
}

/// A category with what's spent, its budget, and a bar when it has one.
private struct BudgetLine: View {
    @Environment(AppStore.self) private var store
    let category: Category
    let spent: Int
    let limit: Int?

    var body: some View {
        Button { store.sheet = .budget(category) } label: {
            HStack(spacing: 12) {
                CategoryIcon(category: category, size: 34)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(category.label).font(Knead.font(14, .semibold))
                        Spacer()
                        if let limit {
                            Text(spent > limit ? "\(store.inr(spent - limit)) over" : "\(store.inr(limit - spent)) left")
                                .font(Knead.font(12, .semibold))
                                .foregroundStyle(spent > limit ? Theme.red : Theme.subtle)
                        }
                        Text(store.inr(spent)).font(Knead.font(14, .bold)).monospacedDigit()
                    }
                    if let limit {
                        PaceBar(fraction: Double(spent) / Double(max(1, limit)), expected: nil,
                                color: spent > limit ? Knead.over : store.planColor(category), height: 8)
                    }
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(category.label): \(store.inr(spent))" + (limit.map { " of \(store.inr($0))" } ?? ""))
    }
}

/// Every bucket in one card, as charts. On top, the buckets side by side: what's used, with the bucket's
/// share of the plan faint behind. Then pick a bucket: its pace, and its categories (or, for savings, what
/// went in) as bars, each budget faint behind its bar.
private struct BucketsCard: View {
    @Environment(AppStore.self) private var store
    let plan: MoneyPlan
    @State private var picked: String?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let bucket = plan.buckets.first { $0.id == picked } ?? plan.buckets.first
        VStack(alignment: .leading, spacing: 16) {
            // What's been used in each bucket; spin it and the bucket under the notch opens below.
            let used = plan.buckets.map { store.used($0) }
            let anyUsed = used.contains { $0 > 0 }
            DialDonut(title: "Buckets",
                      slices: plan.buckets.enumerated().map { i, b in
                          DialDonut.Slice(label: "\(b.name) · \(b.percent)%", value: anyUsed ? used[i] : store.target(b), color: store.color(of: b))
                      },
                      money: { store.inr($0) },
                      onSelect: { i in
                          guard plan.buckets.indices.contains(i) else { return }
                          withAnimation(.snappy) { picked = plan.buckets[i].id }
                      })

            if let bucket {
                SegmentedPills(options: plan.buckets.map { ($0.id, $0.name) },
                               selection: Binding(get: { bucket.id }, set: { picked = $0 }), height: 32, fontSize: 12.5)
                detail(bucket)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Theme.card))
        .sticker(shape)
    }

    @ViewBuilder
    private func detail(_ bucket: PlanBucket) -> some View {
        let target = store.target(bucket)
        let used = store.used(bucket)
        let expected = store.expectedByToday(bucket)
        let color = store.color(of: bucket)
        let spend = store.categorySpend
        let categories = store.categories(in: bucket.id).filter { (spend[$0] ?? 0) > 0 || store.budgets[$0] != nil }
        let budgeted = store.categories(in: bucket.id).reduce(0) { $0 + (store.budgets[$1] ?? 0) }
        let pace = paceInfo(bucket, used: used, target: target, expected: expected)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(store.inr(used)).font(Knead.font(22, .bold)).monospacedDigit()
                    .contentTransition(.numericText(value: Double(used)))
                Text("of \(store.inr(target))").font(Knead.font(13)).foregroundStyle(Theme.subtle).monospacedDigit()
                Spacer(minLength: 4)
            }
            .animation(.snappy, value: bucket.id)
            StatusChip(text: pace.text, symbol: pace.symbol, tint: pace.tint)

            if bucket.isSavings {
                let entries = store.planner.savings
                if entries.isEmpty {
                    Text("Add money to a goal or pay a SIP and it shows up here.")
                        .font(Knead.font(12)).foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ValueBars(items: entries.map { entry in
                                  ValueBars.Item(id: entry.id, label: entry.title, value: entry.amount, color: color,
                                                 detail: "+\(store.inr(entry.amount)) · \(entry.day) \(store.monthShort)")
                              },
                              height: 140,
                              short: { Self.short($0) })
                        .accessibilityLabel("What went into savings")
                }
            } else if !categories.isEmpty {
                ValueBars(items: categories.map { category in
                              let spent = spend[category] ?? 0
                              let limit = store.budgets[category]
                              let over = limit.map { spent > $0 } ?? false
                              return ValueBars.Item(id: category.rawValue, label: category.label, value: spent, ghost: limit,
                                                    color: over ? ChartTone.pink : store.planColor(category),
                                                    detail: limit.map { spent > $0 ? "\(store.inr(spent)) · \(store.inr(spent - $0)) over"
                                                                                  : "\(store.inr(spent)) · \(store.inr($0 - spent)) left" }
                                                        ?? store.inr(spent))
                          },
                          height: 150,
                          short: { Self.short($0) })
                    .accessibilityLabel("\(bucket.name) by category")
                HStack {
                    Text("Faint bars are budgets. Touch a bar to read it.")
                        .font(Knead.font(11)).foregroundStyle(Theme.subtle)
                    Spacer(minLength: 8)
                    Menu {
                        ForEach(categories) { category in
                            Button { store.sheet = .budget(category) } label: { Label(category.label, systemImage: category.symbol) }
                        }
                    } label: {
                        Text("Edit a budget")
                            .font(Knead.font(12, .semibold))
                            .foregroundStyle(Till.ground)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background(Capsule().fill(Till.ink))
                    }
                }
            }

            if budgeted > target && target > 0 {
                Text("Budgets here add up to \(store.inr(budgeted)), more than this bucket's \(store.inr(target)).")
                    .font(Knead.font(12, .medium)).foregroundStyle(Theme.warn)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func paceInfo(_ bucket: PlanBucket, used: Int, target: Int, expected: Int) -> (text: String, symbol: String, tint: Color) {
        if bucket.isSavings {
            return used >= target
                ? ("Target reached for \(store.monthName)", "checkmark", Till.good)
                : ("\(store.inr(target - used)) still to put aside", "arrow.down.to.line", Till.ink2)
        }
        if used > target { return ("Over by \(store.inr(used - target))", "exclamationmark.triangle.fill", ChartTone.overText) }
        if used > expected { return ("\(store.inr(used - expected)) ahead of pace · go easy", "gauge.with.dots.needle.67percent", Color(hex: 0xFFB547)) }
        return ("On track · \(store.inr(target - used)) left", "checkmark", Till.good)
    }

    private static func short(_ value: Int) -> String {
        if AppStore.shared.settings.hideAmounts { return "₹••" }
        if value >= 1_00_000 { return "₹" + (Double(value) / 1_00_000).formatted(.number.precision(.fractionLength(0...1))) + "L" }
        if value >= 1_000 { return "₹" + (Double(value) / 1_000).formatted(.number.precision(.fractionLength(0...1))) + "k" }
        return "₹\(value)"
    }
}

/// One goal as a card: a filling ring, who it's with, and whether this month has had enough.
private struct GoalSheetCard: View {
    @Environment(AppStore.self) private var store
    let goal: Goal

    var body: some View {
        let group = goal.groupID.flatMap { store.groups[$0] }
        let schedule = store.goalSchedule(goal)
        let reached = goal.progress >= 1
        let onTrack = schedule.map { $0.thisMonth >= $0.perMonth } ?? true
        let status: (text: String, symbol: String, tint: Color) = {
            if reached { return ("Reached", "checkmark", Till.good) }
            if store.isOverdue(goal), let schedule {
                return ("Date passed in \(Planner.monthYear(schedule.date)) · pick a new one", "exclamationmark.circle.fill", Till.bad)
            }
            guard let schedule else { return ("\(store.inr(goal.target - goal.saved)) to go", "flag.fill", Till.ink2) }
            if onTrack { return ("On track · \(store.inr(schedule.perMonth)) a month till \(Planner.monthYear(schedule.date))", "checkmark", Till.good) }
            return ("\(store.inr(schedule.perMonth - schedule.thisMonth)) to add this month", "clock.fill", Color(hex: 0xFFB547))
        }()
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                PlanRing(progress: goal.progress)
                VStack(alignment: .leading, spacing: 4) {
                    Text(goal.name).font(Knead.font(16, .bold)).fixedSize(horizontal: false, vertical: true)
                    if let group {
                        HStack(spacing: 6) {
                            HStack(spacing: -5) {
                                ForEach((goal.members.isEmpty ? group.members : goal.members).prefix(4), id: \.self) { member in
                                    PersonAvatar(personID: member, size: 18)
                                }
                            }
                            Text(group.name).font(Knead.font(12)).foregroundStyle(Theme.subtle).fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        Text("Personal").font(Knead.font(12)).foregroundStyle(Theme.subtle)
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(store.inr(goal.saved)).font(Knead.font(16, .bold)).monospacedDigit()
                    Text("of \(store.inr(goal.target))").font(Knead.font(12)).foregroundStyle(Theme.subtle).monospacedDigit()
                }
            }
            HStack(spacing: 8) {
                StatusChip(text: status.text, symbol: status.symbol, tint: status.tint)
                Spacer(minLength: 4)
                if !reached {
                    SmallButton(title: "Add money", style: .dark, height: 32) { store.sheet = .contribute(goal.id) }
                }
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Theme.card))
        .sticker(shape)
        // The whole card opens the goal; its Add money button still adds money. Hold it to delete.
        .contentShape(shape)
        .onTapGesture { store.push(.goal(goal.id)) }
        .contextMenu {
            Button("Open", systemImage: "arrow.up.right") { store.push(.goal(goal.id)) }
            Button("Edit goal", systemImage: "pencil") { store.push(.editGoal(goal.id)) }
            Button("Delete goal", systemImage: "trash", role: .destructive) { store.askDeleteGoal(goal.id) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(goal.name): \(store.inr(goal.saved)) of \(store.inr(goal.target)). \(status.text)")
        .accessibilityAction(named: "Open") { store.push(.goal(goal.id)) }
    }
}

// MARK: - Month review

/// Plan against what really happened this month: a tile per bucket, then what stands out.
private struct MonthReview: View {
    @Environment(AppStore.self) private var store
    let plan: MoneyPlan

    var body: some View {
        let income = max(1, store.monthlyIncome)
        let spend = store.categorySpend
        let over = Category.allCases.compactMap { category -> (Category, Int)? in
            guard let limit = store.budgets[category], let spent = spend[category], spent > limit else { return nil }
            return (category, spent - limit)
        }
        let dated = store.goals.compactMap { goal in store.goalSchedule(goal).map { (goal, $0) } }.filter { $0.0.progress < 1 }
        let onTrack = dated.filter { $0.1.thisMonth >= $0.1.perMonth }.count
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(store.monthName) so far").font(Knead.font(17, .bold))
                Text("As a share of your \(store.inr(store.monthlyIncome)) income").font(Knead.font(12)).foregroundStyle(Theme.subtle)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: min(3, max(1, plan.buckets.count))), spacing: 8) {
                ForEach(plan.buckets) { bucket in
                    let used = store.used(bucket)
                    let isOver = !bucket.isSavings && used > store.target(bucket)
                    let tile = RoundedRectangle(cornerRadius: 14, style: .continuous)
                    VStack(alignment: .leading, spacing: 4) {
                        Capsule().fill(store.color(of: bucket)).frame(width: 22, height: 6)
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                        Text(bucket.name).font(Knead.font(12, .semibold)).fixedSize(horizontal: false, vertical: true)
                        Text("\(wholePercent(used, of: income))%")
                            .font(Knead.font(20, .bold)).monospacedDigit()
                            .foregroundStyle(isOver ? Theme.red : Theme.ink)
                        Text("of \(bucket.percent)% planned").font(Knead.font(10, .medium)).foregroundStyle(Theme.subtle)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(tile.fill(Theme.bg))
                    .overlay(tile.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                }
            }
            VStack(spacing: 10) {
                if !over.isEmpty {
                    callout("exclamationmark.triangle.fill", tint: Till.bad,
                            "Over budget: " + over.map { "\($0.0.label) by \(store.inr($0.1))" }.joined(separator: ", "))
                }
                if !dated.isEmpty {
                    callout("target", tint: onTrack == dated.count ? Till.good : Color(hex: 0xFFB547),
                            "\(onTrack) of \(dated.count) goal\(dated.count == 1 ? "" : "s") with a date got enough this month")
                }
                if store.pastLoggedMonths.contains(1) {
                    let last = store.monthTotal(ago: 1)
                    callout("calendar", tint: Till.ink2,
                            "In \(store.monthFullName(ago: 1)) you spent \(store.inr(last)), \(wholePercent(last, of: income))% of your income")
                }
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Theme.card))
        .sticker(shape)
    }

    private func callout(_ symbol: String, tint: Color, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(Circle().fill(tint.opacity(0.14)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
            Text(text)
                .font(Knead.font(13, .medium))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 5)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Plan row

struct PlanRow: View {
    var initial: String
    var swatch: Swatch
    var title: String
    var subtitle: String
    var subtitleColor: Color = Theme.subtle
    var amount: String
    var progress: Double? = nil
    /// Goals are "later" on the board: teal.
    var barColor: Color = Knead.kind(2)
    var button: (String, SmallButtonStyle)?
    /// Opens the row's details; nil when there's nothing more to show, so the row isn't a button.
    var open: (() -> Void)?
    var act: () -> Void
    /// On the Logger's screens: SF type, round glass initials, Till's ink.
    @Environment(\.till) private var till

    private var tillSubtitle: Color {
        subtitleColor == Theme.warn ? Color(hex: 0xFFB547) : subtitleColor == Theme.green ? Till.good
            : subtitleColor == Theme.red ? Till.bad : Till.ink2
    }

    var body: some View {
        HStack(spacing: 12) {
            if let open {
                Button(action: open) { label }.buttonStyle(.plain)
            } else {
                label
            }

            VStack(alignment: .trailing, spacing: 4) {
                if !amount.isEmpty {
                    Text(amount).font(till ? .system(size: 15, weight: .semibold) : Knead.font(15, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(till ? Till.ink : Theme.ink)
                }
                if let button {
                    SmallButton(title: button.0, style: button.1, height: 30, action: act)
                }
            }
        }
        .frame(minHeight: 62)
        .padding(.vertical, 4)
    }

    private var label: some View {
                HStack(spacing: 12) {
                    Avatar(text: initial, swatch: swatch, size: 40, square: !till)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(till ? .system(size: 15, weight: .semibold) : Knead.font(15, .semibold))
                            .foregroundStyle(till ? Till.ink : Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(subtitle).font(till ? .system(size: 12.5, weight: .medium) : Knead.font(12))
                            .foregroundStyle(till ? tillSubtitle : subtitleColor)
                            .fixedSize(horizontal: false, vertical: true)
                        if let progress {
                            ProgressBar(fraction: progress, color: barColor, height: 6, track: Theme.line).padding(.top, 3)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
    }
}
