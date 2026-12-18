import SwiftUI

/// One goal, as the Logger's Till: the goal is the tank and the dashed line its target. Every amount
/// added drops in as a marble, sized and coloured by how much it was, so the pile climbs toward the line.
/// Three tiles light up parts of the pile, the slider adds money, and the goal's date and history follow.
struct GoalTillView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let goalID: String

    @State private var lens: TillLens = .all
    @State private var tank = TillTankModel()
    @State private var awake = true
    @State private var visible = false
    @State private var tankOnScreen = true
    /// Amounts still falling: the big number only counts them once they land.
    @State private var inFlight: [String: Int] = [:]
    @State private var sale: TillSale?
    @State private var saleCount = 0
    @State private var lensTick = 0
    /// "Keep saving": asking for the new target.
    @State private var raising = false
    @State private var newTarget = ""

    private var goal: Goal? { store.goals.first { $0.id == goalID } }

    var body: some View {
        Group {
            if let goal {
                screen(goal)
            } else {
                Text("This goal is gone")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Till.ink2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .tillScreen("")
        .onAppear {
            visible = true
            syncTank()
        }
        .onDisappear { visible = false }
        .onChange(of: marbles) {
            if visible { syncTank() }
        }
        .sensoryFeedback(.selection, trigger: lensTick)
        .alert("Keep saving", isPresented: $raising) {
            TextField("New target (₹)", text: $newTarget).keyboardType(.numberPad)
            Button("Cancel", role: .cancel) {}
            Button("Raise target") { store.keepSaving(goalID, newTarget: rupees(newTarget)) }
        } message: {
            Text("A new target above \(store.inr(goal?.saved ?? 0)), what's saved so far.")
        }
    }

    private func screen(_ goal: Goal) -> some View {
        GeometryReader { geo in
            let width = max(0, geo.size.width - 32)
            // The first screen ends at the bottom of the phone, the slider resting just above it.
            let firstScreen = max(560, geo.size.height - 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        topBar(goal)
                        hero(goal)
                            .padding(.top, 14)
                        TillTank(model: tank, marbles: marbles, fill: goal.target > 0 ? goal.progress : nil,
                                 planLabel: targetLabel(goal), lens: lens, visible: visible && tankOnScreen,
                                 awake: $awake, sale: sale,
                                 emptyTitle: "Every rupee you add drops in here",
                                 emptyDetail: "One marble each, sized by the amount. Slide below to add money.",
                                 label: "A tank of marbles, one for each amount added to \(goal.name)") { id in
                            inFlight[id] = nil
                        }
                        .frame(width: width)
                        .frame(minHeight: 170, maxHeight: 352)
                        .padding(.top, 18)
                        .padding(.horizontal, 16)
                        .onScrollVisibilityChange(threshold: 0.05) { tankOnScreen = $0 }
                        lenses(goal, width: width)
                            .padding(.top, 16)
                        Spacer(minLength: 0)
                        add(goal)
                            .padding(.top, 20)
                    }
                    .frame(height: firstScreen, alignment: .top)
                    below(goal)
                }
                .background(alignment: .top) {
                    // A faint lift in the ground behind the tank.
                    EllipticalGradient(colors: [Till.lift, Till.ground], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
                        .frame(width: 840, height: 600)
                        .offset(y: 30)
                        .allowsHitTesting(false)
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    // MARK: Data

    /// One marble per amount added, oldest first. Money saved before amounts were kept one by one
    /// comes first, as even marbles (about two dozen of them), so the pile still shows it.
    private var marbles: [TillMarble] {
        guard let goal else { return [] }
        var out: [TillMarble] = []
        let recorded = goal.contributions.reduce(0) { $0 + $1.amount }
        let earlier = max(0, goal.saved - recorded)
        if earlier > 0 {
            let steps = [100, 200, 250, 500, 1000, 2000, 2500, 5000, 10_000, 20_000, 25_000, 50_000, 1_00_000]
            let per = steps.first { $0 >= earlier / 24 } ?? 1_00_000
            var left = earlier, k = 0
            while left > 0 && k < 40 {
                let amount = min(per, left)
                out.append(TillMarble(id: "e\(k)", amount: amount, kind: Till.band(amount), shared: false, repeats: false,
                                      title: "Saved before", detail: goal.name))
                left -= amount
                k += 1
            }
        }
        // The amounts added this month are the latest ones. Money taken out comes off the newest marbles.
        let thisMonth = store.planner.savings.filter { $0.goalID == goal.id }.count
        let count = goal.contributions.count
        var amounts = goal.contributions.map { max(0, $0.amount) }
        var takenOut = goal.contributions.reduce(0) { $0 + max(0, -$1.amount) }
        for k in amounts.indices.reversed() where takenOut > 0 {
            let cut = min(takenOut, amounts[k])
            amounts[k] -= cut
            takenOut -= cut
        }
        for (k, c) in goal.contributions.enumerated() where amounts[k] > 0 {
            out.append(TillMarble(id: "c\(k)", amount: amounts[k], kind: Till.band(amounts[k]), shared: c.who != "You",
                                  repeats: c.date == nil ? k >= count - thisMonth : store.addedThisMonth(goal, at: k),
                                  title: c.who, detail: goal.name))
        }
        return out
    }

    private func targetLabel(_ goal: Goal) -> String? {
        guard goal.target > 0 else { return nil }
        if store.settings.hideAmounts { return "Goal" }
        let k = Double(goal.target) / 1000
        let figure = k >= 100 || k == k.rounded() ? String(Int(k.rounded())) : String(format: "%.1f", k)
        return "Goal ₹\(figure)k"
    }

    private func syncTank() {
        let added = tank.sync(marbles, fill: goal.flatMap { $0.target > 0 ? $0.progress : nil }, reduced: reduceMotion)
        if added.isEmpty {
            inFlight = [:]
        } else {
            for m in added { inFlight[m.id] = m.amount }
            if let last = added.last {
                saleCount += 1
                sale = TillSale(id: saleCount, marble: last)
            }
        }
        awake = true
    }

    private func pick(_ next: TillLens) {
        lens = next == .all || lens != next ? next : .all
        lensTick += 1
        awake = true
    }

    // MARK: Top

    private func topBar(_ goal: Goal) -> some View {
        let group = goal.groupID.flatMap { store.groups[$0] }
        let people = group.map { goal.members.isEmpty ? $0.members : goal.members } ?? []
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(goal.name)
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.4)
                    .foregroundStyle(Till.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(group.map { "With \($0.name)" } ?? "Personal goal")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Till.ink2)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let group {
                Button {
                    store.push(.group(group.id))
                } label: {
                    HStack(spacing: -8) {
                        ForEach(people.prefix(4), id: \.self) { member in
                            PersonAvatar(personID: member, size: 30)
                        }
                    }
                    .padding(.horizontal, 4)
                    .frame(height: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(TillPress())
                .accessibilityLabel("Open \(group.name)")
            }
            Menu {
                Button("Edit goal", systemImage: "pencil") { store.push(.editGoal(goal.id)) }
                if goal.groupID == nil && !goal.isArchived {
                    if store.emergencyFund?.id == goal.id {
                        Button("Not my emergency fund", systemImage: "cross.case") { store.setEmergencyFund(goal.id, false) }
                    } else {
                        Button("This is my emergency fund", systemImage: "cross.case.fill") { store.setEmergencyFund(goal.id, true) }
                    }
                }
                if goal.isArchived {
                    Button("Back to goals", systemImage: "arrow.uturn.backward") { store.reopenGoal(goal.id) }
                } else if goal.target > 0 && goal.saved >= goal.target {
                    Button("I spent it", systemImage: "checkmark.seal") { store.spentGoal(goal.id) }
                    Button("Keep saving", systemImage: "arrow.up.forward") { newTarget = ""; raising = true }
                }
                // Add, take out, or tie it to a bill or SIP: the same sheet.
                Button(goal.saved > 0 ? "Take out or tie to a bill" : "Tie to a bill or SIP", systemImage: "arrow.up.arrow.down") {
                    store.sheet = .contribute(goal.id)
                }
                Button("Delete goal", systemImage: "trash", role: .destructive) {
                    store.askDeleteGoal(goal.id, leaving: true)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Till.ink)
                    .frame(width: 44, height: 44)
                    .background(TillGlass(shape: Circle()))
                    .contentShape(Circle())
            }
            .accessibilityLabel("More")
        }
        .padding(.horizontal, 24)
        .padding(.top, 4)
    }

    private func hero(_ goal: Goal) -> some View {
        let saved = max(0, goal.saved - inFlight.values.reduce(0, +))
        let left = max(0, goal.target - saved)
        let schedule = store.goalSchedule(goal)
        let pct = goal.target > 0 ? Int((Double(saved) / Double(goal.target) * 100).rounded()) : 0
        return VStack(alignment: .leading, spacing: 0) {
            Text("Saved so far")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Till.ink2)
            TillMoney(text: store.inr(saved), size: 66, value: Double(saved))
                .padding(.top, 2)
            Group {
                if goal.target > 0 && left == 0 {
                    Text("\(Text("Reached").foregroundStyle(Till.good).fontWeight(.semibold)) · your \(store.inr(goal.target)) goal")
                } else if goal.target > 0 {
                    let when = schedule.map { " · by \(Planner.monthYear($0.date))" } ?? ""
                    Text("\(Text("\(pct)%").foregroundStyle(Till.ink).fontWeight(.semibold)) of your \(store.inr(goal.target)) goal · \(store.inr(left)) to go\(when)")
                } else {
                    Text("No target set")
                }
            }
            .font(.system(size: 14, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(Till.ink2)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.top, 6)
        }
        .padding(.horizontal, 24)
    }

    // MARK: Lenses

    /// Per month, this month (lights up what went in this month), and friends (what others put in) or
    /// what's left on your own goal.
    private func lenses(_ goal: Goal, width: CGFloat) -> some View {
        let unit = max(0, (width - 16) / 3.24)
        let schedule = store.goalSchedule(goal)
        let thisMonth = schedule?.thisMonth ?? store.planner.savings.filter { $0.goalID == goal.id }.reduce(0) { $0 + $1.amount }
        let reached = goal.target > 0 && goal.saved >= goal.target
        let others = goal.contributions.filter { $0.who != "You" }
        let friends = Set(others.map(\.who))
        let fromFriends = others.reduce(0) { $0 + $1.amount }
        return HStack(spacing: 8) {
            TillLensTile(title: "Per month", mark: .none,
                         value: schedule.map { store.inr($0.perMonth) } ?? "No date", amount: Double(schedule?.perMonth ?? 0),
                         detail: reached ? "Goal reached" : schedule.map { "Till \(Planner.monthYear($0.date))" } ?? "Set one below",
                         detailColor: reached ? Till.good : Till.ink2,
                         selected: lens == .all, outlined: true, width: unit * 1.24) { pick(.all) }
            TillLensTile(title: "This month", mark: .tone, value: store.inr(thisMonth), amount: Double(thisMonth),
                         detail: {
                             guard let schedule, !reached else { return thisMonth > 0 ? "Added in \(store.monthName)" : "Nothing yet" }
                             return thisMonth >= schedule.perMonth ? "On track" : "\(store.inr(schedule.perMonth - thisMonth)) to add"
                         }(),
                         detailColor: schedule.map { reached || thisMonth >= $0.perMonth ? Till.good : Till.bad } ?? Till.ink2,
                         selected: lens == .repeats, width: unit) { pick(.repeats) }
            if goal.groupID != nil {
                TillLensTile(title: "Friends", mark: .ring, value: "\(friends.count)", amount: Double(friends.count),
                             detail: others.isEmpty ? "Nothing in yet" : "\(store.inr(fromFriends)) in",
                             selected: lens == .shared, width: unit) { pick(.shared) }
            } else {
                TillLensTile(title: "To go", mark: .ring, value: store.inr(max(0, goal.target - goal.saved)),
                             amount: Double(max(0, goal.target - goal.saved)),
                             detail: "of \(store.inr(goal.target))",
                             selected: false, width: unit) { pick(.all) }
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: Slide to add

    private func add(_ goal: Goal) -> some View {
        let schedule = store.goalSchedule(goal)
        let reached = goal.target > 0 && goal.saved >= goal.target
        let due = schedule.map { max(0, $0.perMonth - $0.thisMonth) } ?? 0
        return VStack(spacing: 14) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(reached ? "Goal reached" : due > 0 ? "To add this month" : "Left to save")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Till.ink2)
                    let figure = reached ? goal.saved : due > 0 ? due : max(0, goal.target - goal.saved)
                    TillMoney(text: store.inr(figure), size: 22, value: Double(figure))
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(schedule.map { "By \(Planner.monthYear($0.date))" } ?? "No date yet")
                        .font(.system(size: 13.5, weight: .semibold))
                        .tracking(-0.07)
                        .foregroundStyle(Till.ink)
                    Text(schedule.map { "\(store.inr($0.perMonth)) a month" } ?? "Set one below")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Till.ink2)
                }
            }
            .padding(.horizontal, 8)

            TillSlide(title: "Slide to add money", doneText: "Adding to \(goal.name)") {
                store.sheet = .contribute(goal.id)
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: Below the tank

    private func below(_ goal: Goal) -> some View {
        let schedule = store.goalSchedule(goal)
        let calendar = Calendar(identifier: .gregorian)
        let recorded = goal.contributions.reduce(0) { $0 + $1.amount }
        let earlier = max(0, goal.saved - recorded)
        return VStack(alignment: .leading, spacing: 0) {
            followThrough(goal)
            // When it should be reached, a month at a time.
            HStack(spacing: 12) {
                Image(systemName: "calendar")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Till.ink)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(.white.opacity(0.08)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Reach it by")
                        .font(.system(size: 15, weight: .semibold))
                        .tracking(-0.15)
                        .foregroundStyle(Till.ink)
                    Text(schedule.map { Planner.monthYear($0.date) } ?? "No date")
                        .font(.system(size: 12.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Till.ink2)
                        .contentTransition(.numericText())
                        .animation(Till.spring, value: schedule?.date)
                }
                Spacer(minLength: 8)
                stepButton("minus", "A month sooner") {
                    guard let date = schedule?.date else { return }
                    let earlier = calendar.date(byAdding: .month, value: -1, to: date) ?? date
                    // Stepping back past this month clears the date.
                    store.setGoalDate(goal.id, earlier < AppCalendar.startOfMonth(store.todayDate) ? nil : earlier)
                }
                stepButton("plus", "A month later") {
                    // A date that has passed moves on from this month, not from the old date.
                    let start = max(schedule?.date ?? store.todayDate, AppCalendar.startOfMonth(store.todayDate))
                    store.setGoalDate(goal.id, calendar.date(byAdding: .month, value: 1, to: start))
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 62)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Till.tile))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.07), lineWidth: 0.5))

            AskWrenCard(topic: wrenTopic(goal))
                .padding(.top, 8)

            if let group = goal.groupID.flatMap({ store.groups[$0] }) {
                VStack(spacing: 0) {
                    TillRow(symbol: "rectangle.stack", title: group.name, detail: "Open the group") {
                        store.push(.group(group.id))
                    }
                }
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Till.tile))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.07), lineWidth: 0.5))
                .padding(.top, 8)
            }

            let sources = store.goalSources(goal)
            let feeder = goal.billID.flatMap { id in store.bills.first { $0.id == id } }
            VStack(alignment: .leading, spacing: 3) {
                Text("Every amount")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Till.ink2)
                // What the bank confirmed, against what was typed in.
                Text((feeder.map { "Filled by \($0.name) when its SMS comes · " } ?? "")
                     + (sources.bank > 0 ? "\(store.inr(sources.bank)) confirmed by the bank, \(store.inr(sources.typed)) typed in" : "Typed in amounts are self-reported"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Till.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 30)
            .padding(.horizontal, 8)

            VStack(spacing: 0) {
                if goal.contributions.isEmpty && earlier == 0 {
                    Text("Nothing added yet. Slide above to add the first amount.")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Till.ink2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
                ForEach(Array(goal.contributions.enumerated().reversed()), id: \.offset) { k, c in
                    if k != goal.contributions.count - 1 { TillRowDivider() }
                    let when = store.addedOn(c) ?? (store.addedThisMonth(goal, at: k) ? "This month" : "Earlier")
                    let how = c.amount < 0 ? "" : c.fromBank ? " · from the bank SMS" : c.source == "bill" ? " · bill ticked by hand" : c.who == "You" ? " · self-reported" : ""
                    amountRow(c.amount, title: c.amount < 0 ? "You took out" : c.who == "You" ? "You added" : "\(c.who) added", detail: when + how)
                        .contextMenu {
                            if let id = c.id, c.who == "You" {
                                Button("Delete entry", systemImage: "trash", role: .destructive) { store.askDeleteContribution(goal.id, id: id) }
                            }
                        }
                        .accessibilityAction(named: "Delete entry") {
                            if let id = c.id, c.who == "You" { store.askDeleteContribution(goal.id, id: id) }
                        }
                }
                if earlier > 0 {
                    if !goal.contributions.isEmpty { TillRowDivider() }
                    amountRow(earlier, title: "Saved before", detail: "Before amounts were kept one by one")
                }
            }
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Till.tile))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.07), lineWidth: 0.5))
            .padding(.top, 10)
        }
        .padding(.horizontal, 16)
        .padding(.top, 40)
        .padding(.bottom, 60)
    }

    /// What a goal needs next: a date that passed, the two ways a reached goal ends, the finished note, and for a
    /// goal years away, saving as cash against investing with prices rising.
    @ViewBuilder
    private func followThrough(_ goal: Goal) -> some View {
        let reached = goal.target > 0 && goal.saved >= goal.target
        if goal.isArchived {
            noteCard(symbol: "checkmark.seal.fill", title: "Finished: you spent it",
                     detail: "Kept here for the record. It's out of your goals, the plan and the Invest tab.") {
                SmallButton(title: "Back to goals", style: .outline, height: 32) { store.reopenGoal(goal.id) }
            }
        } else if reached {
            noteCard(symbol: "flag.checkered", title: "You got there",
                     detail: "Spent it? Finish the goal. Still going? Raise the target.") {
                HStack(spacing: 8) {
                    SmallButton(title: "I spent it", style: .dark, height: 32) { store.spentGoal(goal.id) }
                    SmallButton(title: "Keep saving", style: .outline, height: 32) { newTarget = ""; raising = true }
                }
            }
        } else if store.isOverdue(goal), let date = store.planner.goalDates[goal.id] {
            noteCard(symbol: "exclamationmark.circle.fill", title: "The date passed in \(Planner.monthYear(date))",
                     detail: "\(store.inr(max(0, goal.target - goal.saved))) is still to go. Pick a new date to spread it out again.") {
                HStack(spacing: 8) {
                    ForEach([3, 6, 12], id: \.self) { months in
                        SmallButton(title: months == 12 ? "In a year" : "In \(months) months", style: .outline, height: 32) {
                            store.moveGoalDate(goal.id, monthsFromNow: months)
                        }
                    }
                }
            }
        }
        if let outlook = store.longGoalOutlook(goal) {
            let inflation = Int(GoalMath.inflation * 100), growth = Int(GoalMath.growth * 100)
            noteCard(symbol: "chart.line.uptrend.xyaxis", title: "Years away, two ways to look at it",
                     detail: "Kept as cash at today's prices: \(store.inr(outlook.plain)) a month. If prices rise \(inflation)% a year, "
                        + "it will cost about \(store.inr(outlook.futureCost)); invested in a mix that grows \(growth)% a year, about "
                        + "\(store.inr(outlook.invested)) a month gets there. Both rates are assumptions, not promises, and this "
                        + "isn't investment advice.") { EmptyView() }
        }
    }

    private func noteCard<Actions: View>(symbol: String, title: String, detail: String,
                                         @ViewBuilder actions: () -> Actions) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Till.ink)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(.white.opacity(0.08)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .tracking(-0.15)
                        .foregroundStyle(Till.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(detail)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Till.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            actions()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Till.tile))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.07), lineWidth: 0.5))
        .padding(.bottom, 8)
    }

    /// What it takes a month to get there, or how long it takes at the pace so far.
    private func wrenTopic(_ goal: Goal) -> WrenTopic {
        let left = max(0, goal.target - goal.saved)
        let schedule = store.goalSchedule(goal)
        let take: String
        if left == 0 {
            take = "You\u{2019}re there. Ask me what to save for next."
        } else if let schedule {
            let short = schedule.perMonth - schedule.thisMonth
            take = short > 0 ? "\(store.inr(short)) more this month keeps you on time."
                : "This month is done. \(store.inr(schedule.perMonth)) a month gets you there on time."
        } else {
            take = "Done in a year at \(store.inr((left + 11) / 12)) a month. Set a date and I\u{2019}ll keep track."
        }
        var facts = "\(goal.name): \(store.inrShown(goal.saved)) saved of \(store.inrShown(goal.target)), \(store.inrShown(left)) to go."
        if let schedule {
            facts += " Wanted by \(Planner.monthYear(schedule.date)), \(schedule.months) months: \(store.inrShown(schedule.perMonth)) a month, \(store.inrShown(schedule.thisMonth)) added this month."
        } else {
            facts += " No date set."
        }
        facts += " Monthly income \(store.inrShown(store.monthlyIncome))."
        return WrenTopic(title: goal.name, take: take,
                         question: left == 0 ? "What should I save for next?" : "How do I reach \(goal.name) sooner?", facts: facts)
    }

    /// One amount: its marble, who added it and when, and how much.
    private func amountRow(_ amount: Int, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            TillMarbleDot(kind: Till.band(amount))
                .scaleEffect(1.6)
                .frame(width: 36, height: 36)
                .background(Circle().fill(.white.opacity(0.06)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .tracking(-0.15)
                    .foregroundStyle(Till.ink)
                    .lineLimit(1)
                Text(detail)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Till.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Text((amount < 0 ? "−" : "") + store.inr(amount))
                .font(Till.money(17))
                .monospacedDigit()
                .foregroundStyle(Till.ink)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 62)
        .accessibilityElement(children: .combine)
    }

    private func stepButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Till.ink)
                .frame(width: 36, height: 36)
                .background(TillGlass(shape: Circle()))
                .contentShape(Circle())
        }
        .buttonStyle(TillPress(scale: 0.9))
        .accessibilityLabel(label)
    }
}
