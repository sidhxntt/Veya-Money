import SwiftUI

/// The landing: when a tab's home comes on screen, its parts arrive one after another, top to bottom.
/// Each rises 28 pt, grows from 97 % and fades in on a spring with no bounce (0.6 s), 70 ms after the
/// one before, so the screen builds itself as it slides in. It plays when you land on the tab (each
/// tab's home is made fresh then), not when you come back to it from a screen it opened. Reduce
/// Motion: a plain fade, in the same order.
private struct TabLanding: ViewModifier {
    let order: Int
    let rise: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var landed = false

    func body(content: Content) -> some View {
        content
            .opacity(landed ? 1 : 0)
            .scaleEffect(landed || reduce ? 1 : 0.97, anchor: .top)
            .offset(y: landed || reduce ? 0 : rise)
            .animation(reduce ? .easeOut(duration: 0.3).delay(Double(order) * 0.05)
                              : .spring(duration: 0.6, bounce: 0).delay(0.04 + Double(order) * 0.07),
                       value: landed)
            .onAppear { landed = true }
    }
}

extension View {
    /// One part of a tab's home landing, `order` places from the top (see `TabLanding`).
    func tabLanding(_ order: Int, rise: CGFloat = 28) -> some View {
        modifier(TabLanding(order: order, rise: rise))
    }
}
