import Inject
import SwiftUI

/// The Groups tab, as Almanac: five colour cards lying over each other, each one a reading across all
/// your groups. Balance, who owes you most, what's been spent, how much is settled, and the groups
/// themselves (the blue card, which holds the bar: all groups, split a bill, new group).
struct GroupsHomeView: View {
    @ObserveInjection private var inject
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var open: Int?
    @State private var visible = false
    /// False until the tab has landed: the cards wait off the bottom, then deal up into the stack.
    @State private var landed = false
    /// When the Settled card last opened: its wedge sweeps in from nothing.
    @State private var sweepStart = Date.distantPast
    @State private var readings = Readings()
    /// How far each card's open list has been scrolled.
    @State private var lifts: [CGFloat] = [0, 0, 0, 0, 0]

    var body: some View {
        let _ = readings.refresh(store)
        GeometryReader { geo in
            let top = geo.safeAreaInsets.top
            let width = geo.size.width
            let layout = Layout(top: top, bottom: geo.safeAreaInsets.bottom, height: geo.size.height + top + geo.safeAreaInsets.bottom)
            ZStack(alignment: .topLeading) {
                stack(layout, width: width)
                header
                    .tabLanding(0)
                    .frame(width: width)
                    .offset(y: layout.headerY)
                bar
                    .tabLanding(5, rise: 40)
                    .frame(width: width)
                    .offset(y: layout.barY)
            }
            .frame(width: width, height: layout.height, alignment: .topLeading)
            .offset(y: -top)
        }
        .background(AlmanacGround().ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            visible = true
            landed = true
        }
        .onDisappear { visible = false }
        // A knock as a card opens, a lighter one as the stack settles.
        .sensoryFeedback(trigger: open) { _, new in new == nil ? .impact(weight: .light, intensity: 0.7) : .impact(weight: .medium) }
        .enableInjection()
    }

    private var paused: Bool { !visible || calm }

    /// A card tucked away under an open one doesn't need to keep drawing.
    private func still(_ isOpen: Bool) -> Bool { paused || (open != nil && !isOpen) }

    private func choose(_ index: Int?) {
        open = index
        if index == 3 { sweepStart = Date() }
    }

    // MARK: The stack

    /// Where each card's top edge sits, in full-screen points. Settled, the five share the room down to
    /// just above the bar, which sits over the app's tab bar. Open, the tapped card rises to the top and
    /// takes the whole screen, and every other card tucks away off the bottom on the same spring.
    private struct Layout {
        let height: CGFloat
        let headerY: CGFloat
        let first: CGFloat
        let barY: CGFloat
        let windSettled: CGFloat

        init(top: CGFloat, bottom: CGFloat, height: CGFloat) {
            self.height = height
            headerY = top + 4
            first = top + 54
            // The tab bar is 64 tall, 8 off the bottom of the safe area.
            barY = height - bottom - 72 - 14 - 56
            windSettled = barY - 64
        }

        /// An open card's list runs the card's whole length, down to the bottom of the screen; the pill
        /// and the tab bar float over its last stretch, so the list can scroll its last rows above them.
        var openRoom: OpenRoom { OpenRoom(full: height - first, covered: height - (barY - 8)) }

        func tops(_ open: Int?) -> [CGFloat] {
            if let open {
                return (0..<5).map { $0 == open ? first : height + 40 }
            }
            let room = windSettled - first
            return (0..<4).map { first + room / 4 * CGFloat($0) } + [windSettled]
        }
    }

    private func stack(_ layout: Layout, width: CGFloat) -> some View {
        let y = layout.tops(open)
        let cardWidth = width - 16
        return ZStack(alignment: .topLeading) {
            ForEach(0..<5, id: \.self) { i in
                // Landing on Groups, the cards deal up from below one after another, on the stack's spring.
                card(i, width: cardWidth, height: layout.height - layout.first + 40, space: layout.openRoom)
                    .offset(x: 8, y: landed || calm ? y[i] : layout.height + 40)
                    .animation(calm ? nil : Almanac.spring.delay(0.08 + Double(i) * 0.07), value: landed)
                    .zIndex(Double(i))
            }
            // One sheet of film grain over the whole stack.
            Rectangle()
                .fill(ImagePaint(image: Image(uiImage: Almanac.grain), scale: 1))
                .frame(width: cardWidth, height: layout.height - layout.first + 40)
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: Almanac.radius, topTrailingRadius: Almanac.radius, style: .continuous))
                .offset(x: 8, y: layout.first)
                // The grain comes in once the cards are under it.
                .opacity(landed || calm ? 1 : 0)
                .animation(calm ? nil : .easeOut(duration: 0.3).delay(0.5), value: landed)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .zIndex(9)
        }
        .animation(calm ? nil : Almanac.spring, value: open)
    }

    private func card(_ i: Int, width: CGFloat, height: CGFloat, space: OpenRoom) -> some View {
        let isOpen = open == i
        // The Groups card carries Join beside its name: someone else's group, from the code in their invite.
        return AlmanacCard(index: i, name: name(i), sub: sub(i), open: isOpen, width: width, height: height,
                           join: i == 4 && AppConfig.shared.invites) {
            switch i {
            case 0: balanceDrawing(isOpen, width: width, space: space)
            case 1: personDrawing(isOpen, width: width, space: space)
            case 2: activityDrawing(isOpen, width: width, space: space)
            case 3: settledDrawing(isOpen, width: width, space: space)
            default: groupsDrawing(isOpen, width: width, space: space)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: Almanac.radius, style: .continuous))
        .onTapGesture { choose(isOpen ? nil : i) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(name(i)). \(sub(i))")
        .accessibilityHint(isOpen ? "Double tap to fold" : "Double tap to open")
        .accessibilityAction { choose(isOpen ? nil : i) }
    }

    // MARK: Header and bar

    /// The title, and on its right everyone you share groups with, then who owes what across every group. A card folds back into
    /// the stack from its own chevron, or a tap on its top.
    private var header: some View {
        HStack(spacing: 0) {
            TabHeading(title: "Groups", font: Almanac.font(35, .bold))
            // Drawn like the back button: the same outlined circle.
            HStack(spacing: 8) {
                IconCircleButton(systemName: "person.2", label: "People") {
                    store.push(.people)
                }
                IconCircleButton(systemName: "arrow.left.arrow.right", label: "Across all groups") {
                    store.push(.acrossGroups)
                }
                // Groups you deleted in the last 30 days, to bring back (R5).
                IconCircleButton(systemName: "clock.arrow.circlepath", label: "Recently deleted groups") {
                    store.sheet = .deletedGroups
                }
                // Expenses a group turned down, waiting to be saved again (SV4).
                if !store.groupDrafts.isEmpty {
                    IconCircleButton(systemName: "exclamationmark.circle", label: "\(store.groupDrafts.count) not saved", foreground: Theme.warn) {
                        store.push(.groupDrafts)
                    }
                }
            }
            .environment(\.till, false)
            .padding(.trailing, 20)
        }
    }

    /// The white pill, on its own: its dots breathe; hold it and they become a level meter, let go and it
    /// starts a new group.
    private var bar: some View {
        AlmanacPill(label: "Create a group", paused: paused) {
            // A drawer: make a new group, or join someone's with their code. With invites paused, straight to New group.
            if AppConfig.shared.invites { store.sheet = .startGroup } else { store.push(.newGroup) }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 56)
    }

    // MARK: Readings

    private var net: Int { readings.net }
    private var top: Top { readings.top }
    private var monthExpenses: [GroupExpense] { readings.monthExpenses }
    private var settled: (done: Int, open: Int, share: Double) { readings.settled }

    fileprivate enum Top {
        case owesYou(String, Int, [String: Int])
        case youOwe(String, Int, [String: Int])
        case square
    }

    /// Every reading, worked out once per update: the debts behind them walk every expense in every
    /// group, and the cards ask for them many times over.
    @MainActor
    fileprivate final class Readings {
        var net = 0
        var top: Top = .square
        var monthExpenses: [GroupExpense] = []
        var settled: (done: Int, open: Int, share: Double) = (0, 0, 1)
        /// Everyone you have an open balance with, biggest first.
        var people: [(id: String, amount: Int, owesMe: Bool, groups: [String: Int])] = []
        var settleUps: [Settlement] = []

        func refresh(_ store: AppStore) {
            var owed: [String: Int] = [:], owe: [String: Int] = [:]
            var owedIn: [String: [String: Int]] = [:], oweIn: [String: [String: Int]] = [:]
            for groupID in store.groupOrder {
                for debt in store.myDebts(groupID) {
                    if debt.to == "me" {
                        owed[debt.from, default: 0] += debt.amount
                        owedIn[debt.from, default: [:]][groupID, default: 0] += debt.amount
                    } else if debt.from == "me" {
                        owe[debt.to, default: 0] += debt.amount
                        oweIn[debt.to, default: [:]][groupID, default: 0] += debt.amount
                    }
                }
            }
            // One figure per person, as People and Across groups show it: what they owe you in some groups less what
            // you owe them in others. Adding up only the groups where they owe you said ₹2,350 for someone who,
            // all told, owes ₹2,270. The groups listed stay the ones on the side that's left.
            for id in Set(owed.keys).intersection(owe.keys) {
                let theirs: Int = owed[id] ?? 0, mine: Int = owe[id] ?? 0
                owed[id] = theirs > mine ? theirs - mine : nil
                owe[id] = mine > theirs ? mine - theirs : nil
            }
            let toMe = owed.values.reduce(0, +), fromMe = owe.values.reduce(0, +)
            net = toMe - fromMe
            // Whoever owes you most; if nobody does, whoever you owe most.
            // Ties go by id, so the same person stays on top every time this runs.
            let first: (Dictionary<String, Int>.Element, Dictionary<String, Int>.Element) -> Bool = {
                $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key
            }
            if let best = owed.max(by: first) {
                top = .owesYou(best.key, best.value, owedIn[best.key] ?? [:])
            } else if let best = owe.max(by: first) {
                top = .youOwe(best.key, best.value, oweIn[best.key] ?? [:])
            } else {
                top = .square
            }
            // A fixed order: biggest first, then by name and id. This runs on every frame while a list
            // scrolls, and dictionaries come out in a different order each time, so without the tie-breaks
            // rows with the same amount swapped places as you scrolled.
            people = (owed.map { (id: $0.key, amount: $0.value, owesMe: true, groups: owedIn[$0.key] ?? [:]) }
                + owe.map { (id: $0.key, amount: $0.value, owesMe: false, groups: oweIn[$0.key] ?? [:]) })
                .sorted {
                    if $0.amount != $1.amount { return $0.amount > $1.amount }
                    if $0.owesMe != $1.owesMe { return $0.owesMe }
                    let a = store.name($0.id), b = store.name($1.id)
                    return a != b ? a < b : $0.id < $1.id
                }
            monthExpenses = store.groupExpenses
                .filter { $0.monthsAgo == 0 && store.groups[$0.groupID] != nil }
                .sorted { store.ordinal($0) > store.ordinal($1) }
            settleUps = store.settlements
                .filter { $0.monthsAgo == 0 && ($0.from == "me" || $0.to == "me") && store.groups[$0.groupID] != nil }
                .sorted { $0.day > $1.day }
            // Settled this month against what's still open: 0 to 1.
            let done = store.settlements.filter { $0.monthsAgo == 0 && ($0.from == "me" || $0.to == "me") }.reduce(0) { $0 + $1.amount }
            let open = toMe + fromMe
            settled = (done, open, done + open == 0 ? 1 : Double(done) / Double(done + open))
        }
    }

    private func name(_ i: Int) -> String {
        switch i {
        case 0: return "Balance"
        case 1:
            switch top {
            case .owesYou: return "Owes you"
            case .youOwe: return "You owe"
            case .square: return "All square"
            }
        case 2: return "Activity"
        case 3: return "Settled"
        default: return "Groups"
        }
    }

    private func sub(_ i: Int) -> String {
        switch i {
        case 0:
            if store.groupOrder.isEmpty { return "No groups yet" }
            return net > 0 ? "You're owed \(store.inr(net)) overall" : net < 0 ? "You owe \(store.inr(-net)) overall" : "All square across groups"
        case 1:
            switch top {
            case .owesYou(let id, let amount, let groups), .youOwe(let id, let amount, let groups):
                return "\(store.name(id)) · \(store.inr(amount)) across \(groups.count) group\(groups.count == 1 ? "" : "s")"
            case .square:
                return "Nobody owes anybody"
            }
        case 2:
            let list = monthExpenses
            return list.isEmpty ? "No shared expenses this month"
                : "\(list.count) expense\(list.count == 1 ? "" : "s") this month · \(store.inr(list.reduce(0) { $0 + $1.amount }))"
        case 3:
            return "\(store.inr(settled.done)) settled in \(store.monthName)"
        default:
            let n = store.groupOrder.count
            return n == 0 ? "Make your first group" : "\(n) group\(n == 1 ? "" : "s") · tap one to open"
        }
    }

    /// "+₹1.2k", "−₹300", "₹0".
    private func short(_ value: Int) -> String {
        if store.settings.hideAmounts { return "₹ ••" }
        let a = abs(value)
        let body: String
        if a >= 100_000 {
            body = String(format: "%.1fL", Double(a) / 100_000).replacingOccurrences(of: ".0L", with: "L")
        } else if a >= 10_000 {
            body = "\(Int((Double(a) / 1000).rounded()))k"
        } else if a >= 1000 {
            body = String(format: "%.1fk", Double(a) / 1000).replacingOccurrences(of: ".0k", with: "k")
        } else {
            body = "\(a)"
        }
        return (value > 0 ? "+" : value < 0 ? "−" : "") + "₹" + body
    }

    /// The balance in dot digits.
    private var balanceDots: String { Almanac.dots(net, hidden: store.settings.hideAmounts) }

    // MARK: Drawings
    // Each card's drawing sits at the top as before; open, the card fills the screen and its details
    // run down the space below it as a list.

    /// Where an open card's list can scroll up to: just under the card's name and its line.
    private static let listTop: CGFloat = 84

    /// How much of card `i`'s drawing its open list has covered, 0 to 1. The drawing fades and sinks back
    /// as the rows rise over it.
    private func covered(_ i: Int, top: CGFloat) -> Double {
        guard open == i else { return 0 }
        return Double(min(1, max(0, lifts[i]) / max(90, top - Self.listTop)))
    }

    /// The details of an open card: a vertical list down the card's whole length that scrolls if it's
    /// long. It starts under the drawing; scrolled, it rises over the drawing up to the card's name, and
    /// its last rows come up above the pill and the tab bar. Taps between rows don't fold the card.
    private func details<Content: View>(_ i: Int, _ isOpen: Bool, top: CGFloat, width: CGFloat, space: OpenRoom,
                                        @ViewBuilder content: () -> Content) -> some View {
        let length = max(1, space.full - Self.listTop)
        return ScrollView(showsIndicators: false) {
            VStack(spacing: 0) { content() }
                .padding(.top, top - Self.listTop)
                // room to bring the last rows up above the pill and the tab bar
                .padding(.bottom, space.covered + 24)
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
            lifts[i] = offset
        }
        .frame(width: width - 44, height: length)
        // rows soften as they leave at the top, and dim as they pass under the pill and the tab bar
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0),
                                     .init(color: .black, location: min(0.04, 12 / length)),
                                     .init(color: .black, location: max(0.5, (length - space.covered) / length)),
                                     .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .contentShape(Rectangle())
        .onTapGesture {}
        .padding(.leading, 22)
        .padding(.top, Self.listTop)
        .opacity(isOpen ? 1 : 0)
        .offset(y: isOpen ? 0 : 24)
        .animation(isOpen ? .spring(response: 0.56, dampingFraction: 0.7).delay(0.14) : .easeOut(duration: 0.16), value: isOpen)
        .allowsHitTesting(isOpen)
    }

    /// A line in the list when there's nothing to list.
    private func nothing(_ text: String) -> some View {
        Text(text)
            .font(Almanac.font(15, .medium))
            .foregroundStyle(.white.opacity(0.66))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 16)
    }

    /// Balance: your net across groups in dot digits. Open: every group's balance, one per row.
    private func balanceDrawing(_ isOpen: Bool, width: CGFloat, space: OpenRoom) -> some View {
        let groups = store.groupOrder.compactMap { id in store.groups[id].map { (id: id, name: $0.name, people: $0.members.count, net: store.myNet(id)) } }
            .sorted { abs($0.net) > abs($1.net) }
        return ZStack(alignment: .topLeading) {
            AlmanacDots(text: balanceDots)
                .padding(.leading, 22)
                .frame(width: width)
                .padding(.top, 64)
                .offset(y: isOpen ? 14 : 0)
                .covered(by: covered(0, top: 168))
            details(0, isOpen, top: 168, width: width, space: space) {
                if groups.isEmpty { nothing("Make a group and what everyone owes adds up here.") }
                ForEach(groups, id: \.id) { group in
                    // A balance row opens the group straight on its Balances.
                    Button {
                        store.groupTab = .balances
                        store.push(.group(group.id))
                    } label: {
                        AlmanacListRow(title: group.name,
                                       detail: abs(group.net) < 1 ? "Settled · \(group.people) people" : group.net > 0 ? "Owed to you · \(group.people) people" : "You owe · \(group.people) people") {
                            EmptyView()
                        } trailing: {
                            Text(abs(group.net) < 1 ? "₹0" : short(group.net))
                                .font(Almanac.font(17, .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                        }
                    }
                    .buttonStyle(AlmanacPress(scale: 0.98))
                }
            }
        }
    }

    /// Who owes you most, as a memoji moon rising out of the card. Open: everyone you have a balance
    /// with, each with a remind or settle-up.
    private func personDrawing(_ isOpen: Bool, width: CGFloat, space: OpenRoom) -> some View {
        let personID: String
        switch top {
        case .owesYou(let id, _, _), .youOwe(let id, _, _): personID = id
        case .square: personID = "me"
        }
        return ZStack(alignment: .topLeading) {
            AlmanacMoon(personID: personID, open: isOpen, still: still(isOpen))
                .frame(width: width)
                .padding(.top, 84 - 68)
                .covered(by: covered(1, top: 336))
            details(1, isOpen, top: 336, width: width, space: space) {
                if readings.people.isEmpty { nothing("Nobody owes anybody. New expenses will show up here.") }
                // keyed by person and direction: someone can owe you in one group while you owe them in another
                ForEach(readings.people.map { (key: "\($0.id)-\($0.owesMe)", person: $0) }, id: \.key) { item in
                    let person = item.person
                    // Someone who owes you opens the group they owe most in, on its Balances;
                    // someone you owe opens the settle-up with them.
                    Button {
                        open(person)
                    } label: {
                        AlmanacListRow(title: store.name(person.id),
                                       detail: "\(person.owesMe ? "Owes you" : "You owe") \(store.inr(person.amount)) · \(groupNames(person.groups))") {
                            PersonAvatar(personID: person.id, size: 38)
                        } trailing: {
                            personAction(person)
                        }
                    }
                    .buttonStyle(AlmanacPress(scale: 0.98))
                }
            }
        }
    }

    private func open(_ person: (id: String, amount: Int, owesMe: Bool, groups: [String: Int])) {
        guard let biggest = person.groups.max(by: { $0.value < $1.value }) else { return }
        if person.owesMe {
            store.groupTab = .balances
            store.push(.group(biggest.key))
        } else {
            store.push(.settle(SettleTarget(groupID: biggest.key, from: "me", to: person.id, amount: biggest.value)))
        }
    }

    private func groupNames(_ groups: [String: Int]) -> String {
        let names = groups.sorted { $0.value > $1.value }.compactMap { store.groups[$0.key]?.name }
        return names.count > 1 ? "\(names[0]) +\(names.count - 1)" : names.first ?? ""
    }

    @ViewBuilder
    private func personAction(_ person: (id: String, amount: Int, owesMe: Bool, groups: [String: Int])) -> some View {
        if person.owesMe {
            let unreminded = person.groups.filter { !store.isReminded(groupID: $0.key, personID: person.id) }
            AlmanacChip(title: unreminded.isEmpty ? "Reminded" : "Remind", symbol: unreminded.isEmpty ? "checkmark" : "bell") {
                store.remind(personID: person.id, owed: unreminded.sorted { $0.key < $1.key }.map { (groupID: $0.key, amount: $0.value) })
            }
            .disabled(unreminded.isEmpty)
        } else if let biggest = person.groups.max(by: { $0.value < $1.value }) {
            AlmanacChip(title: "Settle", symbol: "arrow.right") {
                store.push(.settle(SettleTarget(groupID: biggest.key, from: "me", to: person.id, amount: biggest.value)))
            }
        }
    }

    /// Activity: three loops of money moving through each other. Open: this month's shared expenses,
    /// newest first.
    private func activityDrawing(_ isOpen: Bool, width: CGFloat, space: OpenRoom) -> some View {
        ZStack(alignment: .topLeading) {
            AlmanacTide(open: isOpen, paused: still(isOpen))
                .frame(width: width, height: 262)
                .covered(by: covered(2, top: 268))
            details(2, isOpen, top: 268, width: width, space: space) {
                if monthExpenses.isEmpty { nothing("No shared expenses in \(store.monthName) yet.") }
                ForEach(monthExpenses) { expense in
                    Button {
                        store.push(.groupExpense(expense.id))
                    } label: {
                        AlmanacListRow(title: expense.title,
                                       detail: "\(store.groups[expense.groupID]?.name ?? "") · \(store.dayLabel(expense.day)) · \(store.name(expense.paidBy)) paid") {
                            EmptyView()
                        } trailing: {
                            Text(short(expense.amount).replacingOccurrences(of: "+", with: ""))
                                .font(Almanac.font(17, .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                        }
                    }
                    .buttonStyle(AlmanacPress(scale: 0.98))
                }
            }
        }
    }

    /// Settled: an arc of ticks from nothing settled to all square; the lit wedge marks this month.
    /// Open: this month's settle-ups.
    private func settledDrawing(_ isOpen: Bool, width: CGFloat, space: OpenRoom) -> some View {
        let s = settled
        let hidden = store.settings.hideAmounts
        return ZStack(alignment: .topLeading) {
            AlmanacDial(
                target: s.share * 60,
                sweepStart: sweepStart,
                open: isOpen,
                paused: still(isOpen),
                reading: { at in "\(Int((at / 60 * 100).rounded()))%" },
                detail: s.open == 0 ? "Nothing left to settle" : hidden ? "Still open" : "\(store.inr(s.open)) still open",
                ends: ("0%", "All square"))
                .frame(width: width)
                .padding(.top, 78)
                .covered(by: covered(3, top: 268))
            details(3, isOpen, top: 268, width: width, space: space) {
                if readings.settleUps.isEmpty { nothing("No settle-ups in \(store.monthName) yet.") }
                ForEach(readings.settleUps) { settlement in
                    let paid = settlement.from == "me"
                    Button {
                        store.groupTab = .activity
                        store.push(.group(settlement.groupID))
                    } label: {
                        AlmanacListRow(title: paid ? "You paid \(store.name(settlement.to))" : "\(store.name(settlement.from)) paid you",
                                       detail: "\(store.groups[settlement.groupID]?.name ?? "") · \(store.dayLabel(settlement.day))") {
                            PersonAvatar(personID: paid ? settlement.to : settlement.from, size: 38)
                        } trailing: {
                            Text(store.inr(settlement.amount))
                                .font(Almanac.font(17, .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                        }
                    }
                    .buttonStyle(AlmanacPress(scale: 0.98))
                }
            }
        }
    }

    /// Groups: gusts of light. Open: every group, one per row, one tap away.
    private func groupsDrawing(_ isOpen: Bool, width: CGFloat, space: OpenRoom) -> some View {
        ZStack(alignment: .topLeading) {
            // The light runs the card's whole length, behind the list.
            AlmanacGusts(open: isOpen, paused: still(isOpen))
                .frame(width: width, height: space.full + 40)
            details(4, isOpen, top: 84, width: width, space: space) {
                if store.groupOrder.isEmpty {
                    nothing("Flatmates, a trip, office lunches: make a group and split what you spend.")
                    AlmanacChip(title: "Make your first group", symbol: "plus") { store.push(.newGroup) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(store.groupOrder, id: \.self) { id in
                    if let group = store.groups[id] {
                        Button {
                            store.groupTab = .activity
                            store.push(.group(id))
                        } label: {
                            AlmanacListRow(title: group.name,
                                           detail: "\(group.members.count) people\(group.tripMode ? " · trip" : "")\(group.meta.isEmpty ? "" : " · \(group.meta)")") {
                                HStack(spacing: -10) {
                                    ForEach(group.members.prefix(3), id: \.self) { member in
                                        PersonAvatar(personID: member, size: 30)
                                    }
                                }
                            } trailing: {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                        }
                        .buttonStyle(AlmanacPress(scale: 0.98))
                    }
                }
            }
        }
    }
}

/// One row in an open card's list: something on the left, a name and a line under it, something on the
/// right, and a hairline beneath.
private struct AlmanacListRow<Leading: View, Trailing: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            leading()
            // Nothing is cut short: a long name or line wraps, and the row grows to hold it.
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Almanac.font(17, .semibold))
                    .tracking(-0.17)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(Almanac.font(13, .medium))
                    .foregroundStyle(.white.opacity(0.62))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // The button keeps its size; the words take what's left.
            trailing()
                .fixedSize()
        }
        .padding(.vertical, 12)
        .frame(minHeight: 62)
        .overlay(alignment: .bottom) {
            Rectangle().fill(.white.opacity(0.14)).frame(height: 0.5)
        }
        .contentShape(Rectangle())
    }
}

extension View {
    /// A card's drawing under its rising list: it fades and sinks back as the rows cover it.
    fileprivate func covered(by amount: Double) -> some View {
        opacity(1 - amount)
            .scaleEffect(1 - 0.06 * amount, anchor: .top)
            .offset(y: -18 * amount)
    }
}

/// How long an open card's list is, and how much of its bottom the pill and the tab bar cover.
private struct OpenRoom {
    let full: CGFloat
    let covered: CGFloat
}

// MARK: - A card

/// One card: the surface, its drawing, the name in its corner, the detail line that comes in when it
/// opens, and the chevron that turns.
private struct AlmanacCard<Content: View>: View {
    let index: Int
    let name: String
    let sub: String
    let open: Bool
    let width: CGFloat
    let height: CGFloat
    /// Join with a code, beside the name (the Groups card).
    var join = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Almanac.radius, style: .continuous)
        ZStack(alignment: .topLeading) {
            content()
            HStack(spacing: 6) {
                Text(name)
                    .font(Almanac.font(26, .bold))
                    .tracking(-0.57)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if join {
                    // Asks for the code (or the link pasted), then the join sheet opens.
                    InviteCodeEntry {
                        // The icon alone, in a round glass button; a 44 pt place to tap round it.
                        Image(systemName: "ticket")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(.white.opacity(0.16)))
                            .overlay(Circle().strokeBorder(.white.opacity(0.24), lineWidth: 1))
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .accessibilityLabel("Join a group with a code")
                }
            }
            .padding(.leading, 24)
            .padding(.top, join ? 10 : 17)
            Text(sub)
                .font(Almanac.font(14, .medium))
                .tracking(-0.04)
                .foregroundStyle(.white.opacity(0.72))
                .lineLimit(1)
                .padding(.leading, 24)
                .padding(.trailing, 24)
                .padding(.top, 52)
                .opacity(open ? 1 : 0)
                .offset(y: open ? 0 : -6)
                .animation(open ? .spring(response: 0.52, dampingFraction: 0.66).delay(0.08) : .easeOut(duration: 0.18), value: open)
            AlmanacChevron(size: 22)
                .opacity(0.78)
                .rotationEffect(.degrees(open ? 180 : 0))
                .animation(Almanac.spring, value: open)
                .padding(.top, 23)
                .frame(width: width - 22, alignment: .trailing)
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .clipShape(shape)
        .background(AlmanacSurface(tint: Almanac.tints[index], wind: index == 4, shadow: !open))
    }
}

/// The down chevron on the cards and the fold button.
private struct AlmanacChevron: View {
    let size: CGFloat

    var body: some View {
        Path { p in
            let s = size / 24
            p.move(to: CGPoint(x: 7 * s, y: 10 * s))
            p.addLine(to: CGPoint(x: 12 * s, y: 15 * s))
            p.addLine(to: CGPoint(x: 17 * s, y: 10 * s))
        }
        .stroke(.white, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A small glass pill for the one thing a card lets you do.
private struct AlmanacChip: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 12, weight: .bold))
                Text(title).font(Almanac.font(14, .semibold))
            }
            .foregroundStyle(.white.opacity(enabled ? 1 : 0.7))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(Capsule().fill(.white.opacity(0.16)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.24), lineWidth: 1))
        }
        .buttonStyle(AlmanacPress())
    }
}

/// The person who owes you most, rising out of the card's lower edge: their memoji (or initials), nothing
/// behind it, on a slow float. It's flattened into one layer and only that layer moves.
private struct AlmanacMoon: View {
    let personID: String
    let open: Bool
    let still: Bool

    private struct Drift {
        var rise = 3.0
    }

    var body: some View {
        ZStack {
            // Just the memoji: no disc, shade or halo behind it.
            PersonAvatar(personID: personID, size: 236)
        }
        .frame(width: 372, height: 372)
        .drawingGroup()
        .keyframeAnimator(initialValue: Drift(), repeating: true) { content, d in
            content.offset(y: still ? 0 : d.rise)
        } keyframes: { _ in
            KeyframeTrack(\.rise) {
                CubicKeyframe(-5, duration: 9)
                CubicKeyframe(3, duration: 9)
            }
        }
        .scaleEffect(open ? 1.02 : 1)
        .offset(y: open ? -4 : 0)
        .animation(.spring(response: 0.62, dampingFraction: 0.68), value: open)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Group card

// MARK: - Debt row

/// One "X owes you / you owe X" line with the right action.
struct DebtRow: View {
    @Environment(AppStore.self) private var store
    let groupID: String
    let debt: Debt
    var compact = false

    var body: some View {
        let owesMe = debt.to == "me"
        let other = owesMe ? debt.from : debt.to
        let reminded = store.isReminded(groupID: groupID, personID: other)
        HStack(spacing: 12) {
            PersonAvatar(personID: other, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(store.name(other)).font(Almanac.font(15, .semibold))
                Text(owesMe ? "owes you \(store.inr(debt.amount))" : "you owe \(store.inr(debt.amount))")
                    .font(Almanac.font(13, .medium))
                    .foregroundStyle(owesMe ? Theme.green : Theme.red)
            }
            Spacer()
            if owesMe {
                if compact {
                    SmallButton(title: reminded ? "Reminded" : "Remind", style: reminded ? .done : .dark) {
                        store.remind(groupID: groupID, personID: other, amount: debt.amount)
                    }
                } else if reminded {
                    SmallButton(title: "Record payment") {
                        store.push(.settle(SettleTarget(groupID: groupID, from: debt.from, to: debt.to, amount: debt.amount)))
                    }
                } else {
                    SmallButton(title: "Remind") { store.remind(groupID: groupID, personID: other, amount: debt.amount) }
                }
            } else {
                SmallButton(title: "Settle up") {
                    store.push(.settle(SettleTarget(groupID: groupID, from: debt.from, to: debt.to, amount: debt.amount)))
                }
            }
        }
        .frame(minHeight: 60)
    }
}
