import AVFoundation
import Speech
import SwiftUI

// MARK: - Tokens

/// Wren: the assistant you watch at work, not a chat list. A drop of black ferrofluid
/// listens, works, writes and settles; under it sit what you said, the steps as they tick off, and the
/// answer, which types itself out and becomes a card you can keep. The motion is the design's, tuned by
/// hand: leave the physics. On the app's black (Till's ground and inks), so it sits with every other tab.
enum Wren {
    static var ink: Color { Till.ink }
    static var ink2: Color { Till.ink2 }
    static var ink3: Color { Till.ink3 }
    /// Text on the white pieces (the pill, Keep, the tile, the badge).
    static var paper: Color { Till.ground }
    static let line = Color.white.opacity(0.08)
    /// The one live colour (the app's blue): the waveform ring, the bounce light, the running step, the caret, the pill while listening.
    static var accent: Color { Till.toneColor }
    static let accentRGB: (r: Double, g: Double, b: Double) = (47.0 / 255, 107.0 / 255, 1)
    /// Quiet fills: the answer card, the second button, the suggestions.
    static var tile: Color { Till.tile }
    static let button = Color.white.opacity(0.08)

    /// cubic-bezier(.3, 1.4, .5, 1): presses, swaps and arrivals land with a little overshoot.
    static func spring(_ duration: Double) -> Animation { .timingCurve(0.3, 1.4, 0.5, 1, duration: duration) }
    /// cubic-bezier(.2, .9, .3, 1): each word blurring in.
    static let word = Animation.timingCurve(0.2, 0.9, 0.3, 1, duration: 0.32)

    /// The system face, as everywhere else in the app, at the design's fixed sizes.
    static func font(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight)
    }
}

enum WrenPhase: Equatable {
    case idle, listening, working, speaking, done, stopped
}

/// One word of a streamed answer; `breaks` starts a new line (the answer's own line breaks).
struct WrenWord: Hashable {
    let text: String
    let breaks: Bool

    static func split(_ text: String) -> [WrenWord] {
        var words: [WrenWord] = []
        for (n, line) in text.components(separatedBy: "\n").enumerated() {
            for (k, word) in line.split(separator: " ").enumerated() {
                words.append(WrenWord(text: String(word), breaks: n > 0 && k == 0))
            }
        }
        return words
    }
}

// MARK: - The request, step by step

/// Everything the screen does, in the order the design does it: hold and it listens (the words appear as
/// it hears them), let go and it works (the steps tick in), then it speaks (the answer streams in word by
/// word), then it is done (the answer becomes a card: Keep sends it to the tray).
@Observable @MainActor
final class WrenModel {
    enum Leaving { case none, keep, drop }

    private(set) var phase: WrenPhase = .idle
    /// What you said, and how many of its words are showing.
    private(set) var words: [String] = []
    private(set) var heard = 0
    private(set) var reply: ChatMessage?
    private(set) var answer: [WrenWord] = []
    private(set) var stepDone = 0
    /// Words of the answer showing.
    private(set) var said = 0
    private(set) var held = false
    private(set) var leaving: Leaving = .none
    /// What Stop interrupted.
    private(set) var before: WrenPhase = .working
    /// Replaces "Hold and say what you need." when the microphone needs something.
    private(set) var hint: String?
    /// Goes up when a card lands in the tray, so the badge pops.
    private(set) var bump = 0
    var reduced = false
    /// The insight or magazine story it's being asked about, pinned until you take it off or start a new chat.
    var topic: WrenTopic?

    @ObservationIgnored let drop = WrenDrop()
    /// Answers a question (the store's on-phone answers); the screen sets it.
    @ObservationIgnored var answerer: @MainActor (String) async -> ChatMessage = { ChatMessage(fromAI: true, text: $0) }
    /// The answer on its way (from the server it can take a moment).
    @ObservationIgnored private var asking: Task<Void, Never>?
    /// Puts a kept answer in the tray; the screen sets it.
    @ObservationIgnored var onKeep: @MainActor (ChatMessage) -> Void = { _ in }

    @ObservationIgnored private let ear = WrenEar()
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var micLive = false
    /// Which hold the ear's words belong to, so late words from an old one are dropped.
    @ObservationIgnored private var session = 0
    /// When the finger went down, to tell a tap from a hold.
    @ObservationIgnored private var pressedAt = Date.distantPast
    /// Let go, waiting for the recognizer's last words.
    private(set) var finishing = false

    static let deniedHint = "Turn on the microphone and speech recognition for Veya Money in Settings, or type."

    var steps: [String] { reply?.steps ?? [] }

    /// How long each step takes, 0.7 to 1.2 s like the design's.
    func stepTime(_ i: Int) -> Double { [0.7, 1.1, 0.9, 1.2, 0.8][i % 5] }

    var stepsTime: Double { steps.indices.reduce(0) { $0 + stepTime($1) } }

    var status: String {
        switch phase {
        case .idle: return "Ready"
        case .listening: return "Listening"
        case .working: return steps.isEmpty ? "Working" : "Working · \(min(steps.count, stepDone + 1)) of \(steps.count)"
        case .speaking: return "Writing"
        case .done: return "Done in \(String(format: "%.1f", stepsTime + Double(answer.count) * 0.074)) s"
        case .stopped: return "Stopped"
        }
    }

    var canStop: Bool { phase == .working || phase == .speaking || phase == .stopped }
    /// While it speaks or is done (or stopped while speaking) the steps fold into one line and the card shows.
    var folded: Bool { phase == .speaking || phase == .done || (phase == .stopped && before == .speaking) }
    var showsSteps: Bool { phase != .idle && phase != .listening }

    // MARK: Each frame

    func frame(_ now: Double) {
        drop.phase = phase
        drop.held = held
        drop.reduced = reduced
        drop.mic = micLive ? ear.level : nil
        drop.step(now: now)
    }

    // MARK: What you do

    /// Finger down on the drop or the pill: it listens. The screen answers at once; the microphone
    /// comes on a moment later off the main thread, and the words follow as they're recognized.
    func holdStart() {
        guard !held else { return }
        switch WrenEar.access {
        case .unknown:
            hint = "Allow the microphone, then hold again."
            Task { [weak self] in
                let granted = await WrenEar.ask()
                self?.hint = granted ? nil : Self.deniedHint
                if granted { self?.ear.prepare() }
            }
            return
        case .denied:
            hint = Self.deniedHint
            blip([.init(f: 300, to: 220, d: 0.05, g: 0.03)])
            return
        case .granted:
            break
        }
        reset()
        finishing = false
        session += 1
        let current = session
        pressedAt = .now
        micLive = true
        ear.start(heard: { [weak self] text, final in
            guard let self, self.session == current, self.phase == .listening else { return }
            self.hear(text, final: final)
        }, failed: { [weak self] in
            guard let self, self.session == current else { return }
            self.micLive = false
            self.held = false
            self.finishing = false
            self.phase = .idle
            self.hint = "Speech isn't available right now. Type instead."
        })
        phase = .listening
        held = true
        drop.energy = 0.6
        blip([.init(f: 520, to: 880, d: 0.05, g: 0.04)])
    }

    /// Typing instead: a line about holding no longer applies.
    func clearHint() { hint = nil }

    /// Moving the finger while you hold makes it louder.
    func move(_ distance: Double) {
        guard held else { return }
        drop.energy = min(1, drop.energy + distance / 60)
    }

    /// Finger up: it sends what it heard once the recognizer has the last words (or after a short wait).
    /// A quick tap says to hold; a hold with nothing heard says so, rather than going quiet.
    func holdEnd() {
        guard held else { return }
        held = false
        if micLive {
            if Date.now.timeIntervalSince(pressedAt) < 0.3 && words.isEmpty {
                ear.stop()
                micLive = false
                phase = .idle
                hint = "Keep holding while you talk, then let go."
                blip([.init(f: 300, to: 220, d: 0.05, g: 0.03)])
                return
            }
            finishing = true
            ear.finish()
            // the final words usually come within half a second; never wait longer than this
            later(1.4) { self.finishListening() }
        } else if heard < 2 {
            phase = .idle
            blip([.init(f: 300, to: 220, d: 0.05, g: 0.03)])
        } else {
            heard = words.count
            schedule()
        }
    }

    /// The recognizer is done (or the wait is over): send, or say nothing was heard.
    private func finishListening() {
        guard finishing else { return }
        finishing = false
        timer?.cancel()
        ear.stop()
        micLive = false
        if words.isEmpty {
            phase = .idle
            hint = "Didn't catch that. Hold and try again, or type."
            blip([.init(f: 300, to: 220, d: 0.05, g: 0.03)])
        } else {
            send()
        }
    }

    /// A question from a suggestion (`replay`: it "hears" it word by word first) or typed in.
    func ask(_ question: String, replay: Bool) {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if micLive {
            ear.stop()
            micLive = false
        }
        held = false
        finishing = false
        reset()
        words = text.split(separator: " ").map(String.init)
        blip([.init(f: 520, to: 880, d: 0.05, g: 0.04)])
        if replay {
            phase = .listening
            schedule()
        } else {
            send()
        }
    }

    /// Stop freezes it mid-step; Resume carries on.
    func stop() {
        switch phase {
        case .working, .speaking:
            before = phase
            phase = .stopped
            timer?.cancel()
            blip([.init(f: 420, to: 240, d: 0.06, g: 0.045)])
        case .stopped:
            phase = before
            blip([.init(f: 520, to: 780, d: 0.05, g: 0.04)])
            schedule()
        default:
            break
        }
    }

    /// Keep: the card flies into the tray and the count goes up.
    func keep() {
        guard phase == .done, leaving == .none, let reply else { return }
        leaving = .keep
        blip([.init(f: 300, to: 620, d: 0.06, g: 0.04)])
        later(0.52) {
            self.onKeep(reply)
            self.bump += 1
            self.blip([.init(f: 1480, d: 0.04, g: 0.04)])
            self.later(0.24) {
                self.phase = .idle
                self.reset(keepingLeaving: true)
            }
        }
    }

    /// The card drops away.
    func dismiss() {
        guard phase == .done, leaving == .none else { return }
        leaving = .drop
        blip([.init(f: 420, to: 200, d: 0.06, g: 0.04)])
        later(0.46) {
            self.phase = .idle
            self.reset(keepingLeaving: true)
        }
    }

    /// New chat: whatever it was doing stops, and the screen is Ready again.
    func newChat() {
        topic = nil
        guard phase != .idle || hint != nil else { return }
        if micLive {
            ear.stop()
            micLive = false
        }
        held = false
        finishing = false
        phase = .idle
        reset()
        blip([.init(f: 1500, d: 0.015, g: 0.025, noise: true)])
    }

    /// The screen went away (another screen opened on top): nothing listens behind it.
    func pause() {
        timer?.cancel()
        micLive = false
        ear.release()
        if phase == .listening {
            held = false
            finishing = false
            phase = .idle
            reset()
        }
    }

    /// Back on screen: whatever was running carries on, and the microphone is made ready for a press.
    func resume() {
        ear.prepare()
        schedule()
    }

    // MARK: The request, step by step

    private func hear(_ text: String, final: Bool) {
        let next = text.split(separator: " ").map(String.init)
        // an empty final (nothing more was recognized) keeps what was already heard
        if !next.isEmpty {
            words = next
            heard = words.count
        }
        if final && finishing { finishListening() }
    }

    private func send() {
        let question = words.joined(separator: " ")
        reply = nil
        answer = []
        heard = words.count
        stepDone = 0
        said = 0
        phase = .working
        blip([.init(f: 880, d: 0.045, g: 0.035), .init(f: 660, d: 0.05, g: 0.03, at: 0.07)])
        asking?.cancel()
        asking = Task { @MainActor in
            let reply = await answerer(question)
            guard !Task.isCancelled, phase == .working || phase == .stopped else { return }
            self.reply = reply
            answer = WrenWord.split(reply.text)
            if phase == .working { schedule() }
        }
    }

    /// It types the answer out, word by word.
    private func write() {
        phase = .speaking
        if reduced { said = answer.count }
        schedule()
    }

    /// The design's timers: one at a time, each moving the request on by one beat.
    private func schedule() {
        timer?.cancel()
        timer = nil
        switch phase {
        case .listening:
            guard !micLive else { return }
            if heard < words.count {
                later(held ? 0.15 : 0.19) {
                    self.heard += 1
                    self.schedule()
                }
            } else if !held {
                later(0.38) { self.send() }
            }
        case .working:
            // Still waiting for the answer: the drop keeps working until it comes.
            guard reply != nil else { return }
            if stepDone < steps.count {
                later(stepTime(stepDone)) {
                    self.stepDone += 1
                    self.blip([.init(f: 2100, d: 0.018, g: 0.03, noise: true)])
                    self.schedule()
                }
            } else {
                later(0.42) { self.write() }
            }
        case .speaking:
            if said < answer.count {
                later(0.074) {
                    self.said += 1
                    self.drop.pulse = 1
                    self.schedule()
                }
            } else {
                later(0.36) {
                    self.phase = .done
                    self.blip([.init(f: 784, d: 0.06, g: 0.04), .init(f: 1175, d: 0.06, g: 0.04, at: 0.09)])
                }
            }
        case .idle, .done, .stopped:
            break
        }
    }

    private func later(_ seconds: Double, _ body: @escaping @MainActor @Sendable () -> Void) {
        timer?.cancel()
        timer = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            if Task.isCancelled { return }
            body()
        }
    }

    /// Clears the request. After Keep or Dismiss the card is already gone, so it keeps `leaving` and
    /// leaves the screen without a flash; the next request clears it.
    private func reset(keepingLeaving: Bool = false) {
        timer?.cancel()
        timer = nil
        asking?.cancel()
        asking = nil
        words = []
        heard = 0
        reply = nil
        answer = []
        stepDone = 0
        said = 0
        if !keepingLeaving { leaving = .none }
        hint = nil
    }

    private func blip(_ tones: [Blip.Tone]) {
        Blip.shared.play(tones)
    }
}

// MARK: - The drop

/// The hero: one closed curve of 360 points whose radius is a base plus one term per state. The states'
/// weights ease towards 0 or 1, so it flows from one body to the next and never cuts; the base radius
/// sits on a spring, so every change of state lands with a little overshoot.
@MainActor
final class WrenDrop {
    static let height: CGFloat = 312
    private static let R = 84.0, CY = 152.0, N = 360, S = 26

    var phase: WrenPhase = .idle
    var held = false
    var reduced = false
    /// The microphone's level (0…1) while it really listens; nil when it plays words it was given.
    var mic: Double?
    var energy = 0.0
    var pulse = 0.0
    /// The two quiet rings round it; off where it's shown small (the Profile tile).
    var stage = true

    private var listen = 0.0, think = 0.0, speak = 0.0, done = 0.0, calm = 0.0
    private var scale = 0.84, vel = 0.0, tick = 0.0, time = 0.0, speech = 0.0, micEnv = 0.0, env = 0.0
    private var prev: Double?
    private var xs = [Double](repeating: 0, count: 360)
    private var ys = [Double](repeating: 0, count: 360)

    private static func target(_ phase: WrenPhase) -> Double {
        switch phase {
        case .idle: return 0.84
        case .listening: return 0.98
        case .working: return 0.88
        case .speaking: return 0.94
        case .done: return 0.80
        case .stopped: return 0.78
        }
    }

    /// A smooth, repeatable wobble in −1…1.
    private static func wob(_ x: Double) -> Double {
        sin(x * 1.7 + 1.3) * 0.5 + sin(x * 3.1 + 4.1) * 0.3 + sin(x * 5.3 + 0.7) * 0.2
    }

    func step(now: Double) {
        let dt = prev.map { min(0.05, max(0, now - $0)) } ?? 0
        prev = now
        if !reduced { time += dt * (phase == .stopped ? 0.15 : 1) }
        let ease = reduced ? 1 : 1 - exp(-dt * 7)
        listen += ((phase == .listening ? 1.0 : 0.0) - listen) * ease
        think += ((phase == .working ? 1.0 : 0.0) - think) * ease
        speak += ((phase == .speaking ? 1.0 : 0.0) - speak) * ease
        done += ((phase == .done ? 1.0 : 0.0) - done) * ease
        calm += ((phase == .stopped ? 1.0 : 0.0) - calm) * ease
        let target = Self.target(phase)
        if reduced {
            scale = target
            vel = 0
        } else {
            vel += ((target - scale) * 190 - vel * 13) * dt
            scale += vel * dt
        }
        tick += ((done > 0.6 ? 1.0 : 0.0) - tick) * (reduced ? 1 : 1 - exp(-dt * 9))
        energy *= exp(-dt * 3.2)
        pulse *= exp(-dt * 9)
        // Followed slowly: without a voice under it, a jolt on every word read as a judder. Each word
        // now adds to one smooth swell that breathes while the answer types out.
        speech += (pulse - speech) * (1 - exp(-dt * 6))
        // a voice: the microphone when it really listens, else syllables and breaths; the finger adds to it
        let syll = max(0, sin(time * 9.1) * 0.5 + sin(time * 14.3 + 1) * 0.3 + sin(time * 3.3 + 2) * 0.35 + 0.35)
        if let mic {
            micEnv += (mic - micEnv) * (1 - exp(-dt * 18))
            env = reduced ? 0.7 : min(1, micEnv * 1.15 + syll * 0.12 + energy * 0.75)
        } else {
            micEnv = 0
            env = reduced ? 0.7 : min(1, syll * (held ? 0.55 : 0.8) + energy * 0.75)
        }
    }

    func draw(_ ctx: inout GraphicsContext, width: Double) {
        let R = Self.R, CY = Self.CY, N = Self.N, S = Self.S
        let CX = width / 2
        let r0 = R * scale
        let (ar, ag, ab) = Wren.accentRGB
        func accent(_ opacity: Double) -> Color { Color(.sRGB, red: ar, green: ag, blue: ab, opacity: opacity) }
        func ink(_ opacity: Double) -> Color { .white.opacity(opacity) }
        func circle(_ c: CGPoint, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)) }
        let center = CGPoint(x: CX, y: CY)

        // the stage: two quiet rings; while listening the inner one is the waveform
        if stage {
            for rr in [R * 1.52, R * 1.78] {
                ctx.stroke(circle(center, rr), with: .color(ink(0.07)), lineWidth: 1)
            }
        }
        if listen > 0.02 {
            var wave = Path()
            for i in 0...180 {
                let a = Double(i) / 180 * 2 * .pi
                let v = Self.wob(cos(a) * 3.1 + sin(a * 2) * 2.3 + time * 6) * sin(a * 24 + time * 9)
                let rr = R * 1.52 + v * env * 13 * listen
                let p = CGPoint(x: CX + cos(a) * rr, y: CY + sin(a) * rr)
                if i == 0 { wave.move(to: p) } else { wave.addLine(to: p) }
            }
            ctx.stroke(wave, with: .color(accent(0.9 * listen)), lineWidth: 1.6)
        }

        // on black the floor glows a little where it sits, instead of a shadow
        var floor = ctx
        floor.translateBy(x: 0, y: CY + R * 1.24)
        floor.scaleBy(x: 1, y: 0.13)
        floor.fill(circle(CGPoint(x: CX, y: 0), r0 * 1.25),
                   with: .radialGradient(Gradient(colors: [ink(0.09), ink(0)]),
                                         center: CGPoint(x: CX, y: 0), startRadius: 0, endRadius: r0 * 1.25))

        // the body: one closed curve, every state adds its own term
        let loose = 1 - done
        let rot = time * 0.22
        let orbit = (0..<3).map { j -> Double in
            let o = time * 1.55 + Double(j) * 2 * .pi / 3 + sin(time * 0.9 + Double(j)) * 0.35
            let wrapped = o.truncatingRemainder(dividingBy: 2 * .pi)
            return wrapped < 0 ? wrapped + 2 * .pi : wrapped
        }
        for i in 0..<N {
            let a = Double(i) / Double(N) * 2 * .pi
            var r = r0
            r += loose * (1 - calm * 0.7) * (2.4 * sin(2 * a + time * 0.7) + 1.7 * sin(3 * a - time * 0.5))
            if listen > 0.01 {
                let amp = 0.5 + 0.5 * Self.wob(cos(a) * 2.2 + sin(a * 2) * 1.7 + time * 3.4)
                let spike = pow(0.5 + 0.5 * cos(Double(S) * (a + rot)), 2.6)
                r += listen * loose * (r0 * 0.5 * env * (0.25 + 0.75 * amp) * spike - r0 * 0.1 * env)
            }
            if think > 0.01 {
                var bulge = 0.0
                for o in orbit {
                    var d = abs(a - o)
                    if d > .pi { d = 2 * .pi - d }
                    bulge += exp(-(d * d) / 0.05)
                }
                r += think * loose * (7 * sin(3 * a - time * 2.6) + 4 * sin(5 * a + time * 1.9) + 2.5 * sin(2 * a - time * 3.3) + bulge * 9)
            }
            if speak > 0.01 {
                r += speak * loose * (speech * 11 + speech * 4 * sin(2 * a + time * 2) + 3 * sin(3 * a - time * 1.6))
            }
            xs[i] = CX + cos(a) * r
            ys[i] = CY + sin(a) * r
        }
        var shape = Path()
        shape.move(to: CGPoint(x: xs[0], y: ys[0]))
        for i in 1..<N { shape.addLine(to: CGPoint(x: xs[i], y: ys[i])) }
        shape.closeSubpath()

        // black glass, lit from the upper left (a touch lighter than on white, so it reads on black)
        func gloss(_ c: CGPoint, _ rad: Double) -> GraphicsContext.Shading {
            .radialGradient(Gradient(stops: [.init(color: Color(hex: 0x6A7083), location: 0),
                                             .init(color: Color(hex: 0x2A2D37), location: 0.2),
                                             .init(color: Color(hex: 0x111217), location: 0.55),
                                             .init(color: .black, location: 1)]),
                            center: CGPoint(x: c.x - rad * 0.36, y: c.y - rad * 0.46), startRadius: 0, endRadius: rad * 1.75)
        }
        func ellipse(_ g: GraphicsContext, _ c: CGPoint, _ rx: Double, _ ry: Double, _ angle: Double, _ color: Color) {
            var e = g
            e.translateBy(x: c.x, y: c.y)
            e.rotate(by: .radians(angle))
            e.fill(Path(ellipseIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2)), with: .color(color))
        }

        // the three droplets that pinch off while it thinks (they sink back in when it stops)
        if think > 0.03 {
            for (j, o) in orbit.enumerated() {
                let rho = r0 * 0.5 + think * (r0 * 0.92 + 5 * sin(time * 2.1 + Double(j) * 2))
                let rad = (6.5 + Double(j) * 2.2) * min(1, think * 1.4)
                let c = CGPoint(x: CX + cos(o) * rho, y: CY + sin(o) * rho)
                ctx.fill(circle(c, rad), with: gloss(c, rad))
                ellipse(ctx, CGPoint(x: c.x - rad * 0.3, y: c.y - rad * 0.38), rad * 0.3, rad * 0.17, -0.6, .white.opacity(0.7))
            }
        }
        ctx.fill(shape, with: gloss(center, r0))

        var inside = ctx
        inside.clip(to: shape)
        // ridges running up each spike
        if listen > 0.03 {
            for j in 0..<S {
                let a = Double(j) / Double(S) * 2 * .pi - rot
                let amp = 0.5 + 0.5 * Self.wob(cos(a) * 2.2 + sin(a * 2) * 1.7 + time * 3.4)
                let lit = 0.5 + 0.5 * cos(a + 2.3) // the light comes from the upper left
                let alpha = (0.1 + 0.5 * lit) * env * amp * listen
                if alpha < 0.004 { continue }
                let from = CGPoint(x: CX + cos(a) * r0 * 0.55, y: CY + sin(a) * r0 * 0.55)
                var ridge = Path()
                ridge.move(to: from)
                ridge.addLine(to: CGPoint(x: CX + cos(a) * r0 * 1.5, y: CY + sin(a) * r0 * 1.5))
                inside.stroke(ridge,
                              with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(alpha)]),
                                                    startPoint: from,
                                                    endPoint: CGPoint(x: CX + cos(a) * r0 * 1.35, y: CY + sin(a) * r0 * 1.35)),
                              style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            }
        }
        // bounce light in the accent, from the lower right
        let live = max(listen, think * 0.75, speak * 0.6)
        let bounce = CGPoint(x: CX + r0 * 0.62, y: CY + r0 * 0.72)
        inside.blendMode = .plusLighter
        inside.fill(Path(CGRect(x: 0, y: 0, width: width, height: Double(Self.height))),
                    with: .radialGradient(Gradient(colors: [accent(0.3 + 0.5 * live), accent(0)]),
                                          center: bounce, startRadius: 0, endRadius: r0 * 1.05))
        // the window in it: a soft highlight and a hard glint that drift with the surface
        let hx = CX - r0 * 0.36 + sin(time * 0.8) * 3, hy = CY - r0 * 0.44 + cos(time * 0.6) * 2
        var soft = inside
        soft.translateBy(x: hx, y: hy)
        soft.rotate(by: .radians(-0.62))
        soft.scaleBy(x: 1, y: 0.56)
        soft.fill(Path(CGRect(x: -r0, y: -r0, width: r0 * 2, height: r0 * 2)),
                  with: .radialGradient(Gradient(stops: [.init(color: .white.opacity(0.62), location: 0),
                                                         .init(color: .white.opacity(0.16), location: 0.45),
                                                         .init(color: .white.opacity(0), location: 1)]),
                                        center: .zero, startRadius: 0, endRadius: r0 * 0.52))
        inside.blendMode = .normal
        ellipse(inside, CGPoint(x: hx - r0 * 0.06, y: hy - r0 * 0.05), r0 * 0.12, r0 * 0.052, -0.62, .white.opacity(0.92))

        // a thin rim so the edge reads as liquid, and against the black
        ctx.stroke(shape, with: .color(.white.opacity(0.14)), lineWidth: 1)

        // done: the tick draws itself
        if tick > 0.01 {
            let pts: [(Double, Double)] = [(-0.34, 0.03), (-0.09, 0.27), (0.37, -0.25)]
            let l1 = hypot(0.25, 0.24), l2 = hypot(0.46, 0.52), p = tick * (l1 + l2)
            func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: CX + x * r0, y: CY + y * r0) }
            var mark = Path()
            mark.move(to: at(pts[0].0, pts[0].1))
            let a1 = min(1, p / l1)
            mark.addLine(to: at(pts[0].0 + (pts[1].0 - pts[0].0) * a1, pts[0].1 + (pts[1].1 - pts[0].1) * a1))
            if p > l1 {
                let a2 = min(1, (p - l1) / l2)
                mark.addLine(to: at(pts[1].0 + (pts[2].0 - pts[1].0) * a2, pts[1].1 + (pts[2].1 - pts[1].1) * a2))
            }
            ctx.stroke(mark, with: .color(.white), style: StrokeStyle(lineWidth: 7.5, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - Hearing

/// The microphone through Apple's speech recognizer, plus the input level that makes the drop bristle.
/// Not on the main actor on purpose: starting the microphone means switching the audio session and
/// starting an engine, which takes a few hundred milliseconds, so it all runs on its own serial queue and
/// the press shows at once. The tap and the recognizer call back on their own threads; what they touch
/// sits behind a lock.
final class WrenEar: @unchecked Sendable {
    enum Access { case unknown, granted, denied }

    private let queue = DispatchQueue(label: "in.veyastudio.veyamoney.wren-ear", qos: .userInitiated)
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var tapped = false
    private var prepared = false
    private var rawLevel = 0.0
    /// Which start the recognizer's answers belong to, so a cancelled one can't speak for the next.
    private var run = 0

    var level: Double { lock.withLock { rawLevel } }

    static var access: Access {
        let speech = SFSpeechRecognizer.authorizationStatus()
        let mic = AVAudioApplication.shared.recordPermission
        if speech == .denied || speech == .restricted || mic == .denied { return .denied }
        if speech == .authorized && mic == .granted { return .granted }
        return .unknown
    }

    /// Asks for speech recognition, then the microphone.
    static func ask() async -> Bool {
        let speech = await withCheckedContinuation { (answer: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { answer.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    /// While Wren is on screen: the recognizer is made and the session can record, so a press only has to
    /// turn the microphone on. Nothing records until `start`.
    func prepare() {
        queue.async { [self] in
            guard !prepared, Self.access == .granted else { return }
            if recognizer == nil {
                recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
            }
            try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .mixWithOthers])
            prepared = true
        }
    }

    /// Starts listening. `heard` gets the words so far and whether they're final, on the main actor;
    /// `failed` if the microphone or the recognizer couldn't start.
    func start(heard: @escaping @MainActor @Sendable (String, Bool) -> Void,
               failed: @escaping @MainActor @Sendable () -> Void) {
        queue.async { [self] in
            if !begin(heard: heard) {
                tearDown()
                Task { @MainActor in failed() }
            }
        }
    }

    /// Stops the microphone but lets the recognizer finish the last words (they arrive as final).
    func finish() {
        queue.async { [self] in endAudio() }
    }

    /// Stops listening at once, dropping anything still on its way.
    func stop() {
        queue.async { [self] in tearDown() }
    }

    /// Wren left the screen: stop, and hand the audio back to the app's sounds.
    func release() {
        queue.async { [self] in
            tearDown()
            guard prepared else { return }
            prepared = false
            try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        }
    }

    // MARK: On the queue

    private func begin(heard: @escaping @MainActor @Sendable (String, Bool) -> Void) -> Bool {
        tearDown()
        if recognizer == nil {
            recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        }
        guard let recognizer, recognizer.isAvailable else {
            Log.wren.notice("Speech recognizer unavailable")
            return false
        }
        let audio = AVAudioSession.sharedInstance()
        do {
            if audio.category != .playAndRecord {
                try audio.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .mixWithOthers])
            }
            try audio.setActive(true)
        } catch {
            Log.wren.error("Couldn't open the microphone: \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)")
            return false
        }
        prepared = true
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .search
        request.addsPunctuation = true
        // On the iPhone when it can: words show sooner, and it works without a connection.
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            Log.wren.error("The microphone has no input format")
            return false
        }
        lock.withLock { self.request = request }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.take(buffer)
        }
        tapped = true
        engine.prepare()
        do {
            try engine.start()
        } catch {
            Log.wren.error("The microphone didn't start: \((error as NSError).code, privacy: .public)")
            return false
        }
        let current = lock.withLock { run += 1; return run }
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self, self.lock.withLock({ self.run == current }) else { return }
            if let result {
                let text = result.bestTranscription.formattedString
                let final = result.isFinal
                Task { @MainActor in heard(text, final) }
            } else if let error {
                let error = error as NSError
                // 1110 is "no speech detected": an empty hold, not a fault.
                if error.code != 1110 && error.code != 216 {
                    Log.wren.notice("Speech recognition ended: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
                }
                Task { @MainActor in heard("", true) }
            }
        }
        return true
    }

    private func endAudio() {
        if engine.isRunning { engine.stop() }
        if tapped {
            engine.inputNode.removeTap(onBus: 0)
            tapped = false
        }
        lock.withLock {
            request?.endAudio()
            rawLevel = 0
        }
    }

    private func tearDown() {
        endAudio()
        lock.withLock {
            run += 1
            request = nil
        }
        task?.cancel()
        task = nil
    }

    /// On the audio thread: feeds the recognizer and measures how loud it is.
    private func take(_ buffer: AVAudioPCMBuffer) {
        let request = lock.withLock { self.request }
        request?.append(buffer)
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
        let count = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<count { sum += data[i] * data[i] }
        let rms = sqrt(sum / Float(count))
        let db = 20 * log10(max(rms, 0.000_01))
        let level = Double(min(1, max(0, (db + 52) / 40)))
        lock.withLock { rawLevel = level }
    }
}

// MARK: - Pieces

/// Words that wrap like text but arrive one by one (each blurs in). `WrenBreak` starts a new line.
struct WrenFlow: Layout {
    var space: CGFloat
    var line: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let laid = arrange(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? laid.width, height: laid.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let laid = arrange(bounds.width, subviews)
        for (i, point) in laid.points.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                              anchor: .topLeading, proposal: .unspecified)
        }
    }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
        var points: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if !points.isEmpty && (view[WrenBreak.self] || x + size.width > width) {
                x = 0
                y += line
            }
            points.append(CGPoint(x: x, y: y + (line - size.height) / 2))
            widest = max(widest, x + size.width)
            x += size.width + space
        }
        return (points, widest, points.isEmpty ? 0 : y + line)
    }
}

struct WrenBreak: LayoutValueKey {
    static let defaultValue = false
}

/// Rises into place from `y` below, out of a blur.
struct WrenRise: ViewModifier {
    var y: CGFloat
    var blur: CGFloat
    var opacity: Double

    func body(content: Content) -> some View {
        content.blur(radius: blur).opacity(opacity).offset(y: y)
    }
}

extension AnyTransition {
    static func wrenRise(y: CGFloat, blur: CGFloat) -> AnyTransition {
        .modifier(active: WrenRise(y: y, blur: blur, opacity: 0), identity: WrenRise(y: 0, blur: 0, opacity: 1))
    }
}

struct WrenPress: ButtonStyle {
    var scale: CGFloat = 0.94

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(Wren.spring(0.3), value: configuration.isPressed)
    }
}

/// The design's line icons, drawn from its SVG paths in their own boxes.
enum WrenGlyph: Shape {
    case speaker, waves, mute, keyboard, bookmark, keep, micBody, micStand, stop, play, arrow, tick

    private var box: CGFloat {
        switch self {
        case .speaker, .waves, .mute, .keyboard, .bookmark: return 24
        case .micBody, .micStand, .stop, .play: return 20
        case .keep, .tick: return 18
        case .arrow: return 16
        }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        func arc(from start: CGPoint, center: CGPoint, radius: CGFloat, degrees: Double) {
            p.move(to: start)
            p.addArc(center: center, radius: radius, startAngle: .degrees(-degrees), endAngle: .degrees(degrees), clockwise: false)
        }
        switch self {
        case .speaker:
            p.addLines([pt(4.5, 9.5), pt(4.5, 14.5), pt(7.8, 14.5), pt(12.5, 18.3), pt(12.5, 5.7), pt(7.8, 9.5)])
            p.closeSubpath()
        case .waves:
            arc(from: pt(15.8, 9), center: pt(12.86, 12), radius: 4.2, degrees: 45.6)
            arc(from: pt(18.3, 6.6), center: pt(12.95, 12), radius: 7.6, degrees: 45.3)
        case .mute:
            p.move(to: pt(16, 9.5)); p.addLine(to: pt(21, 14.5))
            p.move(to: pt(21, 9.5)); p.addLine(to: pt(16, 14.5))
        case .keyboard:
            p.addRoundedRect(in: CGRect(x: 3, y: 6.5, width: 18, height: 11), cornerSize: CGSize(width: 3, height: 3))
            for x in [7, 10.3, 13.7, 17] as [CGFloat] {
                p.move(to: pt(x, 10.2)); p.addLine(to: pt(x + 0.01, 10.2))
            }
            p.move(to: pt(8.5, 13.8)); p.addLine(to: pt(15.5, 13.8))
        case .bookmark:
            p.addLines([pt(6, 4.5), pt(18, 4.5), pt(18, 19.5), pt(12, 15.3), pt(6, 19.5)])
            p.closeSubpath()
        case .keep:
            p.addLines([pt(5, 3.2), pt(13, 3.2), pt(13, 14.8), pt(9, 11.9), pt(5, 14.8)])
            p.closeSubpath()
        case .micBody:
            p.addRoundedRect(in: CGRect(x: 7, y: 2.5, width: 6, height: 10), cornerSize: CGSize(width: 3, height: 3))
        case .micStand:
            p.move(to: pt(15.8, 9.6))
            p.addArc(center: pt(10, 9.6), radius: 5.8, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
            p.move(to: pt(10, 15.4)); p.addLine(to: pt(10, 17.8))
        case .stop:
            p.addRoundedRect(in: CGRect(x: 5, y: 5, width: 10, height: 10), cornerSize: CGSize(width: 2.6, height: 2.6))
        case .play:
            p.addLines([pt(6.5, 4.2), pt(6.5, 15.8), pt(16, 10)])
            p.closeSubpath()
        case .arrow:
            p.move(to: pt(4, 12)); p.addLine(to: pt(12, 4))
            p.move(to: pt(6, 4)); p.addLine(to: pt(12, 4)); p.addLine(to: pt(12, 10))
        case .tick:
            p.addLines([pt(5.6, 9.3), pt(7.9, 11.6), pt(12.5, 6.6)])
        }
        let s = min(rect.width, rect.height) / box
        return p.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: s, y: s))
    }
}

extension StrokeStyle {
    /// The design's icon line, round at the ends and corners.
    static func wren(_ width: CGFloat) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }
}
