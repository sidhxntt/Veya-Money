import SwiftUI

/// The Invest side of the Money plan screen: what your plan saves each month, split across equity,
/// debt, gold and cash to fit your age, goals, income, spending and how you feel about risk.
struct InvestView: View {
    @Environment(AppStore.self) private var store
    @State private var age = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // What there is to invest: what you really keep, else your plan's savings, else an amount you set.
            if let amount = store.investAmount {
                if amount.monthly == 0 {
                    nothingSaved
                } else if store.planner.invest?.isComplete == true && store.age == nil {
                    askAge
                } else if let invest = store.investPlan {
                    InvestResult(invest: invest)
                } else {
                    intro(amount.monthly)
                }
            } else {
                needsAmount
            }
            PictureEntry()
        }
    }

    /// What the plan's savings buckets come to each month.
    private var planSaves: Int {
        store.plan?.buckets.filter(\.isSavings).reduce(0) { $0 + store.target($1) } ?? 0
    }

    /// Age moves the mix, so it's asked for when it's been cleared, not guessed.
    private var askAge: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return VStack(alignment: .leading, spacing: 14) {
            Text("How old are you?")
                .font(Knead.font(22, .bold)).tracking(-0.5)
                .fixedSize(horizontal: false, vertical: true)
            Text("Your age was cleared. It decides how much of the mix can sit in equity, so the split waits for it.")
                .font(Knead.font(14)).foregroundStyle(Theme.body)
                .fixedSize(horizontal: false, vertical: true)
            AgeReadout(age: age)
            AgeRuler(age: $age)
            PrimaryButton(title: "Save my age", enabled: true) { store.setAge(age) }
        }
        .foregroundStyle(Theme.ink)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Color.white.opacity(0.08)))
        .sticker(shape)
    }

    // MARK: Before there's anything to invest

    @State private var typedText = ""

    /// No plan and not enough logged yet: an amount you type is enough to start (U2).
    private var needsAmount: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Investing starts with what you keep each month. Once a month or two is logged we work it out; until then, say roughly how much you could put away, or pick a money plan.")
                .font(Knead.font(14))
                .foregroundStyle(Theme.subtle)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
            let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
            VStack(alignment: .leading, spacing: 10) {
                SheetTextField(label: "Each month (₹)", text: $typedText, placeholder: "5000", numeric: true)
                SmallButton(title: "Use this amount", style: .dark, height: 40) {
                    let amount = rupees(typedText)
                    guard amount > 0 else { return store.showToast("Type an amount first") }
                    store.setInvestTyped(amount)
                }
            }
            .padding(16)
            .background(shape.fill(Theme.card))
            .sticker(shape)
            MoneyPlansEntry()
        }
    }

    private var nothingSaved: some View {
        let real = store.picture.saving != nil
        return RichEmptyState(
            animation: "EmptyInvestSave", tint: AssetClass.cash.color, title: real ? "Nothing kept lately" : "Your plan saves ₹0",
            message: real ? "Over the last few months spending has used everything that came in, so there's nothing to invest yet. Trim a bucket and it shows up here."
                : "There's nothing set aside to invest yet. Give your plan a savings bucket, even a small one, and it shows up here.",
            primary: ("Edit plan", { if let style = store.planStyle { store.push(.planStyle(style)) } }),
            secondary: ("See all plans", { withAnimation(.snappy) { store.moneyPlanTab = .plan } }),
            cardTitle: "How to start",
            steps: [
                EmptyStep(symbol: "chart.pie.fill", title: "Open your money plan", detail: "Or switch to Save first, which saves on payday"),
                EmptyStep(symbol: "arrow.down.to.line", title: "Set aside a little each month", detail: "10% of income is a good start"),
                EmptyStep(symbol: "sparkles", title: "Come back for your split", detail: "Equity, debt, gold and cash, worked out for you"),
            ])
    }

    // MARK: Intro

    private func intro(_ monthly: Int) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            let hero = RoundedRectangle(cornerRadius: 24, style: .continuous)
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    ForEach([AssetClass.equity, .debt, .gold, .cash], id: \.self) { asset in
                        Image(systemName: asset.symbol)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(asset.color)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                    }
                }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Put \(store.inr(monthly)) a month to work")
                        .font(Knead.font(24, .bold)).tracking(-0.6)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Answer a few quick questions and we'll split what you keep across equity, debt, gold and cash, fitted to your age, goals, income and how you feel about risk. Some answers are filled in from your data for you to check.")
                        .font(Knead.font(14)).foregroundStyle(Theme.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button { store.push(.investQuiz) } label: {
                    HStack(spacing: 8) {
                        Text("Start")
                        Text("· about a minute").foregroundStyle(Theme.onInk.opacity(0.7))
                        Image(systemName: "arrow.right").font(.system(size: 14, weight: .bold))
                    }
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.onInk)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Capsule().fill(Theme.ink))
                }
                .buttonStyle(.plain)
            }
            .foregroundStyle(Theme.ink)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hero.fill(Color.white.opacity(0.08)))
            .sticker(hero)

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel("What we already know")
                VStack(spacing: 0) {
                    KnownRow(symbol: "birthday.cake.fill", tint: Theme.amber, title: "Age",
                             value: store.age.map { "\($0) · \(LifeStage(age: $0).name)" } ?? "We'll ask")
                    InvestDivider()
                    KnownRow(symbol: "indianrupeesign", tint: Color(hex: 0x3DDC97), title: "Income",
                             value: "\(store.inr(store.pictureIncome)) a month")
                    InvestDivider()
                    KnownRow(symbol: "chart.pie.fill", tint: Color.white, title: "Kept each month",
                             value: store.inr(monthly))
                    InvestDivider()
                    KnownRow(symbol: "target", tint: Color(hex: 0xB9A1FF), title: "Goals",
                             value: goalsLine)
                    InvestDivider()
                    KnownRow(symbol: "calendar.badge.clock", tint: Color(hex: 0xFF8A8A), title: "EMIs", value: emiLine)
                }
                .padding(.horizontal, 14)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card))
                .sticker(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel("The four places money can go")
                VStack(spacing: 10) {
                    ForEach([AssetClass.equity, .debt, .gold, .cash], id: \.self) { asset in
                        HStack(alignment: .top, spacing: 12) {
                            AssetIcon(asset: asset, size: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(asset.name).font(Knead.font(15, .semibold))
                                Text(asset.note).font(Knead.font(12)).foregroundStyle(Theme.body)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                .foregroundStyle(Theme.ink)
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card))
                .sticker(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
    }

    private var goalsLine: String {
        let open = store.goals.filter { $0.progress < 1 }
        guard !open.isEmpty else { return "None yet" }
        let dated = open.filter { store.planner.goalDates[$0.id] != nil }.count
        return "\(open.count) open · \(dated) with a date"
    }

    private var emiLine: String {
        let total = store.planner.emis.filter { $0.monthsLeft > 0 }.reduce(0) { $0 + $1.amount }
        guard total > 0 else { return "None" }
        let share = store.pictureIncome > 0 ? total * 100 / store.pictureIncome : 0
        return "\(store.inr(total)) · \(share)% of income"
    }
}

// MARK: - Result

private struct InvestResult: View {
    @Environment(AppStore.self) private var store
    let invest: InvestPlan

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            hero
            if let reason = store.investRecheck { recheck(reason) }
            if let idle = store.idleCash { idleCard(idle) }
            if invest.shortfall > 0 || !invest.undated.isEmpty { heads }
            if let wrenTopic { AskWrenCard(topic: wrenTopic) }
            slicesCard
            if invest.invested != nil || !invest.held.isEmpty { alreadyCard }
            profileCard
            checksCard
            footer
        }
    }

    // MARK: Keeping up

    /// After a year or a new EMI: look at the answers again.
    private func recheck(_ reason: String) -> some View {
        note(symbol: "arrow.triangle.2.circlepath", title: "Are your answers still right?", detail: reason) {
            HStack(spacing: 8) {
                SmallButton(title: "Review answers", style: .dark, height: 34) { store.push(.investQuiz) }
                SmallButton(title: "Still right", style: .outline, height: 34) { store.keepInvestAnswers() }
            }
        }
    }

    /// Cash far above the emergency fund: said once a month, as an observation, with no product named.
    private func idleCard(_ idle: (spare: Int, cash: Int)) -> some View {
        note(symbol: "banknote.fill", title: "Cash sitting still",
             detail: "Your savings accounts held about \(store.inr(idle.cash)) at the last balance in SMS. That's "
                + "\(store.inr(idle.spare)) more than your emergency fund needs. Money you won't need soon could sit in debt "
                + "or equity instead, as your mix above suggests. Just an observation.") {
            SmallButton(title: "Got it", style: .outline, height: 34) { store.dismissIdleCash() }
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

    // MARK: Wren

    /// Why the split leans the way it does. General ideas only: Wren never names a fund or a share.
    private var wrenTopic: WrenTopic? {
        guard let top = invest.byClass.first, invest.monthly > 0 else { return nil }
        let gap = invest.emergencyTarget - invest.emergencyHave
        let name = top.asset.name
        let take = gap > 0 ? "Your emergency fund is \(store.inr(gap)) short, so part of this goes to safe money first."
            : "Your emergency fund is full, so more of this can grow. \(name) is the biggest part, at \(invest.percent(top.asset))%."
        let split = invest.byClass.map { "\($0.asset.name) \(store.inrShown($0.amount)) (\(invest.percent($0.asset))%)" }.joined(separator: ", ")
        var facts: String = "\(store.inrShown(invest.monthly)) a month, investor profile \(invest.profile.name): \(invest.profile.blurb)"
        facts += "\nSplit: \(split).\nEmergency fund: \(store.inrShown(invest.emergencyHave)) of \(store.inrShown(invest.emergencyTarget))."
        if invest.shortfall > 0 { facts += " Goals need \(store.inrShown(invest.shortfall)) a month more than the plan leaves." }
        return WrenTopic(title: "your invest split", take: take, question: "Why is my money split this way?",
                         facts: facts)
    }

    // MARK: Hero: the split

    private var hero: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("EVERY MONTH").font(Knead.font(11, .bold)).tracking(0.6).foregroundStyle(Theme.subtle)
                    Text(store.inr(invest.monthly)).font(Knead.font(32, .bold)).tracking(-1).monospacedDigit()
                    Text(invest.source).font(Knead.font(12)).foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Label(invest.profile.name, systemImage: "gauge.with.dots.needle.50percent")
                    .font(Knead.font(12, .bold))
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Capsule().fill(Color.white))
                    .environment(\.colorScheme, .light)
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            }

            // The month's split: spin the ring, and the class under the notch fills the middle.
            DialDonut(title: "Every month",
                      slices: invest.byClass.map { part in
                          DialDonut.Slice(label: part.asset == .loans ? "Loans" : part.asset.name, value: part.amount, color: part.asset.color)
                      },
                      money: { store.inr($0) })

            VStack(spacing: 0) {
                ForEach(Array(invest.byClass.enumerated()), id: \.element.asset) { index, part in
                    if index > 0 { InvestDivider() }
                    HStack(alignment: .top, spacing: 12) {
                        AssetIcon(asset: part.asset, size: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(part.asset.name).font(Knead.font(15, .semibold))
                                Spacer()
                                Text(store.inr(part.amount)).font(Knead.font(15, .bold)).monospacedDigit()
                            }
                            Text(part.asset.note).font(Knead.font(12)).foregroundStyle(Theme.body)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 10)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Theme.card))
        .sticker(shape)
    }

    // MARK: Heads-ups

    private var heads: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return VStack(alignment: .leading, spacing: 10) {
            if invest.shortfall > 0 {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 14, weight: .bold)).padding(.top, 2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your goals need \(store.inr(invest.shortfall)) more a month")
                            .font(Knead.font(14, .semibold)).fixedSize(horizontal: false, vertical: true)
                        Text("Than your plan leaves for them. Save more in your plan, or push a goal's date back.")
                            .font(Knead.font(12)).foregroundStyle(Theme.body).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if !invest.undated.isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "calendar.badge.plus").font(.system(size: 14, weight: .bold)).padding(.top, 2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Add a date to \(ListFormatter.localizedString(byJoining: invest.undated))")
                            .font(Knead.font(14, .semibold)).fixedSize(horizontal: false, vertical: true)
                        Text("A date tells us whether that money should be safe or growing.")
                            .font(Knead.font(12)).foregroundStyle(Theme.body).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    SmallButton(title: "Goals", style: .outline, height: 32) { store.push(.goals) }
                }
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Color.white.opacity(0.08)))
        .sticker(shape)
    }

    // MARK: Where it goes

    private var slicesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Where this month's \(store.inr(invest.monthly)) goes")
            VStack(spacing: 0) {
                ForEach(Array(invest.slices.enumerated()), id: \.element.id) { index, slice in
                    if index > 0 { InvestDivider() }
                    SliceRow(slice: slice)
                }
            }
            .padding(.horizontal, 14)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card))
            .sticker(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    // MARK: What you already do

    /// Plan against what you already invest and hold (from the financial picture), by type of asset only.
    private var alreadyCard: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let held = AssetClass.allCases.compactMap { asset in invest.held[asset].map { (asset: asset, amount: $0) } }.filter { $0.amount > 0 }
        let heldTotal = held.reduce(0) { $0 + $1.amount }
        return VStack(alignment: .leading, spacing: 8) {
            SectionLabel("What you already do")
            VStack(alignment: .leading, spacing: 12) {
                if let invested = invest.invested {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("You invest about \(store.inr(invested)) a month").font(Knead.font(15, .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Text(invested >= invest.monthly ? "That's all of what this plan puts to work, or more."
                             : "This plan puts \(store.inr(invest.monthly - invested)) more to work each month.")
                            .font(Knead.font(12)).foregroundStyle(Theme.body).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if heldTotal > 0 {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("You hold \(store.inr(heldTotal))").font(Knead.font(15, .semibold))
                        MixBar(mix: Dictionary(uniqueKeysWithValues: held.map { ($0.asset, $0.amount * 100 / heldTotal) }), height: 10)
                        Text(held.map { "\($0.asset.name) \($0.amount * 100 / heldTotal)%" }.joined(separator: " · "))
                            .font(Knead.font(12, .medium)).foregroundStyle(Theme.body).fixedSize(horizontal: false, vertical: true)
                        if invest.steered {
                            Text("New long-term money goes to what your holdings are short of, so the whole lot moves towards your mix.")
                                .font(Knead.font(12)).foregroundStyle(Theme.body).fixedSize(horizontal: false, vertical: true)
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

    // MARK: Profile

    private var profileCard: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let mix = AssetClass.allCases.compactMap { asset in invest.longTermMix[asset].map { (asset: asset, percent: $0) } }.filter { $0.percent > 0 }
        return VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Your investor profile")
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(invest.profile.name).font(Knead.font(22, .bold)).tracking(-0.5)
                    Text(invest.profile.blurb).font(Knead.font(13)).foregroundStyle(Theme.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // Where you sit on the scale.
                VStack(spacing: 6) {
                    HStack(spacing: 4) {
                        ForEach(RiskProfile.allCases, id: \.self) { level in
                            Capsule()
                                .fill(level == invest.profile ? Theme.ink : level < invest.profile ? Theme.ink.opacity(0.45) : Theme.card)
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                                .frame(height: 12)
                        }
                    }
                    HStack {
                        Text("Safer").font(Knead.font(11, .semibold))
                        Spacer()
                        Text("More growth").font(Knead.font(11, .semibold))
                    }
                    .foregroundStyle(Theme.subtle)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(invest.profile.name), level \(invest.profile.rawValue + 1) of \(RiskProfile.allCases.count)")

                VStack(alignment: .leading, spacing: 6) {
                    Text("Long-term money").font(Knead.font(12, .semibold)).foregroundStyle(Theme.subtle)
                    DialDonut(title: "Long-term money",
                              slices: mix.map { DialDonut.Slice(label: $0.asset.name, value: $0.percent, color: $0.asset.color) },
                              money: { "\($0)%" })
                        .padding(.vertical, 6)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("What shaped it").font(Knead.font(12, .semibold)).foregroundStyle(Theme.subtle)
                    FlowLayout(spacing: 6) {
                        ForEach(invest.factors) { factor in
                            HStack(spacing: 4) {
                                Image(systemName: factor.push == .growth ? "arrow.up.right" : factor.push == .safety ? "shield.lefthalf.filled" : "minus")
                                    .font(.system(size: 10, weight: .bold))
                                Text(factor.label).font(Knead.font(12, .semibold))
                            }
                            // On the white chips the words are dark, so they read.
                            .foregroundStyle(factor.push == .growth ? Till.ground : Theme.ink)
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(Capsule().fill(factor.push == .growth ? Color.white : factor.push == .safety ? Color.white.opacity(0.08) : Theme.chip))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                        }
                    }
                    HStack(spacing: 12) {
                        Label("Towards growth", systemImage: "arrow.up.right")
                        Label("Towards safety", systemImage: "shield.lefthalf.filled")
                    }
                    .font(Knead.font(11, .medium))
                    .foregroundStyle(Theme.subtle)
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(Theme.card))
            .sticker(shape)
        }
    }

    // MARK: Foundations

    private var checksCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Before you invest")
            VStack(spacing: 0) {
                ForEach(Array(invest.checks.enumerated()), id: \.element.id) { index, check in
                    if index > 0 { InvestDivider() }
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: check.done ? "checkmark" : "exclamationmark")
                            .font(.system(size: 12, weight: .heavy))
                            .foregroundStyle(check.done ? Color.white : Theme.amber)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Color.white.opacity(0.08)))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(check.title).font(Knead.font(15, .semibold))
                            Text(check.detail).font(Knead.font(12)).foregroundStyle(Theme.body)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 12)
                    .accessibilityElement(children: .combine)
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card))
            .sticker(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    private var footer: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                SmallButton(title: "Change my answers", style: .outline, height: 42) { store.push(.investQuiz) }
                SmallButton(title: "Edit plan", style: .outline, height: 42) {
                    withAnimation(.snappy) { store.moneyPlanTab = .plan }
                }
            }
            Text(InvestMath.notice)
                .font(Knead.font(11))
                .foregroundStyle(Theme.subtle)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Pieces

/// One use of the month's money, with its own mini split.
private struct SliceRow: View {
    @Environment(AppStore.self) private var store
    let slice: InvestSlice

    var body: some View {
        let parts = AssetClass.allCases.compactMap { asset in slice.mix[asset].map { (asset: asset, percent: $0) } }.filter { $0.percent > 0 }
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: slice.symbol)
                    .font(.system(size: 14, weight: .bold))
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.chip))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(slice.title).font(Knead.font(15, .semibold)).lineLimit(1)
                        Spacer(minLength: 6)
                        Text(store.inr(slice.amount)).font(Knead.font(15, .bold)).monospacedDigit()
                    }
                    Text(slice.detail).font(Knead.font(12)).foregroundStyle(Theme.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                MixBar(mix: slice.mix, height: 10)
                Text(parts.count == 1 ? parts[0].asset.name : parts.map { "\($0.asset.name.prefix(1))\($0.percent)" }.joined(separator: " "))
                    .font(Knead.font(11, .bold))
                    .monospacedDigit()
                    .fixedSize()
            }
            .padding(.leading, 46)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(parts.map { "\($0.asset.name) \($0.percent) percent" }.joined(separator: ", "))
        }
        .foregroundStyle(Theme.ink)
        .padding(.vertical, 12)
    }
}

/// A thin stacked bar of a mix.
private struct MixBar: View {
    let mix: [AssetClass: Int]
    var height: CGFloat = 12

    var body: some View {
        let parts = AssetClass.allCases.compactMap { asset in mix[asset].map { (asset: asset, percent: $0) } }.filter { $0.percent > 0 }
        GeometryReader { geo in
            HStack(spacing: 0) {
                ForEach(Array(parts.enumerated()), id: \.element.asset) { index, part in
                    Rectangle()
                        .fill(part.asset.color)
                        .frame(width: geo.size.width * CGFloat(part.percent) / 100)
                        .overlay(alignment: .trailing) {
                            if index < parts.count - 1 { Rectangle().fill(Theme.ink).frame(width: 1.25) }
                        }
                }
                Spacer(minLength: 0)
            }
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
        }
        .frame(height: height)
    }
}

/// An asset class's coloured, outlined icon.
struct AssetIcon: View {
    let asset: AssetClass
    var size: CGFloat = 34

    var body: some View {
        Image(systemName: asset.symbol)
            .font(.system(size: size * 0.4, weight: .bold))
            .foregroundStyle(asset.color)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(Color.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
    }
}

private struct KnownRow: View {
    let symbol: String
    let tint: Color
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            Text(title).font(Knead.font(14, .medium)).lineLimit(1)
            Spacer(minLength: 8)
            Text(value).font(Knead.font(14, .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(Theme.ink)
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }
}

private struct InvestDivider: View {
    var body: some View {
        Rectangle().fill(Theme.ink.opacity(0.12)).frame(height: 1)
    }
}
