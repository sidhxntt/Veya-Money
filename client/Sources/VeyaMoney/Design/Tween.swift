import SwiftUI

/// One number easing from where it is now to a new target over a set time, after an optional delay,
/// on a cubic-bezier curve (overshoot allowed) — exactly what a CSS transition does. Retargeting
/// mid-flight starts from wherever it is at that moment, so nothing jumps. Read it every frame from a
/// TimelineView; nothing here asks SwiftUI to animate.
struct Tween {
    private(set) var from: Double
    private(set) var to: Double
    private var start = Date.distantPast
    private var duration = 0.0
    private var delay = 0.0
    private var curve = UnitCurve.linear

    init(_ value: Double) {
        from = value
        to = value
    }

    func value(at t: Date) -> Double {
        let elapsed = t.timeIntervalSince(start) - delay
        if elapsed <= 0 { return from }
        if duration <= 0 || elapsed >= duration { return to }
        return from + (to - from) * curve.value(at: elapsed / duration)
    }

    mutating func go(_ target: Double, at now: Date, duration: Double, delay: Double = 0, curve: UnitCurve) {
        guard target != to else { return }
        from = value(at: now)
        to = target
        start = now
        self.duration = duration
        self.delay = delay
        self.curve = curve
    }

    /// Straight there, no motion.
    mutating func set(_ target: Double) {
        from = target
        to = target
        duration = 0
        delay = 0
    }
}

extension UnitCurve {
    /// cubic-bezier(x1, y1, x2, y2), as in CSS.
    static func css(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> UnitCurve {
        .bezier(startControlPoint: UnitPoint(x: x1, y: y1), endControlPoint: UnitPoint(x: x2, y: y2))
    }
    /// CSS's "ease".
    static let cssEase = UnitCurve.css(0.25, 0.1, 0.25, 1)
}
