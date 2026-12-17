import SwiftUI

/// Grow's questions about the basics, one at a time. Picking an answer moves on by itself. Only what your data can't
/// tell is asked: how long savings would last (skipped when balances or an emergency fund goal say), costly debt
/// (skipped when card dues and loan rates say), health cover and term cover. Answers are kept, so redoing starts
/// from them. Nothing here asks your age, how you feel about risk, or what you hold (`HANDOFF-GROW.md`).
struct InvestQuizView: View {
    @Environment(AppStore.self) private var store
    @State private var answers = InvestAnswers()
    @State private var index = 0
    @State private var forward = true
    @State private var started = false
    @State private var advancing = false
    /// Asked only when balances and the emergency fund goal can't tell.
    @State private var askCushion = true
    /// Asked only when card dues and loan rates can't tell.
    @State private var askDebt = true
    @State private var term: Int?

    private enum Step: Hashable {
        case question(InvestQuestion)
        case term
    }

    private var steps: [Step] {
        var out: [Step] = []
        if askCushion { out.append(.question(.cushion)) }
        if askDebt { out.append(.question(.costlyDebt)) }
        out.append(.question(.health))
        out.append(.term)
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
        .kneadScreen("Your basics", chrome: true)
        .onAppear {
            guard !started else { return }
            started = true
            answers = store.investAnswers ?? InvestAnswers()
            askCushion = store.cushionPick == nil && store.emergencyFund == nil
            askDebt = store.costlyDebtPick == nil
            term = store.pictureAnswers.termCover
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
        case .term:
            header(symbol: TermCover.symbol, title: TermCover.title, hint: TermCover.hint)
            VStack(spacing: 10) {
                ForEach(Array(TermCover.options.enumerated()), id: \.offset) { offset, option in
                    optionRow(on: term == offset, label: option.label, detail: option.detail) { pickTerm(offset) }
                }
            }
        }
    }

    /// A hint from your data.
    private func note(for question: InvestQuestion) -> String? {
        question == .health && store.picture.premiumsSeen ? "Insurance premiums show up in your SMS. Pick what they cover." : nil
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
                        Text(index == steps.count - 1 ? "Done" : "Next")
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
        case .term: return term != nil
        }
    }

    // MARK: Flow

    private func pick(_ question: InvestQuestion, _ offset: Int) {
        withAnimation(.snappy) { answers.picks[question] = offset }
        advance()
    }

    private func pickTerm(_ offset: Int) {
        withAnimation(.snappy) { term = offset }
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

    /// Saves what was answered. Grow works with any of it missing, so nothing here insists.
    private func finish() {
        store.saveInvestAnswers(answers)
        if let term { store.setTermCover(term) }
        store.moneyPlanTab = .invest
        store.pop()
        store.showToast("Grow is up to date")
    }
}

/// A hint from your data, above the choices.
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
