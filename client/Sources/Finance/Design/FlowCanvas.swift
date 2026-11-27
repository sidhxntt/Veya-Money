import SwiftUI

// Construct Design · flow-canvas, ported to SwiftUI. Its motion is tuned by hand: leave the timings.

/// A workflow on a dotted canvas that runs itself: a trigger, a check, an if / else, then one of two
/// actions (it takes the other branch on the next run). A token of light travels each connector and
/// fills it with the accent behind it, the node it reaches lights up with a ring, and when a step is
/// done a tick springs into its corner. At the end the status spins, then the run starts over. Tap a
/// node to select it: it takes the accent outline and the strip under the canvas shows what it does
/// and what comes next (a tap pins it for six seconds).
///
/// Drawn on the original's 396 × 276 canvas and scaled to the width it's given. `running` false (or
/// Reduce Motion) holds one finished frame: the check running, the first connector lit.
struct FlowCanvas: View {
    enum Kind { case trigger, check, branch, action }

    struct Node: Hashable {
        var title: String
        var sub: String
        var chips: [String] = []
        var next: String
    }

    var name: String
    /// The trigger for each run, in turn.
    var triggers: [Node]
    var check: Node
    var branch: Node
    /// The upper action, then the lower one.
    var actions: (Node, Node)
    /// On the two branches.
    var branchLabels: (String, String)
    /// The status at the top right, and what it says while it saves.
    var status: String
    var busy = "Saving…"
    var statusTone = Color(hex: 0x30D158)
    var accent = Color(hex: 0x2F6BFF)
    var running = true
    var sound = true

    // the original's frame (heights are what its nodes come to)
    // Wider than the original's so titles and chips have room in this app's type: the left column
    // 124, the fork 98, the right column 106 (the original: 112, 92, 114).
    private static let frames: [CGRect] = [
        CGRect(x: 14, y: 14, width: 124, height: 48),
        CGRect(x: 14, y: 92, width: 124, height: 66),
        CGRect(x: 158, y: 103, width: 98, height: 44),
        CGRect(x: 278, y: 40, width: 106, height: 48),
        CGRect(x: 278, y: 156, width: 106, height: 48),
    ]
    private static let kinds: [Kind] = [.trigger, .check, .branch, .action, .action]

    private enum StepKind { case node(Int), edge(Int), save, rest }
    private static func run(_ b: Int) -> [(StepKind, Double)] {
        [(.node(0), 650), (.edge(0), 420), (.node(1), 950), (.edge(1), 420), (.node(2), 700),
         (.edge(b == 1 ? 3 : 2), 780), (.node(b == 1 ? 4 : 3), 950), (.save, 950), (.rest, 1500)]
    }
    private static let total = 7320.0
    /// The first run starts at the check, with the trigger done and its connector lit.
    private static let lead = 1070.0

    private static let edges: [Path] = {
        var e0 = Path(); e0.move(to: CGPoint(x: 76, y: 62)); e0.addLine(to: CGPoint(x: 76, y: 92))
        var e1 = Path(); e1.move(to: CGPoint(x: 138, y: 125)); e1.addLine(to: CGPoint(x: 158, y: 125))
        func fork(_ up: Bool) -> Path {
            let s: CGFloat = up ? -1 : 1
            var p = Path()
            p.move(to: CGPoint(x: 256, y: 125))
            p.addLine(to: CGPoint(x: 262, y: 125))
            p.addQuadCurve(to: CGPoint(x: 267, y: 125 + 5 * s), control: CGPoint(x: 267, y: 125))
            let end: CGFloat = up ? 64 : 180
            p.addLine(to: CGPoint(x: 267, y: end - 5 * s))
            p.addQuadCurve(to: CGPoint(x: 272, y: end), control: CGPoint(x: 267, y: end))
            p.addLine(to: CGPoint(x: 278, y: end))
            return p
        }
        return [e0, e1, fork(true), fork(false)]
    }()

    /// Where the run is at one moment.
    private struct Frame {
        var run = 0
        var active = -1
        var done = 0
        var lastNode = 1
        var fills: [Double] = [1, 0, 0, 0]
        var token: (edge: Int, at: Double)?
        var saving = false
        var lit = true
        var ms = 0.0
    }

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var start = Date.now
    @State private var seen = true
    @State private var pin: (index: Int, until: Date)?

    private var moving: Bool { running && !reduce && seen }

    var body: some View {
        Color.clear
            .aspectRatio(396 / 276, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                GeometryReader { geo in
                    TimelineView(.animation(minimumInterval: nil, paused: !moving)) { ctx in
                        let f = frame(moving ? ctx.date.timeIntervalSince(start) * 1000 : 0)
                        canvas(f, now: ctx.date)
                            .frame(width: 396, height: 276, alignment: .topLeading)
                            .scaleEffect(geo.size.width / 396, anchor: .topLeading)
                    }
                }
            }
            .onScrollVisibilityChange(threshold: 0.2) { seen = $0 }
            .onChange(of: running) { if running { start = .now } }
    }

    // MARK: - The run, worked out from the clock

    private func frame(_ elapsed: Double) -> Frame {
        var f = Frame()
        let t = elapsed + Self.lead
        f.run = Int(t / Self.total)
        f.ms = t
        var within = t - Double(f.run) * Self.total
        let steps = Self.run(f.run % 2)
        var index = 0
        while index < steps.count - 1 && within >= steps[index].1 {
            within -= steps[index].1
            index += 1
        }
        let p = min(1, within / steps[index].1)
        f.fills = [0, 0, 0, 0]
        f.done = 0
        for (i, step) in steps.enumerated() where i < index {
            switch step.0 {
            case .node(let n): f.done |= 1 << n; f.lastNode = n
            case .edge(let e): f.fills[e] = 1
            default: break
            }
        }
        switch steps[index].0 {
        case .node(let n):
            f.active = n
            f.lastNode = n
        case .edge(let e):
            let q = p < 0.5 ? 2 * p * p : 1 - pow(-2 * p + 2, 2) / 2 // ease in-out
            f.fills[e] = q
            f.token = (e, q)
        case .save:
            f.saving = true
        case .rest:
            f.lit = p <= 0.62
        }
        return f
    }

    private func selected(_ f: Frame, now: Date) -> Int {
        if let pin, pin.until > now { return pin.index }
        return f.lastNode
    }

    private func node(_ i: Int, run: Int) -> Node {
        switch i {
        case 0: return triggers.isEmpty ? Node(title: "", sub: "", next: "") : triggers[run % triggers.count]
        case 1: return check
        case 2: return branch
        case 3: return actions.0
        default: return actions.1
        }
    }

    // MARK: - Drawing

    private func canvas(_ f: Frame, now: Date) -> some View {
        let sel = selected(f, now: now)
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return ZStack(alignment: .topLeading) {
            Color(hex: 0x141414)
            DotGrid().opacity(0.07)

            // the head: the name, and the status
            HStack {
                Text(name).font(.system(size: 11.5, weight: .semibold)).tracking(-0.1)
                Spacer()
                HStack(spacing: 5) {
                    SyncGlyph()
                        .frame(width: 11, height: 11)
                        .rotationEffect(.degrees(f.saving ? (f.ms.truncatingRemainder(dividingBy: 800) / 800 * 360) : 0))
                    Text(f.saving ? busy : status)
                }
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(f.saving ? Color(hex: 0x8D8A90) : statusTone)
                .animation(.easeInOut(duration: 0.25), value: f.saving)
            }
            .foregroundStyle(.white)
            .padding(.leading, 14)
            .padding(.trailing, 12)
            .frame(width: 396, height: 34)
            .background(Color.white.opacity(0.04))
            .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.06)).frame(height: 1) }

            plane(f, sel: sel, now: now).offset(y: 34)
            inspector(node(sel, run: f.run), kind: Self.kinds[sel], index: sel)
                .offset(x: 8, y: 276 - 8 - 26)
        }
        .frame(width: 396, height: 276, alignment: .topLeading)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.07), lineWidth: 1))
    }

    private func plane(_ f: Frame, sel: Int, now: Date) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<5, id: \.self) { i in
                nodeView(i, f: f, selected: sel == i)
            }
            // the connectors, over the nodes
            ZStack(alignment: .topLeading) {
                ForEach(0..<4, id: \.self) { e in
                    Self.edges[e].stroke(Color(hex: 0x3A3A3E), lineWidth: 1.3)
                }
                ZStack(alignment: .topLeading) {
                    ForEach(0..<4, id: \.self) { e in
                        Self.edges[e].trimmedPath(from: 0, to: f.fills[e])
                            .stroke(accent, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                    }
                }
                .animation(.easeInOut(duration: 0.45)) { $0.opacity(f.lit ? 1 : 0) }
                branchLabel(branchLabels.0, at: CGPoint(x: 267, y: 95))
                branchLabel(branchLabels.1, at: CGPoint(x: 267, y: 152))
                let at = f.token.map { Self.edges[$0.edge].trimmedPath(from: 0, to: max(0.0001, $0.at)).currentPoint ?? .zero }
                ZStack {
                    Circle().fill(accent.opacity(0.28)).frame(width: 16, height: 16)
                    Circle().fill(accent).frame(width: 6.8, height: 6.8)
                }
                .position(at ?? CGPoint(x: 76, y: 62))
                .animation(.easeInOut(duration: 0.18)) { $0.opacity(f.token == nil ? 0 : 1) }
            }
            .frame(width: 396, height: 210, alignment: .topLeading)
            .allowsHitTesting(false)
        }
        .frame(width: 396, height: 210, alignment: .topLeading)
    }

    private func branchLabel(_ text: String, at point: CGPoint) -> some View {
        Text(text)
            .font(.system(size: 6.4, weight: .medium))
            .foregroundStyle(Color(hex: 0x8D8A90))
            .padding(.horizontal, 4)
            .frame(height: 12)
            .background(Capsule().fill(Color(hex: 0x141414)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 0.8))
            .fixedSize()
            .position(point)
    }

    private func nodeView(_ i: Int, f: Frame, selected: Bool) -> some View {
        let n = node(i, run: f.run)
        let rect = Self.frames[i]
        let active = f.active == i
        let done = f.done & (1 << i) != 0
        // the active glyph beats: up 12% and back, once a second
        let beat = active && moving ? 1 + 0.12 * (0.5 - 0.5 * cos(2 * .pi * f.ms.truncatingRemainder(dividingBy: 1000) / 1000)) : 1
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return Button { pick(i) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    KindGlyph(kind: Self.kinds[i]).frame(width: 16, height: 16).scaleEffect(beat)
                    Text(n.title).font(.system(size: 11, weight: .semibold)).tracking(-0.1)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .padding(.trailing, 14)
                Text(n.sub).font(.system(size: 9.5)).foregroundStyle(Color(hex: 0x8A8A8A))
                    .lineLimit(1).minimumScaleFactor(0.85)
                if !n.chips.isEmpty {
                    HStack(spacing: 3) {
                        ForEach(n.chips, id: \.self) { chip in
                            Text(chip).font(.system(size: 8.5)).foregroundStyle(Color(hex: 0x8A8A8A))
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.06)))
                        }
                    }
                }
            }
            .foregroundStyle(.white)
            .padding(EdgeInsets(top: 8, leading: 9, bottom: 9, trailing: 9))
            .frame(width: rect.width, height: rect.height, alignment: .topLeading)
            // done: a tick springs into the top corner
            .overlay(alignment: .topTrailing) {
                ZStack {
                    Circle().fill(Color(hex: 0x1F9256))
                    Image(systemName: "checkmark").font(.system(size: 6.5, weight: .heavy)).foregroundStyle(.white)
                }
                .frame(width: 13, height: 13)
                .animation(reduce ? nil : .spring(response: 0.38, dampingFraction: 0.55)) { $0.scaleEffect(done ? 1 : 0.001) }
                .padding(.top, 9)
                .padding(.trailing, 8)
            }
            .background(shape.fill(selected ? accent.opacity(0.08) : Color(hex: 0x1E1E21)))
            .overlay(shape.strokeBorder(selected ? accent.mix(.white, 0.3) : .white.opacity(0.07), lineWidth: selected ? 1.5 : 1))
            // running: an accent ring with a soft halo round it
            .overlay(shape.inset(by: -1).stroke(accent, lineWidth: 2).opacity(active ? 1 : 0))
            .overlay(shape.inset(by: -4).stroke(accent.opacity(0.18), lineWidth: 4).opacity(active ? 1 : 0))
            .animation(reduce ? nil : .easeInOut(duration: 0.3), value: active)
            .animation(reduce ? nil : .easeInOut(duration: 0.3), value: selected)
        }
        .buttonStyle(NodePress(still: reduce))
        .accessibilityLabel("\(n.title): \(n.sub)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .offset(x: rect.minX, y: rect.minY)
    }

    private func inspector(_ n: Node, kind: Kind, index: Int) -> some View {
        HStack(spacing: 6) {
            KindGlyph(kind: kind).frame(width: 14, height: 14)
            Text(n.title).font(.system(size: 10.5, weight: .semibold))
            Text(n.sub).font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x8D8A90)).lineLimit(1)
            Spacer(minLength: 4)
            if !n.next.isEmpty {
                (Text("Next ").foregroundStyle(Color(hex: 0x8D8A90)) + Text(n.next).foregroundStyle(.white))
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
            }
        }
        .foregroundStyle(.white)
        .id(index)
        .transition(reduce ? .identity : .opacity.combined(with: .offset(y: 5)))
        .padding(.horizontal, 9)
        .frame(width: 380, height: 26)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(hex: 0x1E1E21)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.07), lineWidth: 1))
        .clipped()
        .animation(reduce ? nil : .timingCurve(0.3, 1.3, 0.5, 1, duration: 0.32), value: index)
        .accessibilityElement(children: .combine)
    }

    private func pick(_ i: Int) {
        pin = (i, Date.now.addingTimeInterval(6))
        if sound { Blip.shared.play([.init(f: 1320, to: 1180, d: 0.045, g: 0.04)]) }
    }
}

// MARK: - Pieces

private struct NodePress: ButtonStyle {
    var still: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !still ? 0.97 : 1)
            .animation(.timingCurve(0.3, 1.4, 0.5, 1, duration: 0.3), value: configuration.isPressed)
            .sensoryFeedback(.selection, trigger: configuration.isPressed) { _, down in down }
    }
}

/// The canvas's dots, 14 apart.
private struct DotGrid: View {
    var body: some View {
        Canvas { ctx, size in
            var y: CGFloat = 1
            while y < size.height {
                var x: CGFloat = 1
                while x < size.width {
                    ctx.fill(Path(ellipseIn: CGRect(x: x - 1, y: y - 1, width: 2, height: 2)), with: .color(.white))
                    x += 14
                }
                y += 14
            }
        }
        .allowsHitTesting(false)
    }
}

/// Two arrows round a circle: saved, or saving when it spins.
private struct SyncGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let s = size.width / 16
            var p = Path()
            p.addArc(center: CGPoint(x: 8 * s, y: 8 * s), radius: 4.8 * s, startAngle: .degrees(-20), endAngle: .degrees(-160), clockwise: true)
            p.addArc(center: CGPoint(x: 8 * s, y: 8 * s), radius: 4.8 * s, startAngle: .degrees(160), endAngle: .degrees(20), clockwise: true)
            p.move(to: CGPoint(x: 3.6 * s, y: 3.2 * s)); p.addLine(to: CGPoint(x: 3.6 * s, y: 5.8 * s)); p.addLine(to: CGPoint(x: 6.2 * s, y: 5.8 * s))
            p.move(to: CGPoint(x: 12.4 * s, y: 12.8 * s)); p.addLine(to: CGPoint(x: 12.4 * s, y: 10.2 * s)); p.addLine(to: CGPoint(x: 9.8 * s, y: 10.2 * s))
            ctx.stroke(p, with: .foreground, style: StrokeStyle(lineWidth: 1.5 * s, lineCap: .round, lineJoin: .round))
        }
    }
}

/// The node's little coloured well: a bolt, a tick, a fork or a play mark.
private struct KindGlyph: View {
    let kind: FlowCanvas.Kind
    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / 16
            ZStack {
                switch kind {
                case .trigger: RoundedRectangle(cornerRadius: 5 * s).fill(.white.opacity(0.16))
                case .check: Circle().fill(Color(hex: 0xF29A3E))
                case .branch: RoundedRectangle(cornerRadius: 5 * s).fill(Color(hex: 0x6E6AE8))
                case .action: RoundedRectangle(cornerRadius: 5 * s).fill(Color(hex: 0x3F7CF0))
                }
                Canvas { ctx, size in
                    let k = size.width / 16 * 0.82
                    let o = size.width * 0.09
                    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o + x * k, y: o + y * k) }
                    var p = Path()
                    switch kind {
                    case .trigger:
                        p.move(to: pt(9.2, 2.5)); p.addLine(to: pt(4.6, 9)); p.addLine(to: pt(7.9, 9))
                        p.addLine(to: pt(6.9, 13.5)); p.addLine(to: pt(11.4, 7)); p.addLine(to: pt(8.1, 7)); p.closeSubpath()
                        ctx.fill(p, with: .color(.white))
                    case .check:
                        p.move(to: pt(4.6, 8.3)); p.addLine(to: pt(6.8, 10.5)); p.addLine(to: pt(11.4, 5.7))
                        ctx.stroke(p, with: .color(.white), style: StrokeStyle(lineWidth: 1.8 * k, lineCap: .round, lineJoin: .round))
                    case .branch:
                        p.move(to: pt(4, 8)); p.addLine(to: pt(7.5, 8))
                        p.move(to: pt(7.5, 8)); p.addCurve(to: pt(12, 5), control1: pt(9, 8), control2: pt(9.1, 5))
                        p.move(to: pt(7.5, 8)); p.addCurve(to: pt(12, 11), control1: pt(9, 8), control2: pt(9.1, 11))
                        ctx.stroke(p, with: .color(.white), style: StrokeStyle(lineWidth: 1.5 * k, lineCap: .round))
                    case .action:
                        p.move(to: pt(6, 4.6)); p.addLine(to: pt(6, 11.4)); p.addLine(to: pt(11.4, 8)); p.closeSubpath()
                        ctx.fill(p, with: .color(.white))
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private extension Color {
    /// This colour mixed toward another, like CSS color-mix.
    func mix(_ other: Color, _ share: Double) -> Color {
        let a = UIColor(self), b = UIColor(other)
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return Color(red: r1 + (r2 - r1) * share, green: g1 + (g2 - g1) * share, blue: b1 + (b2 - b1) * share)
    }
}
