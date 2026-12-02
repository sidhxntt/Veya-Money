import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

extension Color {
    /// One colour in light screens, another in dark ones (the Groups tab, which follows Almanac and
    /// sets a dark colour scheme). Light screens keep exactly the colour they always had.
    init(light: UInt32, dark: UInt32, lightOpacity: Double = 1, darkOpacity: Double = 1) {
        self.init(uiColor: UIColor { traits in
            func ui(_ hex: UInt32, _ alpha: Double) -> UIColor {
                UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                        blue: CGFloat(hex & 0xFF) / 255, alpha: CGFloat(alpha))
            }
            return traits.userInterfaceStyle == .dark ? ui(dark, darkOpacity) : ui(light, lightOpacity)
        })
    }
}

/// A background / foreground colour pair used for avatars, cards and chips.
struct Swatch: Hashable, Sendable {
    let bg: Color
    let fg: Color
}

/// Design tokens for the "Soft light + lime" look.
enum Theme {
    // Surfaces and text adapt: the light values are the app's own; the dark ones are Almanac's
    // (black ground, near-black panels, white type) for the Groups tab.

    // Surfaces
    static let bg = Color(light: 0xF6F5F2, dark: 0x000000)
    static let card = Color(light: 0xFFFFFF, dark: 0x141416)
    static let chip = Color(light: 0xEFEDE8, dark: 0x232326)
    static let segment = Color(light: 0xEAE8E2, dark: 0x1A1A1D)
    static let track = Color(light: 0xE7E5DF, dark: 0x2A2A2E)
    static let border = Color(light: 0xE2E0DA, dark: 0x2C2C30)
    static let line = Color(light: 0xEEF0F3, dark: 0x26262A)
    static let input = Color(light: 0xF6F5F2, dark: 0x1C1C1F)

    // Text
    static let ink = Color(light: 0x111317, dark: 0xF5F5F7)
    /// Type and icons on an ink-filled button: white on the app's black, black on Almanac's white.
    static let onInk = Color(light: 0xFFFFFF, dark: 0x0A0A0C)
    /// Outlines: the sticker style's ink line in light screens, a faint hairline in dark ones.
    static let outlineColor = Color(light: 0x111317, dark: 0xFFFFFF, darkOpacity: 0.14)
    /// The highlight for what's on or chosen: lime in light screens, Almanac's white accent in dark ones,
    /// and the ink that sits on it.
    static let highlight = Color(light: 0xC8F169, dark: 0xFFFFFF)
    static let onHighlight = Color(light: 0x111317, dark: 0x0A0A0C)
    /// A switch that's on: the app's ink in light screens; in dark ones the same blue as the switches in
    /// Settings (Ember's tone), since a white track would hide the white knob.
    static let toggleOn = Color(light: 0x111317, dark: 0x2F6BFF)
    /// The light grey outline of an unselected chip, and its dark-screen counterpart.
    static let softLine = Color(light: 0xD5D8DE, dark: 0x34343A)
    static let muted = Color(light: 0x6B6A66, dark: 0x8A8A90)
    static let subtle = Color(light: 0x626873, dark: 0x9A9AA2)
    static let body = Color(light: 0x4B505A, dark: 0xC4C4CC)

    // Accent
    static let lime = Color(hex: 0xC8F169)
    static let limeInk = Color(hex: 0x1F2A0A)
    static let olive = Color(hex: 0x3F6212)
    static let goalBar = Color(hex: 0x9BD13A)

    // Status
    static let green = Color(light: 0x15803D, dark: 0x4ADE80)
    static let red = Color(light: 0xB42318, dark: 0xFF6B6B)
    static let warn = Color(light: 0x9A4A00, dark: 0xFFB547)
    static let amber = Color(hex: 0xFFB547)
    static let danger = Color(hex: 0xFF5A5A)
    static let tabIdle = Color(hex: 0xB4B9C2)

    // Home tab headers (shared with the onboarding palette)
    static let loggerHeader = Color(hex: 0x6FA3FF)
    static let planHeader = Color(hex: 0xB9A1FF)
    /// Groups header when you're owed or all square; same green as the category bar.
    static let groupsHeaderOwed = Color(hex: 0x3DDC97)
    /// Series colours for charts, assigned in this order and never black.
    static let chartPalette: [Color] = ChartTone.series
    /// Second chart palette, from the group-card colours, so category charts don't echo member charts.
    static let chartPaletteAlt: [Color] = ChartTone.seriesAlt

    // Onboarding screen colours
    static let obYellow = Color(hex: 0xFFB547)

    /// Sticker style: outline width (flat, no shadows).
    static let outline: CGFloat = 2

    static let tabOrder: [AppTab] = [.plan, .logger, .groups]

    /// Soft avatar colours for people.
    static let personPalette: [Swatch] = [
        Swatch(bg: Color(hex: 0xFFE2B8), fg: Color(hex: 0x7A4300)),
        Swatch(bg: Color(hex: 0xD7F7E8), fg: Color(hex: 0x0B5A37)),
        Swatch(bg: Color(hex: 0xDCE6FF), fg: Color(hex: 0x1E3A8A)),
        Swatch(bg: Color(hex: 0xEDE5FF), fg: Color(hex: 0x4B2A99)),
        Swatch(bg: Color(hex: 0xFFDCDC), fg: Color(hex: 0x8A1C1C)),
        Swatch(bg: Color(hex: 0xFFF4B8), fg: Color(hex: 0x5C4A00)),
    ]

    static let settledSwatch = Swatch(bg: Color(hex: 0xD7F7E8), fg: Color(hex: 0x0B5A37))
    static let owedSwatch = Swatch(bg: Color(hex: 0xFFDCDC), fg: Color(hex: 0x8A1C1C))
    static let subSwatch = Swatch(bg: Color(hex: 0xEDE5FF), fg: Color(hex: 0x4B2A99))

    /// Colour of the little dot that shows where a payment was captured from.
    static func sourceColor(_ source: String) -> Color {
        switch source {
        case "HDFC SMS": return Color(hex: 0x2F6BFF)
        case "ICICI SMS": return Color(hex: 0x6FA3FF)
        // "Apple Pay": a card tap an older version logged.
        case "Card", "Apple Pay": return Color(hex: 0x111317)
        case "Screenshot": return Color(hex: 0x3DDC97)
        case "Bill scan": return Color(hex: 0xFFB547)
        case "Group": return Color(hex: 0xFFC94D)
        case "GPay", "PhonePe", "Paytm", "BHIM", "UPI": return Color(hex: 0x7C5CFF)
        default: return Color(hex: 0xB4B9C2)
        }
    }
}
