import PhotosUI
import SwiftUI

/// Add or edit a Logger entry: money you spent or money that came in, built like Ledger's buy sheet in
/// Till's dark ink. The amount is the hero, typed on a keypad with a blinking caret; quick amounts sit
/// above the keys; a bill scan, a payment screenshot or a copied bank alert can fill it in; and you hold
/// the button to log it. Spending can be split across categories, shared with a group or left out of your
/// totals; income can repeat every month and part of it can go straight to a goal.
struct AddExpenseView: View {
    private enum Field: Hashable {
        case title, note, goal
        case part(String)
    }

    /// One slice while "Split into categories" is on.
    private struct PartRow: Identifiable, Hashable {
        var id: String
        var category: Category
        var amountText = ""
    }

    private static let excludeReasons = ["Reimbursed by work", "Not mine", "Investment", "Card bill"]

    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var startKind: TxnKind = .expense
    /// Set when editing an existing row.
    var txnID: String? = nil

    @State private var kind: TxnKind = .expense
    @State private var title = ""
    @State private var amountText = ""
    @State private var category: Category = .food
    @State private var incomeType: IncomeType = .salary
    @State private var method: PayMethod = .upi
    @State private var date = Date()
    @State private var note = ""
    @State private var receipt: Data?
    @State private var screenshotItem: PhotosPickerItem?
    @State private var showScanner = false
    @State private var reading = false
    @State private var showDatePicker = false
    @State private var loaded = false
    @State private var splitParts = false
    @State private var parts: [PartRow] = []
    @State private var excluded = false
    @State private var excludeReason = "Reimbursed by work"
    @State private var repeats = false
    @State private var withGroup = false
    @State private var groupID = ""
    @State private var toGoal = false
    @State private var goalID = ""
    @State private var goalText = ""
    @State private var fillMessage: String?
    /// A bank SMS pasted with Paste alert that couldn't be read: offered to send, if you choose to (P11).
    @State private var unreadPaste: String?
    /// The hold-to-log button: how far it has filled, and whether it went through.
    @State private var hold: CGFloat = 0
    @State private var done = false
    @State private var keyTick = 0
    @FocusState private var focus: Field?

    private var editing: Txn? { txnID.flatMap { store.txn($0) } }
    private var isIncome: Bool { kind == .income }
    private var isSpending: Bool { kind == .expense }
    private var amount: Int { rupees(amountText) }
    private var cleanTitle: String { title.trimmingCharacters(in: .whitespaces) }
    /// What gets saved as the title: what was typed, or the kind of income.
    private var finalTitle: String { cleanTitle.isEmpty && isIncome ? incomeType.label : cleanTitle }
    private var partsTotal: Int { parts.reduce(0) { $0 + rupees($1.amountText) } }
    private var when: (day: Int, monthsAgo: Int) { store.dayAndMonthsAgo(date) }

    private var duplicate: Txn? {
        guard txnID == nil else { return nil }
        return store.possibleDuplicate(title: finalTitle, amount: amount, day: when.day, monthsAgo: when.monthsAgo, ignoring: nil)
    }

    private var tile: RoundedRectangle { RoundedRectangle(cornerRadius: 20, style: .continuous) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if editing == nil || editing?.kind == .expense || editing?.kind == .income {
                    kindSwitch
                }
                if let duplicate {
                    duplicateBanner(duplicate)
                        .padding(.top, 14)
                }
                amountBlock
                    .padding(.top, 30)
                titleField
                    .padding(.top, 18)
                quickAmounts
                    .padding(.top, 16)
                keypad
                    .padding(.top, 10)
                quickFillRow
                    .padding(.top, 14)
                if let fillMessage {
                    Text(fillMessage)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Till.ink2)
                        .padding(.horizontal, 8)
                        .padding(.top, 10)
                        .transition(.opacity)
                }
                if let unreadPaste {
                    Button {
                        store.sheet = .reportSMS(SMSReportDraft(text: unreadPaste, problem: .missed))
                    } label: {
                        Text("Send us this SMS so Veya Money learns to read it")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Till.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .padding(.horizontal, 8)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(TillPress(scale: 0.97))
                    .transition(.opacity)
                }
                if isIncome {
                    section("Kind of money in") { incomeGrid }
                } else if kind == .expense || kind == .refund {
                    section(kind == .refund ? "Refunded from" : "Category") { categoryGrid }
                }
                section("When") { dateRow }
                section(isIncome ? "Received in" : "Paid with") { methodRow }
                if isSpending { section("Options") { spendingOptions } }
                if isIncome { section("Options") { incomeOptions } }
                section("Note & receipt") { noteCard }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 24)
            .animation(.snappy, value: kind)
            .animation(.snappy, value: splitParts)
            .animation(.snappy, value: withGroup)
            .animation(.snappy, value: excluded)
            .animation(.snappy, value: toGoal)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .tillScreen(txnID == nil ? (isIncome ? "Add money in" : "Log a payment") : "Edit")
        .sensoryFeedback(.impact(weight: .light, intensity: 0.6), trigger: keyTick)
        .sensoryFeedback(trigger: done) { _, new in new ? .success : nil }
        .fullScreenCover(isPresented: $showScanner) {
            ScanScreen(start: .bill) { scan in
                showScanner = false
                if let scan { useScan(scan) }
            }
        }
        .onChange(of: screenshotItem) { _, item in
            guard let item else { return }
            // From the moment it's picked: fetching one from iCloud can take longer than reading it.
            withAnimation(.snappy) {
                reading = true
                fillMessage = nil
                unreadPaste = nil
            }
            Task {
                if let data = await PhotoIntake.load(item) {
                    await readScreenshot(data)
                } else {
                    withAnimation(.snappy) { fillMessage = PhotoIntake.failed }
                }
                withAnimation(.snappy) { reading = false }
                screenshotItem = nil
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let editing {
                load(editing)
            } else {
                kind = startKind
                date = store.todayDate
                groupID = store.groupOrder.first ?? ""
                goalID = store.goals.first?.id ?? ""
                if startKind == .income { method = .bank }
            }
        }
    }

    // MARK: Loading a row to edit

    private func load(_ t: Txn) {
        kind = t.kind
        title = t.title
        amountText = String(t.total)
        category = t.category
        incomeType = t.incomeType ?? .other
        // An "Apple Pay" row from an older version was a card tap.
        method = PayMethod(rawValue: t.source) ?? (t.source == "Cash" ? .cash : AccountKey.legacySources.contains(t.source) ? .card : .upi)
        date = store.date(day: t.day, monthsAgo: t.monthsAgo)
        note = t.note
        receipt = t.receipt
        if !t.parts.isEmpty {
            splitParts = true
            parts = t.parts.map { PartRow(id: $0.id, category: $0.category, amountText: String($0.amount)) }
        }
        if t.notSpending {
            excluded = true
            excludeReason = t.excludeReason ?? AddExpenseView.excludeReasons[0]
        }
        repeats = t.recurringID != nil
        groupID = store.groupOrder.first ?? ""
        goalID = store.goals.first?.id ?? ""
    }

    // MARK: Spent or money in

    /// Ledger's segmented capsule: a light thumb slides under the one you pick.
    private var kindSwitch: some View {
        let options: [(TxnKind, String)] = [(.expense, "Spent"), (.income, "Money in")]
        let index = options.firstIndex { $0.0 == kind } ?? 0
        return GeometryReader { geo in
            let w = (geo.size.width - 6) / CGFloat(options.count)
            ZStack(alignment: .leading) {
                Capsule().fill(Till.tile)
                    .overlay(Capsule().strokeBorder(.white.opacity(0.07), lineWidth: 0.5))
                Capsule().fill(Till.ink)
                    .frame(width: w, height: 34)
                    .offset(x: 3 + CGFloat(index) * w)
                    .animation(.spring(response: 0.45, dampingFraction: 0.72), value: index)
                HStack(spacing: 0) {
                    ForEach(options.indices, id: \.self) { i in
                        let option = options[i]
                        Button {
                            guard kind != option.0 else { return }
                            withAnimation(.snappy) { kind = option.0 }
                            Blip.shared.play([.init(f: 660, d: 0.035, g: 0.03), .init(f: 990, d: 0.04, g: 0.022, at: 0.045)])
                        } label: {
                            Text(option.1)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(kind == option.0 ? Till.ground : Till.ink2)
                                .frame(width: w, height: 34)
                                .contentShape(Capsule())
                                .animation(.easeOut(duration: 0.2), value: kind)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(kind == option.0 ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 3)
            }
        }
        .frame(height: 40)
        .sensoryFeedback(.selection, trigger: kind)
    }

    // MARK: Duplicate warning

    private func duplicateBanner(_ other: Txn) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(Color(hex: 0xFFB547))
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text("Already logged?").font(.system(size: 15, weight: .semibold)).foregroundStyle(Till.ink)
                Text("\"\(other.title)\" is \(store.inr(other.total)) on \(store.dayLabel(other.day, monthsAgo: other.monthsAgo)), from \(other.source).")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Till.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open it") { store.push(.transaction(other.id)) }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Till.ink)
                    .underline()
                    .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(tile.fill(Color(hex: 0xFFB547).opacity(0.1)))
        .overlay(tile.strokeBorder(Color(hex: 0xFFB547).opacity(0.35), lineWidth: 0.75))
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: The amount

    /// "₹250" at 64 pt with a blinking caret, then what it is, when and how, in a quiet mono line.
    private var amountBlock: some View {
        let figure = amount > 0 ? store.inr(amount).replacingOccurrences(of: "₹", with: "").trimmingCharacters(in: .whitespaces) : "0"
        let what = isIncome ? incomeType.label : category.label
        return VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 4) {
                Text(isIncome ? "+₹" : "₹")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(isIncome && amount > 0 ? Till.good : Till.ink3)
                    .padding(.top, 6)
                Text(figure)
                    .font(.system(size: 64, weight: .semibold))
                    .tracking(-3.2)
                    .monospacedDigit()
                    .foregroundStyle(amount > 0 ? Till.ink : Till.ink3)
                    .contentTransition(.numericText(value: Double(amount)))
                    .animation(.snappy(duration: 0.22), value: amount)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if !done {
                    Caret(still: reduceMotion)
                        .padding(.top, 6)
                }
            }
            .frame(height: 70)
            HStack(spacing: 6) {
                Text(done ? (txnID == nil ? "Logged" : "Saved") : what)
                    .foregroundStyle(done ? Till.good : Till.ink)
                Text("· \(dayText) · \(method.label)")
                    .foregroundStyle(Till.ink3)
            }
            .font(.system(size: 14, weight: .medium, design: .monospaced))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Amount \(store.inr(amount)), \(what), \(dayText), \(method.label)")
    }

    private var dayText: String {
        let calendar = Calendar(identifier: .gregorian)
        if calendar.isDate(date, inSameDayAs: store.todayDate) { return "Today" }
        if let y = calendar.date(byAdding: .day, value: -1, to: store.todayDate), calendar.isDate(date, inSameDayAs: y) { return "Yesterday" }
        return store.dayLabel(when.day, monthsAgo: when.monthsAgo)
    }

    private var titleField: some View {
        TextField("", text: $title, prompt: Text(isIncome ? "From (e.g. Pixel Labs)" : "What was it for?").foregroundStyle(Till.ink3))
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Till.ink)
            .tint(Till.toneColor)
            .multilineTextAlignment(.center)
            .focused($focus, equals: .title)
            .submitLabel(.done)
            .padding(.horizontal, 18)
            .frame(height: 48)
            .background(Capsule().fill(Till.tile))
            .overlay(Capsule().strokeBorder(.white.opacity(focus == .title ? 0.22 : 0.07), lineWidth: focus == .title ? 1 : 0.5))
    }

    /// ₹100 · ₹250 · ₹500 · ₹1,000: tile capsules, the one that matches in ink.
    private var quickAmounts: some View {
        HStack(spacing: 8) {
            ForEach([100, 250, 500, 1000], id: \.self) { value in
                let on = amount == value
                Button {
                    amountText = String(value)
                    focus = nil
                    keyTick += 1
                    Blip.shared.play([.init(f: 1400, d: 0.014, g: 0.025, noise: true)])
                } label: {
                    Text(store.inr(value))
                        .font(.system(size: 14, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(on ? Till.ground : Till.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(Capsule().fill(on ? Till.ink : Till.tile))
                        .overlay(Capsule().strokeBorder(.white.opacity(on ? 0 : 0.07), lineWidth: 0.5))
                        .animation(.easeOut(duration: 0.2), value: on)
                }
                .buttonStyle(TillPress(scale: 0.94))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    /// A 3 × 4 keypad: 56 pt keys, 26 pt digits, 00 and a delete glyph.
    private var keypad: some View {
        let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "00", "0", "del"]
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 3), spacing: 0) {
            ForEach(keys, id: \.self) { key in
                Button {
                    press(key)
                } label: {
                    Group {
                        if key == "del" {
                            Image(systemName: "delete.left")
                                .font(.system(size: 22, weight: .light))
                        } else {
                            Text(key)
                                .font(.system(size: 26, weight: .medium))
                                .monospacedDigit()
                        }
                    }
                    .foregroundStyle(Till.ink)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(KeyStyle())
                .accessibilityLabel(key == "del" ? "Delete" : key)
            }
        }
    }

    private func press(_ key: String) {
        focus = nil
        var s = amountText
        if key == "del" {
            s = String(s.dropLast())
        } else {
            let next = s == "0" ? key : s + key
            let digits = next.drop { $0 == "0" }
            guard digits.count <= 7 else { return }
            s = digits.isEmpty ? "" : String(digits)
        }
        guard s != amountText || key == "del" else { return }
        amountText = s
        keyTick += 1
        Blip.shared.play([.init(f: 1700, d: 0.012, g: 0.026, noise: true)])
    }

    // MARK: Fill it in for me

    private var quickFillRow: some View {
        HStack(spacing: 8) {
            Button { showScanner = true } label: { FillPill(title: "Scan bill", symbol: "doc.viewfinder") }
                .buttonStyle(TillPress(scale: 0.95))
            PhotosPicker(selection: $screenshotItem, matching: .images) {
                FillPill(title: reading ? "Reading\u{2026}" : "Photo", symbol: "photo", busy: reading)
            }
            .buttonStyle(TillPress(scale: 0.95))
            Button { pasteAlert() } label: { FillPill(title: "Paste alert", symbol: "doc.on.clipboard") }
                .buttonStyle(TillPress(scale: 0.95))
        }
        .disabled(reading)
    }

    /// Fills in what the scanner read, without overwriting anything you typed. The page is attached.
    private func useScan(_ scan: ScanResult) {
        let found = scan.found
        withAnimation(.snappy) {
            receipt = scan.data
            if let value = found.amount, amountText.isEmpty {
                amountText = String(value)
                if !isIncome, let guess = found.category { category = guess }
            }
            if let name = found.title, cleanTitle.isEmpty { title = name }
            fillMessage = found.amount == nil ? "Couldn't find a total on that bill. The photo is attached." : "Filled in from the bill. Check it looks right."
        }
    }

    private func readScreenshot(_ data: Data) async {
        withAnimation(.snappy) { reading = true }
        let lines = await ScreenshotReader.lines(from: data)
        // Not a payment app's screenshot: read it as a photo of a bill instead. A payment app's screen that
        // didn't read (failed, pending, a history list) isn't a bill.
        if AlertParser.parseScreenshot(lines) == nil, !Ledger.isPaymentAppScreen(lines), let image = UIImage(data: data) {
            let found = await ReceiptReader.read(data)
            withAnimation(.snappy) { reading = false }
            guard found.amount != nil else {
                withAnimation(.snappy) { fillMessage = "Couldn't find a payment or a bill total in that photo." }
                return
            }
            useScan(ScanResult(image: image, data: data, found: found))
            return
        }
        withAnimation(.snappy) {
            reading = false
            guard let alert = AlertParser.parseScreenshot(lines) else {
                fillMessage = Ledger.screenshotProblem(lines) ?? "Couldn't find a payment in that screenshot."
                return
            }
            apply(alert)
            receipt = data
            fillMessage = "Filled in from your \(alert.app ?? "payment") screenshot."
        }
    }

    private func pasteAlert() {
        // Several alerts copied at once (payments from before the app): all of them are logged.
        if let text = UIPasteboard.general.string, AppStore.splitAlerts(text).count > 1 {
            let result = store.logPastedAlerts(text)
            withAnimation(.snappy) {
                fillMessage = result.added == 0 ? "No new payments in what you copied."
                    : "\(result.added) payment\(result.added == 1 ? "" : "s") from what you copied added to your Logger."
            }
            return
        }
        guard let text = UIPasteboard.general.string, let alert = AlertParser.parse(text, ownUPI: store.settings.upi, ownDigits: store.accountDigits) else {
            let copied = UIPasteboard.general.string ?? ""
            // Something from a bank (it names one, or an account) that couldn't be read: it can be sent, if you choose.
            let fromBank = AlertParser.unreadBank(copied, sender: nil) != nil
            withAnimation(.snappy) {
                fillMessage = fromBank ? "Couldn\u{2019}t find a payment in what you copied." : "Copy a bank SMS first, then tap Paste alert."
                unreadPaste = fromBank ? copied : nil
            }
            return
        }
        withAnimation(.snappy) {
            unreadPaste = nil
            apply(alert)
            fillMessage = "Filled in from the alert you copied."
        }
    }

    private func apply(_ alert: ParsedAlert) {
        amountText = String(alert.amount)
        title = alert.name
        if alert.direction == .credit {
            kind = alert.isRefund ? .refund : .income
            incomeType = alert.isSalary ? .salary : alert.isInterest ? .interest : alert.isCashback ? .cashback : .other
            method = .bank
        } else {
            kind = .expense
            if let guess = store.ruleFor(alert.name, counterparty: alert.counterparty)?.category
                ?? store.categoryFromHistory(alert.name, amount: alert.amount) ?? MerchantNames.category(for: alert.name) { category = guess }
            method = .upi
        }
    }

    // MARK: Pickers

    private var categoryGrid: some View {
        IconPickerGrid(options: Category.allCases, selected: category, symbol: { $0.symbol }, label: { $0.label }) { category = $0 }
            .padding(.vertical, 16)
            .padding(.horizontal, 8)
            .background(tile.fill(Till.tile))
            .overlay(tile.strokeBorder(.white.opacity(0.07), lineWidth: 0.5))
    }

    private var incomeGrid: some View {
        IconPickerGrid(options: IncomeType.allCases, selected: incomeType, symbol: { $0.symbol }, label: { $0.label }) { incomeType = $0 }
            .padding(.vertical, 16)
            .padding(.horizontal, 8)
            .background(tile.fill(Till.tile))
            .overlay(tile.strokeBorder(.white.opacity(0.07), lineWidth: 0.5))
    }

    /// Anything from six months ago up to today.
    private var dateRange: ClosedRange<Date> {
        let today = store.todayDate
        let earliest = Calendar(identifier: .gregorian).date(byAdding: .month, value: -6, to: today) ?? today
        return earliest...today
    }

    private var dateRow: some View {
        let calendar = Calendar(identifier: .gregorian)
        let today = store.todayDate
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let isToday = calendar.isDate(date, inSameDayAs: today)
        let isYesterday = calendar.isDate(date, inSameDayAs: yesterday)
        let picked = !isToday && !isYesterday
        return HStack(spacing: 8) {
            chip("Today", selected: isToday) { date = today }
            chip("Yesterday", selected: isYesterday) { date = yesterday }
            chip(picked ? store.dayLabel(when.day, monthsAgo: when.monthsAgo) : "Pick date", symbol: "calendar", selected: picked) {
                showDatePicker = true
            }
        }
        .sheet(isPresented: $showDatePicker) {
            DatePickerSheet(date: $date, range: dateRange)
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
        }
    }

    /// A capsule: tile, or ink when it's the one.
    private func chip(_ label: String, symbol: String? = nil, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
            Blip.shared.play([.init(f: 520, d: 0.03, g: 0.03)])
        } label: {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 13, weight: .regular)) }
                Text(label).lineLimit(1)
            }
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(selected ? Till.ground : Till.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(Capsule().fill(selected ? Till.ink : Till.tile))
            .overlay(Capsule().strokeBorder(.white.opacity(selected ? 0 : 0.07), lineWidth: 0.5))
        }
        .buttonStyle(TillPress(scale: 0.95))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var methodRow: some View {
        HStack(spacing: 8) {
            ForEach(PayMethod.allCases, id: \.self) { option in
                let selected = method == option
                Button {
                    withAnimation(.snappy) { method = option }
                    Blip.shared.play([.init(f: 520, d: 0.03, g: 0.03)])
                } label: {
                    VStack(spacing: 7) {
                        Image(systemName: LineIcon.line(option.symbol)).font(.system(size: 18, weight: .light))
                        Text(option.label).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(selected ? Till.ground : Till.ink)
                    .frame(maxWidth: .infinity, minHeight: 66)
                    .background(tile.fill(selected ? Till.ink : Till.tile))
                    .overlay(tile.strokeBorder(.white.opacity(selected ? 0 : 0.07), lineWidth: 0.5))
                }
                .buttonStyle(TillPress(scale: 0.95))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: method)
    }

    // MARK: Options for spending

    private var spendingOptions: some View {
        VStack(spacing: 0) {
            ToggleRow(label: "Split into categories", subtitle: "One payment, several kinds of spending",
                      isOn: Binding(get: { splitParts }, set: { on in
                          withAnimation(.snappy) {
                              splitParts = on
                              if on {
                                  withGroup = false
                                  if parts.isEmpty {
                                      parts = [PartRow(id: UUID().uuidString, category: category, amountText: amount > 0 ? String(amount) : ""),
                                               PartRow(id: UUID().uuidString, category: category == .shopping ? .groceries : .shopping)]
                                  }
                              }
                          }
                      }))
            if splitParts { partsEditor.padding(.bottom, 12) }
            TillRowDivider().padding(.leading, -48)
            if txnID == nil {
                ToggleRow(label: "Split with a group", subtitle: "Equal split, you paid",
                          isOn: Binding(get: { withGroup }, set: { on in
                              withAnimation(.snappy) {
                                  withGroup = on
                                  if on { splitParts = false; excluded = false }
                              }
                          }))
                if withGroup { groupPicker.padding(.bottom, 12) }
                TillRowDivider().padding(.leading, -48)
            }
            ToggleRow(label: "Don't count as spending", subtitle: "Work will pay it back, it wasn't yours, or it's an investment",
                      isOn: Binding(get: { excluded }, set: { on in withAnimation(.snappy) { excluded = on; if on { withGroup = false } } }))
            if excluded {
                ChipPicker(options: AddExpenseView.excludeReasons.map { ($0, $0) }, selection: $excludeReason)
                    .padding(.bottom, 12)
            }
            TillRowDivider().padding(.leading, -48)
            ToggleRow(label: "Repeat every month", subtitle: "Logged automatically on the \(ordinalDay(when.day))", isOn: $repeats)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .background(tile.fill(Till.tile))
        .overlay(tile.strokeBorder(.white.opacity(0.07), lineWidth: 0.5))
    }

    private var partsEditor: some View {
        VStack(spacing: 8) {
            ForEach($parts) { $part in
                HStack(spacing: 8) {
                    Menu {
                        ForEach(Category.allCases) { option in
                            Button(option.label) { part.category = option }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            LineIcon(symbol: part.category.symbol, size: 32, selected: false)
                            Text(part.category.label).font(.system(size: 14, weight: .semibold)).foregroundStyle(Till.ink)
                            Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Till.ink3)
                        }
                    }
                    Spacer(minLength: 6)
                    HStack(spacing: 2) {
                        Text("₹").font(.system(size: 14, weight: .semibold)).foregroundStyle(Till.ink3)
                        TextField("0", text: $part.amountText)
                            .keyboardType(.numberPad)
                            .focused($focus, equals: .part(part.id))
                            .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(Till.ink)
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.horizontal, 12)
                    .frame(width: 108, height: 38)
                    .background(Capsule().fill(.white.opacity(0.06)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.1), lineWidth: 0.5))
                    Button {
                        withAnimation(.snappy) { parts.removeAll { $0.id == part.id } }
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Till.ink3)
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .disabled(parts.count <= 2)
                    .accessibilityLabel("Remove")
                }
            }
            HStack {
                Button {
                    withAnimation(.snappy) { parts.append(PartRow(id: UUID().uuidString, category: .other)) }
                } label: {
                    Label("Add a category", systemImage: "plus")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Till.ink)
                }
                .buttonStyle(.plain)
                Spacer()
                let left = amount - partsTotal
                Text(left == 0 ? "Adds up" : left > 0 ? "\(store.inr(left)) left" : "\(store.inr(-left)) too much")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(left == 0 ? Till.good : Till.bad)
            }
            .padding(.top, 4)
        }
    }

    private var groupPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            if store.orderedGroups.isEmpty {
                NoteRow(text: "You don't have any groups yet. Create one in the Groups tab.")
            } else {
                ChipPicker(options: store.orderedGroups.map { ($0.id, $0.name) }, selection: $groupID)
                if let group = store.groups[groupID] {
                    let share = store.splitEqually(amount, among: group.members)["me"] ?? 0
                    Text("Split equally between \(group.members.count) people · your share \(store.inr(share))")
                        .font(.system(size: 12.5, weight: .medium)).foregroundStyle(Till.ink2)
                }
            }
        }
    }

    // MARK: Options for money in

    private var incomeOptions: some View {
        VStack(spacing: 0) {
            ToggleRow(label: "Repeat every month", subtitle: "Logged automatically on the \(ordinalDay(when.day)), like a salary", isOn: $repeats)
            if txnID == nil, !store.goals.isEmpty {
                TillRowDivider().padding(.leading, -48)
                ToggleRow(label: "Put some toward a goal", subtitle: "Adds it to the goal's savings", isOn: $toGoal.animation(.snappy))
                if toGoal { goalEditor.padding(.bottom, 12) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .background(tile.fill(Till.tile))
        .overlay(tile.strokeBorder(.white.opacity(0.07), lineWidth: 0.5))
    }

    private var goalEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            ChipPicker(options: store.goals.map { ($0.id, $0.name) }, selection: $goalID)
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    Text("₹").font(.system(size: 14, weight: .semibold)).foregroundStyle(Till.ink3)
                    TextField("0", text: $goalText)
                        .keyboardType(.numberPad)
                        .focused($focus, equals: .goal)
                        .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(Till.ink)
                }
                .padding(.horizontal, 12)
                .frame(width: 120, height: 38)
                .background(Capsule().fill(.white.opacity(0.06)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.1), lineWidth: 0.5))
                ForEach([10, 20, 30], id: \.self) { percent in
                    chip("\(percent)%", selected: amount > 0 && rupees(goalText) == amount * percent / 100) {
                        goalText = String(amount * percent / 100)
                    }
                }
            }
        }
    }

    // MARK: Note & receipt

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("", text: $note, prompt: Text("Add a note").foregroundStyle(Till.ink3), axis: .vertical)
                .font(.system(size: 15))
                .foregroundStyle(Till.ink)
                .tint(Till.toneColor)
                .lineLimit(1...4)
                .focused($focus, equals: .note)
            if let receipt, let image = UIImage(data: receipt) {
                HStack(spacing: 12) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
                    Text("Receipt attached").font(.system(size: 14, weight: .semibold)).foregroundStyle(Till.ink)
                    Spacer()
                    Button("Remove") { withAnimation(.snappy) { self.receipt = nil } }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Till.bad)
                        .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(tile.fill(Till.tile))
        .overlay(tile.strokeBorder(.white.opacity(0.07), lineWidth: 0.5))
    }

    // MARK: Hold to log

    private var missing: String? {
        if amount == 0 { return "Add an amount" }
        if finalTitle.isEmpty { return "Add what it was for" }
        if isSpending && splitParts && partsTotal != amount { return "Categories don't add up" }
        if isSpending && withGroup && store.groups[groupID] == nil { return "Pick a group" }
        if isIncome && toGoal && rupees(goalText) > amount { return "Goal amount is too big" }
        return nil
    }

    /// Ledger's pay row, then the hold-to-log capsule: it fills left to right over 0.9 s while you hold,
    /// and turns green with a tick when it goes through.
    private var bottomBar: some View {
        let ready = missing == nil
        let verb = txnID == nil ? (isIncome ? "add" : "log") : "save"
        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: LineIcon.line(method.symbol))
                    .font(.system(size: 15, weight: .light))
                    .foregroundStyle(Till.ink)
                    .frame(width: 30, height: 20)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(.white.opacity(0.08)))
                Text(method == .bank ? (isIncome ? "By bank transfer" : "Paid by bank transfer") : isIncome ? "Into \(method.label)" : "Paid with \(method.label)")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Till.ink)
                Spacer(minLength: 8)
                Text(missing ?? (isIncome ? "Money in" : excluded ? "Not counted" : "Counts as spending"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ready ? Till.ink2 : Till.bad)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(height: 36)

            ZStack {
                Capsule().fill(Till.ink)
                Capsule()
                    .fill(done ? Till.good : Till.toneColor)
                    .scaleEffect(x: done ? 1 : max(0.001, hold), y: 1, anchor: .leading)
                HStack(spacing: 8) {
                    if done {
                        Image(systemName: "checkmark").font(.system(size: 17, weight: .bold))
                        Text("Done")
                    } else {
                        Text("Hold to \(verb) \(store.inr(amount))")
                            .monospacedDigit()
                    }
                }
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(done || hold > 0.5 ? Color.white : Till.ground)
                .animation(.easeOut(duration: 0.15), value: hold > 0.5)
            }
            .frame(height: 58)
            .clipShape(Capsule())
            .scaleEffect(hold > 0 && !done ? 0.98 : 1)
            .animation(Till.spring, value: hold > 0)
            .opacity(ready || done ? 1 : 0.35)
            .contentShape(Capsule())
            .onLongPressGesture(minimumDuration: 0.9, maximumDistance: 40) {
                finish()
            } onPressingChanged: { pressing in
                guard ready, !done else { return }
                if pressing {
                    Blip.shared.play([.init(f: 300, d: 0.03, g: 0.03)])
                    withAnimation(.linear(duration: 0.9)) { hold = 1 }
                } else {
                    withAnimation(.easeOut(duration: 0.25)) { hold = 0 }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ready ? "Hold to \(verb) \(store.inr(amount))" : missing ?? "")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { finish() }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(
            Till.ground
                .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.07)).frame(height: 0.5) }
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private func finish() {
        guard missing == nil, !done else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            hold = 1
            done = true
        }
        Blip.shared.play([.init(f: 784, d: 0.05, g: 0.04), .init(f: 1175, d: 0.06, g: 0.035, at: 0.07)])
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(650))
            save()
        }
    }

    private func save() {
        guard missing == nil else { return }
        let day = when
        if isSpending, withGroup, txnID == nil, let group = store.groups[groupID] {
            store.addGroupExpense(groupID: group.id, title: finalTitle, amount: amount, paidBy: "me",
                                  splits: store.splitEqually(amount, among: group.members), category: category,
                                  source: method.rawValue, day: day.day, monthsAgo: day.monthsAgo,
                                  note: note, method: method.rawValue, receipt: receipt)
            store.showToast("Added to \(group.name) and Home")
            store.pop()
            return
        }
        var entry = ManualEntry()
        entry.kind = kind
        entry.title = finalTitle
        entry.amount = amount
        entry.category = category
        entry.incomeType = incomeType
        entry.method = method.rawValue
        entry.day = day.day
        entry.monthsAgo = day.monthsAgo
        entry.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.receipt = receipt
        entry.parts = isSpending && splitParts
            ? parts.filter { rupees($0.amountText) > 0 }.map { TxnPart(id: $0.id, category: $0.category, amount: rupees($0.amountText)) }
            : []
        entry.excludeReason = isSpending && excluded ? excludeReason : nil
        entry.repeats = repeats
        if isIncome, toGoal, !goalID.isEmpty {
            entry.goalID = goalID
            entry.goalAmount = rupees(goalText)
        }
        store.saveManual(entry, editing: txnID)
        store.pop()
    }

    // MARK: Helpers

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Till.ink2)
                .padding(.leading, 8)
            content()
        }
        .padding(.top, 28)
    }

    private func ordinalDay(_ day: Int) -> String {
        let suffix: String
        switch day % 100 {
        case 11, 12, 13: suffix = "th"
        default:
            switch day % 10 {
            case 1: suffix = "st"
            case 2: suffix = "nd"
            case 3: suffix = "rd"
            default: suffix = "th"
            }
        }
        return "\(day)\(suffix)"
    }
}

/// The amount's caret: 2.5 pt in Till's tone, blinking once a second.
private struct Caret: View {
    var still = false

    private struct Blink {
        var on = 1.0
    }

    var body: some View {
        let bar = RoundedRectangle(cornerRadius: 2).fill(Till.toneColor).frame(width: 2.5, height: 52)
        if still {
            bar
        } else {
            bar.keyframeAnimator(initialValue: Blink(), repeating: true) { content, b in
                content.opacity(b.on)
            } keyframes: { _ in
                KeyframeTrack(\.on) {
                    MoveKeyframe(1)
                    LinearKeyframe(1, duration: 0.5)
                    MoveKeyframe(0)
                    LinearKeyframe(0, duration: 0.5)
                }
            }
        }
    }
}

/// A key: lights a tile behind it and dips while pressed.
private struct KeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(configuration.isPressed ? Till.tile : .clear))
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.08) : Till.spring, value: configuration.isPressed)
    }
}

/// A round icon in Ledger's line style: a thin outline glyph on a glass circle; chosen, ink on white.
struct LineIcon: View {
    let symbol: String
    var size: CGFloat = 52
    var selected = false

    /// The outline version of a filled SF Symbol ("cart.fill" → "cart").
    static func line(_ symbol: String) -> String {
        symbol.hasSuffix(".fill") ? String(symbol.dropLast(5)) : symbol.replacingOccurrences(of: ".fill.", with: ".")
    }

    /// Light only inside a picked (white) tile or pill: then the icon turns dark so it never vanishes.
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let onWhite = scheme == .light
        Image(systemName: Self.line(symbol))
            .font(.system(size: size * 0.36, weight: onWhite ? .regular : .light))
            .foregroundStyle(selected != onWhite ? Till.ground : Till.ink)
            .frame(width: size, height: size)
            .background(Circle().fill(selected ? (onWhite ? Till.ground : Till.ink) : (onWhite ? Color.black.opacity(0.07) : Color.white.opacity(0.07))))
            .overlay(Circle().strokeBorder(onWhite ? Color.black.opacity(selected ? 0 : 0.08) : Color.white.opacity(selected ? 0 : 0.1), lineWidth: 0.5))
            .scaleEffect(selected ? 1.04 : 1)
            .animation(Till.spring, value: selected)
            .accessibilityHidden(true)
    }
}

/// A tile capsule for the fill-in buttons, with a line icon.
private struct FillPill: View {
    let title: String
    let symbol: String
    var busy = false

    var body: some View {
        HStack(spacing: 6) {
            if busy {
                ProgressView().controlSize(.small).tint(Till.ink)
            } else {
                Image(systemName: symbol).font(.system(size: 14, weight: .light))
            }
            Text(title).font(.system(size: 13.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(Till.ink)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(Capsule().fill(Till.tile))
        .overlay(Capsule().strokeBorder(.white.opacity(0.07), lineWidth: 0.5))
    }
}

/// The income version of `CategoryIcon`.
struct IncomeIcon: View {
    let type: IncomeType
    var size: CGFloat = 44
    var selected = false
    @Environment(\.till) private var till

    var body: some View {
        if till {
            LineIcon(symbol: type.symbol, size: size, selected: selected)
        } else {
            sticker
        }
    }

    private var sticker: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
        return Image(systemName: type.symbol)
            .font(.system(size: size * 0.38, weight: .semibold))
            .foregroundStyle(Theme.ink)
            .frame(width: size, height: size)
            .background(shape.fill(selected ? type.color : type.color.opacity(0.35)))
            .overlay(shape.strokeBorder(Theme.outlineColor, lineWidth: selected ? 2 : 1.25))
            .scaleEffect(selected ? 1.05 : 1)
            .accessibilityHidden(true)
    }
}
