import SwiftUI

// Construct Design · receipt, ported to SwiftUI. Its motion is tuned by hand: leave the timings.

/// A till receipt coming up out of a counter printer. Press Print and the last receipt tears off
/// and lifts away, then a fresh one feeds up out of the slot a line at a time, in little jerks
/// like a thermal printer: the heading, the items, the total, and last the barcode.
///
/// Left alone on screen it prints the next receipt by itself, silently. Print makes a paper rip,
/// then the head's short buzz per line. VoiceOver hears "Printing", then "Receipt printed".
/// Reduce Motion: no feed or tear, the new receipt fades in whole.
struct ReceiptPrinter: View {
    struct Line: Hashable {
        var name: String
        var amount: String
    }

    /// The heading at the top of the paper.
    var title: String
    /// The date in the meta line, like "24 Nov".
    var date: String
    var items: [Line]
    /// A dimmed line between the items and the total (the original's tax line).
    var note: Line? = nil
    var total: Line
    /// What goes before the receipt's number in the meta line.
    var tag = "No."
    /// Milliseconds per printed line.
    var speed: Double = 110
    /// The printer's button and light.
    var tone = Color(hex: 0x2EE6A6)
    /// The button's label colour, on `tone`.
    var toneInk = Color(hex: 0x04261A)
    /// Prints the next receipt while nobody is using it.
    var autoplay = true
    var sound = true
    var onPrinted: (() -> Void)? = nil

    private enum Phase { case idle, tearing, printing }

    private static let paper = Color(hex: 0xFCFCF8)
    private static let ink = Color(hex: 0x232529)
    private static let space = "rcp-paper"

    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var phase: Phase = .idle
    /// A new receipt each print: no. 0418, 0419…
    @State private var run = 0
    /// How far the paper is pushed back down into the printer.
    @State private var off: CGFloat = 0
    @State private var fade = 1.0
    @State private var height: CGFloat = 0
    /// Each printed line's bottom edge on the paper, by line.
    @State private var bottoms: [Int: CGFloat] = [:]
    @State private var job: Task<Void, Never>?
    @State private var printStart = Date.now
    @State private var seen = false
    @State private var touching = false
    @State private var lastTouch = Date.distantPast

    private var number: String { String(format: "%04d", 418 + run) }
    private var time: String {
        let m = 41 + run * 3
        return String(format: "%02d:%02d", 9 + m / 60, m % 60)
    }
    private var tearing: Bool { phase == .tearing }

    /// On screen, nobody touching it and motion welcome: the self-playing demo may run.
    private var demoReady: Bool {
        autoplay && seen && !touching && !reduce && !voiceOver && phase == .idle
    }

    var body: some View {
        VStack(spacing: -7) {
            well
            printer.zIndex(2)
        }
        .frame(width: 244)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if !touching { touching = true } }
                .onEnded { _ in
                    touching = false
                    lastTouch = .now
                }
        )
        .onScrollVisibilityChange(threshold: 0.05) { seen = $0 }
        .onAppear { seen = true }
        .onDisappear {
            seen = false
            job?.cancel()
            job = nil
            phase = .idle
            off = 0
            fade = 1
        }
        // THE DEMO: left alone, it tears the receipt off and prints the next one.
        .task(id: demoReady) {
            guard demoReady else { return }
            let settle = max(0, 1.8 - Date.now.timeIntervalSince(lastTouch))
            try? await Task.sleep(for: .seconds(settle + 2.4))
            guard !Task.isCancelled, demoReady else { return }
            printReceipt(byHand: false)
        }
    }

    // MARK: - Paper

    /// Clipped at the bottom edge only, so the paper can feed up and be pulled away. As tall as
    /// the receipt, so nothing around it moves while it prints.
    private var well: some View {
        paperView
            .id(run)
            .transition(.identity)
            .opacity(fade)
            .offset(y: off)
            // Tearing: the old receipt is pulled up and away, faster than it came.
            .animation(tearing && !reduce ? .timingCurve(0.5, 0, 0.9, 0.5, duration: 0.3) : nil) {
                $0.rotationEffect(.degrees(tearing && !reduce ? 6 : 0))
                    .offset(x: tearing && !reduce ? 10 : 0, y: tearing && !reduce ? -40 : 0)
            }
            .animation(tearing ? (reduce ? .easeInOut(duration: 0.15) : .timingCurve(0.25, 0.1, 0.25, 1, duration: 0.26).delay(0.04)) : nil) {
                $0.opacity(tearing ? 0 : 1)
            }
            .frame(width: 196)
            .mask(Rectangle().padding(.top, -120).padding(.horizontal, -40))
            .zIndex(1)
    }

    private var paperView: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .tracking(0.26)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 7)
                .printedLine(0)
            HStack(spacing: 10) {
                Text("\(tag) \(number)")
                Spacer(minLength: 0)
                Text("\(date) · \(time)")
            }
            .font(.system(size: 9.5, design: .monospaced))
            .opacity(0.6)
            .padding(.bottom, 2)
            .printedLine(1)
            rule
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                row(item).printedLine(2 + i)
            }
            rule
            if let note {
                row(note).opacity(0.6).printedLine(2 + items.count)
            }
            row(total, size: 13, weight: .semibold, top: 6)
                .printedLine(3 + items.count)
            VStack(spacing: 5) {
                ReceiptBarcode(seed: run + 7, color: Self.ink)
                    .frame(width: 140, height: 28)
                Text("4 018240 \(number)0 7")
                    .font(.system(size: 8.5, design: .monospaced))
                    .tracking(8.5 * 0.14)
                    .opacity(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 10)
            .printedLine(4 + items.count)
        }
        .font(.system(size: 11))
        .foregroundStyle(Self.ink)
        .padding(EdgeInsets(top: 15, leading: 16, bottom: 19, trailing: 16))
        .background {
            ZStack(alignment: .bottom) {
                Self.paper
                LinearGradient(colors: [.black.opacity(0), .black.opacity(0.1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 16)
            }
        }
        // the torn edge, where the last receipt came off: 10pt teeth
        .clipShape(TornTop())
        .coordinateSpace(.named(Self.space))
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .onPreferenceChange(LineBottoms.self) { bottoms = $0 }
        .accessibilityElement(children: .combine)
    }

    private func row(_ line: Line, size: CGFloat = 11, weight: Font.Weight = .regular, top: CGFloat = 3.5) -> some View {
        HStack(spacing: 10) {
            Text(line.name).lineLimit(1)
            Spacer(minLength: 0)
            Text(line.amount)
                .font(.system(size: size, weight: weight, design: .monospaced))
                .monospacedDigit()
                .lineLimit(1)
        }
        .font(.system(size: size, weight: weight))
        .padding(.top, top)
        .padding(.bottom, 3.5)
    }

    private var rule: some View {
        RuleLine()
            .stroke(Self.ink.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [4.5, 3]))
            .frame(height: 1.5)
            .padding(.vertical, 8)
    }

    // MARK: - Printer

    /// A dark body with a slot, a status light and the button.
    private var printer: some View {
        let body = UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 14,
                                          bottomTrailingRadius: 14, topTrailingRadius: 10, style: .circular)
        return ZStack(alignment: .topLeading) {
            body.fill(LinearGradient(colors: [Color(hex: 0x2A2C31), Color(hex: 0x1B1C20)], startPoint: .top, endPoint: .bottom))
            body.strokeBorder(LinearGradient(stops: [
                .init(color: .white.opacity(0.1), location: 0),
                .init(color: .clear, location: 0.05),
                .init(color: .clear, location: 0.95),
                .init(color: .black.opacity(0.5), location: 1),
            ], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            // the slot
            ZStack {
                RoundedRectangle(cornerRadius: 3).fill(.white.opacity(0.08)).offset(y: 1)
                RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0x050506))
            }
            .frame(width: 244 - 36, height: 5)
            .offset(x: 18, y: 5)
            led.offset(x: 18 - 2, y: 24 - 2)
        }
        .frame(width: 244, height: 48)
        .overlay(alignment: .topTrailing) {
            printButton.padding(.top, 17).padding(.trailing, 10)
        }
    }

    private var led: some View {
        TimelineView(.animation(minimumInterval: 0.05, paused: phase != .printing)) { ctx in
            // steps(2) over 420 ms: on, off, off, on in 105 ms quarters
            let t = ctx.date.timeIntervalSince(printStart).truncatingRemainder(dividingBy: 0.42)
            let lit = phase != .printing || t < 0.105 || t >= 0.315
            ZStack {
                Circle().fill(tone).frame(width: 7, height: 7).blur(radius: 4).opacity(lit ? 1 : 0)
                Circle().stroke(.black.opacity(0.35), lineWidth: 2).frame(width: 9, height: 9)
                Circle().fill(tone).frame(width: 7, height: 7)
            }
            .frame(width: 11, height: 11)
            .opacity(lit ? 1 : 0.25)
        }
        .accessibilityHidden(true)
    }

    private var printButton: some View {
        let busy = phase != .idle
        return Button { printReceipt(byHand: true) } label: {
            Text(busy ? "Printing" : "Print")
                .font(.system(size: 11.5, weight: .semibold))
                .tracking(0.115)
                .foregroundStyle(toneInk)
                .padding(.horizontal, 11)
                .frame(minWidth: 74)
                .frame(height: 22)
                .background(Capsule().fill(tone))
                .overlay(Capsule().strokeBorder(LinearGradient(stops: [
                    .init(color: .white.opacity(0.45), location: 0),
                    .init(color: .clear, location: 0.2),
                    .init(color: .clear, location: 0.8),
                    .init(color: .black.opacity(0.18), location: 1),
                ], startPoint: .top, endPoint: .bottom), lineWidth: 1))
                .saturation(busy ? 0.4 : 1)
                .colorMultiply(Color(white: busy ? 0.8 : 1))
                .animation(.easeInOut(duration: 0.2), value: busy)
                .contentShape(Capsule().inset(by: -10))
        }
        .buttonStyle(PrinterPress())
        .accessibilityLabel(busy ? "Printing" : "Print a receipt")
    }

    // MARK: - Printing

    private func printReceipt(byHand: Bool) {
        guard phase == .idle else { return }
        job?.cancel()
        let loud = byHand && sound
        if loud { Blip.shared.play([.init(f: 3800, d: 0.05, g: 0.03, noise: true)]) }
        phase = .tearing
        let reduced = reduce
        job = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduced ? 160 : 300))
            guard !Task.isCancelled else { return }
            // the old paper goes; the new one starts inside the slot
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) {
                run += 1
                off = reduced ? 0 : height
                fade = reduced ? 0 : 1
                printStart = .now
                phase = .printing
            }
            if byHand { announce("Printing") }
            if reduced {
                withAnimation(.easeInOut(duration: 0.22)) { fade = 1 }
                try? await Task.sleep(for: .milliseconds(200))
            } else {
                // Feed the paper out line by line: each step moves it to the bottom of the next
                // line, then pauses, the way a thermal head prints.
                let h = height
                let stops = bottoms.keys.sorted().compactMap { bottoms[$0] }.map { $0 + 3 } + [h]
                let step = min(140, speed * 0.8) / 1000
                try? await Task.sleep(for: .milliseconds(120)) // the printer wakes up
                for (i, stop) in stops.enumerated() {
                    guard !Task.isCancelled else { return }
                    withAnimation(.timingCurve(0.2, 0.8, 0.3, 1, duration: step)) { off = (h - stop).rounded() }
                    // the head's buzz, a touch lower each line
                    if loud { Blip.shared.play([.init(f: 1400 - Double(i) * 30, d: 0.04, g: 0.022, noise: true)]) }
                    try? await Task.sleep(for: .milliseconds(Int(i == stops.count - 1 ? 220 : speed)))
                }
            }
            guard !Task.isCancelled else { return }
            phase = .idle
            if byHand { announce("Receipt printed") }
            onPrinted?()
        }
    }

    private func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }
}

// MARK: - Pieces

private struct LineBottoms: PreferenceKey {
    static let defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}

private extension View {
    /// Marks a line the printer stops at, reporting its bottom edge on the paper.
    func printedLine(_ index: Int) -> some View {
        background {
            GeometryReader { geo in
                Color.clear.preference(key: LineBottoms.self,
                                       value: [index: geo.frame(in: .named("rcp-paper")).maxY])
            }
        }
    }
}

/// The press: down to 93% quickly, back with a small overshoot.
private struct PrinterPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.timingCurve(0.3, 1.5, 0.5, 1, duration: configuration.isPressed ? 0.09 : 0.3),
                       value: configuration.isPressed)
    }
}

/// The paper with a torn top edge: 10pt teeth, 6pt tall, centred on the paper.
private struct TornTop: Shape {
    func path(in r: CGRect) -> Path {
        let tooth: CGFloat = 10, depth: CGFloat = 6
        // a tooth's peak sits at the middle, like a centred repeat
        let first = r.midX - tooth / 2 - tooth * ((r.midX - tooth / 2 - r.minX) / tooth).rounded(.up)
        func y(_ x: CGFloat) -> CGFloat {
            let u = (x - first).truncatingRemainder(dividingBy: tooth)
            return r.minY + (u < tooth / 2 ? depth * (1 - u / (tooth / 2)) : depth * (u - tooth / 2) / (tooth / 2))
        }
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: y(r.minX)))
        var x = first + tooth / 2
        while x < r.maxX {
            if x > r.minX { p.addLine(to: CGPoint(x: x, y: y(x))) }
            x += tooth / 2
        }
        p.addLine(to: CGPoint(x: r.maxX, y: y(r.maxX)))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

private struct RuleLine: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        return p
    }
}

/// Bars from a tiny seeded generator: the same seed draws the same code.
private struct ReceiptBarcode: View {
    let seed: Int
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            var s = seed * 9301 + 49297
            var bars: [(x: Double, w: Double)] = []
            var x = 0.0
            func rnd() -> Double {
                s = (s * 9301 + 49297) % 233280
                return Double(s) / 233280
            }
            func guardBars() {
                bars.append((x, 1.2))
                bars.append((x + 2.4, 1.2))
                x += 4.8
            }
            guardBars()
            while x < 132 {
                let w = 0.8 + (rnd() * 3).rounded(.down) * 0.8
                bars.append((x, w))
                x += w + 0.8 + (rnd() * 3).rounded(.down) * 0.8
            }
            x = max(x, 134)
            guardBars()
            let k = size.width / (x - 1.2)
            for bar in bars {
                ctx.fill(Path(CGRect(x: bar.x * k, y: 0, width: bar.w * k, height: size.height)), with: .color(color))
            }
        }
        .accessibilityHidden(true)
    }
}
