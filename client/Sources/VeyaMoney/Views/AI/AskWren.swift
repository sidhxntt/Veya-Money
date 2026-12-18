import SwiftUI

// Wren on every insight: a line of its own under a card's numbers, and a tap that opens Wren already asking about
// that card. `FormCard(title:wren:)` puts the row inside the card; `AskWrenCard` is the same row on a tile of its own,
// for a pair of cards or a whole section.

/// The row: Wren's drop, its line, "Ask Wren" and the arrow.
struct AskWrenRow: View {
    @Environment(AppStore.self) private var store
    let topic: WrenTopic

    var body: some View {
        Button {
            Blip.shared.play([.init(f: 520, to: 880, d: 0.05, g: 0.04)])
            store.push(.askWren(topic))
        } label: {
            HStack(spacing: 11) {
                WrenMark()
                VStack(alignment: .leading, spacing: 2) {
                    Text(topic.take)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Till.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Ask Wren")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Till.ink2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                WrenGlyph.arrow
                    .stroke(Till.ink2, style: .wren(1.5))
                    .frame(width: 14, height: 14)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(TillPress(scale: 0.98))
        .accessibilityLabel("Wren: \(topic.take)")
        .accessibilityHint("Asks Wren: \(topic.question)")
    }
}

/// The row on its own tile.
struct AskWrenCard: View {
    let topic: WrenTopic

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        AskWrenRow(topic: topic)
            .padding(.horizontal, 16)
            .background(shape.fill(Till.tile))
            .overlay(shape.strokeBorder(.white.opacity(0.07), lineWidth: 0.5))
    }
}

/// Wren's drop, small and still: black glass lit from the top left, with the app's blue bouncing off the bottom.
struct WrenMark: View {
    var side: CGFloat = 26

    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [Color(hex: 0x5A5C66), Color(hex: 0x17181C), Color(hex: 0x050506)],
                                 center: UnitPoint(x: 0.34, y: 0.26), startRadius: 0, endRadius: side * 0.72))
            .overlay {
                Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.04), Till.toneColor],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}
