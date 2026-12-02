import SwiftUI

// Construct Design · heat-field, ported to SwiftUI. Its motion is tuned by hand: leave the physics.

/// A fire with no flames in it: a panel of heat that rises from a pale floor through orange and red
/// into black, and never sits still. Nothing here is a picture: a tiny image (52 × 40) is worked out
/// dot by dot every frame (thirty a second), one number per dot for how hot it is, read off a ramp of
/// colours, then stretched over the panel under a blur. Left alone, it breathes between two
/// temperatures. Reduce Motion: it holds still.
struct HeatField: View {
    enum Palette {
        case fire, gas, violet

    }

    var palette: Palette = .fire
    /// How fast the heat moves (0.4 to 2).
    var speed = 1.0
    /// Breathes between a low and a high reading by itself.
    var autoplay = true
    /// Start on the high breath instead of the low one, so fields side by side don't move together.
    var startHigh = false
    /// Stop working out frames (when it's out of sight).
    var paused = false

    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var sim = HeatSim()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: paused)) { ctx in
            let image = sim.frame(at: ctx.date, palette: palette, speed: speed, breathe: autoplay && !reduce,
                                  startHigh: startHigh, still: reduce)
            GeometryReader { geo in
                ZStack {
                    Color.black
                    if let image {
                        // stretched and blurred; it overhangs the panel so the blur has no soft border
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: geo.size.width * 1.12, height: geo.size.height * 1.12)
                            .blur(radius: 8)
                            .saturation(1.08)
                    }
                    LinearGradient(stops: [.init(color: .black.opacity(0.42), location: 0), .init(color: .clear, location: 0.3)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The field's working: the colour ramp, the tiny image's bytes, the clock and how hot it stands.
/// Not observed: the timeline asks it for a frame.
private final class HeatSim {
    static let fw = 52, fh = 40
    private typealias Stop = (Double, Double, Double, Double)
    private static let ramps: [HeatField.Palette: [Stop]] = [
        .fire: [(0, 0, 0, 0), (0.1, 26, 3, 2), (0.26, 92, 7, 5), (0.44, 196, 16, 10), (0.58, 240, 30, 10), (0.7, 255, 76, 12),
                (0.8, 255, 138, 18), (0.89, 255, 186, 60), (0.96, 250, 214, 142), (1, 247, 224, 180)],
        .gas: [(0, 0, 0, 0), (0.1, 1, 6, 16), (0.26, 3, 26, 62), (0.44, 8, 62, 138), (0.58, 18, 100, 214), (0.7, 40, 142, 238),
               (0.8, 84, 182, 244), (0.89, 142, 214, 240), (0.96, 200, 236, 238), (1, 228, 246, 240)],
        .violet: [(0, 0, 0, 0), (0.1, 12, 2, 20), (0.26, 44, 8, 70), (0.44, 106, 18, 144), (0.58, 168, 31, 180), (0.7, 224, 58, 160),
                  (0.8, 255, 106, 138), (0.89, 255, 165, 154), (0.96, 255, 212, 192), (1, 255, 232, 220)],
    ]
    /// Tongues: where across, how wide, how tall, how strong, how fast, where in its climb. The last two are dark.
    private static let tongues: [(Double, Double, Double, Double, Double, Double)] = [
        (0.16, 0.13, 0.2, 0.25, 0.05, 0.0), (0.74, 0.13, 0.24, 0.32, 0.043, 0.37), (0.46, 0.15, 0.2, 0.2, 0.058, 0.71),
        (0.92, 0.1, 0.22, 0.25, 0.037, 0.18), (0.05, 0.1, 0.2, 0.19, 0.047, 0.55), (0.6, 0.11, 0.17, -0.2, 0.027, 0.83),
        (0.3, 0.13, 0.15, -0.18, 0.021, 0.29),
    ]

    private var lut: [UInt8] = []
    private var lutFor: HeatField.Palette?
    private var pixels = [UInt8](repeating: 255, count: HeatSim.fw * HeatSim.fh * 4)
    private var clock = 0.0
    private var last: Date?
    /// The reading as a fraction of the span: where it's heading, and where it's drawn (following softly).
    private var want = 0.3
    private var have = 0.0
    private var nextBreath = Date.distantPast
    private var up = false
    private var image: CGImage?

    private func makeRamp(_ p: HeatField.Palette) {
        let stops = Self.ramps[p] ?? []
        var out = [UInt8](repeating: 0, count: 256 * 3)
        for i in 0..<256 {
            let v = Double(i) / 255
            var k = 0
            while k < stops.count - 2 && v > stops[k + 1].0 { k += 1 }
            let a = stops[k], b = stops[k + 1]
            let f = max(0, min(1, (v - a.0) / (b.0 - a.0)))
            out[i * 3] = UInt8(a.1 + (b.1 - a.1) * f)
            out[i * 3 + 1] = UInt8(a.2 + (b.2 - a.2) * f)
            out[i * 3 + 2] = UInt8(a.3 + (b.3 - a.3) * f)
        }
        lut = out
        lutFor = p
    }

    func frame(at now: Date, palette: HeatField.Palette, speed: Double, breathe: Bool, startHigh: Bool, still: Bool) -> CGImage? {
        if lutFor != palette { makeRamp(palette); up = startHigh; want = startHigh ? 0.86 : 0.3 }
        let dt = min(0.05, last.map { now.timeIntervalSince($0) } ?? 0)
        last = now
        clock += dt * max(0, speed)
        // by itself: it breathes between a low and a high reading, every 2.8 s
        if breathe && now >= nextBreath {
            if nextBreath != .distantPast { up.toggle(); want = up ? 0.86 : 0.3 }
            nextBreath = now.addingTimeInterval(2.8)
        }
        // it follows softly: 8% of the way each frame at thirty a second
        have += (want - have) * (still ? 1 : 1 - pow(0.92, dt * 30))
        let level = 0.34 + have * 0.72
        paint(level: level, t: still ? 7.3 : clock + 3)
        let data = Data(pixels) as CFData
        guard let provider = CGDataProvider(data: data) else { return image }
        image = CGImage(width: Self.fw, height: Self.fh, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: Self.fw * 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        return image
    }

    /// One frame: how hot every dot is, as a colour. `level` is how high the heat stands (0.3 low, 1 full).
    private func paint(level: Double, t: Double) {
        let fw = Self.fw, fh = Self.fh
        var o = 0
        for y in 0..<fh {
            let v = 1 - (Double(y) + 0.5) / Double(fh)
            for x in 0..<fw {
                let flat = (Double(x) + 0.5) / Double(fw)
                // the air shimmers: every row is pushed a little sideways, and the push climbs
                let u = flat + 0.034 * sin(v * 6.4 - t * 0.9 + flat * 3) + 0.015 * sin(v * 14.2 - t * 1.7 + 2)
                // the front: where the heat ends, a wavering line across the panel
                let front = level * (0.86 + 0.13 * sin(u * 7.3 + t * 0.5) + 0.09 * sin(u * 13.1 - t * 0.83 + 1.7)
                                     + 0.05 * sin(u * 21.7 + t * 1.31 + 4.1))
                let b = 1 - v / front
                var heat = b > 0 ? pow(b, 0.92) : 0
                for g in Self.tongues {
                    // each tongue climbs from the floor to the front, over and over
                    let p = (t * g.4 + g.5).truncatingRemainder(dividingBy: 1)
                    let cx = g.0 + 0.05 * sin(t * 0.33 + g.5 * 9)
                    let dx = (u - cx) / g.1
                    let dy = (v - p * front * 1.04) / (g.2 * (0.6 + level * 0.5))
                    heat += g.3 * sin(.pi * p) * (1 - p * 0.45) * exp(-(dx * dx + dy * dy))
                }
                let i = (heat <= 0 ? 0 : heat >= 1 ? 255 : Int(heat * 255)) * 3
                pixels[o] = lut[i]
                pixels[o + 1] = lut[i + 1]
                pixels[o + 2] = lut[i + 2]
                o += 4
            }
        }
    }
}
