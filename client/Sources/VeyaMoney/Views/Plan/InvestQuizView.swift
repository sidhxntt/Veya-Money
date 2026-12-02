import SwiftUI

/// The Invest tab's questions, one at a time. Picking an answer moves on by itself; your age is
/// asked too if your profile doesn't have it. Answers are kept, so redoing starts from them.
struct InvestQuizView: View {
    @Environment(AppStore.self) private var store
    @State private var answers = InvestAnswers()
    @State private var index = 0
    @State private var forward = true
    @State private var askAge = false
    @State private var age = 25
    @State private var started = false
    @State private var advancing = false

    private enum Step: Hashable {
        case age
        case question(InvestQuestion)
    }

    private var steps: [Step] {
        (askAge ? [Step.age] : []) + InvestQuestion.allCases.map { Step.question($0) }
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
            VStack(spacing: 10) {
                ForEach(Array(question.options.enumerated()), id: \.offset) { offset, option in
                    optionRow(question, offset, option)
                }
            }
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

    private func optionRow(_ question: InvestQuestion, _ offset: Int, _ option: InvestOption) -> some View {
        let on = answers.picks[question] == offset
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return Button {
            pick(question, offset)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.label).font(Knead.font(16, .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if let detail = option.detail {
                        Text(detail).font(Knead.font(12)).foregroundStyle(Theme.body)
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
            // Questions move on when you pick; the age step and an already-answered question need a button.
            if step == .age || isAnswered {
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
        if case .question(let question) = step { return answers.picks[question] != nil }
        return false
    }

    // MARK: Flow

    private func pick(_ question: InvestQuestion, _ offset: Int) {
        withAnimation(.snappy) { answers.picks[question] = offset }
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
        guard answers.isComplete else {
            if let first = steps.firstIndex(where: { if case .question(let q) = $0 { return answers.picks[q] == nil } else { return false } }) {
                forward = first > index
                withAnimation(.snappy) { index = first }
            }
            store.showToast("One more to answer")
            return
        }
        if askAge { store.setAge(age) }
        store.saveInvestAnswers(answers)
        store.moneyPlanTab = .invest
        store.pop()
        store.showToast("Your investing mix is ready")
    }
}
