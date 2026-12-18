import SwiftUI

// MARK: - Drawers

// The app's own bottom drawer, used in place of system sheets. iOS 26 and later float short sheets above the
// bottom of the screen with a gap around them; a drawer sits on the bottom edge, edge to edge, with only its top
// corners rounded. It's shown in a see-through full-screen cover, so it covers the tab bar and anything open,
// carries the screen's environment, and can open covers, alerts and other drawers of its own.

/// How tall a drawer opens.
enum DrawerHeight: Equatable {
    /// Half the screen.
    case medium
    /// Nearly the whole screen, as a full sheet would.
    case large
}

extension EnvironmentValues {
    /// Closes the drawer this view is in, sliding it away; nil outside a drawer.
    @Entry var closeDrawer: DrawerCloser? = nil
}

struct DrawerCloser {
    let close: @MainActor () -> Void
    @MainActor func callAsFunction() { close() }
}

/// `dismiss` for a view shown in a drawer: slides the drawer away, or dismisses as usual anywhere else.
@MainActor @propertyWrapper
struct DismissDrawer: DynamicProperty {
    @Environment(\.dismiss) private var system
    @Environment(\.closeDrawer) private var drawer

    init() {}

    var wrappedValue: () -> Void {
        let drawer = drawer, system = system
        return { if let drawer { drawer() } else { system() } }
    }
}

/// The height the drawer's content asks for, if it fits itself to its content (`fitsSheetToContent`).
struct DrawerFitKey: PreferenceKey {
    static let defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) { value = value ?? nextValue() }
}

/// A fixed height the drawer's content asks for, and whether it can be dragged up to full height from there.
private struct DrawerHeightKey: PreferenceKey {
    static let defaultValue: DrawerSize? = nil
    static func reduce(value: inout DrawerSize?, nextValue: () -> DrawerSize?) { value = value ?? nextValue() }
}

private struct DrawerSize: Equatable {
    var height: DrawerHeight
    var expandable: Bool
}

/// The drawer's ground, when its content asks for one other than the card colour.
private struct DrawerBackgroundKey: PreferenceKey {
    static let defaultValue: Color? = nil
    static func reduce(value: inout Color?, nextValue: () -> Color?) { value = value ?? nextValue() }
}

/// Lets `drawer(isPresented:)` share the item-based drawer.
private struct DrawerFlag: Identifiable { let id = 0 }

extension View {
    /// Opens a drawer while `item` is set; closing it (drag, tap outside, or `dismiss`) sets it back to nil.
    func drawer<Item: Identifiable, Content: View>(item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        modifier(DrawerPresenter(item: item, drawerContent: content))
    }

    /// Opens a drawer while `isPresented` is true.
    func drawer<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        let flag = Binding<DrawerFlag?>(get: { isPresented.wrappedValue ? DrawerFlag() : nil },
                                        set: { isPresented.wrappedValue = $0 != nil })
        return drawer(item: flag) { _ in content() }
    }

    /// The drawer this view is in opens at a fixed height. Without this (or `fitsSheetToContent`) it opens large.
    func drawerHeight(_ height: DrawerHeight, expandable: Bool = false) -> some View {
        preference(key: DrawerHeightKey.self, value: DrawerSize(height: height, expandable: expandable))
    }

    /// The ground of the drawer this view is in.
    func drawerBackground(_ color: Color) -> some View {
        preference(key: DrawerBackgroundKey.self, value: color)
    }
}

private struct DrawerPresenter<Item: Identifiable, DrawerContent: View>: ViewModifier {
    @Binding var item: Item?
    let drawerContent: (Item) -> DrawerContent
    /// What the drawer shows: kept while it slides away after `item` is cleared.
    @State private var shown: Item?
    @State private var coverUp = false

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $coverUp, onDismiss: {
                // Dismissed some other way (a system `dismiss` from inside): let go of the item too.
                shown = nil
                if item != nil { item = nil }
            }) {
                if let shown {
                    DrawerChrome(isOpen: item != nil, close: { [binding = $item] in binding.wrappedValue = nil }, closed: finishClosing) {
                        drawerContent(shown)
                    }
                    .presentationBackground(.clear)
                }
            }
            .onChange(of: item?.id, initial: true) { _, id in
                guard id != nil, let item else { return }
                shown = item
                if !coverUp { withoutAnimation { coverUp = true } }
            }
    }

    /// The drawer has slid away: take the cover down at once (it's see-through, so nothing shows).
    private func finishClosing() {
        guard item == nil else { return }  // opened again while it was closing
        withoutAnimation { coverUp = false }
        shown = nil
    }

    private func withoutAnimation(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }
}

/// The dimmed screen and the drawer on its bottom edge.
private struct DrawerChrome<Content: View>: View {
    let isOpen: Bool
    let close: @MainActor @Sendable () -> Void
    let closed: () -> Void
    @ViewBuilder let content: Content

    @State private var raised = false
    @State private var drag: CGFloat = 0
    @State private var expanded = false
    @State private var fit: CGFloat?
    @State private var size: DrawerSize?
    @State private var background: Color?

    private let corner: CGFloat = 28

    var body: some View {
        ZStack {
            Color.black.opacity(raised ? 0.45 : 0)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { close() }
                .accessibilityHidden(true)

            GeometryReader { geo in
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    panel(height: height(in: geo.size.height))
                }
            }
        }
        .onAppear { withAnimation(.spring(duration: 0.42, bounce: 0.1)) { raised = true } }
        .onChange(of: isOpen) { _, open in
            if open {
                withAnimation(.spring(duration: 0.42, bounce: 0.1)) { raised = true; drag = 0 }
            } else {
                withAnimation(.smooth(duration: 0.28)) { raised = false } completion: { closed() }
            }
        }
        .accessibilityAction(.escape) { close() }
        .lockCovered()
    }

    /// The drawer's height: its content's own when it fits itself, else the fixed height it asked for.
    private func height(in available: CGFloat) -> CGFloat {
        let most = max(available - 10, 0)
        if let fit, size == nil { return min(fit, most) }
        switch (size?.height ?? .large, expanded) {
        case (.medium, false): return min(available * 0.55, most)
        default: return most
        }
    }

    private func panel(height: CGFloat) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: corner, topTrailingRadius: corner, style: .continuous)
        let ground = background ?? Theme.card
        let raised = raised, drag = drag
        return content
            .environment(\.closeDrawer, DrawerCloser(close: close))
            .frame(maxWidth: .infinity)
            .frame(height: height, alignment: .top)
            .clipShape(shape)
            .overlay(alignment: .top) { grabber }
            .background(ground.clipShape(shape).ignoresSafeArea(edges: .bottom))
            .onPreferenceChange(DrawerFitKey.self) { fit = $0 }
            .onPreferenceChange(DrawerHeightKey.self) { size = $0 }
            .onPreferenceChange(DrawerBackgroundKey.self) { background = $0 }
            // Off the bottom of the screen until raised; follows a drag down.
            .visualEffect { effect, proxy in
                effect.offset(y: raised ? drag : proxy.size.height + 80)
            }
            .animation(.snappy, value: height)
    }

    /// The handle at the top: drag down to close, or up to open fully when the drawer can.
    private var grabber: some View {
        Capsule()
            .fill(Color.primary.opacity(0.28))
            .frame(width: 36, height: 5)
            .padding(.top, 6)
            .frame(width: 140, height: 26, alignment: .top)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .onChanged { value in drag = max(value.translation.height, 0) }
                    .onEnded { value in
                        let down = value.translation.height, flung = value.predictedEndTranslation.height
                        if down > 110 || flung > 260 {
                            if size?.expandable == true && expanded {
                                withAnimation(.spring(duration: 0.4, bounce: 0.1)) { expanded = false; drag = 0 }
                            } else {
                                close()
                            }
                        } else {
                            withAnimation(.spring(duration: 0.4, bounce: 0.1)) {
                                if size?.expandable == true && (down < -50 || flung < -200) { expanded = true }
                                drag = 0
                            }
                        }
                    }
            )
            .accessibilityLabel("Close")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { close() }
    }
}
