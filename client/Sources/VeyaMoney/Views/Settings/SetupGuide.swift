import SwiftUI
import UIKit

// MARK: - The guides

/// Step-by-step guides for the Shortcuts automations auto-logging needs. Apple doesn't let an app make
/// automations for you, so each guide walks through the Shortcuts app one tap at a time: a drawing of the
/// screen you'll see with the thing to tap lit up, and one short line. Where you are is kept, so going to
/// Shortcuts and back (even after the app has been closed) picks up on the same step.
enum SetupGuide: String, CaseIterable, Identifiable {
    case smsRs, smsINR, smsAccount, email, screenshot

    var id: String { rawValue }

    /// The trigger word, for the three SMS automations.
    var word: String? {
        switch self {
        case .smsRs: return "Rs"
        case .smsINR: return "INR"
        case .smsAccount: return "A/c"
        case .email, .screenshot: return nil
        }
    }

    var title: String {
        if let word { return "SMS with \u{201C}\(word)\u{201D}" }
        return self == .email ? "Alert emails" : "Screenshots"
    }

    var symbol: String {
        switch self {
        case .smsRs, .smsINR, .smsAccount: return "message"
        case .email: return "envelope"
        case .screenshot: return "square.and.arrow.up"
        }
    }

    /// What lights it up in Auto-logging.
    var channel: CaptureLog.Channel {
        switch self {
        case .smsRs: return .smsRs
        case .smsINR: return .smsINR
        case .smsAccount: return .smsAccount
        case .email: return .email
        case .screenshot: return .screenshot
        }
    }

    /// Whether its source is switched on.
    func isOn(_ settings: AppSettings) -> Bool {
        switch self {
        case .smsRs, .smsINR, .smsAccount: return settings.smsCapture
        case .email: return settings.emailCapture
        case .screenshot: return settings.screenshotCapture
        }
    }

    /// Set up but nothing through yet: what it's waiting for.
    var waiting: String {
        switch self {
        case .smsRs, .smsINR, .smsAccount: return "Waiting for an SMS"
        case .email: return "Waiting for an email"
        case .screenshot: return "Waiting for a share"
        }
    }

    /// The last screen's two lines.
    var doneTitle: String {
        if let word { return "\u{201C}\(word)\u{201D} is set up" }
        return self == .email ? "Alert emails are set up" : "Screenshots are set up"
    }

    var doneNote: String {
        if let word { return "It lights up in Auto-logging after your next bank SMS with \u{201C}\(word)\u{201D}. If Shortcuts asks the first time, tap Always Allow." }
        return self == .email
            ? "It lights up in Auto-logging after your bank's next alert email."
            : "Share any UPI receipt to \(sharedLink != nil ? shortcutName : "Log payment screenshot"), and it logs itself."
    }

    /// Ready-made shortcuts, shared from iCloud. On iOS 27 an automation travels inside its shortcut, so
    /// adding one brings the trigger ("When I receive a message where Message contains Rs") and the action
    /// (Log bank alert, with the message); the person only turns Automation on, which Apple leaves to them.
    /// A guide without a link here walks through building it by hand.
    private static var sharedLinks: [SetupGuide: String] {
        [
            .smsRs: "https://www.icloud.com/shortcuts/2c454ab2a1d24adfb812ee612f4914c9",
            .smsINR: "https://www.icloud.com/shortcuts/ce19d3c35c674a3591bb4d4a8725dc0e",
            .smsAccount: "https://www.icloud.com/shortcuts/d8d6d561c12a415885ed29addb6e0181",
            .email: "https://www.icloud.com/shortcuts/8df4c4a88d36403cad524e804c56da38",
            .screenshot: "https://www.icloud.com/shortcuts/5ea0e91f132e48808af50becc2444fc6",
        ]
    }

    /// The shared shortcut's name, as it shows in Shortcuts and the share sheet (the server can rename it along
    /// with a new link).
    var shortcutName: String {
        if let name = remote["name"] as? String, !name.isEmpty { return name }
        if let word { return "Veya Money \u{00B7} Bank SMS (\(word))" }
        return self == .email ? "Veya Money \u{00B7} Bank emails" : "Log to Veya Money"
    }

    /// The ready-made shortcut, on an iPhone that can use it (iOS 27, where automations live in shortcuts).
    /// The server can swap the link, take it away (the guide falls back to building it by hand) or stop it at
    /// an iOS version, when an update changes Shortcuts.
    var sharedLink: URL? {
        guard #available(iOS 27, *) else { return nil }
        let remote = self.remote
        if let newest = remote["maxIOS"] as? Int, ProcessInfo.processInfo.operatingSystemVersion.majorVersion > newest { return nil }
        // Absent: the one the app ships with. Empty: the server switched it off.
        guard let link = remote["link"] as? String ?? Self.sharedLinks[self], !link.isEmpty else { return nil }
        return URL(string: link)
    }

    /// Which set of steps a saved step number belongs to: the ready-made shortcut's link, or building it by hand.
    var stepsVersion: String { sharedLink?.absoluteString ?? "by hand" }

    /// A line from the server shown on every step, for what's changed since this version of the app.
    var note: String? {
        (remote["note"] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Where the server's changes are kept (`AppConfig.load`), so they hold offline.
    static let remoteKey = "setupGuides.remote"

    private var remote: [String: Any] {
        UserDefaults.standard.dictionary(forKey: Self.remoteKey)?[rawValue] as? [String: Any] ?? [:]
    }

    var steps: [GuideStep] {
        if let link = sharedLink {
            switch self {
            case .smsRs, .smsINR, .smsAccount: return Self.ready(.message(word ?? "Rs"), name: shortcutName, link: link)
            case .email: return Self.ready(.email, name: shortcutName, link: link)
            case .screenshot: return Self.readyShare(name: shortcutName, link: link)
            }
        }
        switch self {
        case .smsRs, .smsINR, .smsAccount: return Self.automation(.message(word ?? "Rs"))
        case .email: return Self.automation(.email)
        case .screenshot: return Self.shareShortcut
        }
    }

    // MARK: The steps

    /// iOS 27 with a shared shortcut: add it, open it, switch its automation on.
    private static func ready(_ kind: GuideScreen.Trigger, name: String, link: URL) -> [GuideStep] {
        let watches: String
        switch kind {
        case .message(let word): watches = "bank SMS with \u{201C}\(word)\u{201D}"
        case .email: watches = "bank alert emails"
        }
        return [
            GuideStep(screen: .addShortcut(name),
                      line: "Tap **Get the shortcut**, then **Add Shortcut**.",
                      detail: "It's ready-made: it watches for \(watches) and hands them to Veya Money.",
                      link: link),
            GuideStep(screen: .ready(kind, name: name, open: false),
                      line: "Open it and tap the **\u{203A}** next to **where**.",
                      detail: "It arrives switched off: Apple leaves turning it on to you."),
            GuideStep(screen: .ready(kind, name: name, open: true),
                      line: "Turn **Automation** on. That's it.",
                      detail: kind == .email
                          ? "It sees the accounts in Apple's Mail app. The first time it runs, tap **Always Allow** if asked."
                          : "The first time it runs, Shortcuts may ask: tap **Always Allow**."),
        ]
    }

    /// iOS 27, the share-sheet shortcut: add it, then share a receipt to it.
    private static func readyShare(name: String, link: URL) -> [GuideStep] {
        [
            GuideStep(screen: .addShortcut(name),
                      line: "Tap **Get the shortcut**, then **Add Shortcut**.",
                      detail: "It puts **\(name)** in your share sheet, for UPI receipts.",
                      link: link),
            GuideStep(screen: .share,
                      line: "Try it: share a UPI receipt and tap **\(name)**.",
                      detail: "Screenshot the receipt in GPay or PhonePe, tap the preview, then the share button."),
        ]
    }

    /// A Message or Email automation that hands each alert to Log bank alert.
    private static func automation(_ kind: GuideScreen.Trigger) -> [GuideStep] {
        var steps: [GuideStep] = [
            GuideStep(screen: .home(.automationTab),
                      line: "Open Shortcuts, then tap **Automation** at the bottom.",
                      opensShortcuts: true),
            GuideStep(screen: .automations,
                      line: "Tap **+** at the top right.",
                      detail: "Your first automation? Tap **New Automation** in the middle instead."),
        ]
        switch kind {
        case .message(let word):
            steps += [
                GuideStep(screen: .triggers("Message"),
                          line: "Scroll down a little and tap **Message**."),
                GuideStep(screen: .trigger(kind, .contains),
                          line: "Tap **Message Contains**, type **\(word)**, then tap **Done**.",
                          detail: "Leave Sender as it is, so alerts from every bank count.",
                          copy: word),
            ]
        case .email:
            steps += [
                GuideStep(screen: .triggers("Email"),
                          line: "Tap **Email**."),
                GuideStep(screen: .trigger(kind, .sender),
                          line: "Tap **Sender** and pick your bank's alert address.",
                          detail: "Not in your contacts? Use **Subject Contains** with a word from your bank's alert subject instead."),
            ]
        }
        steps += [
            GuideStep(screen: .trigger(kind, .run),
                      line: "Pick **Run Immediately**, turn **Notify When Run** off, then tap **Next**.",
                      detail: "So it logs quietly, without asking you every time."),
            GuideStep(screen: .newBlank(kind),
                      line: "Tap **New Blank Automation**."),
            GuideStep(screen: .actions(.bankAlert),
                      line: "Search **Veya**, then tap **Log bank alert**.",
                      detail: "Not Log an expense: that one is for Siri.",
                      copy: "Veya"),
            GuideStep(screen: .action(.bankAlert, .slot),
                      line: "Tap the blue **Message** in the action."),
            GuideStep(screen: .action(.bankAlert, .variable),
                      line: "Pick **Shortcut Input** from the bar that opens.",
                      detail: kind == .email
                          ? "This hands each alert email to Veya Money. Without it there's nothing to read."
                          : "This hands each new SMS to Veya Money. Without it there's nothing to read."),
        ]
        if kind == .email {
            steps.append(GuideStep(screen: .action(.bankAlert, .expand),
                                   line: "Tap the **arrow** on the action and turn on **From an email**."))
        }
        steps.append(GuideStep(screen: .finished(kind),
                               line: "Tap **Done** at the top right. That's it."))
        return steps
    }

    /// A shortcut in the share sheet that hands a screenshot to Log payment screenshot.
    private static var shareShortcut: [GuideStep] { [
        GuideStep(screen: .home(.plus),
                  line: "Open Shortcuts and tap **+** at the top right.",
                  detail: "Stay on the Shortcuts tab: this one is a shortcut, not an automation.",
                  opensShortcuts: true),
        GuideStep(screen: .actions(.screenshot),
                  line: "Search **Veya**, then tap **Log payment screenshot**.",
                  copy: "Veya"),
        GuideStep(screen: .action(.screenshot, .slot),
                  line: "Tap the blue **Screenshot** in the action."),
        GuideStep(screen: .action(.screenshot, .variable),
                  line: "Pick **Shortcut Input** from the bar that opens."),
        GuideStep(screen: .details(.info),
                  line: "Tap **\u{24D8}** at the bottom."),
        GuideStep(screen: .details(.shareSheet),
                  line: "Turn on **Show in Share Sheet**, then tap **Done**.",
                  detail: "Then close the shortcut with **Done** too."),
        GuideStep(screen: .share,
                  line: "Try it: share a UPI receipt and tap **Log payment screenshot**.",
                  detail: "Screenshot the receipt in GPay or PhonePe, tap the preview, then the share button."),
    ] }
}

/// One step: the screen to draw, one line to do, and maybe a word to copy.
struct GuideStep {
    let screen: GuideScreen
    let line: String
    var detail: String? = nil
    var copy: String? = nil
    var opensShortcuts = false
    /// A ready-made shortcut to add: the step's button opens it in Shortcuts.
    var link: URL? = nil
}

/// Where a guide stands on this iPhone: it lights up "working" only once something has come through
/// (the app can't see Shortcuts); "waiting" once you've finished its guide; "quiet" when it worked before but
/// nothing has come its way lately (`CaptureLog.quietSince`).
enum GuideStatus { case working, quiet, waiting, notSet }

extension SetupGuide {
    /// The way its automation delivers, for "gone quiet".
    var way: AutoLogState.Way {
        switch self {
        case .smsRs, .smsINR, .smsAccount: return .sms
        case .email: return .email
        case .screenshot: return .screenshot
        }
    }

    @MainActor var status: GuideStatus {
        if CaptureLog.shared.has(channel) {
            return CaptureLog.shared.quietSince(way, AppStore.shared.settings) != nil ? .quiet : .working
        }
        return GuideProgress.shared.isSetUp(self) ? .waiting : .notSet
    }
}

/// Which guides you've finished and the step each one is on, kept on this iPhone like the automations.
@MainActor
@Observable
final class GuideProgress {
    static let shared = GuideProgress()

    private static let doneKey = "setupGuides.done"
    private(set) var done: Set<String>

    private init() {
        done = Set(UserDefaults.standard.stringArray(forKey: Self.doneKey) ?? [])
    }

    func isSetUp(_ guide: SetupGuide) -> Bool { done.contains(guide.rawValue) }

    func markSetUp(_ guide: SetupGuide) {
        done.insert(guide.rawValue)
        UserDefaults.standard.set(Array(done), forKey: Self.doneKey)
        save(step: 0, for: guide)
    }

    /// Where you were, as long as the steps are still the same ones (the server can swap a guide's ready-made
    /// shortcut, or take it away): otherwise the start, so "Get the shortcut" isn't skipped.
    func step(_ guide: SetupGuide) -> Int {
        // None saved (from before this was kept): take it as the same steps.
        let of = UserDefaults.standard.string(forKey: "setupGuides.stepsOf.\(guide.rawValue)")
        guard of == nil || of == guide.stepsVersion else { return 0 }
        return min(max(0, UserDefaults.standard.integer(forKey: "setupGuides.step.\(guide.rawValue)")), guide.steps.count - 1)
    }

    /// Set by onboarding's "Set it up": Auto-logging opens the first guide as soon as it appears, so there's
    /// no extra screen to find the way in.
    var startFirstGuide = false

    func save(step: Int, for guide: SetupGuide) {
        UserDefaults.standard.set(step, forKey: "setupGuides.step.\(guide.rawValue)")
        UserDefaults.standard.set(guide.stepsVersion, forKey: "setupGuides.stepsOf.\(guide.rawValue)")
    }
}

/// Shortcuts' own link. There's none straight to Automation, so the first step covers that tap.
@MainActor func openShortcutsApp() {
    if let url = URL(string: "shortcuts://") { UIApplication.shared.open(url) }
}

// MARK: - The guide screen

/// One guide, full screen: the step count and bar, the drawing (swipe or Back and Next), the line, and a
/// copy button where there's something to type. Done marks it set up and offers the next one.
struct SetupGuideView: View {
    @State private var guide: SetupGuide
    @State private var index: Int
    @State private var finished = false
    @State private var copied: String?
    /// The guides still to do after this one, in order.
    private let queue: [SetupGuide]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ guide: SetupGuide, then queue: [SetupGuide] = []) {
        _guide = State(initialValue: guide)
        _index = State(initialValue: GuideProgress.shared.step(guide))
        self.queue = queue
    }

    private var next: SetupGuide? {
        queue.first { $0 != guide && $0.status == .notSet }
    }

    var body: some View {
        let steps = guide.steps
        VStack(spacing: 0) {
            header(steps.count)
            if finished {
                doneView
                    .transition(.opacity.combined(with: .scale(scale: reduceMotion ? 1 : 0.96)))
            } else {
                TabView(selection: $index) {
                    ForEach(steps.indices, id: \.self) { i in
                        page(steps[i]).tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .id(guide)
                controls(steps.count)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .environment(\.ember, true)
        .onChange(of: index) { _, step in GuideProgress.shared.save(step: step, for: guide) }
        .sensoryFeedback(.selection, trigger: index)
        .sensoryFeedback(.success, trigger: finished) { _, new in new }
    }

    // MARK: Pieces

    private func header(_ count: Int) -> some View {
        VStack(spacing: 14) {
            HStack {
                circleButton("xmark", label: "Close") { dismiss() }
                Spacer()
                VStack(spacing: 2) {
                    Text(guide.title).font(.ember(16, .semibold)).foregroundStyle(.white)
                    Text(finished ? "All set" : "Step \(index + 1) of \(count)")
                        .font(.ember(12.5)).foregroundStyle(Ember.dim).monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.easeOut(duration: 0.2), value: index)
                }
                Spacer()
                circleButton("arrow.up.forward.app", label: "Open Shortcuts") { openShortcutsApp() }
            }
            HStack(spacing: 4) {
                ForEach(0..<count, id: \.self) { i in
                    Capsule().fill(finished || i <= index ? Color.white : Color.white.opacity(0.1)).frame(height: 4)
                }
            }
            .animation(.easeOut(duration: 0.25), value: index)
            .animation(.easeOut(duration: 0.25), value: finished)
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
    }

    private func circleButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Ember.tile))
        }
        .buttonStyle(EmberPress(scale: 0.9))
        .accessibilityLabel(label)
    }

    private func page(_ step: GuideStep) -> some View {
        VStack(spacing: 22) {
            GeometryReader { geo in
                let fit = min(1, geo.size.height / GuidePhone.size.height, geo.size.width / GuidePhone.size.width)
                GuidePhone(screen: step.screen)
                    .scaleEffect(fit)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            VStack(alignment: .leading, spacing: 8) {
                if let note = guide.note {
                    Label(note, systemImage: "info.circle")
                        .font(.ember(13.5, .medium))
                        .foregroundStyle(Ember.accent)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ember.well))
                        .padding(.bottom, 4)
                }
                Text(LocalizedStringKey(step.line))
                    .font(.ember(21, .semibold)).tracking(-0.3)
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = step.detail {
                    Text(LocalizedStringKey(detail))
                        .font(.ember(14.5))
                        .foregroundStyle(Ember.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if step.copy != nil || step.opensShortcuts || step.link != nil {
                    HStack(spacing: 8) {
                        if let link = step.link {
                            Button {
                                UIApplication.shared.open(link)
                            } label: {
                                Label("Get the shortcut", systemImage: "plus")
                                    .font(.ember(14, .semibold))
                                    .foregroundStyle(Ember.paleInk)
                                    .padding(.horizontal, 16)
                                    .frame(height: 38)
                                    .background(Capsule().fill(.white))
                            }
                            .buttonStyle(EmberPress(scale: 0.95))
                        }
                        if let word = step.copy { copyChip(word) }
                        if step.opensShortcuts {
                            Button(action: openShortcutsApp) {
                                Label("Open Shortcuts", systemImage: "arrow.up.forward")
                                    .font(.ember(14, .semibold))
                                    .foregroundStyle(Ember.paleInk)
                                    .padding(.horizontal, 16)
                                    .frame(height: 38)
                                    .background(Capsule().fill(.white))
                            }
                            .buttonStyle(EmberPress(scale: 0.95))
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
        }
        .padding(.top, 20)
    }

    private func copyChip(_ word: String) -> some View {
        let done = copied == word
        return Button {
            UIPasteboard.general.string = word
            withAnimation(.easeOut(duration: 0.2)) { copied = word }
            Task {
                try? await Task.sleep(for: .seconds(1.6))
                withAnimation(.easeOut(duration: 0.2)) { if copied == word { copied = nil } }
            }
        } label: {
            HStack(spacing: 8) {
                Text(word).font(.system(size: 15, weight: .semibold, design: .monospaced)).foregroundStyle(.white)
                Image(systemName: done ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(done ? Theme.lime : Ember.dim)
                    .contentTransition(.symbolEffect(.replace))
                Text(done ? "Copied" : "Copy").font(.ember(13.5, .medium)).foregroundStyle(done ? Theme.lime : Ember.dim)
            }
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background(Capsule().fill(Ember.tile))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
        }
        .buttonStyle(EmberPress(scale: 0.95))
        .sensoryFeedback(.success, trigger: copied) { _, new in new == word }
    }

    private func controls(_ count: Int) -> some View {
        let last = index >= count - 1
        return HStack(spacing: 10) {
            if index > 0 {
                Button {
                    move(to: index - 1)
                } label: {
                    Text("Back")
                        .font(.ember(16, .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 110, height: 54)
                        .background(Capsule().fill(Ember.tile))
                }
                .buttonStyle(EmberPress(scale: 0.96))
                .transition(.opacity)
            }
            Button {
                if last { finish() } else { move(to: index + 1) }
            } label: {
                Text(last ? "I've done this" : "Next")
                    .font(.ember(16, .semibold))
                    .foregroundStyle(Ember.paleInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(Capsule().fill(.white))
                    .contentTransition(.opacity)
            }
            .buttonStyle(EmberPress(scale: 0.97))
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .animation(.easeOut(duration: 0.2), value: index > 0)
    }

    private func move(to step: Int) {
        if reduceMotion { index = step } else { withAnimation(.easeInOut(duration: 0.32)) { index = step } }
    }

    private func finish() {
        GuideProgress.shared.markSetUp(guide)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { finished = true }
    }

    private var doneView: some View {
        VStack(spacing: 0) {
            Spacer()
            Image(systemName: "checkmark")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Theme.limeInk)
                .frame(width: 76, height: 76)
                .background(Circle().fill(Theme.lime))
                .symbolEffect(.bounce, options: .nonRepeating, value: finished)
            Text(guide.doneTitle)
                .font(.ember(26, .semibold)).tracking(-0.4)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.top, 22)
            Text(guide.doneNote)
                .font(.ember(15))
                .foregroundStyle(Ember.dim)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
                .padding(.horizontal, 36)
            Spacer()
            VStack(spacing: 10) {
                if let next {
                    Button {
                        start(next)
                    } label: {
                        Text("Next: \(next.title)")
                            .font(.ember(16, .semibold))
                            .foregroundStyle(Ember.paleInk)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(Capsule().fill(.white))
                    }
                    .buttonStyle(EmberPress(scale: 0.97))
                    if next.word != nil && guide.word != nil {
                        Text(next.sharedLink != nil ? "Same three steps." : "Same steps, with one new word.")
                            .font(.ember(13)).foregroundStyle(Ember.note)
                    }
                }
                Button {
                    dismiss()
                } label: {
                    Text(next == nil ? "Done" : "Later")
                        .font(.ember(16, .semibold))
                        .foregroundStyle(next == nil ? Ember.paleInk : .white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(Capsule().fill(next == nil ? Color.white : Ember.tile))
                }
                .buttonStyle(EmberPress(scale: 0.97))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
    }

    private func start(_ guide: SetupGuide) {
        let step = GuideProgress.shared.step(guide)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
            self.guide = guide
            index = step
            finished = false
        }
    }
}

// MARK: - The drawings

/// The Shortcuts screens the guides draw, simplified: just what's on screen at that step, with the thing
/// to tap lit up.
enum GuideScreen: Equatable {
    enum Home { case automationTab, plus }
    enum Trigger: Equatable { case message(String), email }
    enum TriggerSpot { case contains, sender, run }
    enum Action { case bankAlert, screenshot }
    enum ActionSpot { case slot, variable, expand }
    enum DetailsSpot { case info, shareSheet }

    case home(Home)
    case automations
    case triggers(String)
    case trigger(Trigger, TriggerSpot)
    case newBlank(Trigger)
    case actions(Action)
    case action(Action, ActionSpot)
    case details(DetailsSpot)
    case finished(Trigger)
    case share
    /// iOS 27, a shared shortcut: the Add Shortcut sheet, and its editor (closed, then with the Automation
    /// switch showing).
    case addShortcut(String)
    case ready(Trigger, name: String, open: Bool)
}

/// The colours of Shortcuts in dark mode, for the drawings.
private enum Mock {
    static let row = Color(hex: 0x1C1C1E)
    static let raised = Color(hex: 0x2C2C2E)
    static let line = Color.white.opacity(0.08)
    static let sub = Color(hex: 0x8E8E93)
    static let blue = Color(hex: 0x0A84FF)
    static let green = Color(hex: 0x30D158)
}

/// A phone, drawn: the bezel, the status bar, and one Shortcuts screen.
struct GuidePhone: View {
    static let size = CGSize(width: 262, height: 500)
    let screen: GuideScreen

    var body: some View {
        ZStack(alignment: .top) {
            Color.black
            content
                .padding(.top, 36)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            HStack {
                Text("9:41").font(.system(size: 11, weight: .semibold))
                Spacer()
                Image(systemName: "battery.75percent").font(.system(size: 11))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .padding(.top, 12)
            Capsule().fill(Color(hex: 0x0A0A0A)).frame(width: 70, height: 20).padding(.top, 9)
        }
        .frame(width: Self.size.width - 16, height: Self.size.height - 16)
        .clipShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 42, style: .continuous).fill(Color(hex: 0x161616)))
        .overlay(RoundedRectangle(cornerRadius: 42, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        switch screen {
        case .home(let spot): home(spot)
        case .automations: automations
        case .triggers(let name): triggers(name)
        case .trigger(let kind, let spot): trigger(kind, spot)
        case .newBlank(let kind): newBlank(kind)
        case .actions(let action): actions(action)
        case .action(let action, let spot): editor(action, spot: spot)
        case .details(let spot): details(spot)
        case .finished(let kind): finished(kind)
        case .share: share
        case .addShortcut(let name): addShortcut(name)
        case .ready(let kind, let name, let open): ready(kind, name: name, open: open)
        }
    }

    // MARK: Screens

    private func home(_ spot: GuideScreen.Home) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                plus.guideFocus(spot == .plus, radius: 14)
            }
            .frame(height: 30)
            .padding(.horizontal, 14)
            Text("Shortcuts").font(.system(size: 24, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 14)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach([0x5E5CE6, 0xFF9F0A, 0x30B0C7, 0xFF375F], id: \.self) { tone in
                    VStack(alignment: .leading) {
                        Circle().fill(Color.white.opacity(0.35)).frame(width: 14, height: 14)
                        Spacer()
                        Capsule().fill(Color.white.opacity(0.5)).frame(width: 54, height: 5)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 74)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(hex: UInt32(tone)).opacity(0.85)))
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .opacity(spot == .automationTab ? 0.5 : 1)
            Spacer()
            tabBar(active: 0, focusAutomation: spot == .automationTab)
        }
    }

    private var automations: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                plus.guideFocus(true, radius: 14)
            }
            .frame(height: 30)
            .padding(.horizontal, 14)
            Text("Automation").font(.system(size: 24, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 14)
            Text("Personal").font(.system(size: 12, weight: .semibold)).foregroundStyle(Mock.sub)
                .padding(.horizontal, 14).padding(.top, 14)
            VStack(spacing: 0) {
                placeholderRow(width: 110)
                Mock.line.frame(height: 0.5).padding(.leading, 40)
                placeholderRow(width: 80)
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Mock.row))
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .opacity(0.5)
            Spacer()
            tabBar(active: 1, focusAutomation: false)
        }
    }

    private func triggers(_ name: String) -> some View {
        let items: [(String, String, UInt32)] = [
            ("clock.fill", "Time of Day", 0xFF9F0A), ("alarm.fill", "Alarm", 0xFF9F0A), ("bed.double.fill", "Sleep", 0x30B0C7),
            ("envelope.fill", "Email", 0x0A84FF), ("message.fill", "Message", 0x30D158), ("wallet.pass.fill", "Wallet", 0x1C7CF4),
            ("location.fill", "Arrive", 0x0A84FF), ("location.slash.fill", "Leave", 0x0A84FF),
        ]
        return VStack(spacing: 0) {
            nav(left: "Cancel", title: "New Automation", right: nil)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 11))
                Text("Search").font(.system(size: 12))
                Spacer()
            }
            .foregroundStyle(Mock.sub)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Mock.raised))
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                    if i > 0 { Mock.line.frame(height: 0.5).padding(.leading, 44) }
                    HStack(spacing: 10) {
                        Image(systemName: item.0)
                            .font(.system(size: 11))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(hex: item.2)))
                        Text(item.1).font(.system(size: 13)).foregroundStyle(.white)
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Mock.sub)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 38)
                    .opacity(item.1 == name ? 1 : 0.45)
                    .guideFocus(item.1 == name, radius: 8)
                }
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Mock.row))
            .padding(.horizontal, 12)
        }
    }

    private func trigger(_ kind: GuideScreen.Trigger, _ spot: GuideScreen.TriggerSpot) -> some View {
        let message: Bool
        let word: String
        switch kind {
        case .message(let w): message = true; word = w
        case .email: message = false; word = ""
        }
        let rows: [(String, String, GuideScreen.TriggerSpot?)] = message
            ? [("Sender", "Choose", nil), ("Message Contains", spot == .contains ? "Choose" : word, .contains)]
            : [("Sender", spot == .sender ? "Choose" : "Your bank", .sender), ("Account", "Any", nil), ("Subject Contains", "Choose", nil)]
        let ran = spot == .run
        return VStack(alignment: .leading, spacing: 0) {
            nav(left: "Cancel", title: message ? "Message" : "Email", right: "Next", rightOn: ran)
            Text(message ? "WHEN I GET A MESSAGE" : "WHEN I GET AN EMAIL")
                .font(.system(size: 10, weight: .medium)).foregroundStyle(Mock.sub)
                .padding(.horizontal, 26).padding(.bottom, 6)
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    if i > 0 { Mock.line.frame(height: 0.5).padding(.leading, 12) }
                    HStack {
                        Text(row.0).font(.system(size: 13)).foregroundStyle(.white)
                        Spacer()
                        Text(row.1).font(.system(size: 13)).foregroundStyle(row.1 == "Choose" || row.1 == "Any" ? Mock.blue : Mock.sub)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .guideFocus(row.2 != nil && row.2 == spot, radius: 8)
                }
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Mock.row))
            .padding(.horizontal, 12)
            .opacity(ran ? 0.5 : 1)
            VStack(spacing: 0) {
                radio("Run After Confirmation", on: !ran)
                Mock.line.frame(height: 0.5).padding(.leading, 12)
                radio("Run Immediately", on: ran)
                Mock.line.frame(height: 0.5).padding(.leading, 12)
                HStack {
                    Text("Notify When Run").font(.system(size: 13)).foregroundStyle(.white)
                    Spacer()
                    toggle(on: !ran)
                }
                .padding(.horizontal, 12)
                .frame(height: 40)
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Mock.row))
            .guideFocus(ran, radius: 12)
            .padding(.horizontal, 12)
            .padding(.top, 14)
            .opacity(ran ? 1 : 0.5)
            Spacer()
        }
    }

    private func newBlank(_ kind: GuideScreen.Trigger) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            nav(left: "Back", title: nil, right: nil)
            Text(summary(kind)).font(.system(size: 12)).foregroundStyle(Mock.sub)
                .padding(.horizontal, 16).padding(.bottom, 10)
            HStack(spacing: 10) {
                Image(systemName: "plus.square.on.square").font(.system(size: 13)).foregroundStyle(Mock.blue)
                    .frame(width: 26, height: 26)
                Text("New Blank Automation").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Spacer()
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Mock.row))
            .guideFocus(true, radius: 12)
            .padding(.horizontal, 12)
            Text("Get Started").font(.system(size: 12, weight: .semibold)).foregroundStyle(Mock.sub)
                .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 6)
            VStack(spacing: 0) {
                placeholderRow(width: 90)
                Mock.line.frame(height: 0.5).padding(.leading, 40)
                placeholderRow(width: 120)
                Mock.line.frame(height: 0.5).padding(.leading, 40)
                placeholderRow(width: 70)
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Mock.row))
            .padding(.horizontal, 12)
            .opacity(0.4)
            Spacer()
        }
    }

    private func actions(_ action: GuideScreen.Action) -> some View {
        let names = ["Log an expense", "Log bank alert", "Log money in", "Log payment screenshot"]
        let pick = action == .bankAlert ? "Log bank alert" : "Log payment screenshot"
        return VStack(spacing: 0) {
            Spacer().frame(height: 50)
            VStack(alignment: .leading, spacing: 0) {
                Capsule().fill(Color.white.opacity(0.25)).frame(width: 34, height: 4)
                    .frame(maxWidth: .infinity).padding(.top, 6).padding(.bottom, 10)
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Mock.sub)
                    Text("Veya").font(.system(size: 12)).foregroundStyle(.white)
                    Rectangle().fill(Mock.blue).frame(width: 1.5, height: 14)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Mock.raised))
                .padding(.horizontal, 12)
                HStack(spacing: 8) {
                    appIcon(size: 26)
                    Text("Veya Money").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                VStack(spacing: 6) {
                    ForEach(names, id: \.self) { name in
                        HStack(spacing: 8) {
                            Image(systemName: "indianrupeesign").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
                                .frame(width: 20, height: 20)
                            Text(name).font(.system(size: 13)).foregroundStyle(.white)
                            Spacer()
                            Image(systemName: "info.circle").font(.system(size: 11)).foregroundStyle(Mock.sub)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 36)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Mock.raised))
                        .opacity(name == pick ? 1 : 0.4)
                        .guideFocus(name == pick, radius: 10)
                    }
                }
                .padding(.horizontal, 12)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous).fill(Mock.row))
        }
    }

    private func editor(_ action: GuideScreen.Action, spot: GuideScreen.ActionSpot) -> some View {
        let picked = spot == .expand
        return VStack(spacing: 0) {
            nav(left: "Back", title: action == .bankAlert ? nil : "Log payment screenshot", right: "Done")
            actionCard(action, slotFocus: spot == .slot, picked: picked, typing: spot == .variable,
                       expanded: spot == .expand, expandLit: spot == .expand)
                .padding(.horizontal, 12)
            Spacer()
            if spot == .variable { variableBar }
        }
    }

    private func details(_ spot: GuideScreen.DetailsSpot) -> some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                nav(left: "Back", title: "Log payment screenshot", right: "Done")
                actionCard(.screenshot, slotFocus: false, picked: true, typing: false, expanded: false)
                    .padding(.horizontal, 12)
                Spacer()
                HStack(spacing: 0) {
                    ForEach(["arrow.uturn.backward", "arrow.uturn.forward", "info.circle", "square.and.arrow.up", "play.fill"], id: \.self) { symbol in
                        Image(systemName: symbol)
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(symbol == "info.circle" ? 1 : 0.6))
                            .frame(width: 30, height: 30)
                            .guideFocus(spot == .info && symbol == "info.circle", radius: 15)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 46)
                .background(Capsule().fill(Mock.raised))
                .padding(.horizontal, 14)
                .padding(.bottom, 16)
            }
            if spot == .shareSheet {
                Color.black.opacity(0.55)
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Details").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                        Spacer()
                        Text("Done").font(.system(size: 13, weight: .semibold)).foregroundStyle(Mock.blue)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                    VStack(spacing: 0) {
                        toggleRow("Pin in Menu Bar", on: false, lit: false)
                        Mock.line.frame(height: 0.5).padding(.leading, 12)
                        toggleRow("Show in Share Sheet", on: true, lit: true)
                        Mock.line.frame(height: 0.5).padding(.leading, 12)
                        toggleRow("Show on Apple Watch", on: false, lit: false)
                    }
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Mock.raised))
                    .padding(.horizontal, 12)
                    Spacer()
                }
                .frame(height: 300)
                .frame(maxWidth: .infinity)
                .background(UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous).fill(Mock.row))
            }
        }
    }

    private func finished(_ kind: GuideScreen.Trigger) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            nav(left: "Back", title: nil, right: "Done", rightOn: true)
            Text(summary(kind)).font(.system(size: 12)).foregroundStyle(Mock.sub)
                .padding(.horizontal, 16).padding(.bottom, 10)
            actionCard(.bankAlert, slotFocus: false, picked: true, typing: false, expanded: kind == .email)
                .padding(.horizontal, 12)
            Spacer()
        }
    }

    private var share: some View {
        ZStack(alignment: .bottom) {
            // the receipt being shared, as blank lines
            VStack(spacing: 10) {
                Circle().fill(Mock.green.opacity(0.8)).frame(width: 34, height: 34)
                Capsule().fill(Color.white.opacity(0.5)).frame(width: 90, height: 10)
                Capsule().fill(Color.white.opacity(0.25)).frame(width: 130, height: 6)
                Capsule().fill(Color.white.opacity(0.25)).frame(width: 110, height: 6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.top, 40)
            Color.black.opacity(0.45)
            VStack(alignment: .leading, spacing: 12) {
                Capsule().fill(Color.white.opacity(0.25)).frame(width: 34, height: 4).frame(maxWidth: .infinity).padding(.top, 6)
                HStack(spacing: 12) {
                    ForEach(0..<4, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Mock.raised).frame(width: 40, height: 40)
                    }
                }
                .padding(.horizontal, 14)
                VStack(spacing: 0) {
                    shareRow("doc.on.doc", "Copy", lit: false)
                    Mock.line.frame(height: 0.5).padding(.leading, 40)
                    shareRow("indianrupeesign", SetupGuide.screenshot.sharedLink != nil ? SetupGuide.screenshot.shortcutName : "Log payment screenshot", lit: true)
                    Mock.line.frame(height: 0.5).padding(.leading, 40)
                    shareRow("folder", "Save to Files", lit: false)
                }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Mock.raised))
                .padding(.horizontal, 12)
                Spacer()
            }
            .frame(height: 280)
            .frame(maxWidth: .infinity)
            .background(UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22, style: .continuous).fill(Mock.row))
        }
    }

    // MARK: iOS 27, a shared shortcut

    private func sharedTile(_ name: String, width: CGFloat, height: CGFloat) -> some View {
        VStack(alignment: .leading) {
            Image(systemName: "indianrupeesign")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.black))
            Spacer()
            Text(name).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.white)
                .lineLimit(2).minimumScaleFactor(0.8)
        }
        .padding(9)
        .frame(width: width, height: height, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(hex: 0x7E9A8C)))
    }

    private func addShortcut(_ name: String) -> some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 26, height: 26).background(Circle().fill(Mock.raised))
                Spacer()
                Image(systemName: "square.and.arrow.up").font(.system(size: 12)).foregroundStyle(.white)
                    .frame(width: 26, height: 26).background(Circle().fill(Mock.raised))
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            Text(name).font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 14).padding(.top, 10)
            sharedTile(name, width: 104, height: 70).padding(.top, 18)
            Spacer()
            VStack(alignment: .leading, spacing: 7) {
                Text("About This Shortcut").font(.system(size: 10.5)).foregroundStyle(Mock.sub)
                HStack(spacing: 6) {
                    Image(systemName: "lock.open").font(.system(size: 10)).foregroundStyle(Mock.blue)
                    Text("Can Run When Locked").font(.system(size: 11)).foregroundStyle(.white)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            HStack(spacing: 6) {
                Image(systemName: "plus.circle.fill").font(.system(size: 12))
                Text("Add Shortcut").font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(Capsule().fill(Mock.blue))
            .guideFocus(true, radius: 20)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 22)
        }
        .background(Mock.row)
    }

    /// The shortcut as it arrives: its trigger (switched off) over Log bank alert. Open, the trigger shows
    /// its two switches with Automation on.
    private func ready(_ kind: GuideScreen.Trigger, name: String, open: Bool) -> some View {
        let field: String, value: String
        switch kind {
        case .message(let word): field = "Message"; value = word
        case .email: field = "Subject"; value = "alert"
        }
        return readyEditor(kind, name: name, field: field, value: value, open: open)
    }

    private func readyEditor(_ kind: GuideScreen.Trigger, name: String, field: String, value: String, open: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 26, height: 26).background(Circle().fill(Mock.raised))
                Spacer()
                Text(name).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.75)
                Spacer()
                Color.clear.frame(width: 26, height: 26)
            }
            .padding(.horizontal, 12)
            VStack(alignment: .leading, spacing: 0) {
                if !open {
                    HStack(spacing: 5) {
                        Image(systemName: "clock.badge.xmark").font(.system(size: 9.5))
                        Text("Automation is turned off").font(.system(size: 10))
                    }
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Capsule().fill(Mock.raised))
                    .padding(.horizontal, 8)
                    .padding(.top, 8)
                }
                HStack(spacing: 5) {
                    Image(systemName: kind == .email ? "envelope.fill" : "message.fill").font(.system(size: 11))
                        .foregroundStyle(kind == .email ? Mock.blue : Mock.green)
                    Text(kind == .email ? "When I receive an email where" : "When I receive a message where")
                        .font(.system(size: 12)).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Image(systemName: open ? "chevron.down.circle" : "chevron.right.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(Mock.blue)
                        .frame(width: 22, height: 22)
                        .guideFocus(!open, radius: 11)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .frame(height: 40)
                Mock.line.frame(height: 0.5)
                HStack(spacing: 5) {
                    token(field, variable: false, typing: false)
                    Text("contains").font(.system(size: 12)).foregroundStyle(.white)
                    token(value, variable: false, typing: false)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .frame(height: 36)
                if open {
                    Mock.line.frame(height: 0.5)
                    VStack(spacing: 0) {
                        HStack {
                            Text("Automation").font(.system(size: 12.5)).foregroundStyle(.white)
                            Spacer()
                            toggle(on: true)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 38)
                        .guideFocus(true, radius: 8)
                        Mock.line.frame(height: 0.5)
                        HStack {
                            Text("Confirm Before Run").font(.system(size: 12.5)).foregroundStyle(.white)
                            Spacer()
                            toggle(on: false)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 38)
                        .opacity(0.7)
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Mock.row))
            .padding(.horizontal, 12)
            HStack(spacing: 5) {
                Image(systemName: "indianrupeesign").font(.system(size: 9, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.black))
                Text("Log").font(.system(size: 12)).foregroundStyle(.white)
                HStack(spacing: 3) {
                    Image(systemName: "message").font(.system(size: 8.5, weight: .semibold))
                    Text(kind == .email ? "Email" : "Message").font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(Mock.blue)
                .padding(.horizontal, 6)
                .frame(height: 21)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Mock.blue.opacity(0.18)))
                Text("as a bank alert").font(.system(size: 12)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 42)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Mock.row))
            .padding(.horizontal, 12)
            .opacity(open ? 0.5 : 1)
            Spacer()
        }
    }

    // MARK: Parts

    private func summary(_ kind: GuideScreen.Trigger) -> String {
        switch kind {
        case .message(let word): return "When I get a message containing \u{201C}\(word)\u{201D}"
        case .email: return "When I get an email from your bank"
        }
    }

    private var plus: some View {
        Image(systemName: "plus")
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Mock.blue)
            .frame(width: 28, height: 28)
    }

    private func nav(left: String?, title: String?, right: String?, rightOn: Bool = false) -> some View {
        ZStack {
            if let title {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    .padding(.horizontal, 60)
            }
            HStack {
                if let left {
                    if left == "Back" {
                        Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold)).foregroundStyle(Mock.blue)
                    } else {
                        Text(left).font(.system(size: 13)).foregroundStyle(Mock.blue)
                    }
                }
                Spacer()
                if let right {
                    Text(right).font(.system(size: 13, weight: .semibold)).foregroundStyle(Mock.blue)
                        .padding(.horizontal, 4)
                        .guideFocus(rightOn, radius: 8)
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 40)
    }

    private func tabBar(active: Int, focusAutomation: Bool) -> some View {
        let tabs: [(String, String)] = [("square.stack.fill", "Shortcuts"), ("clock.fill", "Automation"), ("square.grid.2x2.fill", "Gallery")]
        return HStack(spacing: 0) {
            ForEach(Array(tabs.enumerated()), id: \.offset) { i, tab in
                VStack(spacing: 3) {
                    Image(systemName: tab.0).font(.system(size: 13))
                    Text(tab.1).font(.system(size: 8.5, weight: .medium))
                }
                .foregroundStyle(i == active ? Mock.blue : Color.white.opacity(0.7))
                .frame(width: 66, height: 40)
                .guideFocus(i == 1 && focusAutomation, radius: 16)
            }
        }
        .padding(4)
        .background(Capsule().fill(Mock.raised))
        .frame(maxWidth: .infinity)
        .padding(.bottom, 16)
    }

    private func actionCard(_ action: GuideScreen.Action, slotFocus: Bool, picked: Bool, typing: Bool, expanded: Bool,
                            expandLit: Bool = false) -> some View {
        let slot = action == .bankAlert ? "Message" : "Screenshot"
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "indianrupeesign").font(.system(size: 9, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 18, height: 18)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.black))
                Text("Log").font(.system(size: 12.5)).foregroundStyle(.white).fixedSize()
                // The slot keeps its whole name (the step says "tap the blue Message"); the words after it
                // give way instead.
                token(picked ? "Shortcut Input" : slot, variable: picked, typing: typing)
                    .guideFocus(slotFocus, radius: 6)
                    .layoutPriority(1)
                Text(action == .bankAlert ? "as a bank alert" : "payment").font(.system(size: 12.5)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 2)
                if action == .bankAlert {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Mock.sub)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 20, height: 20)
                        .guideFocus(expandLit, radius: 10)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 44)
            if expanded {
                Mock.line.frame(height: 0.5)
                HStack {
                    Text("From an email").font(.system(size: 12.5)).foregroundStyle(.white)
                    Spacer()
                    toggle(on: true)
                }
                .padding(.horizontal, 10)
                .frame(height: 38)
                .guideFocus(expandLit, radius: 8)
            }
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Mock.row))
    }

    private func token(_ text: String, variable: Bool, typing: Bool) -> some View {
        HStack(spacing: 3) {
            if variable { Image(systemName: "square.on.square").font(.system(size: 8, weight: .semibold)) }
            Text(text).font(.system(size: 12, weight: .medium)).lineLimit(1).fixedSize()
            if typing { Rectangle().frame(width: 1.2, height: 11) }
        }
        .foregroundStyle(variable ? .white : Mock.blue)
        .padding(.horizontal, 6)
        .frame(height: 21)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(variable ? Mock.blue : Mock.blue.opacity(0.18)))
    }

    /// The bar of variables over the keyboard, with Shortcut Input lit, and the keyboard below it.
    private var variableBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(["Select Variable", "Shortcut Input", "Clipboard"], id: \.self) { name in
                    Text(name)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(name == "Shortcut Input" ? .white : .white.opacity(0.55))
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(name == "Shortcut Input" ? Mock.blue : Mock.raised))
                        .guideFocus(name == "Shortcut Input", radius: 7)
                }
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(Mock.row)
            VStack(spacing: 6) {
                ForEach([10, 9, 7], id: \.self) { keys in
                    HStack(spacing: 4) {
                        ForEach(0..<keys, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.18)).frame(width: 19, height: 26)
                        }
                    }
                }
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.18)).frame(width: 120, height: 26)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(Color(hex: 0x2B2B2D))
        }
    }

    private func radio(_ title: String, on: Bool) -> some View {
        HStack {
            Text(title).font(.system(size: 13)).foregroundStyle(.white)
            Spacer()
            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 15))
                .foregroundStyle(on ? Mock.blue : Mock.sub)
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
    }

    private func toggle(on: Bool) -> some View {
        Capsule().fill(on ? Mock.green : Color.white.opacity(0.16))
            .frame(width: 38, height: 23)
            .overlay(alignment: on ? .trailing : .leading) {
                Circle().fill(.white).frame(width: 19, height: 19).padding(2)
            }
    }

    private func toggleRow(_ title: String, on: Bool, lit: Bool) -> some View {
        HStack {
            Text(title).font(.system(size: 13)).foregroundStyle(.white)
            Spacer()
            toggle(on: on)
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .opacity(lit ? 1 : 0.45)
        .guideFocus(lit, radius: 8)
    }

    private func shareRow(_ symbol: String, _ title: String, lit: Bool) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 13)).foregroundStyle(.white)
            Spacer()
            Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(.white)
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .opacity(lit ? 1 : 0.45)
        .guideFocus(lit, radius: 8)
    }

    private func placeholderRow(width: CGFloat) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.15)).frame(width: 22, height: 22)
            Capsule().fill(Color.white.opacity(0.22)).frame(width: width, height: 7)
            Spacer()
        }
        .padding(.horizontal, 10)
        .frame(height: 40)
    }

    private func appIcon(size: CGFloat) -> some View {
        Image(systemName: "indianrupeesign")
            .font(.system(size: size * 0.45, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(Color.black))
            .overlay(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).strokeBorder(Color.white.opacity(0.2), lineWidth: 0.5))
    }
}

// MARK: - The highlight

private extension View {
    /// Lights up the thing to tap: a lime ring that breathes, with a finger's tap in the middle.
    /// With Reduce Motion, a still ring.
    func guideFocus(_ on: Bool, radius: CGFloat) -> some View {
        modifier(GuideFocus(on: on, radius: radius))
    }
}

private struct GuideFocus: ViewModifier {
    let on: Bool
    let radius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay {
            if on {
                let shape = RoundedRectangle(cornerRadius: radius + 4, style: .continuous)
                ZStack {
                    shape.fill(Theme.lime.opacity(0.12))
                    if reduceMotion {
                        shape.strokeBorder(Theme.lime, lineWidth: 2)
                    } else {
                        shape.strokeBorder(Theme.lime, lineWidth: 2)
                            .phaseAnimator([false, true]) { ring, out in
                                ring.scaleEffect(out ? 1.06 : 1).opacity(out ? 0.45 : 1)
                            } animation: { _ in .easeInOut(duration: 0.85) }
                        GuideTap()
                    }
                }
                .padding(-4)
                .allowsHitTesting(false)
            }
        }
    }
}

/// A fingertip tapping: it presses in, then lifts with a ripple, over and over.
private struct GuideTap: View {
    var body: some View {
        Circle()
            .fill(Theme.lime.opacity(0.85))
            .frame(width: 14, height: 14)
            .phaseAnimator([0, 1, 2]) { dot, phase in
                dot
                    .scaleEffect(phase == 1 ? 0.7 : 1)
                    .opacity(phase == 2 ? 0 : 1)
                    .background {
                        Circle().stroke(Theme.lime, lineWidth: 1.5)
                            .scaleEffect(phase == 2 ? 2.6 : 1)
                            .opacity(phase == 2 ? 0 : 0.8)
                    }
            } animation: { phase in
                phase == 2 ? .easeOut(duration: 0.6) : .easeInOut(duration: 0.35)
            }
    }
}
