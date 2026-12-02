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
                            .lineLimit(1)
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

    private var notificationsOn: Int {
        let s = store.settings
        return [s.notifyReview, s.notifyBills, s.notifyBudgets, s.notifyGoals, s.notifyIncome, s.notifyPlan,
                s.notifyGroups, s.notifyWeekly, s.notifyAI].filter { $0 }.count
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
                           value: s.faceID ? "Face ID on" : "Face ID off") {
                    store.push(.settingsPrivacy)
                }
                SettingDivider()
                SettingRow(symbol: "number", tint: Color(hex: 0xB9A1FF), title: "Numbers",
                           value: s.indianFormat ? "1,00,000" : "100,000") {
                    store.push(.settingsFormat)
                }
            }
        }
    }

    /// Auto-logging at a glance, on Ember's glow; opens its setup. It says "On" only once something has come
    /// through on this iPhone (the app can't see Shortcuts): until then, "Set up".
    private var autoLoggingHero: some View {
        let s = store.settings
        let seen = CaptureLog.shared.seen
        let state = AutoLogState(s, seen: seen)
        let working = AutoLogState.working(s, seen: seen).count
        let total = AutoLogState.Way.allCases.count
        let headline: String = switch state {
        case .live: "On"
        case .setUp: "Set up"
        case .paused: "Off"
        }
        let detail: String = switch state {
        case .live: "\(working) of \(total) working"
        case .setUp: "Nothing yet"
        case .paused: "Turn one on"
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
                HStack(spacing: 8) {
                    sourceChip("message", "SMS", .sms, s, seen)
                    sourceChip("photo", "Screens", .screenshot, s, seen)
                    sourceChip("envelope", "Email", .email, s, seen)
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
        .accessibilityLabel(state == .live ? "Auto-logging is on, \(working) of \(total) working. Set up"
                            : state == .setUp ? "Auto-logging: nothing has come through yet. Set up" : "Auto-logging is off. Set up")
    }

    /// A source on the pale part of the glow: dark ink once it has caught something, faint until then or when off.
    private func sourceChip(_ symbol: String, _ label: String, _ way: AutoLogState.Way, _ settings: AppSettings,
                            _ seen: Set<String>) -> some View {
        let on = way.isOn(settings) && way.delivered(seen)
        let state = !way.isOn(settings) ? "off" : on ? "working" : "not seen yet"
        return VStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 14, weight: .regular))
            Text(label).font(.ember(11.5, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(on ? Color.white : Ember.paleInk.opacity(0.55))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(on ? Ember.paleInk : Ember.paleInk.opacity(0.08)))
        .accessibilityLabel("\(label) \(state)")
    }
}

// MARK: - Auto-logging

/// How payments log themselves: a flow that runs a payment from alert to your log (Construct's
/// flow-canvas), the three sources on stretch switches with what each caught this month, the
/// Shortcuts automations to set up, and ways to try it.
struct AutoLoggingSettingsView: View {
    @Environment(AppStore.self) private var store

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
        Source(symbol: "photo", title: "Screenshots", how: "Share a UPI receipt", on: \.screenshotCapture,
               match: { $0 == "Screenshot" },
               trigger: .init(title: "Screenshot", sub: "UPI receipt shared", next: "Read it")),
        Source(symbol: "envelope", title: "Alert emails", how: "Via Mail rules", on: \.emailCapture,
               match: { $0.contains("Email") },
               trigger: .init(title: "Alert email", sub: "Card spend alert", next: "Read it")),
    ]

    private func caught(_ source: Source) -> Int {
        store.txns.filter { $0.monthsAgo == 0 && source.match($0.source) }.count
    }

    var body: some View {
        let s = store.settings
        let live = sources.filter { s[keyPath: $0.on] }
        // "Working" only once something has come through on this iPhone.
        let state = AutoLogState(s, seen: CaptureLog.shared.seen)
        let review = store.reviewTxns.count
        SettingsScroll(title: "Auto-logging") {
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
                    statTile("\(live.count) of \(sources.count)", "sources on")
                }
            }

            FormCard(title: "Sources") {
                ForEach(Array(sources.enumerated()), id: \.offset) { index, source in
                    sourceRow(source)
                    if index < sources.count - 1 { RowDivider() }
                }
            }

            shortcutsCard(s)

            if s.emailCapture {
                FormCard(title: "Alert emails") {
                    InfoRow(label: "Email automation", value: CaptureLog.shared.has(.email) ? "Working" : "Not seen yet",
                            valueColor: CaptureLog.shared.has(.email) ? Theme.green : Theme.subtle)
                    RowDivider()
                    NoteRow(text: "Shortcuts → Automation → New → Email. Pick your bank as the sender, choose Run Immediately and turn off Notify When Run. Add \u{201C}Log bank alert\u{201D} with the email, and turn on From an email.")
                        .padding(.top, 6)
                    NoteRow(text: "It only sees accounts in Apple\u{2019}s Mail app. For Gmail or Outlook, add the account to Mail (Settings → Apps → Mail → Mail Accounts), or forward your bank\u{2019}s alerts to your iCloud Mail.")
                        .padding(.bottom, 6)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                SectionLabel("Try it")
                tryTile("doc.on.clipboard", "Paste an alert", "A bank SMS or alert email you copied") { store.logClipboardAlert() }
            }
        }
    }

    // MARK: Pieces

    private func statTile(_ value: String, _ label: String, lit: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.ember(22, .semibold)).tracking(-0.4).monospacedDigit()
                .foregroundStyle(lit ? Ember.accent : .white)
                .contentTransition(.numericText())
            Text(label).font(.ember(12.5)).foregroundStyle(Ember.dim).lineLimit(1).minimumScaleFactor(0.8)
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
                    .font(.ember(13)).foregroundStyle(Ember.dim).lineLimit(1)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 8)
            StretchSwitch(isOn: $store.settings[dynamicMember: source.on], label: source.title, tone: Ember.toneColor)
        }
        .frame(minHeight: 70)
        .animation(.easeOut(duration: 0.2), value: on)
    }

    private func shortcutsCard(_ s: AppSettings) -> some View {
        // Lit once something has actually come through that way on this iPhone (the app can't see Shortcuts).
        let log = CaptureLog.shared
        let steps: [(symbol: String, label: String, done: Bool)] = [
            // Three broad words, in nearly every bank alert however it's worded; what isn't a payment is ignored.
            ("message", "SMS with \u{201C}Rs\u{201D}", s.smsCapture && log.has(.smsRs)),
            ("message", "SMS with \u{201C}INR\u{201D}", s.smsCapture && log.has(.smsINR)),
            ("message", "SMS with \u{201C}A/c\u{201D}", s.smsCapture && log.has(.smsAccount)),
            ("square.and.arrow.up", "Share sheet", s.screenshotCapture && log.has(.screenshot)),
        ]
        let set = steps.filter { $0.done }.count
        return FormCard(title: "Shortcuts") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .lastTextBaseline) {
                    Text("\(set) of \(steps.count) working").font(.ember(20, .semibold)).tracking(-0.3).foregroundStyle(.white)
                        .contentTransition(.numericText())
                    Spacer()
                    Button {
                        if let url = URL(string: "shortcuts://create-automation") { UIApplication.shared.open(url) }
                    } label: {
                        Text("Open Shortcuts")
                            .font(.ember(13.5, .semibold))
                            .foregroundStyle(Ember.paleInk)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(Capsule().fill(.white))
                    }
                    .buttonStyle(EmberPress(scale: 0.95))
                }
                // one pill per automation, lit when it's set
                HStack(spacing: 4) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        Capsule().fill(step.done ? Ember.good : .white.opacity(0.1)).frame(height: 5)
                            .animation(.easeOut(duration: 0.3).delay(Double(index) * 0.04), value: step.done)
                    }
                }
            }
            .padding(.vertical, 14)
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                RowDivider()
                HStack(spacing: 12) {
                    Image(systemName: step.symbol)
                        .font(.system(size: 13, weight: .light))
                        .foregroundStyle(.white.opacity(step.done ? 0.9 : 0.45))
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Ember.well))
                    Text(step.label).font(.ember(15.5)).foregroundStyle(.white.opacity(step.done ? 0.9 : 0.55))
                    Spacer(minLength: 8)
                    ZStack {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 19))
                            .foregroundStyle(Ember.good)
                            .scaleEffect(step.done ? 1 : 0.3)
                            .opacity(step.done ? 1 : 0)
                        Text("Not seen yet").font(.ember(13)).foregroundStyle(Ember.note)
                            .opacity(step.done ? 0 : 1)
                    }
                    .animation(.timingCurve(0.3, 1.6, 0.5, 1, duration: 0.38), value: step.done)
                }
                .frame(minHeight: 52)
                .accessibilityElement(children: .combine)
                .accessibilityValue(step.done ? "Working" : "Not seen yet")
            }
            RowDivider()
            NoteRow(text: "Shortcuts → Automation → New → Message. Set Message Contains to Rs, choose Run Immediately and turn off Notify When Run. Add \u{201C}Log bank alert\u{201D} with the Message. Then the same for INR, and for A/c. Each lights up here after its first SMS.")
                .padding(.top, 6)
            NoteRow(text: "Between them they catch nearly every bank alert, whether it says sent, paid, debited, charged or withdrawn. OTPs, offers and chats are ignored. If an alert still doesn\u{2019}t show up, add one more with a word from it, like \u{20B9}.")
            NoteRow(text: "Bank only alerts in its app or on WhatsApp? Turn on SMS alerts with your bank: iOS doesn\u{2019}t let apps read other apps\u{2019} notifications.")
                .padding(.bottom, 6)
        }
    }

    private func tryTile(_ symbol: String, _ title: String, _ note: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                SettingIcon(symbol: symbol, size: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.ember(15, .medium)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.85)
                    Text(note).font(.ember(12)).foregroundStyle(Ember.dim).lineLimit(1)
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
                .font(.ember(16.5)).lineLimit(1).minimumScaleFactor(0.85)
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
            .lineLimit(1)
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
                                .font(.ember(16.5)).lineLimit(1).minimumScaleFactor(0.85)
                            HStack(spacing: 6) {
                                Text("\(count) payment\(count == 1 ? "" : "s")").foregroundStyle(Ember.dim)
                                if key == .cash {
                                    Text("·").foregroundStyle(Ember.dim)
                                    Text("\(store.inr(store.cashInHand)) in hand").foregroundStyle(.white)
                                }
                            }
                            .font(.ember(13).monospacedDigit())
                            .lineLimit(1)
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
                NoteRow(text: "Learnt from your own alerts. Balances and card limits are as the latest alert gave them. Turn one off to leave it out, like a spouse\u{2019}s add-on card.")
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
                            Text("\u{201C}\(rule.match)\u{201D} → \(rule.category.label)").font(.ember(16.5))
                            Text((rule.groupID.flatMap { store.groups[$0]?.name }.map { (rule.autoConfirm ? "Split with " : "Suggest ") + $0 } ?? "Personal")
                                 + (rule.autoConfirm ? " · no review" : ""))
                                .font(.ember(13)).foregroundStyle(Ember.dim)
                                .lineLimit(1)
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
            }
            FormCard(title: "Groups & recaps") {
                ToggleRow(label: "Groups", subtitle: "Expenses and settlements", isOn: $store.settings.notifyGroups)
                RowDivider()
                ToggleRow(label: "Weekly recap", subtitle: "Sunday evening", isOn: $store.settings.notifyWeekly)
            }
        }
        .onChange(of: store.settings.notifyWeekly) { Notifications.shared.scheduleWeeklyRecap() }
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
                ToggleRow(label: AppLock.shared.method.name, subtitle: "When you open the app", isOn: Binding(
                    get: { store.settings.faceID },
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
                    store.ask("Clear review inbox?", "Payments waiting for review will be removed. Logged history is kept.", action: "Clear inbox") {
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
        ("Log screenshot", "From the share sheet", "photo"),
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
                        .lineLimit(1).minimumScaleFactor(0.6)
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
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.85)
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
                guard ids.allSatisfy({ $0.range(of: #"^[\w.\-]{2,256}@[a-zA-Z]{2,64}$"#, options: .regularExpression) != nil }) else {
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
                store.ask("Merge the two accounts?",
                          "\(needed.errorDescription ?? "") Merge it into this one? Its payments, plans and groups move here, and the other account is deleted. This can't be undone.",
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
        goalsPercent = target > 0 ? store.goals.reduce(0) { $0 + $1.saved } * 100 / target : 0
        groups = store.groupOrder.count
        net = store.totalOwedToMe - store.totalIOwe
        let month = store.txns.filter { $0.monthsAgo == 0 && $0.status == .logged }
        logged = month.count
        let auto = month.filter { t in (["SMS", "Screenshot", "Email"] + AccountKey.legacySources).contains { t.source.contains($0) } }.count
        autoPercent = month.isEmpty ? 0 : auto * 100 / month.count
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

struct TermsView: View {
    var body: some View {
        LegalScreen(title: "Terms of Service", updated: legalUpdated, sections: [
            ("Using Veya Money", "Veya Money helps you track spending, plan your money and split costs with people you choose. You are responsible for the accuracy of what you record, and for keeping your iPhone and your account secure."),
            ("Not a bank", "Veya Money is not a bank or a payment app. It never holds or moves your money. Settling up hands you over to your own UPI app, and Veya Money only records that the settlement happened."),
            ("Groups", "You are responsible for settling balances with the people you share groups with. Balances are worked out from what the group's members record."),
            ("Your content", "What you log belongs to you. You let Veya Money store and process it to provide the app's features, including sync between your devices, groups and Wren."),
            ("It reads, it can misread", "Alerts are read automatically and can be read wrong; anything Veya Money isn't sure about waits in To review for you. Wren's answers can be wrong too. Check before you rely on them."),
            ("Fair use", "Don't misuse the app, try to break it, or add anyone else's details without their permission."),
            ("Availability", "Veya Money is an iPhone app, for iOS 18 and later. Some features depend on iOS, on Shortcuts and on the alerts your bank sends."),
            ("Ending the agreement", "You can stop using Veya Money and delete your account at any time. We may suspend accounts that break these terms or use the app to harm other people."),
        ])
    }
}

struct PrivacyPolicyView: View {
    var body: some View {
        LegalScreen(title: "Privacy Policy", updated: legalUpdated, sections: [
            ("What we collect", "Your name, whether you sign in with Apple or Google (and the email address they share, if any), your UPI ID if you add it, the payments you log, your plans and goals, and the groups you share."),
            ("Your bank messages", "Auto-logging reads only the alerts you point at it: a bank SMS or alert email your Shortcuts automation hands over, a screenshot you share or an alert you paste. They are read on your iPhone, and the message text stays there. Only the payment it describes is kept (the amount, the name, the category and the day), with a fingerprint of the message so the same alert isn't logged twice."),
            ("No bank login", "Veya Money never asks for your net banking password, card details or UPI PIN, and it never moves money. Settling up opens your own UPI app."),
            ("Where it's kept", "What you log is saved to your account on Veya Money's servers, so it is there when you sign in on another iPhone. Receipt photos you add are kept with it."),
            ("Wren", "Questions your iPhone can answer, it answers on its own. For the rest, it sends the question with a short summary it puts together: this month's spending by category, your budgets, plan and goals, bills and EMIs due, and group balances. Never your messages or statements. Those answers are written by Claude, an AI model made by Anthropic, through our server."),
            ("Who can see it", "People in a group see the expenses in that group and your share of them. Nobody sees your personal payments."),
            ("Crash reports", "When the app crashes or a sync fails, Veya Money sends a report to Sentry, the service we use to find and fix bugs. It says what went wrong and where, with the app and iOS version, your iPhone model and your account's id number. Never your payments, amounts, names, messages or contacts."),
            ("Never sold", "We never sell your data, and we never share it with advertisers."),
            ("Your choices", "Turn any auto-logging source off, lock the app with Face ID, hide amounts, download any month as a CSV statement, or delete your account. Deleting it removes your personal data, sessions, devices and receipt photos. In groups your name, phone and UPI ID are wiped; the amounts stay, so everyone else's balances still add up."),
        ])
    }
}

struct DisclaimerView: View {
    var body: some View {
        LegalScreen(title: "Not financial advice", updated: legalUpdated, sections: [
            ("General information", "Money plans, budgets, insights, the investment split and Wren's answers are general information to help you see your own money. They are not financial, investment, tax or legal advice."),
            ("The investment split", "The Invest guide is worked out from your plan and your answers, by type of asset only. It isn't investment advice. Returns aren't guaranteed, and equity can fall in the short term. Check with a SEBI-registered adviser before big decisions."),
            ("Your numbers", "Figures come from the alerts you send and what you enter, and can be incomplete or misread. Check them against your bank before you act on them."),
            ("Your decisions", "What you do with your money is your decision. Veya Money is not a bank, an adviser or a party to any payment."),
        ])
    }
}

struct HelpView: View {
    var body: some View {
        LegalScreen(title: "Help", updated: legalUpdated, sections: [
            ("Bank SMS", "Tap Set up (Live, once it works) at the top of Home (or open Auto-logging in Settings) and follow the Shortcuts steps. A Shortcuts automation hands each bank SMS to Veya Money as it arrives, and the payment logs itself, even with the app closed. Make three Message automations, for messages containing Rs, INR and A/c: between them they catch alerts that say sent, paid, debited, credited, spent, charged, deducted, withdrawn or transferred. Anything that isn\u{2019}t a payment is ignored. Choose Run Immediately, and turn off Notify When Run so nothing shows on your lock screen."),
            ("An alert didn\u{2019}t show up", "Check its automation is set to Run Immediately and that you\u{2019}re signed in. An alert that arrives while you\u{2019}re signed out is kept on your iPhone and logged once you sign in. If your bank only alerts in its app or on WhatsApp, turn on SMS alerts with your bank: iOS doesn\u{2019}t let apps read other apps\u{2019} notifications."),
            ("Screenshots and alert emails", "Share a UPI payment screenshot to Veya Money from the share sheet. For alert emails, add an Email automation in Shortcuts with Log bank alert and From an email on. It only sees accounts in Apple\u{2019}s Mail app: add Gmail or Outlook to Mail, or forward your bank\u{2019}s alerts to iCloud Mail. You can also copy any alert and paste it in To review."),
            ("A payment looks wrong", "Open it to change the name, the amount or the category. Anything Veya Money wasn't sure about waits in To review, and Rules can sort payments like it for you next time."),
            ("Log faster", "Say \u{201C}Log an expense in Veya Money\u{201D} to Siri, or add a widget to your home or lock screen to log in one tap."),
            ("Privacy settings", "In Settings, Privacy: lock the app with Face ID, hide amounts (they show as \u{20B9} \u{2022}\u{2022}\u{2022}\u{2022}), or clear Wren's chat."),
            ("Your data", "Download any month as a CSV statement from its page in Past months. Delete your account from Profile; it can't be undone."),
        ])
    }
}
