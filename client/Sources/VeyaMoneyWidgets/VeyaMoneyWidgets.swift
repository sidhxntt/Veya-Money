import AppIntents
import SwiftUI
import WidgetKit

// Home Screen and Lock Screen widgets for logging in one tap. They open the app at the right
// screen through veyamoney:// links, so they need no shared data.
//
// They look like the app's Home (Till: Design/Theme.swift, Views/Logger/TillHome.swift): its black with a faint lift of
// blue, near-black tiles with a hairline, white for the one thing to tap, line icons. The colours are copied here
// because the widget is its own target; keep them in step.

private extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

private enum WidgetTill {
    static let ground = Color(hex: 0x0A0A0C)
    static let ink = Color(hex: 0xF5F5F7)
    static let ink2 = Color(hex: 0x8F9099)
    static let tone = Color(hex: 0x2F6BFF)
    static let tile = Color.white.opacity(0.055)
    static let hairline = Color.white.opacity(0.09)
}

/// The app's black, with one soft light in its blue low in a corner, as on Home's cards.
private struct WidgetGround: View {
    var body: some View {
        ZStack {
            WidgetTill.ground
            RadialGradient(colors: [WidgetTill.tone.opacity(0.42), WidgetTill.tone.opacity(0)], center: .init(x: 1, y: 1.1),
                           startRadius: 0, endRadius: 190)
        }
    }
}

struct QuickAddEntry: TimelineEntry {
    let date: Date
}

struct QuickAddProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuickAddEntry { QuickAddEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (QuickAddEntry) -> Void) {
        completion(QuickAddEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<QuickAddEntry>) -> Void) {
        completion(Timeline(entries: [QuickAddEntry(date: .now)], policy: .never))
    }
}

struct QuickAddView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "plus").font(.system(size: 22, weight: .semibold))
            }
            .widgetURL(URL(string: "veyamoney://add"))
        case .accessoryRectangular:
            HStack(spacing: 8) {
                Image(systemName: "plus.circle").font(.system(size: 24, weight: .medium))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Log a payment").font(.system(size: 15, weight: .semibold))
                    Text("Veya Money").font(.system(size: 12, weight: .medium)).opacity(0.7)
                }
                Spacer(minLength: 0)
            }
            .widgetURL(URL(string: "veyamoney://add"))
        case .systemMedium:
            VStack(alignment: .leading, spacing: 12) {
                Text("Veya Money")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(WidgetTill.ink2)
                HStack(spacing: 8) {
                    tile("Payment", symbol: "plus", filled: true, url: "veyamoney://add")
                    tile("Money in", symbol: "arrow.down", url: "veyamoney://income")
                    tile("Review", symbol: "tray", url: "veyamoney://review")
                }
            }
        default:
            VStack(alignment: .leading, spacing: 0) {
                Text("Veya Money")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(WidgetTill.ink2)
                Text("Log a\npayment")
                    .font(.system(size: 21, weight: .semibold))
                    .tracking(-0.5)
                    .foregroundStyle(WidgetTill.ink)
                    .padding(.top, 3)
                Spacer(minLength: 0)
                mark("plus", filled: true, size: 44)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .widgetURL(URL(string: "veyamoney://add"))
        }
    }

    private func mark(_ symbol: String, filled: Bool, size: CGFloat) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: filled ? .semibold : .light))
            .foregroundStyle(filled ? WidgetTill.ground : WidgetTill.ink)
            .frame(width: size, height: size)
            .background(Circle().fill(filled ? WidgetTill.ink : Color.white.opacity(0.1)))
            .widgetAccentable(filled)
    }

    private func tile(_ title: String, symbol: String, filled: Bool = false, url: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return Link(destination: URL(string: url)!) {
            VStack(alignment: .leading, spacing: 0) {
                mark(symbol, filled: filled, size: 34)
                Spacer(minLength: 6)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WidgetTill.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(shape.fill(WidgetTill.tile))
            .overlay(shape.strokeBorder(WidgetTill.hairline, lineWidth: 0.5))
        }
    }
}

struct QuickAddWidget: Widget {
    let kind = "QuickAdd"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QuickAddProvider()) { _ in
            QuickAddView()
                .containerBackground(for: .widget) { WidgetGround() }
        }
        .configurationDisplayName("Quick log")
        .description("Log a payment or money in with one tap.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

@main
struct VeyaMoneyWidgetsBundle: WidgetBundle {
    var body: some Widget {
        QuickAddWidget()
        LogPaymentControl()
    }
}

/// One tap from Control Center, the Lock Screen or the Action button to the Add screen: for the small UPI
/// payments banks no longer send an SMS for (from January 2027, ₹500 or less at HDFC and ICICI).
struct LogPaymentControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "in.veyastudio.veyamoney.log-payment") {
            ControlWidgetButton(action: OpenURLIntent(URL(string: "veyamoney://add")!)) {
                Label("Log a payment", systemImage: "indianrupeesign")
            }
        }
        .displayName("Log a payment")
        .description("Opens Veya Money's Add screen.")
    }
}
