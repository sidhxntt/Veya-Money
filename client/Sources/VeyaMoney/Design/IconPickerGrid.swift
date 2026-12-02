import SwiftUI

/// Log a payment's picker: four across, a round dark well with a white line icon over each label;
/// the picked one turns into a white circle. Used for categories and income kinds wherever you pick one.
/// Callers put it on whatever card they sit in.
struct IconPickerGrid<Option: Identifiable & Hashable>: View {
    let options: [Option]
    let selected: Option?
    let symbol: (Option) -> String
    let label: (Option) -> String
    let onPick: (Option) -> Void
    var iconSize: CGFloat = 54

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 16) {
            ForEach(options) { option in
                let on = selected == option
                Button {
                    withAnimation(.snappy) { onPick(option) }
                    Blip.shared.play([.init(f: 520, d: 0.03, g: 0.03)])
                } label: {
                    VStack(spacing: 7) {
                        LineIcon(symbol: symbol(option), size: iconSize, selected: on)
                        Text(label(option))
                            .font(.system(size: 12, weight: on ? .semibold : .medium))
                            .foregroundStyle(on ? Till.ink : Till.ink2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(TillPress(scale: 0.94))
                .accessibilityLabel(label(option))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .environment(\.colorScheme, .dark)
        .sensoryFeedback(.selection, trigger: selected)
    }
}
