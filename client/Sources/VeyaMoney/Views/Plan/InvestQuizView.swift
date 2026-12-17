import SwiftUI

/// The Invest tab's questions, one at a time. Picking an answer moves on by itself; your age is
/// asked too if your profile doesn't have it. Answers are kept, so redoing starts from them.
///
/// Built on the financial picture (`docs/edge-cases.md`, section V): what the data can answer is filled in for you
/// to check (how steady income is, costly debt, investing before), how long savings would last is worked out from
/// your balances and not asked at all when they're known, and three more are asked: what you already hold, how
/// much you invest each month, and when you'd like to stop working.
struct InvestQuizView: View {
    @Environment(AppStore.self) private var store
    @State private var answers = InvestAnswers()
    @State private var index = 0
    @State private var forward = true
    @State private var askAge = false
    @State private var age = 25
    @State private var started = false
    @State private var advancing = false
    /// Questions filled in from your data, for you to check.
    @State private var filled: Set<InvestQuestion> = []
    /// Asked only when balances can't tell.
    @State private var askCushion = true
    @State private var holdingTexts: [HoldingType: String] = [:]
    @State private var holdingsTouched = false
    @State private var investingText = ""
    @State private var seenInvesting: Int?
    @State private var retire: Int?
    @State private var retireAnswered = false

    private enum Step: Hashable {
        case age
        case question(InvestQuestion)
        case holdings
        case investing
        case retire
    }

    private var steps: [Step] {
        var out: [Step] = askAge ? [.age] : []
        for question in InvestQuestion.allCases {
            if question == .cushion && !askCushion { continue }
            if question == .horizon { out.append(.retire) }
            out.append(.question(question))
            if question == .experience {
                out.append(.holdings)
                if seenInvesting != nil { out.append(.investing) }
            }
        }
        return out
    }

    private var step: Step { steps[min(index, steps.count - 1)] }

    var body: some View {
        VStack(spacing: 0) {
            progress
                .padding(.horizontal, 20)
                .padding(.top, 6)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    content
                        .id(index)
                        .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                                removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
                }
                .padding(.horizontal, 20)
                .padding(.top, 22)
                .padding(.bottom, 40)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)

            buttons
                .padding(.horizontal, 20)
                .padding(.bottom, 10)
        }
        .kneadScreen("Your investing", chrome: true)
        .onAppear {
            guard !started else { return }
            started = true
            answers = store.investAnswers ?? InvestAnswers()
            askAge = store.age == nil
            // What the picture can answer, filled in where you haven't answered yet.
            for (question, pick) in store.pictureInvestPicks where answers.picks[question] == nil {
                answers.picks[question] = pick
                filled.insert(question)
            }
            askCushion = store.cushionPick == nil
            for (type, holding) in store.pictureAnswers.holdings { holdingTexts[type] = String(holding.amount) }
            seenInvesting = store.picture.investing?.amount
            investingText = seenInvesting.map(String.init) ?? ""
            retire = store.pictureAnswers.retireAge
            retireAnswered = retire != nil
        }
    }

    // MARK: Progress

    private var progress: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(0..<steps.count, id: \.self) { i in
                    Capsule()
                        .fill(i <= index ? Theme.ink : Theme.card)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                        .frame(height: 10)
                }
            }
            Text("\(index + 1)/\(steps.count)")
                .font(Knead.font(13, .bold))
                .monospacedDigit()
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(Theme.card))
                .sticker(Capsule(), line: 1.5)
        }
        .animation(.snappy, value: index)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Question \(index + 1) of \(steps.count)")
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch step {
        case .age:
            header(symbol: "birthday.cake.fill", title: "How old are you?",
                   hint: "Younger money has more time to recover from bad years, so it can take more equity.")
            AgeReadout(age: age)
            AgeRuler(age: $age)
        case .question(let question):
            header(symbol: question.symbol, title: question.title, hint: question.hint)
            if let note = note(for: question) { FilledNote(text: note) }
            VStack(spacing: 10) {
                ForEach(Array(question.options.enumerated()), id: \.offset) { offset, option in
                    optionRow(on: answers.picks[question] == offset, label: option.label, detail: option.detail) {
                        pick(question, offset)
                    }
                }
            }
        case .holdings:
            header(symbol: "chart.pie.fill", title: "What do you already hold?",
                   hint: "Rough amounts by type, including PF and NPS through work. Your mix is then worked out for everything you hold, and new money goes to whatever is short.")
            VStack(spacing: 12) {
                ForEach(HoldingType.allCases) { type in
                    SheetTextField(label: "\(type.name) (₹)",
                                   text: Binding(get: { holdingTexts[type] ?? "" }, set: { holdingTexts[type] = $0; holdingsTouched = true }),
                                   placeholder: "0", numeric: true)
                }
            }
            Button("I don't hold any") {
                holdingTexts = [:]
                holdingsTouched = true
                next()
            }
            .font(Knead.font(14, .semibold))
            .foregroundStyle(Theme.ink)
            Text("Kept with your account and never shared. By type only: no fund or share names.")
                .font(Knead.font(12)).foregroundStyle(Theme.subtle).fixedSize(horizontal: false, vertical: true)
        case .investing:
            header(symbol: "arrow.up.right", title: "How much do you invest each month already?",
                   hint: "Filled in from the SIPs and investment payments in your SMS. Change it if it's wrong.")
            SheetTextField(label: "Each month (₹)", text: $investingText, placeholder: "0", numeric: true)
        case .retire:
            header(symbol: "sun.horizon.fill", title: "When would you like to stop working?",
                   hint: "It sets how long your long-term money has to grow.")
            VStack(spacing: 10) {
                ForEach([45, 50, 55, 58, 60, 65], id: \.self) { when in
                    optionRow(on: retireAnswered && retire == when, label: "At \(when)",
                              detail: store.age.map { $0 < when ? "In about \(when - $0) years" : "Soon" }) {
                        pickRetire(when)
                    }
                }
                optionRow(on: retireAnswered && retire == nil, label: "Not sure yet", detail: "We'll go by your answer to the next question") {
                    pickRetire(nil)
                }
            }
        }
    }

    /// Why an answer is already picked, or a hint from your data.
    private func note(for question: InvestQuestion) -> String? {
        if question == .health && store.picture.premiumsSeen {
            return "Insurance premiums show up in your SMS. Pick what they cover."
        }
        guard filled.contains(question) else { return nil }
        switch question {
        case .income: return "Filled in from \(store.picture.incomeMonths) months of credits. Change it if it's wrong."
        case .costlyDebt: return "Filled in from your card dues and loan rates. Change it if it's wrong."
        case .experience: return "Filled in from the investment payments in your SMS. Change it if it's wrong."
        default: return "Filled in from your data. Change it if it's wrong."
        }
    }

    private func header(symbol: String, title: String, hint: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(width: 52, height: 52)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.08)))
                .sticker(RoundedRectangle(cornerRadius: 16, style: .continuous), line: 1.5)
                .accessibilityHidden(true)
            Text(title)
                .font(Knead.font(26, .bold)).tracking(-0.7)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(hint)
                .font(Knead.font(14)).foregroundStyle(Theme.subtle)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.ink)
    }

    private func optionRow(on: Bool, label: String, detail: String?, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(Knead.font(16, .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if let detail {
                        Text(detail).font(Knead.font(12)).foregroundStyle(Theme.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                Circle()
                    .fill(Theme.card)
                    .frame(width: 24, height: 24)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                    .overlay(Circle().fill(on ? Theme.ink : Color.clear).frame(width: 12, height: 12))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minHeight: 56)
            .background(shape.fill(on ? Color.white : Theme.card))
            .environment(\.colorScheme, on ? .light : .dark)
            .sticker(shape, line: 1.5)
        }
        .buttonStyle(.plain)
        .disabled(advancing)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Buttons

    private var buttons: some View {
        HStack(spacing: 10) {
            if index > 0 {
                Button { move(by: -1) } label: {
                    Image(systemName: "arrow.left")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 56, height: 56)
                        .background(Circle().fill(Theme.card))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Previous question")
            }
            // Questions move on when you pick; the other steps and an already-answered question need a button.
            if isAnswered {
                Button { next() } label: {
                    HStack(spacing: 8) {
                        Text(index == steps.count - 1 ? "See my mix" : "Next")
                        Image(systemName: "arrow.right").font(.system(size: 15, weight: .bold))
                    }
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.onInk)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Capsule().fill(Theme.ink))
                }
                .buttonStyle(.plain)
                .disabled(advancing)
            } else {
                Spacer()
            }
        }
        .frame(height: 56)
    }

    private var isAnswered: Bool {
        switch step {
        case .question(let question): return answers.picks[question] != nil
        case .retire: return retireAnswered
        case .age, .holdings, .investing: return true
        }
    }

    // MARK: Flow

    private func pick(_ question: InvestQuestion, _ offset: Int) {
        withAnimation(.snappy) { answers.picks[question] = offset }
        filled.remove(question)
        advance()
    }

    private func pickRetire(_ when: Int?) {
        withAnimation(.snappy) {
            retire = when
            retireAnswered = true
        }
        advance()
    }

    private func advance() {
        advancing = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(260))
            advancing = false
            next()
        }
    }

    private func next() {
        if index >= steps.count - 1 { finish() } else { move(by: 1) }
    }

    private func move(by delta: Int) {
        forward = delta > 0
        withAnimation(.snappy(duration: 0.3)) { index = min(max(0, index + delta), steps.count - 1) }
    }

    private func finish() {
        // Worked out from your balances when they're known.
        if !askCushion, let cushion = store.cushionPick { answers.picks[.cushion] = cushion }
        guard answers.isComplete else {
            if let first = steps.firstIndex(where: { if case .question(let q) = $0 { return answers.picks[q] == nil } else { return false } }) {
                forward = first > index
                withAnimation(.snappy) { index = first }
            }
            store.showToast("One more to answer")
            return
        }
        if askAge { store.setAge(age) }
        if holdingsTouched { store.saveHoldings(holdingTexts.mapValues { rupees($0) }) }
        if let seen = seenInvesting {
            let said = rupees(investingText)
            if said != seen || store.pictureAnswers.corrections[.investing] == nil { store.correctFigure(.investing, to: said) }
        }
        if retireAnswered { store.setRetireAge(retire) }
        store.saveInvestAnswers(answers)
        store.moneyPlanTab = .invest
        store.pop()
        store.showToast("Your investing mix is ready")
    }
}

/// "Filled in from your data": an answer picked for you to check.
private struct FilledNote: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "sparkles")
            .font(Knead.font(13, .medium))
            .foregroundStyle(Theme.ink)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            .fixedSize(horizontal: false, vertical: true)
    }
}
