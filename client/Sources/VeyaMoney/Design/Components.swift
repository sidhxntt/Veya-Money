import SwiftUI

// MARK: - Avatars & icons

struct Avatar: View {
    var text: String
    var swatch: Swatch
    var size: CGFloat = 42
    var dot: Color? = nil
    var square = false
    /// When this resolves to an avatar image the memoji is shown instead of the initials.
    var gender: Gender? = nil
    @Environment(\.till) private var till
    /// Light only inside a picked (white) tile: the initials turn dark so they never vanish.
    @Environment(\.colorScheme) private var scheme

    private var shape: AnyShape {
        square ? AnyShape(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)) : AnyShape(Circle())
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            shape
                // A memoji stands on nothing: no disc behind it, for you or anyone else. Initials keep theirs.
                .fill(gender?.avatarAsset != nil ? Color.clear
                      : till ? (scheme == .light ? Color.black.opacity(0.07) : Color.white.opacity(0.08)) : swatch.bg)
                .frame(width: size, height: size)
                .overlay {
                    if let asset = gender?.avatarAsset {
                        Image(asset)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Text(text)
                            .font(.system(size: size * 0.34, weight: till ? .semibold : .bold))
                            .foregroundStyle(till ? (scheme == .light ? Till.ground : Till.ink) : swatch.fg)
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                    }
                }
                .clipShape(shape)
                .overlay { if till && gender?.avatarAsset == nil { shape.stroke(Color.white.opacity(0.1), lineWidth: 0.5) } }
            if let dot {
                Circle()
                    .fill(dot)
                    .frame(width: 14, height: 14)
                    .overlay(Circle().stroke(till ? Till.ground : Theme.card, lineWidth: 2))
                    .offset(x: 2, y: 2)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Avatar for someone in the ledger. Resolves their colour and memoji from the store.
struct PersonAvatar: View {
    @Environment(AppStore.self) private var store
    var personID: String
    var size: CGFloat = 42
    var dot: Color? = nil

    var body: some View {
        Avatar(text: store.initials(personID),
               swatch: store.swatch(person: personID),
               size: size,
               dot: dot,
               gender: store.gender(personID))
    }
}

/// A tab's own heading, top left, the way Groups has it: 35 pt bold, white, in the tab's own typeface.
struct TabHeading: View {
    let title: String
    var font: Font = .system(size: 35, weight: .bold)
    var leading: CGFloat = 22

    var body: some View {
        Text(title)
            .font(font)
            .tracking(-0.98)
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .accessibilityAddTraits(.isHeader)
            .padding(.leading, leading)
            .frame(maxWidth: .infinity, maxHeight: 44, alignment: .leading)
    }
}

struct IconCircleButton: View {
    var systemName: String
    var label: String
    var background: Color = Theme.card
    var foreground: Color = Theme.ink
    var size: CGFloat = 44
    var outlined = true
    var action: () -> Void
    @Environment(\.till) private var till

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: till ? .regular : .semibold))
                .foregroundStyle(till ? Till.ink : foreground)
                .frame(width: size, height: size)
                .background(Circle().fill(till ? Color.white.opacity(0.08) : background))
                .overlay(Circle().strokeBorder(till ? Color.white.opacity(0.1) : outlined ? Theme.outlineColor : Color.clear,
                                               lineWidth: till ? 0.5 : Theme.outline))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: - Buttons & chips

struct PrimaryButton: View {
    /// The line under a form's button while it can't be pressed yet.
    static let fillHint = "Fill in the details above to continue."

    var title: String
    var enabled = true
    /// Shown under the button while it's disabled, saying what's still needed.
    var hint: String? = nil
    var action: () -> Void
    @Environment(\.till) private var till

    var body: some View {
        VStack(spacing: 10) {
            Button(action: action) {
                Text(title)
                    .font(.system(size: till ? 17 : 16, weight: .semibold))
                    // Disabled on a dark screen: a faint pill with grey type you can still read. Fading the whole white
                    // button to 35% left near-black type on dark grey ("Save changes" on Edit profile all but vanished).
                    .foregroundStyle(till ? (enabled ? Till.ground : Till.ink2) : Theme.onInk)
                    .frame(maxWidth: .infinity, minHeight: till ? 56 : 54)
                    .background(Capsule().fill(till ? (enabled ? Till.ink : Color.white.opacity(0.1)) : enabled ? Theme.ink : Theme.tabIdle))
                    .overlay { if !till { Capsule().strokeBorder(Theme.outlineColor, lineWidth: Theme.outline) } }
                    .overlay { if till && !enabled { Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5) } }
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            if !enabled, let hint {
                FormHint(text: hint)
            }
        }
        .animation(.snappy, value: enabled)
    }
}

/// "Fill in the details above to continue." under a form's main button.
struct FormHint: View {
    var text: String = PrimaryButton.fillHint

    var body: some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(Theme.body)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .fixedSize(horizontal: false, vertical: true)
            .transition(.opacity)
    }
}

enum SmallButtonStyle {
    case dark, outline, done, lime
}

struct SmallButton: View {
    var title: String
    var style: SmallButtonStyle = .dark
    var height: CGFloat = 34
    var action: () -> Void
    @Environment(\.till) private var till

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(till ? (style == .dark || style == .lime ? Till.ground : style == .done ? Till.ink2 : Till.ink) : foreground)
                .padding(.horizontal, 14)
                .frame(height: height)
                .background(Capsule().fill(till ? (style == .dark || style == .lime ? Till.ink : Till.tile) : background))
                .overlay(Capsule().strokeBorder(till ? Color.white.opacity(style == .dark || style == .lime ? 0 : 0.1) : style == .done ? Color(hex: 0xD5D8DE) : Theme.ink,
                                                lineWidth: till ? 0.5 : 1.5))
        }
        .buttonStyle(.plain)
    }

    private var background: Color {
        switch style {
        case .dark: return Theme.ink
        case .outline, .done: return Theme.card
        case .lime: return Theme.lime
        }
    }

    private var foreground: Color {
        switch style {
        case .dark: return Theme.onInk
        case .outline: return Theme.ink
        case .done: return Theme.subtle
        case .lime: return Theme.limeInk
        }
    }

}

struct ChipButton: View {
    var label: String
    var selected: Bool
    var action: () -> Void
    @Environment(\.ember) private var ember
    @Environment(\.till) private var till

    var body: some View {
        Button(action: action) {
            if till {
                Text(label)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(selected ? Till.ground : Till.ink)
                    .padding(.horizontal, 15)
                    .frame(height: 36)
                    .background(Capsule().fill(selected ? Till.ink : Till.tile))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(selected ? 0 : 0.08), lineWidth: 0.5))
                    .animation(.easeOut(duration: 0.2), value: selected)
            } else {
            Text(label)
                .font(ember ? .ember(14, .semibold) : .system(size: 13, weight: .semibold))
                .foregroundStyle(ember ? .white : selected ? Theme.onInk : Theme.ink)
                .padding(.horizontal, ember ? 16 : 14)
                .frame(height: ember ? 38 : 34)
                .background(Capsule().fill(ember ? (selected ? Ember.toneColor : Color(hex: 0x1F1F1F)) : selected ? Theme.ink : Theme.chip))
                .overlay { if !ember { Capsule().strokeBorder(Theme.outlineColor, lineWidth: 1.5) } }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Every subtab in the app: a white thumb sliding on a dark track, the Logger filter's look.
struct SegmentedPills<Value: Hashable>: View {
    var options: [(Value, String)]
    @Binding var selection: Value
    var height: CGFloat = 36
    var fontSize: CGFloat = 13
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// One thumb shared by every option, so a switch slides it across instead of fading.
    @Namespace private var thumb

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let selected = option.0 == selection
                Button {
                    // .snappy still animates what the switch changes on the page; the thumb uses its own spring below.
                    withAnimation(.snappy) { selection = option.0 }
                } label: {
                    Text(option.1)
                        .font(.system(size: fontSize, weight: .semibold))
                        .foregroundStyle(selected ? Till.ground : Till.ink2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, minHeight: height)
                        .background {
                            if selected {
                                Capsule().fill(Till.ink).matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        // Also slides when the selection changes from outside (a tab restored, a deep link).
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.8), value: selection)
        .padding(4)
        // Solid underneath, so a dotted or patterned page doesn't show through the track.
        .background(Capsule().fill(Color.black).overlay(Capsule().fill(Till.tile)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.07), lineWidth: 0.5))
    }
}

/// Wraps chips onto as many lines as needed.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct ChipPicker<Value: Hashable>: View {
    var options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        FlowLayout {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                ChipButton(label: option.1, selected: option.0 == selection) { selection = option.0 }
            }
        }
    }
}

// MARK: - Bars & labels

struct ProgressBar: View {
    var fraction: Double
    var color: Color
    var height: CGFloat = 8
    var track: Color = Theme.track

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(color).frame(width: proxy.size.width * min(1, max(0, fraction)))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct SectionLabel: View {
    var text: String
    @Environment(\.ember) private var ember
    @Environment(\.till) private var till

    init(_ text: String) { self.text = text }

    /// "WHAT STANDS OUT" reads "What stands out" in Till's style.
    private var sentence: String {
        let lower = text.lowercased()
        return lower.prefix(1).uppercased() + lower.dropFirst()
    }

    var body: some View {
        Text(till ? (text == text.uppercased() ? sentence : text) : ember ? text : text.uppercased())
            .font(till ? .system(size: 13, weight: .medium) : ember ? .ember(13) : .system(size: 12, weight: .semibold))
            .tracking(till ? 0 : ember ? 0.13 : 0.5)
            .foregroundStyle(till ? Till.ink2 : ember ? Ember.dim : Theme.subtle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }
}

// MARK: - Form cards & rows

/// A white rounded block of rows, like an iOS inset-grouped section.
struct FormCard<Content: View>: View {
    var title: String? = nil
    /// Wren's line about this card, under its contents (Views/AI/AskWren.swift).
    var wren: WrenTopic? = nil
    @ViewBuilder var content: Content
    @Environment(\.ember) private var ember
    @Environment(\.till) private var till

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ember ? 26 : 20, style: .continuous)
        VStack(alignment: .leading, spacing: ember ? 10 : 8) {
            if let title { SectionLabel(title) }
            // Room on every side, so text and controls never sit in the rounded corners.
            VStack(spacing: 0) {
                content
                if let wren {
                    RowDivider()
                    AskWrenRow(topic: wren)
                }
            }
                .padding(.horizontal, ember ? 20 : till ? 16 : 20)
                .padding(.vertical, ember ? 4 : 6)
                .background(shape.fill(till ? Till.tile : ember ? Ember.tile : Theme.card))
                .overlay {
                    if till {
                        shape.strokeBorder(Color.white.opacity(0.07), lineWidth: 0.5)
                    } else if !ember {
                        shape.strokeBorder(Theme.outlineColor, lineWidth: Theme.outline)
                    }
                }
        }
    }
}

struct RowDivider: View {
    @Environment(\.ember) private var ember
    @Environment(\.till) private var till
    var body: some View {
        Rectangle().fill(till ? Color.white.opacity(0.06) : ember ? Color.white.opacity(0.07) : Theme.line).frame(height: till ? 0.5 : 1)
    }
}

struct InfoRow: View {
    var label: String
    var value: String
    var valueColor: Color = Theme.ink
    @Environment(\.ember) private var ember
    @Environment(\.till) private var till

    /// The light theme's value colours, in Till's ink.
    private var tillValue: Color {
        valueColor == Theme.green ? Till.good : valueColor == Theme.red ? Till.bad : valueColor == Theme.subtle ? Till.ink2 : Till.ink
    }

    /// The light theme's value colours, as they read on black.
    private var emberValue: Color {
        valueColor == Theme.green ? Ember.good : valueColor == Theme.red ? Ember.danger
            : valueColor == Theme.subtle ? Ember.note : .white
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(label).font(ember ? .ember(16) : .system(size: 15, weight: till ? .medium : .regular))
                .foregroundStyle(till ? Till.ink2 : ember ? Color.white.opacity(0.75) : Theme.body)
            Spacer(minLength: 8)
            Text(value).font(ember ? .ember(15, .semibold) : .system(size: 15, weight: till ? .semibold : .medium))
                .monospacedDigit()
                .foregroundStyle(till ? tillValue : ember ? emberValue : valueColor).multilineTextAlignment(.trailing)
        }
        .padding(.vertical, ember ? 8 : 6)
        .frame(minHeight: ember ? 58 : 52)
    }
}

struct NavRow: View {
    var label: String
    var value: String = ""
    var subtitle: String? = nil
    var dot: Color? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let dot { Circle().fill(dot).frame(width: 10, height: 10) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink)
                    if let subtitle { Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.subtle) }
                }
                Spacer(minLength: 8)
                if !value.isEmpty { Text(value).font(.system(size: 14)).foregroundStyle(Theme.subtle) }
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: 0x9AA0A9))
            }
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ActionRow: View {
    var label: String
    var color: Color = Theme.olive
    var action: () -> Void
    @Environment(\.ember) private var ember
    @Environment(\.till) private var till

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(ember ? .ember(16, .semibold) : .system(size: 15, weight: .semibold))
                .foregroundStyle(till ? (color == Theme.red ? Till.bad : Till.ink) : ember ? (color == Theme.red ? Ember.danger : Ember.accent) : color)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ToggleRow: View {
    var label: String
    var subtitle: String? = nil
    @Binding var isOn: Bool
    @Environment(\.ember) private var ember
    @Environment(\.till) private var till

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: ember ? 4 : 3) {
                Text(label).font(ember ? .ember(16.5) : .system(size: 15, weight: till ? .semibold : .medium))
                    .foregroundStyle(till ? Till.ink : ember ? Color.white : Theme.ink)
                if let subtitle {
                    Text(subtitle).font(ember ? .ember(13) : .system(size: till ? 12.5 : 12, weight: till ? .medium : .regular))
                        .foregroundStyle(till ? Till.ink2 : ember ? Ember.dim : Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // Keep the words clear of the switch.
            .padding(.trailing, 12)
        }
        .tint(till ? Till.toneColor : ember ? Ember.toneColor : Theme.toggleOn)
        .padding(.vertical, ember ? 15 : 12)
        .frame(minHeight: ember ? 68 : 64)
    }
}

struct InputRow: View {
    var label: String
    @Binding var text: String
    var placeholder: String = ""
    var keyboard: UIKeyboardType = .default

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 13)).foregroundStyle(Theme.subtle)
            TextField(placeholder, text: $text)
                .keyboardType(keyboard)
                .font(.system(size: 15))
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.outlineColor, lineWidth: 1.5))
        }
        .padding(.vertical, 12)
    }
}

struct StepperRow: View {
    var label: String
    var value: String
    var minus: () -> Void
    var plus: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(label).font(.system(size: 15)).foregroundStyle(Theme.body)
            Spacer()
            RoundStepButton(symbol: "minus", label: "Decrease", action: minus)
            Text(value).font(.system(size: 15, weight: .semibold)).frame(minWidth: 80)
            RoundStepButton(symbol: "plus", label: "Increase", action: plus)
        }
        .frame(minHeight: 56)
    }
}

struct RoundStepButton: View {
    var symbol: String
    var label: String
    var action: () -> Void
    @Environment(\.till) private var till

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: till ? .semibold : .bold))
                .foregroundStyle(till ? Till.ink : Theme.ink)
                .frame(width: 38, height: 38)
                .background(Circle().fill(till ? Color.white.opacity(0.08) : Theme.chip))
                .overlay(Circle().strokeBorder(till ? Color.white.opacity(0.1) : Theme.outlineColor, lineWidth: till ? 0.5 : 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct NoteRow: View {
    var text: String
    @Environment(\.ember) private var ember
    @Environment(\.till) private var till

    var body: some View {
        Text(text)
            .font(ember ? .ember(13) : .system(size: till ? 12.5 : 12, weight: till ? .medium : .regular))
            .lineSpacing(ember ? 3.5 : till ? 2 : 0)
            .foregroundStyle(till ? Till.ink2 : ember ? Ember.dim : Theme.subtle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
    }
}

/// Big centred amount block at the top of detail screens.
struct DetailHero: View {
    var initials: String
    var swatch: Swatch
    var title: String
    var amount: String
    var amountColor: Color = Theme.ink
    var subtitle: String
    /// In Till's style, a line glyph for what it was (a category) in place of the initials.
    var symbol: String? = nil
    /// A person's memoji, when the hero is someone rather than something.
    var gender: Gender? = nil
    @Environment(\.till) private var till

    var body: some View {
        if till {
            // Ledger's head on open strings, kept faint so the amount reads first: the name on a glass
            // glyph, the amount at 50 pt, what it was under it. The strings run edge to edge.
            // No ground of its own: the screen's shows through (Till's plain dark, or Groups' dots).
            OpenStrings(tone: Color(hex: 0xF4F1EA), ground: .clear, strength: 0.32) {
            VStack(spacing: 10) {
                if let symbol {
                    LineIcon(symbol: symbol, size: 52)
                } else {
                    Avatar(text: initials, swatch: swatch, size: 52, gender: gender)
                }
                Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(Till.ink2).multilineTextAlignment(.center)
                Text(amount)
                    .font(.system(size: 50, weight: .semibold))
                    .tracking(-2.25)
                    .monospacedDigit()
                    .foregroundStyle(amountColor == Theme.green ? Till.good : amountColor == Theme.red ? Till.bad : Till.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(subtitle).font(.system(size: 14, weight: .medium, design: .monospaced)).foregroundStyle(Till.ink2).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 20)
            .padding(.bottom, 18)
            .padding(.horizontal, 16)
            }
            .padding(.horizontal, -16)
        } else {
        VStack(spacing: 8) {
            Avatar(text: initials, swatch: swatch, size: 56)
            Text(title).font(.system(size: 16, weight: .semibold)).multilineTextAlignment(.center)
            Text(amount).font(.system(size: 34, weight: .bold)).tracking(-1).foregroundStyle(amountColor)
            Text(subtitle).font(.system(size: 13)).foregroundStyle(Theme.subtle).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .padding(.horizontal, 20)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card))
        .sticker(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }
}

struct WhiteCard<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content
    @Environment(\.till) private var till

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: till ? 20 : 22, style: .continuous).fill(till ? Till.tile : Theme.card))
            .sticker(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// Empty or all-done message in the sticker style: an outlined icon badge, a title, a line of
/// explanation and, when there's something to do next, a button.
struct EmptyState: View {
    var systemImage: String = "checkmark"
    var title: String
    var message: String
    var tint: Color = Theme.groupsHeaderOwed
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    @Environment(\.till) private var till

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: till ? LineIcon.line(systemImage) : systemImage)
                .font(.system(size: 24, weight: till ? .light : .bold))
                .foregroundStyle(till ? Till.ink : Theme.ink)
                .frame(width: 66, height: 66)
                .background(Circle().fill(till ? Color.white.opacity(0.08) : tint))
                .sticker(Circle())
                .padding(.bottom, 4)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 20, weight: till ? .semibold : .bold)).tracking(-0.4)
                .foregroundStyle(till ? Till.ink : Theme.ink)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.system(size: 14, weight: till ? .medium : .regular)).foregroundStyle(till ? Till.ink2 : Theme.body)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 280)
            if let actionTitle, let action {
                Button(action: action) {
                    Label(actionTitle, systemImage: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(till ? Till.ground : Theme.onInk)
                        .padding(.horizontal, 22)
                        .frame(height: 46)
                        .background(Capsule().fill(till ? Till.ink : Theme.ink))
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 20)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(till ? Till.tile : Theme.card))
        .sticker(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// Title and actions at the top of a sheet.
struct SheetHeader: View {
    var title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 20, weight: .bold))
            if let subtitle { Text(subtitle).font(.system(size: 13)).foregroundStyle(Theme.subtle) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    /// Standard look for pushed screens: warm background and an inline title.
    func screen(_ title: String) -> some View {
        self
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
    }
}

// MARK: - Sticker style

extension View {
    /// Black outline: the app's flat "sticker" look. No shadows anywhere. In Till's style (the Logger
    /// and what it opens) it's a hairline instead.
    func sticker<S: InsettableShape>(_ shape: S, line: CGFloat = Theme.outline) -> some View {
        modifier(StickerOutline(shape: shape, line: line))
    }
}

private struct StickerOutline<S: InsettableShape>: ViewModifier {
    let shape: S
    let line: CGFloat
    @Environment(\.till) private var till

    func body(content: Content) -> some View {
        content.overlay(shape.strokeBorder(till ? Color.white.opacity(0.08) : Theme.outlineColor, lineWidth: till ? 0.5 : line))
    }
}

/// Parses "1,234" or "1234.50" style input into whole rupees.
func rupees(_ text: String) -> Int {
    let cleaned = text.filter { "0123456789.".contains($0) }
    // A figure too long for a whole number is held far past any limit, to be refused, not to crash (GE10).
    let value: Double = Double(cleaned) ?? 0
    return value.isFinite ? Int(min(value, 1e12).rounded()) : 0
}

// MARK: - Sheets that fit their content

/// Sizes a sheet or drawer to its content, so short ones don't open with empty space underneath.
/// The content scrolls if it's ever taller than the screen, and the sheet grows with the keyboard.
extension EnvironmentValues {
    /// True when a sheet's form is shown inside a screen (like Add to your plan) instead of a sheet,
    /// so it lays out at its natural height rather than scrolling and sizing a sheet.
    @Entry var embeddedForm = false
}

private struct FitSheetToContent: ViewModifier {
    @Environment(\.embeddedForm) private var embedded
    @Environment(\.closeDrawer) private var drawer
    @State private var contentHeight: CGFloat = 0
    @State private var bottomInset: CGFloat = 0

    @ViewBuilder
    func body(content: Content) -> some View {
        if embedded {
            content
        } else if drawer != nil {
            // In one of the app's drawers: it takes its height from here.
            ScrollView {
                content
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .preference(key: DrawerFitKey.self, value: contentHeight > 0 ? contentHeight : nil)
        } else {
            sized(content)
        }
    }

    private func sized(_ content: Content) -> some View {
        ScrollView {
            content
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
        .presentationDetents(contentHeight > 0 ? [.height(contentHeight + extraBottom)] : [.medium])
        // Shorter-than-full sheets turn see-through on newer iOS; keep every sheet solid white.
        .presentationBackground(Theme.card)
    }

    /// iOS 26 sheets float above the home indicator, so adding the bottom inset there
    /// only leaves empty space under the last button. Older, edge-to-edge sheets still need it.
    private var extraBottom: CGFloat {
        if #available(iOS 26.0, *) { 0 } else { bottomInset }
    }
}

extension View {
    /// Make the presented sheet exactly as tall as this content.
    func fitsSheetToContent() -> some View { modifier(FitSheetToContent()) }
}
