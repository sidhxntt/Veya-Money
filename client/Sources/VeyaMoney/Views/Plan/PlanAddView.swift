import SwiftUI

/// Which part of the Add screen to open on.
enum PlanAddPage: String, CaseIterable, Hashable, Sendable {
    case goal = "Goal"
    case budget = "Budget"
    case plan = "Plan"

    var symbol: String {
        switch self {
        case .goal: return "target"
        case .budget: return "indianrupeesign.circle.fill"
        case .plan: return "chart.pie.fill"
        }
    }

    var title: String {
        switch self {
        case .goal: return "Add a goal"
        case .budget: return "Add a budget"
        case .plan: return "Money plan"
        }
    }
}

/// One place to add to Goals & plans: a goal, a budget (with your income), or the money plan,
/// with the same floating bar as the insights pages to switch between them.
struct PlanAddView: View {
    @Environment(AppStore.self) private var store
    @State private var page: PlanAddPage

    init(start: PlanAddPage) {
        _page = State(initialValue: start)
    }

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                switch page {
                case .goal:
                    GoalComposer()
                case .budget:
                    BudgetComposer()
                case .plan:
                    // The plan itself, and how what it saves should be invested.
                    SegmentedPills(options: [(MoneyPlanTab.plan, "Money plan"), (MoneyPlanTab.invest, "Invest")],
                                   selection: $store.moneyPlanTab, height: 42, fontSize: 15)
                    switch store.moneyPlanTab {
                    case .plan: PlanCatalogue()
                    case .invest: InvestView()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 120)
            .animation(.snappy, value: page)
        }
        .scrollDismissesKeyboard(.interactively)
        .overlay(alignment: .bottom) {
            ZStack(alignment: .bottom) {
                LinearGradient(colors: [Knead.ground.opacity(0), Knead.ground], startPoint: .top, endPoint: .center)
                    .frame(height: 110)
                    .frame(maxWidth: .infinity)
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(false)
                PlanAddBar(page: $page)
                    .padding(.bottom, 8)
            }
            .ignoresSafeArea(.keyboard)
        }
        .kneadScreen(page.title)
    }
}

/// Floating bar like the Logger's insights pages: the picked page grows into a white pill.
private struct PlanAddBar: View {
    @Binding var page: PlanAddPage
    /// One thumb shared by every option, so a switch slides it across instead of fading.
    @Namespace private var thumb

    var body: some View {
        HStack(spacing: 4) {
            ForEach(PlanAddPage.allCases, id: \.self) { item($0) }
        }
        .padding(6)
        .background(Capsule().fill(Color(hex: 0x1C1C21).opacity(0.94)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
    }

    private func item(_ option: PlanAddPage) -> some View {
        let selected = page == option
        return Button {
            withAnimation(.snappy) { page = option }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: LineIcon.line(option.symbol)).font(.system(size: 17, weight: .semibold))
                if selected {
                    Text("Add \(option.rawValue.lowercased())")
                        .font(Knead.font(14, .semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
                }
            }
            .foregroundStyle(selected ? Till.ground : Till.ink2)
            .padding(.horizontal, selected ? 18 : 0)
            .frame(minWidth: 56, minHeight: 52)
            .background { if selected { Capsule().fill(Till.ink).matchedGeometryEffect(id: "thumb", in: thumb) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add \(option.rawValue.lowercased())")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
