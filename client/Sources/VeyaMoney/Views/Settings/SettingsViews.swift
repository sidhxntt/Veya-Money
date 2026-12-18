import Inject
import SwiftUI

/// Wraps a settings screen's sections in a black Ember scroll view (the Profile screen's design).
private struct SettingsScroll<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 32) { content }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .emberScreen(title)
    }
}

// MARK: - Building blocks

/// Ember's icon well: a near-black rounded square with a thin white symbol.
private struct SettingIcon: View {
    var symbol: String
    /// Kept so call sites read the same; Ember wells are all one colour.
    var tint: Color = Ember.well
    var size: CGFloat = 48

    var body: some View {
        // Ember's icons are line drawings, so filled symbols use their outline version.
        Image(systemName: symbol.replacingOccurrences(of: ".fill", with: ""))
            .font(.system(size: size * 0.4, weight: .light))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.354, style: .continuous).fill(Ember.well))
            .accessibilityHidden(true)
    }
}

/// An Ember row: icon well, title (and a line under it), and a quiet value on the right.
private struct SettingRow: View {
    var symbol: String
    var tint: Color
    var title: String
    var subtitle: String? = nil
    var value: String? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                SettingIcon(symbol: symbol, tint: tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.ember(18)).tracking(-0.05)
                    if let subtitle {
                        Text(subtitle).font(.ember(13)).foregroundStyle(Ember.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                if let value {
                    Text(value).font(.ember(14.5)).foregroundStyle(Ember.note)
                        .lineLimit(1).fixedSize()
                        .padding(.trailing, 6)
                }
            }
            .foregroundStyle(.white)
            .frame(minHeight: 62)
            .contentShape(Rectangle())
        }
        .buttonStyle(EmberPress(scale: 0.98))
        .accessibilityElement(children: .combine)
    }
}

/// Ember rows sit straight on black with no rules between them.
private struct SettingDivider: View {
    var body: some View { Color.clear.frame(height: 0) }
}

/// A labelled run of Ember rows.
private struct SettingGroup<Content: View>: View {
    var title: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { SectionLabel(title) }
            VStack(spacing: 6) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Settings home

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @AppStorage(CaptureLog.nudgeKey) private var notifyQuiet = true

    /// The switches Settings › Notifications shows, and how many are on ("6 on").
    private var notificationsOn: Int {
        let s = store.settings
        return [s.notifyReview, s.notifyIncome, s.notifyBills, s.notifyBudgets, notifyQuiet, s.notifyPlan, s.notifyGoals,
                s.notifyGroups, s.notifyWeekly]
            .filter { $0 }.count
    }

    var body: some View {
        let s = store.settings
        SettingsScroll(title: "Settings") {
            autoLoggingHero
            SettingGroup(title: "Auto-logging") {
                SettingRow(symbol: "building.columns.fill", tint: Color(hex: 0x6FA3FF), title: "Accounts",
                           subtitle: "What counts in spending", value: "\(store.includedAccountCount) on") {
                    store.push(.settingsSources)
                }
                SettingDivider()
                SettingRow(symbol: "tag.fill", tint: Theme.amber, title: "Rules",
                           subtitle: "Sort payments for you", value: "\(store.rules.count)") {
                    store.push(.settingsRules)
                }
            }
            SettingGroup(title: "Log faster") {
                SettingRow(symbol: "waveform", tint: Color(hex: 0xF9A8D4), title: "Siri & widgets",
                           subtitle: "Log in one tap") {
                    store.push(.settingsShortcuts)
                }
            }
            SettingGroup(title: "Preferences") {
                SettingRow(symbol: "bell.fill", tint: Color(hex: 0xFF8A8A), title: "Notifications",
                           value: "\(notificationsOn) on") {
                    store.push(.settingsNotifications)
                }
                SettingDivider()
                SettingRow(symbol: "lock.fill", tint: Color(hex: 0x3DDC97), title: "Privacy",
                           value: AppLock.shared.enabled ? "\(AppLock.shared.method.name) on" : "\(AppLock.shared.method.name) off") {
                    store.push(.settingsPrivacy)
                }
                SettingDivider()
                soundsRow
                SettingDivider()
                SettingRow(symbol: "number", tint: Color(hex: 0xB9A1FF), title: "Numbers",
                           value: s.indianFormat ? "1,00,000" : "100,000") {
                    store.push(.settingsFormat)
                }
            }
        }
    }

    /// One switch for every sound the app makes. The haptics stay.
    private var soundsRow: some View {
        @Bindable var store = store
        return HStack(spacing: 16) {
            SettingIcon(symbol: store.settings.appSounds ? "speaker.wave.2" : "speaker.slash")
            VStack(alignment: .leading, spacing: 2) {
                Text("App sounds").font(.ember(18)).tracking(-0.05)
                Text("Taps, clicks and chimes").font(.ember(13)).foregroundStyle(Ember.dim)
            }
            Spacer(minLength: 8)
            StretchSwitch(isOn: $store.settings.appSounds, label: "App sounds")
        }
        .foregroundStyle(.white)
        .frame(minHeight: 62)
    }

    /// Auto-logging at a glance, on Ember's glow; opens its setup. It says "On" only once something has come
    /// through on this iPhone (the app can't see Shortcuts): until then, "Set up".
    private var autoLoggingHero: some View {
        let s = store.settings
        let seen = CaptureLog.shared.seen
        let state = AutoLogState(s, seen: seen)
        // Worked once, nothing lately: say so before anything else.
        let quiet = CaptureLog.shared.quiet(s).first
        let headline: String = if quiet != nil { "Quiet" } else {
            switch state {
            case .live: "On"
            case .setUp: "Set up"
            case .paused: "Off"
            }
        }
        let detail: String = if quiet != nil { "No SMS lately" } else {
            switch state {
            case .live: "Logging bank SMS"
            case .setUp: "Nothing yet"
            case .paused: "Turn one on"
            }
        }
        let shape = RoundedRectangle(cornerRadius: 40, style: .continuous)
        return Button {
            store.push(.settingsAutoLogging)
        } label: {
            ZStack(alignment: .topLeading) {
                EmberGlow()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Auto-logging").font(.ember(13)).tracking(0.13).foregroundStyle(.white.opacity(0.62))
                    HStack(alignment: .lastTextBaseline, spacing: 6) {
                        Text(headline).font(.ember(31, .semibold)).tracking(-0.3)
                        Text(detail).font(.ember(17, .semibold)).opacity(0.62)
                    }
                    .foregroundStyle(.white)
                }
                .padding(.leading, 26)
                .padding(.top, 24)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, 26)
                    .padding(.trailing, 26)
                // One chip for each of the four words its automations watch for.
                HStack(spacing: 8) {
                    ForEach(SetupGuide.allCases) { guide in
                        wordChip(guide.word, on: s.smsCapture && seen.contains(guide.channel.rawValue))
                    }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            .frame(height: 196)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.07), lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(EmberPress(scale: 0.98))
        .accessibilityLabel(quiet != nil ? "Auto-logging has gone quiet: nothing has come through lately. Check it"
                            : state == .live ? "Auto-logging is on. Set up"
                            : state == .setUp ? "Auto-logging: nothing has come through yet. Set up" : "Auto-logging is off. Set up")
    }

    /// A trigger word on the pale part of the glow: dark ink once an SMS with it has come through, faint until then.
    private func wordChip(_ word: String, on: Bool) -> some View {
        Text(word)
            .font(.ember(14, .semibold))
            .foregroundStyle(on ? Color.white : Ember.paleInk.opacity(0.55))
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(on ? Ember.paleInk : Ember.paleInk.opacity(0.08)))
            .accessibilityLabel("SMS with \(word), \(on ? "working" : "not seen yet")")
    }
}

// MARK: - Auto-logging

/// How payments log themselves: the bank SMS switch first, then, while it's on, a flow that runs a payment from
/// alert to your log (Construct's flow-canvas), the Shortcuts automations to set up, and a way to try it. With the
/// switch off nothing shows but the switch.
struct AutoLoggingSettingsView: View {
    @Environment(AppStore.self) private var store
    /// The step-by-step Shortcuts guide on screen, if any.
    @State private var guide: SetupGuide?

    /// One way payments come in.
    private struct Source {
        let symbol: String
        let title: String
        let how: String
        let on: WritableKeyPath<AppSettings, Bool>
        /// Picks out this source's entries.
        let match: (String) -> Bool
        /// What it looks like as the flow's trigger.
        let trigger: FlowCanvas.Node
    }

    private let sources: [Source] = [
        Source(symbol: "message", title: "Bank SMS", how: "Via Shortcuts", on: \.smsCapture,
               match: { $0.contains("SMS") },
               trigger: .init(title: "Bank SMS", sub: "\u{201C}₹450 debited\u{201D}", next: "Read it")),
    ]

    private func caught(_ source: Source) -> Int {
        store.txns.filter { $0.monthsAgo == 0 && source.match($0.source) }.count
    }

    var body: some View {
        let s = store.settings
        let live = sources.filter { s[keyPath: $0.on] }
        let on = !live.isEmpty
        // "Working" only once something has come through on this iPhone.
        let state = AutoLogState(s, seen: CaptureLog.shared.seen)
        let review = store.reviewCount
        SettingsScroll(title: "Auto-logging") {
            // The switch comes first and never moves. Everything else here depends on it, so it's all hidden while
            // bank SMS is off: the setup card, the flow, the Shortcuts automations and Try it.
            FormCard(title: "Source") {
                ForEach(Array(sources.enumerated()), id: \.offset) { index, source in
                    sourceRow(source)
                    if index < sources.count - 1 { RowDivider() }
                }
            }

            if on {
                Group {
                    quietCard(s)
                    setupCard(s)

                    VStack(spacing: 12) {
                        FlowCanvas(
                            name: "From alert to your log",
                            triggers: (live.isEmpty ? sources : live).map(\.trigger),
                            check: .init(title: "Read it", sub: "Pull out the details", chips: ["amount", "shop", "day"], next: "Sure?"),
                            branch: .init(title: "Sure?", sub: "Category match", next: "Logged"),
                            actions: (.init(title: "Logged", sub: "Filed on its own", next: "Home"),
                                      .init(title: "To review", sub: "You pick one", next: "Logged")),
                            branchLabels: ("sure", "not sure"),
                            status: state == .paused ? "Off" : state == .setUp ? "Waiting for the first alert"
                                : review > 0 ? "Working · \(review) to review" : "Working",
                            busy: "Logging…",
                            statusTone: state == .live ? Ember.good : Ember.note,
                            accent: Ember.toneColor,
                            running: !live.isEmpty)
                        HStack(spacing: 8) {
                            statTile("\(sources.reduce(0) { $0 + caught($1) })", "caught")
                            Button { store.push(.review) } label: { statTile("\(review)", "to review", lit: review > 0) }
                                .buttonStyle(EmberPress(scale: 0.96))
                            statTile(live.isEmpty ? "Off" : "On", "bank SMS")
                        }
                    }

                    shortcutsCard(s)

                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel("Try it")
                        tryTile("doc.on.clipboard", "Paste an alert", "A bank SMS you copied") { store.logClipboardAlert() }
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: on)
        .fullScreenCover(item: $guide) { guide in
            SetupGuideView(guide, then: SetupGuide.allCases.filter { $0.isOn(store.settings) })
                .lockCovered()
        }
        // Straight from onboarding's "Set it up": the first guide opens by itself.
        .task {
            guard GuideProgress.shared.startFirstGuide else { return }
            GuideProgress.shared.startFirstGuide = false
            try? await Task.sleep(for: .milliseconds(450))
            guide = SetupGuide.allCases.first { $0.isOn(store.settings) && $0.status == .notSet }
        }
    }

    /// Worked before, nothing lately: an iOS update may have switched the automation off. Gone with the next
    /// alert that comes through.
    @ViewBuilder private func quietCard(_ s: AppSettings) -> some View {
        if let way = CaptureLog.shared.quiet(s).first, let since = CaptureLog.shared.lastArrived(way) {
            // The guide for the automation that was working (re-adding it is the last resort).
            let fix: SetupGuide = SetupGuide.allCases.first { $0.way == way && CaptureLog.shared.has($0.channel) }
                ?? .smsRs
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.amber)
                    Text("Bank SMS quiet since \(since.formatted(.dateTime.day().month(.abbreviated)))")
                        .font(.ember(17, .semibold)).foregroundStyle(.white)
                }
                Text("Nothing has come through for a week. If you\u{2019}ve paid since, an iOS update or a change in Shortcuts may have switched the automation off. Open Shortcuts and check it\u{2019}s still there and on. Only if it\u{2019}s gone, set it up again.")
                    .font(.ember(14)).foregroundStyle(Ember.dim)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button(action: openShortcutsApp) {
                        Text("Open Shortcuts")
                            .font(.ember(15, .semibold))
                            .foregroundStyle(Ember.paleInk)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(Capsule().fill(.white))
                    }
                    .buttonStyle(EmberPress(scale: 0.97))
                    Button { guide = fix } label: {
                        Text("Set it up again")
                            .font(.ember(15, .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(Capsule().fill(Ember.well))
                    }
                    .buttonStyle(EmberPress(scale: 0.97))
                }
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Ember.tile))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Theme.amber.opacity(0.35), lineWidth: 1))
            .accessibilityElement(children: .contain)
        }
    }

    /// The way in at the top: how many automations are set up, and the next one to do, step by step.
    /// Gone once every switched-on source is set up.
    @ViewBuilder private func setupCard(_ s: AppSettings) -> some View {
        let relevant = SetupGuide.allCases.filter { $0.isOn(s) }
        let done = relevant.filter { $0.status != .notSet }.count
        if let next = relevant.first(where: { $0.status == .notSet }) {
            Button { guide = next } label: {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top) {
                        SettingIcon(symbol: "wand.and.stars", size: 44)
                        Spacer()
                        Text("\(done) of \(relevant.count) set up")
                            .font(.ember(13)).foregroundStyle(Ember.dim).monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(done == 0 ? "Set up auto-logging" : "Finish setting up")
                            .font(.ember(21, .semibold)).tracking(-0.3).foregroundStyle(.white)
                        Text(next.sharedLink != nil
                             ? "Three quick steps each, with a picture of every screen. Next: \(next.title)."
                             : "About a minute each, one tap at a time, with pictures of every screen. Next: \(next.title).")
                            .font(.ember(14)).foregroundStyle(Ember.dim)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 4) {
                        ForEach(relevant) { item in
                            Capsule()
                                .fill(item.status == .working ? Ember.good : item.status == .quiet ? Theme.amber
                                      : item.status == .waiting ? Color.white : Color.white.opacity(0.1))
                                .frame(height: 5)
                        }
                    }
                    Text(done == 0 ? "Start" : "Continue")
                        .font(.ember(15.5, .semibold))
                        .foregroundStyle(Ember.paleInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Capsule().fill(.white))
                }
                .padding(20)
                .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Ember.tile))
                .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
            .buttonStyle(EmberPress(scale: 0.97))
            .transition(.opacity)
        }
    }

    /// One automation as a row: tap it for its guide. Working once something has come through (quiet, in amber,
    /// when nothing has lately), waiting once its guide is done, otherwise "Set up".
    private func guideRow(_ item: SetupGuide, label: String) -> some View {
        let status = item.status
        return Button { guide = item } label: {
            HStack(spacing: 12) {
                Image(systemName: item.symbol)
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(.white.opacity(status == .working ? 0.9 : 0.45))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Ember.well))
                Text(label).font(.ember(15.5)).foregroundStyle(.white.opacity(status == .working ? 0.9 : 0.7))
                Spacer(minLength: 8)
                ZStack(alignment: .trailing) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 19))
                        .foregroundStyle(Ember.good)
                        .scaleEffect(status == .working ? 1 : 0.3)
                        .opacity(status == .working ? 1 : 0)
                    Text(item.waiting).font(.ember(13)).foregroundStyle(Ember.note)
                        .opacity(status == .waiting ? 1 : 0)
                    Text("Quiet lately").font(.ember(13, .semibold)).foregroundStyle(Theme.amber)
                        .opacity(status == .quiet ? 1 : 0)
                    HStack(spacing: 4) {
                        Text(item.sharedLink != nil ? "Add" : "Set up").font(.ember(14, .semibold))
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(Ember.accent)
                    .opacity(status == .notSet ? 1 : 0)
                }
                .animation(.timingCurve(0.3, 1.6, 0.5, 1, duration: 0.38), value: status)
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(EmberPress(scale: 0.98))
        .accessibilityElement(children: .combine)
        .accessibilityValue(status == .working ? "Working" : status == .quiet ? "Nothing has come through lately"
                            : status == .waiting ? item.waiting : "Not set up")
    }

    // MARK: Pieces

    private func statTile(_ value: String, _ label: String, lit: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.ember(22, .semibold)).tracking(-0.4).monospacedDigit()
                .foregroundStyle(lit ? Ember.accent : .white)
                .contentTransition(.numericText())
            Text(label).font(.ember(12.5)).foregroundStyle(Ember.dim).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Ember.tile))
        .accessibilityElement(children: .combine)
    }

    private func sourceRow(_ source: Source) -> some View {
        @Bindable var store = store
        let on = store.settings[keyPath: source.on]
        let count = caught(source)
        return HStack(spacing: 14) {
            SettingIcon(symbol: source.symbol, size: 42)
                .opacity(on ? 1 : 0.55)
            VStack(alignment: .leading, spacing: 3) {
                Text(source.title).font(.ember(16.5)).foregroundStyle(.white)
                Text(on && count > 0 ? "\(source.how) · \(count) this month" : source.how)
                    .font(.ember(13)).foregroundStyle(Ember.dim).fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 8)
            StretchSwitch(isOn: $store.settings[dynamicMember: source.on], label: source.title, tone: Ember.toneColor)
        }
        .frame(minHeight: 70)
        .animation(.easeOut(duration: 0.2), value: on)
        // Switched back on by hand: the time it was off isn't "gone quiet".
        .onChange(of: on) { _, now in
            guard now, let way = AutoLogState.Way.allCases.first(where: { $0.setting == source.on }) else { return }
            CaptureLog.shared.switchedOn(way)
        }
    }

    private func shortcutsCard(_ s: AppSettings) -> some View {
        // Lit once something has actually come through that way on this iPhone (the app can't see Shortcuts).
        let rows: [(guide: SetupGuide, label: String)] = [
            // Four broad words, in nearly every bank alert however it's worded; what isn't a payment is ignored.
            (.smsRs, "SMS with \u{201C}Rs\u{201D}"),
            (.smsINR, "SMS with \u{201C}INR\u{201D}"),
            (.smsAccount, "SMS with \u{201C}A/c\u{201D}"),
            (.smsRupee, "SMS with \u{201C}\u{20B9}\u{201D}"),
        ]
        let working = rows.filter { $0.guide.isOn(s) && $0.guide.status == .working }.count
        return FormCard(title: "Shortcuts") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .lastTextBaseline) {
                    Text("\(working) of \(rows.count) working").font(.ember(20, .semibold)).tracking(-0.3).foregroundStyle(.white)
                        .contentTransition(.numericText())
                    Spacer()
                    Button(action: openShortcutsApp) {
                        Text("Open Shortcuts")
                            .font(.ember(13.5, .semibold))
                            .foregroundStyle(Ember.paleInk)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(Capsule().fill(.white))
                    }
                    .buttonStyle(EmberPress(scale: 0.95))
                }
                // one pill per automation, lit when it's working
                HStack(spacing: 4) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        let on = row.guide.isOn(s) && row.guide.status == .working
                        Capsule().fill(on ? Ember.good : .white.opacity(0.1)).frame(height: 5)
                            .animation(.easeOut(duration: 0.3).delay(Double(index) * 0.04), value: on)
                    }
                }
            }
            .padding(.vertical, 14)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                RowDivider()
                guideRow(row.guide, label: row.label)
            }
            RowDivider()
            NoteRow(text: "Banks word amounts differently, so it takes four SMS automations: one each for \u{201C}Rs\u{201D}, \u{201C}INR\u{201D}, \u{201C}A/c\u{201D} and \u{201C}\u{20B9}\u{201D}. Between them they catch nearly every bank alert. Tap one to set it up, step by step.")
                .padding(.top, 6)
            NoteRow(text: "OTPs, offers and chats are ignored. If an alert still doesn\u{2019}t show up, add one more automation with a word from it, like \u{201C}debited\u{201D}.")
            NoteRow(text: "Bank only alerts in its app or on WhatsApp? Turn on SMS alerts with your bank: iOS doesn\u{2019}t let apps read other apps\u{2019} notifications.")
                .padding(.bottom, 6)
        }
    }

    private func tryTile(_ symbol: String, _ title: String, _ note: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                SettingIcon(symbol: symbol, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.ember(15, .medium)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                    Text(note).font(.ember(12)).foregroundStyle(Ember.dim).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Ember.tile))
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(EmberPress(scale: 0.96))
    }
}

// MARK: - Accounts & sources

/// One account or card in Accounts & sources: "HDFC ••0937 · Account · ₹12,000", or a card's limit left and due,
/// with its own switch so one card (a spouse's add-on card) can be left out of spending.
private struct AccountRowView: View {
    @Environment(AppStore.self) private var store
    let row: AccountRow

    var body: some View {
        if let counted = row.counted {
            Toggle(isOn: Binding(get: { counted }, set: { store.setAccountCounted(row.id, $0) })) {
                details.padding(.trailing, 12)
            }
            .tint(Ember.toneColor)
            .padding(.vertical, 15)
            .frame(minHeight: 68)
            .contentShape(Rectangle())
            .contextMenu {
                // A card renewed or replaced with new digits: its payments move to the new one (F7).
                ForEach(store.replacements(for: row.id)) { newer in
                    Button("Replaced by \(newer.name)", systemImage: "arrow.triangle.merge") {
                        store.retireAccount(row.id, into: newer.id)
                    }
                }
                Button(row.kind.isCard ? "Remove card" : "Remove account", systemImage: "trash", role: .destructive) {
                    store.retireAccount(row.id)
                }
            }
        } else {
            details
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 15)
                .frame(minHeight: 68)
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(row.title)
                .font(.ember(16.5)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Text(row.kind.label).foregroundStyle(Ember.dim)
                if let card = row.card {
                    if let available = card.available {
                        Text("·").foregroundStyle(Ember.dim)
                        Text("\(store.inr(available)) left" + (card.limit.map { " of \(store.inr($0))" } ?? "")).foregroundStyle(.white)
                    }
                    if let due = card.due {
                        Text("·").foregroundStyle(Ember.dim)
                        Text("\(store.inr(due)) due").foregroundStyle(Ember.dim)
                    }
                } else if let balance = row.balance {
                    Text("·").foregroundStyle(Ember.dim)
                    Text(store.inr(balance.amount)).foregroundStyle(.white)
                }
            }
            .font(.ember(13).monospacedDigit())
        }
    }
}

struct SourcesSettingsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        SettingsScroll(title: "Accounts") {
            // Banks show up once one of their alerts has come in.
            let keys = store.shownSourceKeys
            FormCard(title: "Count in spending") {
                ForEach(keys) { key in
                    let count = store.txns.filter { $0.monthsAgo == 0 && key.sources.contains($0.source) }.count
                    Toggle(isOn: Binding(
                        get: { store.accountIncluded[key, default: true] },
                        set: { store.accountIncluded[key] = $0 }
                    )) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(key.label)
                                .font(.ember(16.5)).fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 6) {
                                Text("\(count) payment\(count == 1 ? "" : "s")").foregroundStyle(Ember.dim)
                                if key == .cash {
                                    Text("·").foregroundStyle(Ember.dim)
                                    Text("\(store.inr(store.cashInHand)) in hand").foregroundStyle(.white)
                                }
                            }
                            .font(.ember(13).monospacedDigit())
                        }
                        .padding(.trailing, 12)
                    }
                    .tint(Ember.toneColor)
                    .padding(.vertical, 15)
                    .frame(minHeight: 68)
                    if key != keys.last { RowDivider() }
                }
            }
            NoteRow(text: "Found from your bank SMS. Turn one off to leave it out, like a business card.")
                .padding(.horizontal, 4)
                .padding(.top, -22)
            let rows = store.accountRows
            if !rows.isEmpty {
                FormCard(title: "Your accounts") {
                    ForEach(rows) { row in
                        AccountRowView(row: row)
                        if row.id != rows.last?.id { RowDivider() }
                    }
                }
                // Only a row whose digits are known has a switch (and can be merged or removed): the note doesn't
                // tell you to turn one off when none of the rows can be.
                let switches: Bool = rows.contains { $0.counted != nil }
                NoteRow(text: "Learnt from your own alerts. Balances and card limits are as the latest alert gave them."
                        + (switches ? " Turn one off to leave it out, like a spouse\u{2019}s add-on card. Got a new card? Press and hold the old one to merge it into the new one, or remove it."
                           : " An account gets its own switch here once an alert names its last digits."))
                    .padding(.horizontal, 4)
                    .padding(.top, -22)
            }
            // Wallets, FASTags and prepaid cards you've topped up: count the top-up, or what's paid from it.
            let wallets = store.toppedUpWallets
            if !wallets.isEmpty {
                FormCard(title: "Wallets and cards you top up") {
                    ForEach(wallets, id: \.self) { wallet in
                        ToggleRow(label: wallet, subtitle: "Count top-ups as spending", isOn: Binding(
                            get: { store.walletsSpentOnTopUp.contains(wallet) },
                            set: { store.setTopUpsSpent(wallet, $0) }
                        ))
                        if wallet != wallets.last { RowDivider() }
                    }
                }
                NoteRow(text: "Off: a top-up only moves your money, and what you pay from it is the spending. On, for one that sends no SMS when you pay: the top-up counts, and its payments don\u{2019}t.")
                    .padding(.horizontal, 4)
                    .padding(.top, -22)
            }
            FormCard(title: "Bank statements") {
                InfoRow(label: "Account Aggregator", value: "Coming soon", valueColor: Theme.subtle)
            }
        }
    }
}

// MARK: - Rules

struct RulesSettingsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        SettingsScroll(title: "Rules") {
            FormCard(title: "When a payment matches") {
                ForEach($store.rules) { $rule in
                    Toggle(isOn: $rule.enabled) {
                        VStack(alignment: .leading, spacing: 4) {
                            // A payee you named: what it's matched by, and the name it gets.
                            Text("\u{201C}\(rule.match)\u{201D} → \(rule.name.map { "\($0) · " } ?? "")\(rule.category.label)").font(.ember(16.5))
                            Text((rule.groupID.flatMap { store.groups[$0]?.name }.map { (rule.autoConfirm ? "Split with " : "Suggest ") + $0 } ?? "Personal")
                                 + (rule.autoConfirm ? " · no review" : ""))
                                .font(.ember(13)).foregroundStyle(Ember.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.trailing, 12)
                    }
                    .tint(Ember.toneColor)
                    .padding(.vertical, 15)
                    .frame(minHeight: 68)
                    if rule.enabled {
                        Toggle(isOn: $rule.autoConfirm) {
                            Text("Skip review").font(.ember(14)).foregroundStyle(Ember.dim)
                        }
                        // Switched on: what's already waiting for this rule is logged too.
                        .onChange(of: rule.autoConfirm) { _, on in
                            guard on, let now = store.rules.first(where: { $0.id == rule.id }) else { return }
                            let kept: Int = store.applySkipReview(now)
                            if kept > 0 { store.showToast("\(kept) payment\(kept == 1 ? "" : "s") in review logged as personal") }
                        }
                        .tint(Ember.toneColor)
                        .padding(.leading, 12)
                        .padding(.bottom, 8)
                        .frame(minHeight: 44)
                    }
                    RowDivider()
                }
                ActionRow(label: "Add a rule") { store.sheet = .rule }
            }
            NoteRow(text: "Runs on every auto-logged payment.")
                .padding(.horizontal, 4)
                .padding(.top, -22)
        }
    }
}

// MARK: - Notifications

struct NotificationSettingsView: View {
    @Environment(AppStore.self) private var store
    /// "Auto-logging stopped": on this iPhone only, like the automations it watches.
    @AppStorage(CaptureLog.nudgeKey) private var notifyQuiet = true

    var body: some View {
        @Bindable var store = store
        SettingsScroll(title: "Notifications") {
            FormCard(title: "Logging") {
                ToggleRow(label: "To review", subtitle: "When one's auto-logged", isOn: $store.settings.notifyReview)
                RowDivider()
                ToggleRow(label: "Income", subtitle: "When money comes in", isOn: $store.settings.notifyIncome)
                RowDivider()
                ToggleRow(label: "Bills & EMIs", subtitle: "On the day and 3 days before", isOn: $store.settings.notifyBills)
                RowDivider()
                ToggleRow(label: "Budgets", subtitle: "At 80% and when over", isOn: $store.settings.notifyBudgets)
                RowDivider()
                ToggleRow(label: "Auto-logging stopped", subtitle: "When no bank SMS has logged for a week", isOn: $notifyQuiet)
            }
            FormCard(title: "Goals & plans") {
                ToggleRow(label: "Money plan", subtitle: "On payday, and when a bucket runs ahead of its pace", isOn: $store.settings.notifyPlan)
                RowDivider()
                ToggleRow(label: "Goals", subtitle: "On the 20th, when a goal is behind for the month", isOn: $store.settings.notifyGoals)
            }
            FormCard(title: "Groups & recaps") {
                ToggleRow(label: "Groups", subtitle: "Expenses and settlements", isOn: $store.settings.notifyGroups)
                RowDivider()
                ToggleRow(label: "Weekly recap", subtitle: "Sunday evening", isOn: $store.settings.notifyWeekly)
            }
        }
        .onChange(of: store.settings.notifyWeekly) { Notifications.shared.scheduleWeeklyRecap() }
        .onChange(of: notifyQuiet) { Task { await CaptureLog.shared.reconcileNudges(store.settings) } }
    }
}

// MARK: - Privacy

struct PrivacySettingsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        SettingsScroll(title: "Privacy") {
            FormCard {
                // Turning it on checks Face ID works here first, so you can't lock yourself out.
                ToggleRow(label: AppLock.shared.method.name,
                          subtitle: AppLock.shared.enabled && !AppLock.shared.passcodeSet
                            ? "The lock needs a passcode on this iPhone" : "When you open the app", isOn: Binding(
                    // The lock is this iPhone's own: another phone switching its lock off doesn't switch this one.
                    // (Reading the setting keeps the row fresh when it changes.)
                    get: { _ = store.settings.faceID; return AppLock.shared.enabled },
                    set: { on in
                        guard on else {
                            store.settings.faceID = false
                            AppLock.shared.follow(false)
                            return
                        }
                        Task {
                            if await AppLock.shared.turnOn() { AppStore.shared.settings.faceID = true }
                        }
                    }))
                RowDivider()
                ToggleRow(label: "Hide amounts", subtitle: "Shows ₹ ••••", isOn: $store.settings.hideAmounts)
            }
            FormCard(title: "Your data") {
                InfoRow(label: "SMS read", value: "On this iPhone")
                RowDivider()
                InfoRow(label: "Bank logins", value: "None kept")
                RowDivider()
                ActionRow(label: "Clear review inbox", color: Theme.red) {
                    store.ask("Clear review inbox?", "Payments already counted stay logged as they are. Money in and anything not yet counted is removed. You can undo straight after.", action: "Clear inbox") {
                        store.clearReviewInbox()
                    }
                }
            }
            FormCard(title: "Wren") {
                InfoRow(label: "Reads", value: "This app only")
                RowDivider()
                InfoRow(label: "Messages", value: "\(max(0, store.chat.count - 1))")
                RowDivider()
                ActionRow(label: "Clear chat", color: Theme.red) {
                    store.ask("Clear your chat with Wren?", "Your questions and its answers are removed. Nothing else changes.", action: "Clear chat") {
                        store.resetChat()
                        store.showToast("Chat cleared")
                    }
                }
            }
        }
    }
}

// MARK: - Number format

struct NumberFormatSettingsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        SettingsScroll(title: "Numbers") {
            FormCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Group digits").font(.ember(13)).foregroundStyle(Ember.dim)
                    ChipPicker(options: [(true, "Indian · 1,00,000"), (false, "International · 100,000")], selection: $store.settings.indianFormat)
                }
                .padding(.vertical, 12)
                RowDivider()
                InfoRow(label: "Currency", value: "Rupee (₹)")
                RowDivider()
                InfoRow(label: "Example", value: store.inr(124500))
            }
        }
    }
}

// MARK: - Export

// MARK: - Siri, Shortcuts & widgets

struct ShortcutsSettingsView: View {
    @Environment(AppStore.self) private var store

    private let actions: [(name: String, phrase: String, symbol: String)] = [
        ("Log an expense", "\u{201C}Log an expense in Veya Money\u{201D}", "plus.circle"),
        ("Log money in", "\u{201C}Add income to Veya Money\u{201D}", "arrow.down.circle"),
        ("Log bank alert", "For SMS automations", "message"),
    ]

    var body: some View {
        SettingsScroll(title: "Siri & widgets") {
            FormCard(title: "Siri & Shortcuts") {
                ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
                    HStack(spacing: 12) {
                        SettingIcon(symbol: action.symbol, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(action.name).font(.ember(16))
                            Text(action.phrase).font(.ember(13)).foregroundStyle(Ember.dim)
                        }
                        Spacer()
                    }
                    .foregroundStyle(.white)
                    .padding(.vertical, 8)
                    .frame(minHeight: 66)
                    if index < actions.count - 1 { RowDivider() }
                }
            }
            FormCard {
                ActionRow(label: "Open Shortcuts") {
                    if let url = URL(string: "shortcuts://") { UIApplication.shared.open(url) }
                }
            }
            FormCard(title: "Widget") {
                InfoRow(label: "Quick log", value: "Home & Lock Screen")
            }
            NoteRow(text: "Hold your Home Screen → Edit → Add Widget → Veya Money.")
                .padding(.horizontal, 4)
                .padding(.top, -22)
        }
    }
}

// MARK: - Edit profile

struct ProfileSettingsView: View {
    @Environment(AppStore.self) private var store
    /// Edits wait here until Save changes.
    @State private var draft: AppSettings?

    var body: some View {
        let settings = draft ?? store.settings
        let edit = Binding(get: { draft ?? store.settings }, set: { draft = $0 })
        SettingsScroll(title: "Edit profile") {
            // How friends see you in groups, on Ember's glow.
            let shape = RoundedRectangle(cornerRadius: 40, style: .continuous)
            ZStack(alignment: .topLeading) {
                EmberGlow()
                VStack(alignment: .leading, spacing: 2) {
                    Text("How friends see you").font(.ember(13)).tracking(0.13).foregroundStyle(.white.opacity(0.62))
                    Text(settings.name.isEmpty ? "Your name" : settings.name)
                        .font(.ember(28, .semibold)).tracking(-0.3)
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, 26)
                .padding(.top, 24)
                .padding(.trailing, 110)
                Avatar(text: settings.initials, swatch: store.swatch(person: "me"), size: 76, square: true,
                       gender: settings.gender)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(22)
                Text(settings.upi.isEmpty ? "Add your UPI ID below" : settings.upi)
                    .font(.ember(14.5))
                    .foregroundStyle(Ember.paleInk.opacity(0.6))
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.leading, 26)
                    .padding(.bottom, 26)
            }
            .frame(height: 180)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.07), lineWidth: 1))

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel("Avatar")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 4), spacing: 9) {
                    ForEach(Gender.allCases) { option in
                        let selected = settings.gender == option
                        let tile = RoundedRectangle(cornerRadius: 24, style: .continuous)
                        Button {
                            withAnimation(Ember.spring) { edit.wrappedValue.gender = option }
                        } label: {
                            VStack(spacing: 6) {
                                Avatar(text: settings.initials, swatch: store.swatch(person: "me"), size: 48,
                                       square: true, gender: option)
                                Text(option.label)
                                    .font(.ember(11.5, .semibold))
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .foregroundStyle(selected ? Color.white : Ember.dim)
                            .frame(maxWidth: .infinity, minHeight: 100)
                            .padding(.horizontal, 4)
                            .background(tile.fill(Ember.tile))
                            .overlay(tile.strokeBorder(selected ? Ember.toneColor : Color.clear, lineWidth: 2))
                        }
                        .buttonStyle(EmberPress())
                        .accessibilityLabel(option.label)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }

            SettingGroup(title: "Details") {
                ProfileField(symbol: "person.fill", tint: Color(hex: 0x6FA3FF), label: "Name", text: edit.name)
                SettingDivider()
                ProfileField(symbol: "at", tint: Theme.lime, label: "UPI IDs", note: "Friends pay the first",
                             prompt: "name@bank, add more with commas", text: edit.upi, keyboard: .emailAddress)
                SettingDivider()
                ProfileSignInRow(way: .apple)
                SettingDivider()
                ProfileSignInRow(way: .google)
            }

            ProfileAgeCard(settings: edit)

            if let since = store.memberSince {
                Label("Member since \(since.formatted(.dateTime.month(.wide).year()))", systemImage: "calendar")
                    .font(.ember(12.5))
                    .foregroundStyle(Ember.note)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
            }
        }
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(title: "Save changes", enabled: draft != nil && draft != store.settings) {
                guard let draft else { return store.pop() }
                // The server only takes a UPI ID like name@bank; anything else would quietly not save. Several
                // are kept as "a@bank, b@bank".
                let ids = draft.upi.split { $0 == "," || $0 == ";" || $0.isWhitespace }.map(String.init)
                guard ids.allSatisfy({ $0.range(of: #"^[\w.\-]{2,256}@[a-zA-Z][a-zA-Z0-9.\-]{1,63}$"#, options: .regularExpression) != nil }) else {
                    store.showToast("A UPI ID doesn\u{2019}t look right. Each should be like name@bank")
                    return
                }
                var saved = draft
                saved.upi = ids.joined(separator: ", ")
                saved.phone = store.settings.phone  // not edited here
                store.settings = saved
                store.pop()
            }
            .environment(\.till, true)
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .background(Color.black.ignoresSafeArea())
        }
    }
}

/// Your age, with the life stage it puts you in. Private: it tailors your plan, friends never see it.
private struct ProfileAgeCard: View {
    @Environment(AppStore.self) private var store
    @Binding var settings: AppSettings

    var body: some View {
        let current = store.age(in: settings)
        let card = RoundedRectangle(cornerRadius: 26, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionLabel("Age")
                Spacer()
                if current != nil {
                    Label("Only you", systemImage: "lock.fill")
                        .font(.ember(12, .semibold))
                        .foregroundStyle(Ember.dim)
                        .padding(.trailing, 4)
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                if let age = current {
                    AgeDial(age: Binding(get: { store.age(in: settings) ?? 25 }, set: { settings.birthYear = store.birthYear(age: $0) }),
                            tint: Ember.toneColor)
                    Text(LifeStage(age: age).focus)
                        .font(.ember(13))
                        .foregroundStyle(Ember.dim)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity)
                        .contentTransition(.opacity)
                        .animation(.easeOut(duration: 0.25), value: LifeStage(age: age))
                    Button {
                        withAnimation(.snappy) { settings.birthYear = nil }
                    } label: {
                        Text("Rather not say")
                            .font(.ember(14, .semibold))
                            .foregroundStyle(Ember.dim)
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.plain)
                } else {
                    HStack(spacing: 12) {
                        SettingIcon(symbol: "birthday.cake.fill", tint: Theme.amber)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Add your age").font(.ember(17, .semibold))
                            Text("It tailors your plan and tips. Only you see it.")
                                .font(.ember(13)).foregroundStyle(Ember.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Button {
                            withAnimation(.snappy) { settings.birthYear = store.birthYear(age: 25) }
                        } label: {
                            Text("Add")
                                .font(.ember(14, .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18)
                                .frame(height: 38)
                                .background(Capsule().fill(Ember.toneColor))
                        }
                        .buttonStyle(.plain)
                    }
                    .foregroundStyle(.white)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(card.fill(Ember.tile))
        }
    }
}

/// A way to sign in on this account, Apple or Google: linked, or a button to link it, so that
/// "Continue with Apple" or "Continue with Google" on a new iPhone opens this account.
private struct ProfileSignInRow: View {
    enum Way { case apple, google }
    var way: Way
    @Environment(AppStore.self) private var store
    @State private var busy = false

    private var name: String { way == .apple ? "Apple" : "Google" }

    var body: some View {
        let linked = way == .apple ? SyncEngine.shared.hasApple : SyncEngine.shared.hasGoogle
        HStack(spacing: 16) {
            if way == .apple {
                SettingIcon(symbol: "apple.logo", tint: .white)
            } else {
                // Google's mark keeps its own colours, in the same well as the other icons.
                Image("GoogleLogo").resizable().scaledToFit()
                    .frame(width: 20, height: 20)
                    .frame(width: 48, height: 48)
                    .background(RoundedRectangle(cornerRadius: 48 * 0.354, style: .continuous).fill(Ember.well))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Sign in with \(name)").font(.ember(13)).foregroundStyle(Ember.dim)
                Text(linked ? "Linked" : "Not linked").font(.ember(17)).foregroundStyle(linked ? .white : Ember.note)
            }
            Spacer()
            if !linked {
                Button(busy ? "Linking\u{2026}" : "Link") { link() }
                    .font(.ember(15, .semibold))
                    .foregroundStyle(Ember.accent)
                    .frame(minHeight: 44)
                    .disabled(busy)
            }
        }
        .padding(.vertical, 8)
    }

    private func link() {
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                if way == .apple { try await SyncEngine.shared.linkApple() } else { try await SyncEngine.shared.linkGoogle() }
                store.showToast("\(name) Account linked")
            } catch is CancellationError {
            } catch let needed as SyncEngine.MergeNeeded {
                // That sign-in has its own account: offer to bring it into this one.
                // What it would bring over, show twice or drop, when the server says (AC6).
                let what = needed.preview.map { " " + $0.summary } ?? ""
                store.ask("Merge the two accounts?",
                          "\(needed.errorDescription ?? "")\(what) Merge it into this one? Its payments, plans and groups move here, and the other account is deleted. This can't be undone.",
                          action: "Merge") {
                    Task { @MainActor in
                        do {
                            try await SyncEngine.shared.merge()
                            store.showToast("Accounts merged")
                        } catch {
                            store.showToast(SyncEngine.describe(error))
                        }
                    }
                }
            } catch {
                store.showToast(SyncEngine.describe(error))
            }
        }
    }
}

/// An editable detail: an icon well, a quiet label and a dark field.
private struct ProfileField: View {
    var symbol: String
    var tint: Color
    var label: String
    var note: String? = nil
    /// Shown in the empty field. The label when not given.
    var prompt: String? = nil
    @Binding var text: String
    var keyboard: UIKeyboardType = .default

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            SettingIcon(symbol: symbol, tint: tint)
                .padding(.top, 22)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(label).font(.ember(13)).foregroundStyle(Ember.dim)
                    if let note { Text("· \(note)").font(.ember(13)).foregroundStyle(Ember.note) }
                }
                TextField("", text: $text, prompt: Text(prompt ?? label).foregroundStyle(Ember.note))
                    .keyboardType(keyboard)
                    .textInputAutocapitalization(keyboard == .default ? .words : .never)
                    .autocorrectionDisabled(keyboard != .default)
                    .font(.ember(17))
                    .foregroundStyle(.white)
                    .tint(Ember.accent)
                    .padding(.horizontal, 16)
                    .frame(height: 52)
                    .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(Ember.tile))
            }
        }
        .padding(.vertical, 8)
    }
}

// MARK: - Profile

/// The screen behind the avatar in every tab header.
struct ProfileView: View {
    @ObserveInjection private var inject

    var body: some View {
        // Black, Ember design: see ProfileEmber.swift.
        EmberProfileScreen()
            .enableInjection()
    }
}

// MARK: - Profile stats

/// The numbers behind "Your stats" on the Profile screen.
struct ProfileStats {
    var spent: Int
    var saved: Int
    var goals: Int
    var goalsPercent: Int
    var groups: Int
    var net: Int
    var logged: Int
    var autoPercent: Int
    var streak: Int
    var months: Int
    var categories: Int

    @MainActor
    init(store: AppStore) {
        spent = store.totalSpend
        saved = store.savedThisMonth
        goals = store.goals.count
        let target = store.goals.reduce(0) { $0 + $1.target }
        goalsPercent = target > 0 ? wholePercent(store.goals.reduce(0) { $0 + $1.saved }, of: target) : 0
        groups = store.groupOrder.count
        net = store.totalOwedToMe - store.totalIOwe
        let month = store.txns.filter { $0.monthsAgo == 0 && $0.status == .logged }
        logged = month.count
        let auto = month.filter { t in (["SMS", "Screenshot", "Email"] + AccountKey.legacySources).contains { t.source.contains($0) } }.count
        autoPercent = month.isEmpty ? 0 : wholePercent(auto, of: month.count)
        // Days in a row, up to today, with something logged.
        let days = Set(month.map(\.day))
        var run = 0
        var day = store.today
        while day >= 1 && days.contains(day) {
            run += 1
            day -= 1
        }
        streak = run
        months = store.pastLoggedMonths.filter { $0 > 0 }.count + 1
        categories = store.categorySpend.filter { $0.value > 0 }.count
    }
}

// MARK: - Legal

/// Shared layout for the Terms and Privacy screens.
// The same text as the website's legal pages (web/src/legal/Legal.tsx): change both together.

private struct LegalScreen: View {
    var title: String
    var updated: String
    var sections: [(String, String)]

    var body: some View {
        SettingsScroll(title: title) {
            FormCard {
                NoteRow(text: "Updated \(updated). The same text is on the Veya Money website.")
            }
            ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                FormCard(title: section.0) {
                    Text(section.1)
                        .font(.ember(15))
                        .lineSpacing(3)
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                }
            }
        }
    }
}

private let legalUpdated = "2 December 2026"

struct HelpView: View {
    var body: some View {
        LegalScreen(title: "Help", updated: legalUpdated, sections: [
            ("Bank SMS", "Tap Set up (Live, once it works) at the top of Home (or open Auto-logging in Settings) and follow the Shortcuts steps. A Shortcuts automation hands each bank SMS to Veya Money as it arrives, and the payment logs itself, even with the app closed. Make four Message automations, for messages containing Rs, INR, A/c and \u{20B9}: between them they catch alerts that say sent, paid, debited, credited, spent, charged, deducted, withdrawn or transferred. Anything that isn\u{2019}t a payment is ignored. Choose Run Immediately, and turn off Notify When Run so nothing shows on your lock screen."),
            ("An alert didn\u{2019}t show up", "Check its automation is set to Run Immediately and that you\u{2019}re signed in. An alert that arrives while you\u{2019}re signed out is kept on your iPhone and logged once you sign in. If your bank only alerts in its app or on WhatsApp, turn on SMS alerts with your bank: iOS doesn\u{2019}t let apps read other apps\u{2019} notifications."),
            ("Receipts and screenshots", "Log a payment by hand and tap Photo to fill it in from a UPI screenshot or a bill, or Scan bill to use the camera. You can also copy a bank SMS and paste it in To review."),
            ("A payment looks wrong", "Open it to change the name, the amount or the category. Anything Veya Money wasn't sure about waits in To review, and Rules can sort payments like it for you next time."),
            ("Log faster", "Say \u{201C}Log an expense in Veya Money\u{201D} to Siri, or add a widget to your home or lock screen to log in one tap."),
            ("Privacy settings", "In Settings, Privacy: lock the app with Face ID, hide amounts (they show as \u{20B9} \u{2022}\u{2022}\u{2022}\u{2022}), or clear Wren's chat."),
            ("Your data", "Download any month as a CSV statement from its page in Past months. Delete your account from Profile; it can't be undone."),
        ])
    }
}
