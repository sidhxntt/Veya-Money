import SwiftUI

/// "Send this SMS?": one message someone chose to send because it was read wrong or not at all (P11). Shows
/// exactly what goes, the text with every digit already replaced by X, and what goes with it, before anything is
/// sent. Nothing is sent unless Send is tapped, and only this one message: there's no "always send".
struct SMSReportSheet: View {
    @Environment(AppStore.self) private var store
    let draft: SMSReportDraft
    @State private var problem: SMSReport.Problem?

    init(draft: SMSReportDraft) {
        self.draft = draft
        _problem = State(initialValue: draft.problem)
    }

    var body: some View {
        let shown = SMSReport.masked(draft.text)
        SheetForm(title: "Send this SMS?", subtitle: "So we can fix how Veya Money reads your bank\u{2019}s messages.",
                  primary: "Send this SMS", enabled: problem != nil && !shown.isEmpty, onSave: send) {
            Text("What was wrong").font(Knead.font(13)).foregroundStyle(Till.ink2)
            ChipPicker(options: SMSReport.Problem.allCases.map { (Optional($0), $0.label) }, selection: $problem)

            Text("Exactly what\u{2019}s sent").font(Knead.font(13)).foregroundStyle(Till.ink2)
                .padding(.top, 4)
            Text(shown)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Till.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Till.tile))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 0.5))
                .accessibilityLabel("The message as it will be sent: \(shown)")

            Text("Every digit is replaced with X, so amounts, account numbers, dates, references and phone numbers don\u{2019}t go. Names and words go as shown. With it go the bank, what you picked and the app\u{2019}s version. It isn\u{2019}t kept with your account, and it\u{2019}s deleted after 90 days.")
                .font(.system(size: 12.5, weight: .medium))
                .lineSpacing(2)
                .foregroundStyle(Till.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .environment(\.till, true)
    }

    private func send() {
        guard let problem else { return }
        let text = draft.text
        Task { @MainActor in
            let sent = await SMSReport.send(text, problem: problem)
            store.showToast(sent ? "Sent. Thank you for helping." : "Couldn\u{2019}t send it, so nothing was sent. Try again later.")
        }
    }
}
