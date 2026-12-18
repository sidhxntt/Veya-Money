import SwiftUI

/// Grow, the second side of the Money plan screen: the next step after saving. Basics first, then what you really
/// keep, then each goal by when its money is needed, then what you said you hold. General guidance by type of money
/// only: no split, no percentages, no products, no tax (`HANDOFF-GROW.md`). It always has something to show.
struct InvestView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        let grow = store.growPlan
        VStack(alignment: .leading, spacing: 18) {
            hero(grow)
            if let reason = store.investRecheck { recheck(reason) }
            basicsCard(grow)
            keepCard(grow)
            goalsCard(grow)
            holdingsCard(grow)
            AskWrenCard(topic: wrenTopic(grow))
            PictureEntry()
            footer
        }
    }

    // MARK: Hero

    private func hero(_ grow: GrowPlan) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let open = grow.openBasic
        return VStack(alignment: .leading, spacing: 10) {
            Text("THE NEXT STEP AFTER SAVING").font(Knead.font(11, .bold)).tracking(0.6).foregroundStyle(Theme.subtle)
                .fixedSize(horizontal: false, vertical: true)
            Text(open == nil ? "Your basics are in place" : "Basics first")
                .font(Knead.font(26, .bold)).tracking(-0.6)
                .fixedSize(horizontal: false, vertical: true)
            Text(open.map { "Start here: " + sentence($0.title) } ?? "Next, keep each goal's money in a way that fits when you'll need it.")
                .font(Knead.font(14)).foregroundStyle(Theme.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.ink)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Color.white.opacity(0.08)))
        .sticker(shape)
    }

    // MARK: Keeping up

    /// After a year or a new EMI: look at the basics again.
    private func recheck(_ reason: String) -> some View {
        note(symbol: "arrow.triangle.2.circlepath", title: "Time for a fresh look", detail: reason) {
            FlowLayout(spacing: 8) {
                SmallButton(title: "Review answers", style: .dark, height: 34) { store.push(.investQuiz) }
                SmallButton(title: "Still right", style: .outline, height: 34) { store.keepInvestAnswers() }
            }
        }
    }

    private func note<Actions: View>(symbol: String, title: String, detail: String, @ViewBuilder actions: () -> Actions) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: symbol).font(.system(size: 14, weight: .bold)).padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(Knead.font(15, .semibold)).fixedSize(horizontal: false, vertical: true)
                    Text(detail).font(Knead.font(13)).foregroundStyle(Theme.body).fixedSize(horizontal: false, vertical: true)
                }
            }
            actions()
        }
        .foregroundStyle(Theme.ink)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Theme.card))
        .sticker(shape)
    }

    // MARK: A. Basics

    private func basicsCard(_ grow: GrowPlan) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Basics first")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(grow.basics.enumerated()), id: \.element.id) { index, basic in
                    if index > 0 { GrowDivider() }
                    basicRow(basic)
                }
            }
            .padding(.horizontal, 14)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card))
            .sticker(RoundedRectangle(cornerRadius: 22, style: .continuous))
            Text("These come before growing money. Nothing below waits for them.")
                .font(Knead.font(12)).foregroundStyle(Theme.subtle)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
    }

    private func basicRow(_ basic: GrowBasic) -> some View {
        let symbol: String = basic.inPlace == true ? "checkmark.circle.fill" : basic.inPlace == false ? "exclamationmark.circle.fill" : "questionmark.circle.fill"
        let tint: Color = basic.inPlace == true ? Theme.green : basic.inPlace == false ? Theme.amber : Theme.subtle
        let state: String = basic.inPlace == true ? "In place" : basic.inPlace == false ? "To sort out" : "Not answered yet"
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(tint)
                    .frame(width: 26)
                    .padding(.top, 1)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(basic.title).font(Knead.font(15, .semibold)).fixedSize(horizontal: false, vertical: true)
                    Text(basic.detail).font(Knead.font(13)).foregroundStyle(Theme.body).fixedSize(horizontal: false, vertical: true)
                    if basic.said {
                        // Like the financial picture's asked figures: this rests on the person's answer.
                        Text(FigureBasis.asked.label)
                            .font(Knead.font(11, .bold))
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                            .background(Capsule().fill(Theme.ink.opacity(0.06)))
                            .fixedSize()
                            .padding(.top, 4)
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityValue(state)
            if let button = basicButton(basic) {
                SmallButton(title: button.title, style: basic.inPlace == nil ? .dark : .outline, height: 34, action: button.action)
                    .padding(.leading, 38)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func basicButton(_ basic: GrowBasic) -> (title: String, action: () -> Void)? {
        switch basic.action {
        case .none: return nil
        case .answer: return (basic.inPlace == nil ? "Answer" : "Change my answers", { store.push(.investQuiz) })
        case .startEmergencyFund: return ("Start an emergency fund", { store.startEmergencyFund() })
        case .openGoals: return ("Open goals", { store.push(.goals) })
        case .openPicture: return ("Open financial picture", { store.push(.picture) })
        }
    }

    // MARK: B. What you keep

    private func keepCard(_ grow: GrowPlan) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let top: Int = max(1, grow.keptByMonth.map { max(0, $0.kept) }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 8) {
            SectionLabel("What you keep")
            VStack(alignment: .leading, spacing: 14) {
                if let kept = grow.kept {
                    VStack(alignment: .leading, spacing: 3) {
                        Text((kept < 0 ? "−" : "") + store.inr(kept)).font(Knead.font(30, .bold)).tracking(-0.8).monospacedDigit()
                            .fixedSize(horizontal: false, vertical: true)
                        Text(keptLine(kept, months: grow.keptMonths))
                            .font(Knead.font(13)).foregroundStyle(Theme.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("Once a full month is logged, this shows what you really keep each month: money in minus spending.")
                        .font(Knead.font(14)).foregroundStyle(Theme.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let steadiness = grow.steadiness {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(steadiness.label).font(Knead.font(15, .semibold)).fixedSize(horizontal: false, vertical: true)
                        Text(steadyLine(steadiness)).font(Knead.font(13)).foregroundStyle(Theme.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !grow.keptByMonth.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(grow.keptByMonth) { month in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(month.label).font(Knead.font(13, .medium)).foregroundStyle(Theme.body)
                                    Spacer(minLength: 8)
                                    Text((month.kept < 0 ? "−" : "") + store.inr(month.kept)).font(Knead.font(13, .semibold)).monospacedDigit()
                                }
                                GrowBar(fraction: Double(max(0, month.kept)) / Double(top))
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                if let aims = grow.planAims, aims > 0 {
                    GrowDivider()
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Your plan aims for \(store.inr(aims)) a month.")
                            .font(Knead.font(13)).foregroundStyle(Theme.body)
                            .fixedSize(horizontal: false, vertical: true)
                        SmallButton(title: "Open money plan", style: .outline, height: 34) {
                            withAnimation(.snappy) { store.moneyPlanTab = .plan }
                        }
                    }
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(Theme.card))
            .sticker(shape)
        }
    }

    private func keptLine(_ kept: Int, months: Int) -> String {
        // Your usual income (averaged over up to six months) less what you spent a month over these months: the same
        // figure as "Kept each month" in your financial picture. It isn't the average of the months listed below,
        // so it doesn't say it is.
        let span: String = months <= 1 ? "last month" : "a month over the last \(months) months"
        if kept <= 0 { return "Your usual income less what you spent \(span). Spending has used everything that came in." }
        return "Your usual income less what you spent \(span)."
    }

    private func steadyLine(_ steadiness: GrowSteadiness) -> String {
        switch steadiness {
        case .steady: return "You keep about the same each month."
        case .varies: return "What you keep moves a little from month to month."
        case .uneven: return "What you keep changes a lot from month to month. Count on the lower months."
        }
    }

    // MARK: C. Goals, by when the money is needed

    private func goalsCard(_ grow: GrowPlan) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Goals, by when you need the money")
            VStack(alignment: .leading, spacing: 16) {
                if grow.goals.isEmpty && grow.undated.isEmpty {
                    Text("No goals yet. Add one with a date, and it shows here by when you'll need the money.")
                        .font(Knead.font(14)).foregroundStyle(Theme.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(GrowBand.allCases, id: \.self) { band in
                    let goals = grow.goals.filter { $0.band == band }
                    if !goals.isEmpty { bandBlock(band, goals) }
                }
                if grow.goalsNeed > 0, let kept = grow.kept {
                    GrowDivider()
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Your goals need \(store.inr(grow.goalsNeed)) a month. You keep about \(store.inr(max(0, kept))).")
                            .font(Knead.font(14, .semibold)).fixedSize(horizontal: false, vertical: true)
                        if grow.shortfall > 0 {
                            Text("That's \(store.inr(grow.shortfall)) more than you keep. Save more in your plan, or move a date back.")
                                .font(Knead.font(13)).foregroundStyle(Theme.body).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if !grow.undated.isEmpty {
                    GrowDivider()
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Add a date to \(ListFormatter.localizedString(byJoining: grow.undated))")
                                .font(Knead.font(14, .semibold)).fixedSize(horizontal: false, vertical: true)
                            Text("A date says whether that money should stay safe or has room to grow.")
                                .font(Knead.font(13)).foregroundStyle(Theme.body).fixedSize(horizontal: false, vertical: true)
                        }
                        SmallButton(title: "Open goals", style: .outline, height: 34) { store.push(.goals) }
                    }
                }
                if !grow.hasLongGoal {
                    GrowDivider()
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Add a long-term goal, such as retirement.")
                            .font(Knead.font(14, .semibold)).fixedSize(horizontal: false, vertical: true)
                        SmallButton(title: "Add a goal", style: .outline, height: 34) { store.push(.planAdd(.goal)) }
                    }
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(Theme.card))
            .sticker(shape)
        }
    }

    private func bandBlock(_ band: GrowBand, _ goals: [GrowGoal]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: band.symbol)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(bandTint(band))
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(band.label).font(Knead.font(15, .semibold)).fixedSize(horizontal: false, vertical: true)
                    Text(band.note).font(Knead.font(13)).foregroundStyle(Theme.body).fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(goals) { goal in
                Button { store.push(.goal(goal.id)) } label: { goalRow(goal) }
                    .buttonStyle(.plain)
            }
        }
    }

    private func goalRow(_ goal: GrowGoal) -> some View {
        let onTrack = goal.behindBy == 0
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(goal.name).font(Knead.font(14, .semibold)).fixedSize(horizontal: false, vertical: true)
                Text("\(Planner.monthYear(goal.date)), \(GrowMath.awayText(goal.monthsAway))")
                    .font(Knead.font(12)).foregroundStyle(Theme.body).fixedSize(horizontal: false, vertical: true)
                Text(goal.shared
                     ? "\(store.inr(goal.perMonth)) a month between \(goal.people) of you · your share \(store.inr(goal.yourShare))"
                     : "Needs \(store.inr(goal.perMonth)) a month")
                    .font(Knead.font(12)).foregroundStyle(Theme.body).fixedSize(horizontal: false, vertical: true)
                Text(onTrack ? "On track" : "Behind by \(store.inr(goal.behindBy)) this month")
                    .font(Knead.font(12, .semibold)).foregroundStyle(onTrack ? Theme.green : Theme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.subtle).padding(.top, 3)
                .accessibilityHidden(true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Color.white.opacity(0.06)))
        .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
        .contentShape(shape)
        .accessibilityElement(children: .combine)
    }

    private func bandTint(_ band: GrowBand) -> Color {
        switch band {
        case .safe: return ChartTone.teal
        case .mixed: return ChartTone.orange
        case .growth: return ChartTone.blue
        }
    }

    // MARK: D. What you already hold

    /// Holdings by type, exactly as given. Nothing is worked out from them: no mix, no comparison, no steering.
    private func holdingsCard(_ grow: GrowPlan) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let held = HoldingType.allCases.compactMap { type in grow.holdings[type].map { (type: type, holding: $0) } }
        let given: Date? = held.map { $0.holding.date }.max()
        return VStack(alignment: .leading, spacing: 8) {
            SectionLabel("What you already hold")
            VStack(alignment: .leading, spacing: 12) {
                if held.isEmpty {
                    Text("If you'd like, say roughly what you hold, by type. It's shown here next to your goals, as you gave it.")
                        .font(Knead.font(14)).foregroundStyle(Theme.body)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(held.enumerated()), id: \.element.type) { index, item in
                            if index > 0 { GrowDivider() }
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(item.type.name).font(Knead.font(14, .medium)).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 8)
                                Text(store.inr(item.holding.amount)).font(Knead.font(14, .semibold)).monospacedDigit()
                            }
                            .padding(.vertical, 10)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    Text(given.map { "Shown as you gave it in \(Planner.monthYear($0))." } ?? "Shown as you gave it.")
                        .font(Knead.font(12)).foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SmallButton(title: held.isEmpty ? "Add what you hold" : "Update", style: .outline, height: 34) { store.sheet = .holdings }
            }
            .foregroundStyle(Theme.ink)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(Theme.card))
            .sticker(shape)
        }
    }

    // MARK: Wren

    /// What to look at first. General ideas only: Wren never names a fund or a share.
    private func wrenTopic(_ grow: GrowPlan) -> WrenTopic {
        let rest: String = grow.shortfall > 0 ? "Your goals ask for more each month than you keep." : "Your basics are in place."
        let take: String = grow.openBasic.map { "First: " + sentence($0.title) } ?? rest
        var facts: [String] = grow.basics.map { basic in
            let state: String = basic.inPlace == true ? "in place" : basic.inPlace == false ? "to sort out" : "not answered"
            return "\(basic.title) (\(state))"
        }
        if let kept = grow.kept { facts.append("Keeps about \(store.inrShown(max(0, kept))) a month") }
        if let steadiness = grow.steadiness { facts.append("What's kept: \(steadiness.label.lowercased())") }
        for goal in grow.goals {
            let track: String = goal.behindBy == 0 ? "on track" : "behind"
            facts.append("\(goal.name), \(GrowMath.awayText(goal.monthsAway)): \(bandWords(goal.band)), \(track)")
        }
        if grow.goalsNeed > 0 { facts.append("Goals need \(store.inrShown(grow.goalsNeed)) a month") }
        return WrenTopic(title: "your next step", take: take, question: "What should I sort out first?",
                         facts: facts.joined(separator: ". "))
    }

    private func bandWords(_ band: GrowBand) -> String { lowerFirst(band.label) }

    private func lowerFirst(_ text: String) -> String { text.prefix(1).lowercased() + String(text.dropFirst()) }

    /// A title as the end of a sentence: lower-case first letter, and a full stop unless it's a question.
    private func sentence(_ title: String) -> String { lowerFirst(title) + (title.hasSuffix("?") ? "" : ".") }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 12) {
            FlowLayout(spacing: 10) {
                SmallButton(title: "Change my answers", style: .outline, height: 42) { store.push(.investQuiz) }
                SmallButton(title: "Open money plan", style: .outline, height: 42) {
                    withAnimation(.snappy) { store.moneyPlanTab = .plan }
                }
            }
            Text(GrowMath.notice)
                .font(Knead.font(11))
                .foregroundStyle(Theme.subtle)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Pieces

private struct GrowDivider: View {
    var body: some View {
        Rectangle().fill(Theme.ink.opacity(0.12)).frame(height: 1)
    }
}

/// A thin bar filled to a fraction of its width.
private struct GrowBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.ink.opacity(0.12))
                Capsule().fill(Theme.ink).frame(width: geo.size.width * min(1, max(0, fraction)))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}
