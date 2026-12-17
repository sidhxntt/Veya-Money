import AVFoundation

/// The designs' tiny synthesized sounds (≤ 60 ms each), made on the phone the way the originals make
/// them in the browser: a sine, triangle or square tone that may glide from one pitch to another,
/// rising in a few milliseconds and dying away. Every sound the app makes goes through here, so
/// Settings › App sounds turns them all off. Ambient, so the silent switch
/// mutes them and other audio keeps playing.
@MainActor
final class Blip {
    static let shared = Blip()

    enum Wave { case sine, triangle, square }

    struct Tone {
        var f: Double
        /// Glides (exponentially) to this pitch over the tone.
        var to: Double? = nil
        var d = 0.04
        var g = 0.04
        var wave: Wave = .sine
        /// Starts this many seconds after the first tone.
        var at = 0.0
        /// A click instead of a tone: a burst of noise through a band-pass around `f`.
        var noise = false
    }

    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)
    private var wired = false

    private func ready() -> Bool {
        guard let format else { return false }
        if !wired {
            // Wren may already have the session recording; switching to ambient then would cut the microphone.
            let session = AVAudioSession.sharedInstance()
            if session.category != .playAndRecord {
                try? session.setCategory(.ambient, options: [.mixWithOthers])
            }
            for _ in 0..<4 {
                let p = AVAudioPlayerNode()
                engine.attach(p)
                engine.connect(p, to: engine.mainMixerNode, format: format)
                players.append(p)
            }
            wired = true
        }
        if !engine.isRunning {
            do { try engine.start() } catch { return false }
        }
        return true
    }

    /// Plays the tones together (each at its own `at`). `attack` is how long each takes to rise.
    func play(_ tones: [Tone], attack: Double = 0.004) {
        // Settings › App sounds
        guard AppStore.shared.settings.appSounds, !tones.isEmpty, ready(), let format else { return }
        let rate = format.sampleRate
        let length = tones.map { $0.at + min(0.06, $0.d) + 0.012 }.max() ?? 0.05
        let frames = AVAudioFrameCount(length * rate)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let out = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = frames
        for n in 0..<Int(frames) { out[n] = 0 }
        for tone in tones {
            let d = min(0.06, tone.d), g = min(0.06, tone.g)
            let start = Int(tone.at * rate), count = Int((d + 0.01) * rate)
            var phase = 0.0
            // the band-pass for noise (RBJ, constant 0 dB peak, Q 1.2)
            let w0 = 2 * Double.pi * tone.f / rate, alpha = sin(w0) / (2 * 1.2)
            let a0 = 1 + alpha, a1 = -2 * cos(w0), a2 = 1 - alpha
            var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
            for n in 0..<count {
                let at = start + n
                guard at < Int(frames) else { break }
                let time = Double(n) / rate
                let freq = tone.to.map { tone.f * pow($0 / tone.f, min(1, time / d)) } ?? tone.f
                phase += freq / rate
                phase -= phase.rounded(.down)
                var wave: Double
                switch tone.wave {
                case .sine: wave = sin(2 * .pi * phase)
                case .triangle: wave = 1 - 4 * abs(phase - 0.5)
                case .square: wave = phase < 0.5 ? 1 : -1
                }
                if tone.noise {
                    let x = Double.random(in: -1...1) * (1 - Double(n) / Double(count))
                    let y = (alpha * x - alpha * x2 - a1 * y1 - a2 * y2) / a0
                    x2 = x1; x1 = x; y2 = y1; y1 = y
                    wave = y * 2.5
                }
                // up to g in `attack`, then down to nothing by d (both exponential)
                let env: Double
                if time < attack {
                    env = 0.0001 * pow(g / 0.0001, time / attack)
                } else if time < d {
                    env = g * pow(0.0001 / g, (time - attack) / max(0.001, d - attack))
                } else {
                    env = 0
                }
                out[at] += Float(wave * env)
            }
        }
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        if !player.isPlaying { player.play() }
    }
}
