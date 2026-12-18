import SwiftUI

/// Wren: one request carried out in front of you, not a chat list. Hold the drop or the
/// pill and say what you need (or type it); it works through your data step by step, types the answer
/// out, and the answer settles into a card you can keep (the tray) or act on. On the app's black. See
/// WrenKit.swift for the drop and the request's timing.
struct VeyaMoneyAIView: View {
    /// Opened from an insight: it asks about that straight away.
    var topic: WrenTopic? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var model = WrenModel()
    /// The topic's question has gone (coming back to this screen doesn't ask it again).
    @State private var asked = false
    @State private var visible = false
    @State private var pressing = false
    /// True while a finger is on the drop or the pill; SwiftUI resets it when the system takes the touch
    /// away (a call, Control Centre, a swipe), which `onEnded` never hears about.
    @GestureState private var touching = false
    @State private var lastPoint: CGPoint?
    @State private var typing = false
    @State private var draft = ""
    @FocusState private var fieldFocused: Bool
    @State private var trayOpen = false
    @State private var cardFrame: CGRect = .zero
    @State private var trayFrame: CGRect = .zero
    /// Where Keep sends the card: from its centre to the tray's, fixed when Keep is tapped.
    @State private var fly: CGSize = .zero

    /// The Ready screen's three ways in: a label and the question it asks.
    private let ideas: [(label: String, question: String)] = [
        ("Safe to spend today", "How much can I spend today?"),
        ("What's due this week", "What's due this week?"),
        ("Am I over budget?", "Am I over budget?"),
    ]

    var body: some View {
        GeometryReader { geo in
            let top = max(50, geo.safeAreaInsets.top - 4)
            let bottom: CGFloat = typing ? 10 : (geo.safeAreaInsets.bottom > 0 ? 28 : 16)
            let dropTop = top + 28
            ZStack(alignment: .top) {
                stage(dropCenter: dropTop + 152, height: geo.size.height)
                // Typing, the keyboard takes half the screen: the drop draws in and the flow moves up under it.
                orb(width: geo.size.width)
                    .scaleEffect(typing ? Self.smallDrop : 1, anchor: .top)
                    .padding(.top, dropTop)
                    .allowsHitTesting(!typing)
                flow
                    .padding(.top, dropTop + 306 * (typing ? Self.smallDrop : 1))
                    .padding(.bottom, bottom + 68 + 8)
                topRow
                    .padding(.top, top)
                bar
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, bottom)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(Wren.spring(0.4), value: typing)
        }
        .ignoresSafeArea(.container)
        .environment(\.colorScheme, .dark)
        .toolbar(.hidden, for: .navigationBar)
        .drawer(isPresented: $trayOpen) {
            WrenTray { question in
                model.topic = nil
                model.ask(question, replay: false)
            }
        }
        .onAppear {
            model.answerer = { [store, weak model = model] question in await store.askAI(question, about: model?.topic) }
            model.onKeep = { [store] reply in store.aiKept.append(reply) }
            model.reduced = reduced
            visible = true
            model.resume()
            if let topic, !asked {
                asked = true
                model.topic = topic
                model.ask(topic.question, replay: false)
            }
        }
        .onDisappear {
            visible = false
            model.pause()
        }
        .onChange(of: reduced) { _, on in model.reduced = on }
        // a cancelled touch ends the hold too, so it never sticks on "Release to send"
        .onChange(of: touching) { _, now in if !now { letGo() } }
        // the pill sits by the home indicator: a press there shouldn't turn into the swipe home
        .defersSystemGestures(on: .bottom)
        .sensoryFeedback(trigger: model.stepDone) { old, new in new > old ? .impact(flexibility: .soft, intensity: 0.7) : nil }
        .sensoryFeedback(trigger: model.phase) { _, new in new == .done ? .success : nil }
        .sensoryFeedback(trigger: model.held) { _, new in new ? .impact(weight: .light) : nil }
    }

    /// The drop's size while you type.
    private static let smallDrop: CGFloat = 0.4

    // MARK: Stage

    /// The app's black, with a faint lift behind the drop so the black glass still reads.
    private func stage(dropCenter: CGFloat, height: CGFloat) -> some View {
        RadialGradient(stops: [.init(color: Color(hex: 0x1B1C21), location: 0),
                               .init(color: Till.lift, location: 0.4),
                               .init(color: Till.ground, location: 1)],
                       center: UnitPoint(x: 0.5, y: dropCenter / max(1, height)), startRadius: 0, endRadius: 330)
            .background(Till.ground)
            .ignoresSafeArea()
    }

    /// The drop. Hold it and you are talking into it: move while you hold and it gets louder; let go and it sends.
    private func orb(width: CGFloat) -> some View {
        TimelineView(.animation(paused: !visible)) { timeline in
            // The time has to be captured by the canvas: a canvas whose closure captures only the model
            // looks unchanged to SwiftUI and is redrawn only when something else changes, so the drop
            // moved in jumps. With `now` in it, it is drawn every frame.
            let now = timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                model.frame(now)
                model.drop.draw(&ctx, width: size.width)
            }
        }
        .frame(width: width, height: WrenDrop.height)
        .contentShape(Rectangle())
        .gesture(talk)
        .accessibilityElement()
        .accessibilityLabel("Hold to talk to Wren")
        .accessibilityAddTraits(.isButton)
    }

    /// Hold to talk, on the drop and on the pill.
    private var talk: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($touching) { _, touching, _ in touching = true }
            .onChanged { value in
                if !pressing {
                    pressing = true
                    lastPoint = value.location
                    model.holdStart()
                } else if let last = lastPoint {
                    model.move(hypot(value.location.x - last.x, value.location.y - last.y))
                    lastPoint = value.location
                }
            }
            .onEnded { _ in letGo() }
    }

    private func letGo() {
        guard pressing else { return }
        pressing = false
        lastPoint = nil
        model.holdEnd()
    }

    // MARK: Top

    private var topRow: some View {
        HStack(spacing: 0) {
            Button {
                store.pop()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Wren.ink)
                    .frame(width: 44, height: 44)
                    .background(TillGlass(shape: Circle()))
            }
            .buttonStyle(WrenPress(scale: 0.9))
            .accessibilityLabel("Back")

            Spacer(minLength: 8)
            statusCapsule
            Spacer(minLength: 8)

            Button {
                model.newChat()
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 17, weight: .semibold))
                    .offset(y: -1)
                    .foregroundStyle(Wren.ink)
                    .frame(width: 44, height: 44)
                    .background(TillGlass(shape: Circle()))
            }
            .buttonStyle(WrenPress(scale: 0.9))
            .accessibilityLabel("New chat")
        }
        .padding(.horizontal, 16)
    }

    /// An LED and what it is doing; the words swap with a spring from 7 pt below.
    private var statusCapsule: some View {
        HStack(spacing: 8) {
            WrenLED(phase: model.phase)
            ZStack {
                Text(model.status)
                    .id(model.status)
                    .transition(.asymmetric(insertion: .wrenRise(y: 7, blur: 3), removal: .opacity.animation(.linear(duration: 0.08))))
            }
            .font(Wren.font(14, .semibold))
            .tracking(-0.07)
            .monospacedDigit()
            .foregroundStyle(Wren.ink)
            .lineLimit(1)
        }
        .padding(.leading, 12)
        .padding(.trailing, 15)
        .frame(height: 36)
        .background(TillGlass(shape: Capsule()))
        .animation(Wren.spring(0.34), value: model.status)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    // MARK: The flow

    private var flow: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let topic = model.topic {
                    topicTag(topic)
                        .padding(.bottom, 12)
                        .transition(.opacity)
                }
                // "Hold and say what you need" is no help while typing.
                if !(typing && model.phase == .idle) { said }
                if model.phase == .idle {
                    ideasList
                        .padding(.top, 6)
                }
                if model.showsSteps {
                    stepsList
                        .padding(.top, 14)
                        .transition(.opacity)
                }
                if model.folded, model.reply != nil {
                    card
                        .padding(.top, 12)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22)
            .padding(.bottom, 16)
            .animation(Wren.spring(0.45), value: model.phase)
        }
        .scrollIndicators(.hidden)
        // It can run past its edges on the open screen, but not behind the bar you're typing in.
        .scrollClipDisabled(!typing)
        .defaultScrollAnchor(.top, for: .alignment)
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
    }

    /// What the questions are about, with a cross to talk about anything else.
    private func topicTag(_ topic: WrenTopic) -> some View {
        Button {
            withAnimation(Wren.spring(0.32)) { model.topic = nil }
        } label: {
            HStack(spacing: 7) {
                Text("About \(topic.title)")
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Wren.ink3)
            }
            .font(Wren.font(13, .semibold))
            .foregroundStyle(Wren.ink2)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: 30)
            .background(Capsule().fill(Wren.tile))
            .overlay(Capsule().strokeBorder(Wren.line, lineWidth: 0.5))
            .contentShape(Capsule())
        }
        .buttonStyle(WrenPress(scale: 0.95))
        .accessibilityLabel("Asking about \(topic.title)")
        .accessibilityHint("Takes it off, so you can ask about anything")
    }

    /// What you said: 26 pt while it listens, 17 pt in ink-2 once it works on it.
    @ViewBuilder private var said: some View {
        let large = model.phase == .listening || model.phase == .idle
        if model.phase == .idle {
            Text(model.hint ?? "Hold and say what you need.")
                .font(Wren.font(26))
                .tracking(-0.57)
                .foregroundStyle(Wren.ink3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
                .transition(.opacity.animation(.easeOut(duration: 0.5)))
        } else {
            WrenFlow(space: large ? 6.5 : 4.3, line: large ? 30 : 22) {
                ForEach(Array(model.words.prefix(model.heard).enumerated()), id: \.offset) { _, word in
                    Text(word)
                        .transition(.wrenRise(y: 0, blur: 5))
                }
                if model.phase == .listening {
                    WrenCaret()
                }
            }
            .font(large ? Wren.font(26) : Wren.font(17))
            .tracking(large ? -0.57 : -0.2)
            .foregroundStyle(large ? Wren.ink : Wren.ink2)
            .frame(maxWidth: .infinity, minHeight: large ? 60 : 0, alignment: .topLeading)
            .animation(Wren.word, value: model.heard)
            .animation(.timingCurve(0.3, 1.1, 0.4, 1, duration: 0.45), value: large)
        }
    }

    /// Three suggestions as capsules that spring in one after the other; a tap starts that request.
    private var ideasList: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(ideas.enumerated()), id: \.offset) { i, idea in
                Button {
                    model.ask(idea.question, replay: true)
                } label: {
                    HStack(spacing: 8) {
                        Text(idea.label)
                            .font(Wren.font(15.5))
                            .tracking(-0.155)
                        WrenGlyph.arrow
                            .stroke(Wren.ink3, style: .wren(1.7 * 14 / 16))
                            .frame(width: 14, height: 14)
                    }
                    .foregroundStyle(Wren.ink)
                    .padding(.leading, 16)
                    .padding(.trailing, 14)
                    .frame(height: 44)
                    .background {
                        Capsule().fill(Wren.tile)
                            .overlay(Capsule().strokeBorder(Wren.line, lineWidth: 0.5))
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(WrenPress(scale: 0.95))
                .transition(.asymmetric(insertion: .wrenRise(y: 10, blur: 0).animation(Wren.spring(0.5).delay(Double(i) * 0.06)),
                                        removal: .opacity))
            }
        }
    }

    /// The steps as they tick in; once it speaks they fold into "4 steps".
    private var stepsList: some View {
        let steps = model.steps
        return VStack(alignment: .leading, spacing: 0) {
            if model.folded {
                HStack(spacing: 6) {
                    WrenGlyph.tick
                        .stroke(Wren.ink2, style: .wren(1.9))
                        .frame(width: 16, height: 16)
                    // No time here: the pill at the top already says how long the whole answer took, and the steps'
                    // own time beside it read as a second, different answer ("Done in 5.2 s" over "3 steps · 2.7 s").
                    Text("\(steps.count) step\(steps.count == 1 ? "" : "s")")
                }
                .font(Wren.font(13, .semibold))
                .monospacedDigit()
                .foregroundStyle(Wren.ink2)
                .transition(.opacity.animation(.easeOut(duration: 0.3).delay(0.15)))
            } else {
                ForEach(Array(steps.prefix(min(steps.count, model.stepDone + 1)).enumerated()), id: \.offset) { i, step in
                    WrenStepRow(text: step, done: i < model.stepDone, time: model.stepTime(i),
                                first: i == 0, paused: model.phase == .stopped)
                        .transition(.wrenRise(y: 10, blur: 0))
                }
            }
        }
        .animation(Wren.spring(0.42), value: model.stepDone)
        .animation(.timingCurve(0.4, 0, 0.2, 1, duration: 0.5), value: model.folded)
    }

    // MARK: The answer

    /// The answer streams in as plain text, then a white card forms around it (the text slides 8 pt into
    /// it) and a row grows in: the black tile, a title, a line of detail, Keep and the next step.
    private var card: some View {
        let solid = model.phase == .done
        return VStack(alignment: .leading, spacing: 0) {
            WrenFlow(space: 4.6, line: 24) {
                ForEach(Array(model.answer.prefix(model.said).enumerated()), id: \.offset) { _, word in
                    Text(word.text)
                        .layoutValue(key: WrenBreak.self, value: word.breaks)
                        .transition(.wrenRise(y: 0, blur: 5))
                }
            }
            .font(Wren.font(18.5))
            .tracking(-0.33)
            .foregroundStyle(Wren.ink)
            .frame(maxWidth: .infinity, minHeight: 25, alignment: .topLeading)
            .animation(Wren.word, value: model.said)
            .offset(x: solid ? 0 : -8)

            if solid, let reply = model.reply {
                keepRow(reply)
                    .transition(.opacity.animation(.easeOut(duration: 0.3).delay(0.04)))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .background {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Wren.tile)
                .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Wren.line, lineWidth: 0.5))
                .opacity(solid ? 1 : 0)
                .scaleEffect(solid ? 1 : 0.94)
        }
        .animation(Wren.spring(0.55), value: solid)
        .padding(.horizontal, -8)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { cardFrame = $0 }
        // Keep: it shrinks to 7% along an anticipating curve into the tray. Dismiss: it drops away.
        .animation(model.leaving == .drop ? .timingCurve(0.5, 0, 0.8, 0.4, duration: 0.4) : .timingCurve(0.55, -0.25, 0.75, 0.5, duration: 0.56)) {
            $0.scaleEffect(model.leaving == .keep ? 0.07 : model.leaving == .drop ? 0.96 : 1)
                .offset(model.leaving == .keep ? fly : model.leaving == .drop ? CGSize(width: 0, height: 26) : .zero)
        }
        .animation(model.leaving == .drop ? .easeOut(duration: 0.3) : .linear(duration: 0.14).delay(0.44)) {
            $0.opacity(model.leaving == .none ? 1 : 0)
        }
    }

    private func keepRow(_ reply: ChatMessage) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let card = reply.card {
                HStack(spacing: 12) {
                    VStack(spacing: 1) {
                        Text(card.kicker)
                            .font(Wren.font(9, .bold))
                            .tracking(0.72)
                            .foregroundStyle(Wren.accent)
                        Text(card.big)
                            .font(Wren.font(19, .bold))
                            .tracking(-0.38)
                            .monospacedDigit()
                            .foregroundStyle(Wren.paper)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 3)
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Wren.ink))
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(card.title)
                            .font(Wren.font(16, .semibold))
                            .tracking(-0.19)
                            .foregroundStyle(Wren.ink)
                        Text(card.meta)
                            .font(Wren.font(13))
                            .foregroundStyle(Wren.ink2)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) { Rectangle().fill(Wren.line).frame(height: 1) }
                .padding(.top, 13)
            }
            HStack(spacing: 8) {
                Button {
                    fly = CGSize(width: trayFrame.midX - cardFrame.midX, height: trayFrame.midY - cardFrame.midY)
                    model.keep()
                } label: {
                    HStack(spacing: 7) {
                        WrenGlyph.keep.fill(Wren.paper).frame(width: 17, height: 17)
                        Text("Keep")
                    }
                    .foregroundStyle(Wren.paper)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(Capsule().fill(Wren.ink))
                }
                Button {
                    // Cut off mid-answer: ask for the rest (WR4).
                    if reply.cut {
                        model.ask("Go on", replay: false)
                    } else if let action = reply.action {
                        store.perform(action)
                    } else {
                        model.dismiss()
                    }
                } label: {
                    Text(reply.cut ? "Go on" : reply.action?.label ?? "Dismiss")
                        .foregroundStyle(Wren.ink)
                        .padding(.horizontal, 20)
                        .frame(height: 44)
                        .background(Capsule().fill(Wren.button))
                }
            }
            .font(Wren.font(15, .semibold))
            .buttonStyle(WrenPress(scale: 0.94))
            .padding(.top, 13)
            .padding(.bottom, 14)
        }
    }

    // MARK: Bottom bar

    private var bar: some View {
        HStack(spacing: 8) {
            if typing {
                typeRow
            } else {
                Button {
                    Blip.shared.play([.init(f: 1500, d: 0.015, g: 0.025, noise: true)])
                    model.clearHint()
                    typing = true
                    fieldFocused = true
                } label: {
                    WrenGlyph.keyboard
                        .stroke(Wren.ink, style: .wren(1.8))
                        .frame(width: 24, height: 24)
                        .frame(width: 52, height: 52)
                        .contentShape(Circle())
                }
                .buttonStyle(WrenPress(scale: 0.9))
                .accessibilityLabel("Type instead")

                mainPill
                trayButton
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 68)
        .background(TillGlass(shape: Capsule()))
        .padding(.horizontal, 14)
        .animation(Wren.spring(0.32), value: typing)
    }

    /// Black "Hold to talk"; accent "Release to send" while you hold; white "Stop" while it works; black "Resume" when stopped.
    @ViewBuilder private var mainPill: some View {
        if model.canStop {
            let stopped = model.phase == .stopped
            Button {
                model.stop()
            } label: {
                HStack(spacing: 9) {
                    (stopped ? WrenGlyph.play : WrenGlyph.stop)
                        .fill(stopped ? Wren.paper : Wren.ink)
                        .frame(width: 20, height: 20)
                    Text(stopped ? "Resume" : "Stop")
                        .id(stopped)
                        .transition(.wrenRise(y: 7, blur: 3))
                }
                .font(Wren.font(16, .semibold))
                .tracking(-0.16)
                .foregroundStyle(stopped ? Wren.paper : Wren.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background {
                    if stopped {
                        Capsule().fill(Wren.ink)
                    } else {
                        Capsule().fill(Color.white.opacity(0.1))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
                    }
                }
                .animation(Wren.spring(0.3), value: stopped)
            }
            .buttonStyle(WrenPress(scale: 0.96))
        } else {
            let listening = model.phase == .listening
            HStack(spacing: 9) {
                ZStack {
                    WrenGlyph.micBody.fill()
                    WrenGlyph.micStand.stroke(style: .wren(1.7))
                }
                .frame(width: 20, height: 20)
                Text(model.held ? "Release to send" : model.finishing ? "Sending" : listening ? "Listening" : "Hold to talk")
                    .id(model.held ? 2 : model.finishing ? 3 : listening ? 1 : 0)
                    .transition(.wrenRise(y: 7, blur: 3))
            }
            .font(Wren.font(16, .semibold))
            .tracking(-0.16)
            .foregroundStyle(listening ? .white : Wren.paper)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background {
                Capsule().fill(listening ? Wren.accent : Wren.ink)
                    .overlay(Capsule().inset(by: 0.5).stroke(LinearGradient(colors: [.white.opacity(listening ? 0.3 : 0), .clear], startPoint: .top, endPoint: .center), lineWidth: 1))
                    .background(Capsule().stroke(Wren.accent.opacity(listening ? 0.22 : 0), lineWidth: 12))
            }
            .scaleEffect(model.held ? 0.96 : 1)
            .contentShape(Capsule())
            .gesture(talk)
            .animation(Wren.spring(0.32), value: model.held)
            .animation(.easeOut(duration: 0.3), value: listening)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Hold to talk")
            .accessibilityAddTraits(.isButton)
        }
    }

    /// The kept tray, with its count.
    private var trayButton: some View {
        Button {
            Blip.shared.play([.init(f: 1500, d: 0.015, g: 0.025, noise: true)])
            trayOpen = true
        } label: {
            WrenGlyph.bookmark
                .stroke(Wren.ink, style: .wren(1.8))
                .frame(width: 24, height: 24)
                .frame(width: 52, height: 52)
                .overlay(alignment: .topTrailing) {
                    if !store.aiKept.isEmpty {
                        WrenBadge(count: store.aiKept.count, bump: model.bump)
                            .offset(x: -3, y: 5)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(WrenPress(scale: 0.9))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { trayFrame = $0 }
        .accessibilityLabel("Kept, \(store.aiKept.count) card\(store.aiKept.count == 1 ? "" : "s")")
    }

    /// Typing instead: the bar turns into a field with a send button.
    private var typeRow: some View {
        Group {
            Button {
                typing = false
                fieldFocused = false
                draft = ""
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Wren.ink)
                    .frame(width: 52, height: 52)
                    .contentShape(Circle())
            }
            .buttonStyle(WrenPress(scale: 0.9))
            .accessibilityLabel("Close")

            TextField("Ask about your money", text: $draft)
                .font(Wren.font(16))
                .foregroundStyle(Wren.ink)
                .tint(Wren.accent)
                .focused($fieldFocused)
                .submitLabel(.send)
                .onSubmit(sendDraft)

            let empty = draft.trimmingCharacters(in: .whitespaces).isEmpty
            Button(action: sendDraft) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(empty ? Wren.ink3 : Wren.paper)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(empty ? Wren.button : Wren.ink))
            }
            .buttonStyle(WrenPress(scale: 0.9))
            .disabled(empty)
            .accessibilityLabel("Send")
        }
    }

    private func sendDraft() {
        let question = draft
        draft = ""
        typing = false
        fieldFocused = false
        model.ask(question, replay: false)
    }
}

// MARK: - Pieces

/// The status LED: ink-3 when ready, the accent and breathing while live, ink when done.
private struct WrenLED: View {
    let phase: WrenPhase

    var body: some View {
        let live = phase == .listening || phase == .working || phase == .speaking
        Circle()
            .fill(live ? Wren.accent : phase == .done ? Wren.ink : Wren.ink3)
            .frame(width: 8, height: 8)
            .phaseAnimator(live ? [false, true] : [false]) { content, dim in
                content.opacity(dim ? 0.35 : 1).scaleEffect(dim ? 0.8 : 1)
            } animation: { _ in .easeInOut(duration: 0.55) }
            .animation(.easeInOut(duration: 0.3), value: phase)
    }
}

/// The caret while it listens: the accent, blinking.
private struct WrenCaret: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.45)) { timeline in
            let on = Int(timeline.date.timeIntervalSinceReferenceDate / 0.45) % 2 == 0
            RoundedRectangle(cornerRadius: 2)
                .fill(Wren.accent)
                .frame(width: 3, height: 22)
                .opacity(on ? 1 : 0.35)
                .padding(.leading, 1)
        }
        .accessibilityHidden(true)
    }
}

/// One step: a spinner while it runs (the text shimmers), a black disc with a drawn tick when done, and its time.
private struct WrenStepRow: View {
    let text: String
    let done: Bool
    let time: Double
    let first: Bool
    let paused: Bool

    var body: some View {
        HStack(spacing: 11) {
            WrenStepMark(done: done, paused: paused)
                .frame(width: 18, height: 18)
            label
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(done ? String(format: "%.1f s", time) : "")
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(Wren.ink3)
        }
        .font(Wren.font(15))
        .tracking(-0.12)
        .frame(height: 38)
        .overlay(alignment: .top) {
            if !first { Rectangle().fill(Wren.line).frame(height: 1) }
        }
    }

    @ViewBuilder private var label: some View {
        if done {
            Text(text).foregroundStyle(Wren.ink)
        } else {
            TimelineView(.animation(paused: paused)) { timeline in
                let p = 1 - timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.5) / 1.5
                Text(text)
                    .foregroundStyle(LinearGradient(stops: [.init(color: Wren.ink, location: 0),
                                                            .init(color: Wren.ink, location: 0.35),
                                                            .init(color: Wren.ink3, location: 0.5),
                                                            .init(color: Wren.ink, location: 0.65),
                                                            .init(color: Wren.ink, location: 1)],
                                                    startPoint: UnitPoint(x: -2 * p, y: 0.5),
                                                    endPoint: UnitPoint(x: 3 - 2 * p, y: 0.5)))
            }
        }
    }
}

private struct WrenStepMark: View {
    let done: Bool
    let paused: Bool

    var body: some View {
        ZStack {
            if done {
                Circle().fill(Wren.ink).frame(width: 16, height: 16)
            } else {
                TimelineView(.animation(paused: paused)) { timeline in
                    let turn = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.8) / 0.8
                    Circle()
                        .trim(from: 0, to: 14.0 / 44)
                        .stroke(paused ? Wren.ink3 : Wren.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .frame(width: 14, height: 14)
                        .rotationEffect(.degrees(turn * 360))
                }
            }
            WrenGlyph.tick
                .trim(from: 0, to: done ? 1 : 0)
                .stroke(Wren.paper, style: .wren(1.9))
                .frame(width: 18, height: 18)
                .animation(.easeOut(duration: 0.3).delay(0.08), value: done)
        }
        .keyframeAnimator(initialValue: 1.0, trigger: done) { content, scale in
            content.scaleEffect(scale)
        } keyframes: { _ in
            KeyframeTrack {
                CubicKeyframe(1.28, duration: 0.16)
                CubicKeyframe(1.0, duration: 0.24)
            }
        }
    }
}

/// The tray's count: it pops in the accent when a card lands.
private struct WrenBadge: View {
    let count: Int
    let bump: Int

    private struct Pop {
        var scale = 1.0
        var hot = 0.0
    }

    var body: some View {
        Text("\(count)")
            .font(Wren.font(11.5, .bold))
            .monospacedDigit()
            .foregroundStyle(Wren.paper)
            .contentTransition(.numericText())
            .padding(.horizontal, 5)
            .frame(minWidth: 19, minHeight: 19)
            .keyframeAnimator(initialValue: Pop(), trigger: bump) { content, pop in
                content
                    .background {
                        ZStack {
                            Capsule().fill(Wren.ink)
                            Capsule().fill(Wren.accent).opacity(pop.hot)
                        }
                    }
                    .overlay(Capsule().stroke(Till.ground, lineWidth: 2))
                    .scaleEffect(pop.scale)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    CubicKeyframe(0.4, duration: 0.01)
                    CubicKeyframe(1.5, duration: 0.26)
                    CubicKeyframe(1.0, duration: 0.33)
                }
                KeyframeTrack(\.hot) {
                    CubicKeyframe(1, duration: 0.27)
                    CubicKeyframe(0, duration: 0.33)
                }
            }
            .animation(Wren.spring(0.4), value: count)
    }
}

/// The tray: answers you kept, and your chats (what you asked before). Swipe left on either to delete
/// it; Clear all empties the chats.
private struct WrenTray: View {
    @Environment(AppStore.self) private var store
    @DismissDrawer private var dismiss
    let ask: (String) -> Void
    @State private var confirmClear = false

    /// Your questions, newest first, each once.
    private var asked: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for message in store.chat.reversed() where !message.fromAI {
            let key = message.text.lowercased()
            if seen.insert(key).inserted { out.append(message.text) }
        }
        return out
    }

    var body: some View {
        let questions = asked
        List {
            Text("Kept")
                .font(Wren.font(26, .semibold))
                .tracking(-0.57)
                .foregroundStyle(Wren.ink)
                .padding(.top, 18)
                .wrenRow()
            if store.aiKept.isEmpty {
                Text("Keep an answer and it waits here.")
                    .font(Wren.font(15))
                    .foregroundStyle(Wren.ink3)
                    .wrenRow()
            }
            ForEach(store.aiKept.reversed()) { kept in
                keptCard(kept)
                    .padding(.vertical, 6)
                    .wrenRow()
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            withAnimation(Wren.spring(0.4)) { store.aiKept.removeAll { $0.id == kept.id } }
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        // the app tints everything ink, which turned this white: delete is red, with white text
                        .tint(Till.bad)
                    }
            }

            HStack {
                Text("Chats")
                    .font(Wren.font(13, .semibold))
                    .foregroundStyle(Wren.ink2)
                Spacer()
                if !questions.isEmpty {
                    Button("Clear all") { confirmClear = true }
                        .font(Wren.font(13, .semibold))
                        .foregroundStyle(Till.bad)
                        .buttonStyle(.plain)
                }
            }
            .padding(.top, 22)
            .padding(.bottom, 4)
            .wrenRow()
            if questions.isEmpty {
                Text("What you ask shows up here.")
                    .font(Wren.font(15))
                    .foregroundStyle(Wren.ink3)
                    .wrenRow()
            }
            ForEach(questions, id: \.self) { question in
                Button {
                    dismiss()
                    ask(question)
                } label: {
                    HStack(spacing: 10) {
                        Text(question)
                            .font(Wren.font(15))
                            .foregroundStyle(Wren.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        WrenGlyph.arrow
                            .stroke(Wren.ink3, style: .wren(1.5))
                            .frame(width: 14, height: 14)
                    }
                    .frame(height: 46)
                    .contentShape(Rectangle())
                    .overlay(alignment: .bottom) { Rectangle().fill(Wren.line).frame(height: 1) }
                }
                .buttonStyle(.plain)
                .wrenRow()
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        withAnimation(Wren.spring(0.4)) { store.forgetQuestion(question) }
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    .tint(Till.bad)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .environment(\.defaultMinListRowHeight, 0)
        .background(Till.ground)
        .environment(\.colorScheme, .dark)
        .drawerHeight(.medium, expandable: true)
        .drawerBackground(Till.ground)
        .confirmationDialog("Clear all chats?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear all", role: .destructive) {
                withAnimation(Wren.spring(0.4)) { store.clearChats() }
            }
        } message: {
            Text("Kept answers stay in the tray.")
        }
    }

    private func keptCard(_ kept: ChatMessage) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let card = kept.card {
                HStack(spacing: 12) {
                    VStack(spacing: 1) {
                        Text(card.kicker)
                            .font(Wren.font(9, .bold))
                            .tracking(0.72)
                            .foregroundStyle(Wren.accent)
                        Text(card.big)
                            .font(Wren.font(19, .bold))
                            .monospacedDigit()
                            .foregroundStyle(Wren.paper)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 3)
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Wren.ink))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(card.title)
                            .font(Wren.font(16, .semibold))
                            .foregroundStyle(Wren.ink)
                        Text(card.meta)
                            .font(Wren.font(13))
                            .foregroundStyle(Wren.ink2)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            Text(kept.text)
                .font(Wren.font(15))
                .foregroundStyle(Wren.ink2)
                .fixedSize(horizontal: false, vertical: true)
            if let action = kept.action {
                Button {
                    dismiss()
                    store.perform(action)
                } label: {
                    Text(action.label)
                        .font(Wren.font(14, .semibold))
                        .foregroundStyle(Wren.paper)
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .background(Capsule().fill(Wren.ink))
                }
                .buttonStyle(WrenPress(scale: 0.95))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Wren.tile))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Wren.line, lineWidth: 0.5))
    }
}

private extension View {
    /// A list row with no chrome: the tray draws its own.
    func wrenRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
    }
}
