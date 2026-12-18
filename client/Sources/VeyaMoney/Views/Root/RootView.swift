import Inject
import SwiftUI

/// App shell: three tab stacks, the floating tab bar, profile menu, sheets, confirmations and toasts.
struct RootView: View {
    @ObserveInjection private var inject
    @Environment(AppStore.self) private var store
    /// True while the keyboard is on screen, so the floating tab bar steps aside instead of riding up on it.
    @State private var keyboardUp = false

    var body: some View {
        @Bindable var store = store

        ZStack(alignment: .bottom) {
            Group {
                switch store.tab {
                case .plan:
                    NavigationStack(path: $store.planPath) {
                        PlanHomeView().withRoutes()
                    }
                    .transition(tabTransition)
                case .logger:
                    NavigationStack(path: $store.loggerPath) {
                        LoggerHomeView().withRoutes()
                    }
                    .transition(tabTransition)
                case .groups:
                    NavigationStack(path: $store.groupsPath) {
                        GroupsHomeView().withRoutes()
                    }
                    .transition(tabTransition)
                }
            }

            if store.currentPath.isEmpty && !keyboardUp {
                let fade = store.tab == .plan ? Knead.ground : Till.ground
                LinearGradient(colors: [fade.opacity(0), fade], startPoint: .top, endPoint: .center)
                    .frame(height: 110)
                    .frame(maxWidth: .infinity)
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(false)
                FloatingTabBar()
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

        }
        .animation(.snappy, value: store.currentPath.isEmpty)
        .animation(.snappy, value: keyboardUp)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardUp = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardUp = false
        }
        .drawer(item: $store.sheet) { sheet in
            SheetHost(sheet: sheet)
                .drawerSize(for: sheet)
                .environment(store)
        }
        .alert(store.confirm?.title ?? "", isPresented: $store.confirmPresented, presenting: store.confirm) { request in
            if request.readOnly {
                Button(request.actionLabel, role: .cancel) { store.confirm = nil }
            } else {
                Button(request.actionLabel, role: request.otherLabel == nil ? .destructive : nil) {
                    request.action()
                    store.confirm = nil
                }
                if let otherLabel = request.otherLabel, let other = request.other {
                    Button(otherLabel) {
                        other()
                        store.confirm = nil
                    }
                }
                Button("Cancel", role: .cancel) { store.confirm = nil }
            }
        } message: { request in
            Text(request.message)
        }
        .tint(Theme.ink)
        // The Groups tab (Almanac) and the Logger home (Till) are black: light status bar and dark
        // system pieces there, light everywhere else.
        .preferredColorScheme(darkHome ? .dark : .light)
        .enableInjection()
    }
}

extension AppSheet {
    /// Nil means the sheet fits its own content (see `fitsSheetToContent`).
    /// The split sheets open halfway and drag up to full; the rest fit themselves or open large.
    var opensHalfway: Bool {
        switch self {
        case .splitTransaction, .splitSubscription: return true
        default: return false
        }
    }
}

extension RootView {
    /// Every tab is dark now, home screens, the screens they open, sheets and alerts: Till (Logger),
    /// Knead (Goals & plans), Almanac (Groups), Ember (Profile), and Wren.
    var darkHome: Bool { true }

    /// Whole screens push sideways when switching tabs, in the direction of the tab bar.
    var tabTransition: AnyTransition {
        .push(from: store.tabForward ? .trailing : .leading)
    }
}

// MARK: - Tab bar

struct FloatingTabBar: View {
    @Environment(AppStore.self) private var store

    /// Every tab's home is dark now (Till, Knead, Almanac): the bar is dark glass, with the selected tab in white.
    private var dark: Bool { true }

    var body: some View {
        HStack(spacing: 4) {
            // The Plan tab is its blobs (the buckets as soft bubbles), so its icon is bubbles.
            item(.plan, symbol: "circle.hexagongrid", label: "Goals and plans")
            item(.logger, symbol: "house", label: "Home")
            item(.groups, symbol: "rectangle.stack", label: "Groups")
        }
        .padding(6)
        .background(Capsule().fill(dark ? Color(hex: 0x1C1C21) : Color.white))
        .overlay(Capsule().strokeBorder(dark ? Color.white.opacity(0.1) : Theme.ink, lineWidth: dark ? 0.5 : Theme.outline))
    }

    private func item(_ tab: AppTab, symbol: String, label: String) -> some View {
        let selected = store.tab == tab
        return Button {
            store.switchTab(tab)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(selected ? (dark ? Till.ground : Theme.ink) : (dark ? Till.ink2 : Theme.muted))
                .frame(width: selected ? 84 : 64, height: 52)
                .background(Capsule().fill(selected ? (dark ? Till.ink : Theme.lime) : Color.clear))
                .overlay(Capsule().strokeBorder(selected && !dark ? Theme.ink : Color.clear, lineWidth: Theme.outline))
                .animation(.snappy, value: selected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Routing

extension View {
    func withRoutes() -> some View {
        navigationDestination(for: Route.self) { route in
            RouteView(route: route)
        }
    }
}

struct RouteView: View {
    @Environment(AppStore.self) private var store
    let route: Route

    var body: some View {
        screen
            // One back button for every pushed screen: the app's outlined white circle.
            .navigationBarBackButtonHidden(true)
            .toolbar { BackToolbarItem { store.pop() } }
    }

    @ViewBuilder
    private var screen: some View {
        switch route {
        case .review: ReviewInboxView()
        case .transaction(let id): TransactionDetailView(txnID: id)
        case .addExpense: AddExpenseView()
        case .addIncome: AddExpenseView(startKind: .income)
        case .editTxn(let id): AddExpenseView(txnID: id)
        case .recurring: RecurringView()
        case .weeklySummary: WeeklySummaryView()
        case .loggerMonths: LoggerMonthsView()
        case .loggerMonth(let monthsAgo): MonthInsightsView(monthsAgo: monthsAgo)
        case .monthInsights: MonthInsightsView()
        case .statement(let monthsAgo): StatementView(monthsAgo: monthsAgo)
        case .bills: BillsView()
        case .planAdd(let start): PlanAddView(start: start)
        case .planStyle(let style):
            if style == .percent { MoneyPlanSetupView() } else { PlanStyleSetupView(style: style) }
        case .investQuiz: InvestQuizView()
        case .group(let id): GroupDetailView(groupID: id)
        case .groupExpense(let id): GroupExpenseDetailView(expenseID: id)
        case .addGroupExpense(let id): AddGroupExpenseView(groupID: id)
        case .editGroupExpense(let id):
            AddGroupExpenseView(groupID: store.groupExpenses.first { $0.id == id }?.groupID ?? "", expenseID: id)
        case .groupDrafts: GroupDraftsView()
        case .groupDraft(let id):
            AddGroupExpenseView(groupID: store.groupDrafts.first { $0.id == id }?.expense.groupID ?? "", draftID: id)
        case .acrossGroups: AcrossGroupsView()
        case .settle(let target): SettleUpView(target: target)
        case .newGroup: NewGroupView()
        case .newGroupWith(let person): NewGroupView(with: person)
        case .people: PeopleView()
        case .groupSettings(let id): GroupSettingsView(groupID: id)
        case .bill(let id): BillDetailView(billID: id)
        case .goals: GoalsView()
        case .goal(let id): GoalTillView(goalID: id)
        case .picture: PictureGateView()
        case .editGoal(let id):
            ScrollView {
                GoalComposer(editing: store.goals.first { $0.id == id })
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
            .kneadScreen("Edit goal")
        case .profile: ProfileView()
        case .help: HelpView()
        case .settings: SettingsView()
        case .settingsAutoLogging: AutoLoggingSettingsView()
        case .settingsSources: SourcesSettingsView()
        case .settingsRules: RulesSettingsView()
        case .settingsNotifications: NotificationSettingsView()
        case .settingsPrivacy: PrivacySettingsView()
        case .settingsFormat: NumberFormatSettingsView()
        case .settingsShortcuts: ShortcutsSettingsView()
        case .settingsProfile: ProfileSettingsView()
        case .stats: StatsHaloView()
        case .veyaMoneyAI: VeyaMoneyAIView()
        case .askWren(let topic): VeyaMoneyAIView(topic: topic)
        case .moneyPlan: MoneyPlanSetupView()
        }
    }
}

/// The outlined back button, without the system's glass capsule behind it.
private struct BackToolbarItem: ToolbarContent {
    var action: () -> Void

    var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            item.sharedBackgroundVisibility(.hidden)
        } else {
            item
        }
    }

    private var item: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            IconCircleButton(systemName: "chevron.left", label: "Back", action: action)
        }
    }
}

/// Hiding the system back button also turns off swipe-to-go-back; this turns it back on.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}

// MARK: - Sheets

struct SheetHost: View {
    let sheet: AppSheet

    var body: some View {
        switch sheet {
        case .splitTransaction(let id): SplitWithGroupSheet(mode: .transaction(id))
        case .splitSubscription(let id): SplitWithGroupSheet(mode: .subscription(id))
        // Goals & plans' sheets, in the app's dark look like the screens they open from.
        case .addBill: AddBillSheet(isSubscription: false).environment(\.till, true)
        case .addSubscription: AddBillSheet(isSubscription: true).environment(\.till, true)
        case .budget(let category): BudgetSheet(existing: category).environment(\.till, true)
        case .lent: LentSheet().environment(\.till, true)
        case .rule: RuleSheet().environment(\.till, true)
        case .contribute(let id): ContributeSheet(goalID: id).environment(\.till, true)
        case .upiHandoff(let handoff): UPIHandoffSheet(handoff: handoff)
        case .myQR(let groupID): MyQRSheet(groupID: groupID)
        case .inviteQR(let id): InviteQRSheet(groupID: id)
        case .joinGroup(let code): JoinGroupSheet(code: code)
        case .startGroup: StartGroupSheet()
        case .balanceCard(let id): BalanceCardSheet(groupID: id)
        case .moneyMove(let move): MoneyMoveSheet(move: move)
        case .refund(let id): RefundSheet(expenseID: id)
        case .income(let id): IncomeSheet(incomeID: id).environment(\.till, true)
        case .emi(let id): EMISheet(emiID: id).environment(\.till, true)
        case .holdings: HoldingsSheet().environment(\.till, true)
        case .loanDetail(let id): LoanDetailSheet(emiID: id).environment(\.till, true)
        case .correctFigure(let figure): CorrectFigureSheet(figure: figure).environment(\.till, true)
        case .groupHistory(let id): GroupHistorySheet(groupID: id)
        case .deletedGroups: DeletedGroupsSheet()
        }
    }
}

private extension View {
    @ViewBuilder func drawerSize(for sheet: AppSheet) -> some View {
        if sheet.opensHalfway { drawerHeight(.medium, expandable: true) } else { self }
    }
}
