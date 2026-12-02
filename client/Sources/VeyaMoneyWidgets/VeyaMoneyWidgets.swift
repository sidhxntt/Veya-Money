import SwiftUI
import WidgetKit

// Home Screen and Lock Screen widgets for logging in one tap. They open the app at the right
// screen through veyamoney:// links, so they need no shared data.

private extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

private enum WidgetTheme {
    static let ink = Color(hex: 0x111317)
    static let blue = Color(hex: 0x6FA3FF)
    static let lime = Color(hex: 0xC8F169)
    static let green = Color(hex: 0x3DDC97)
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
                Image(systemName: "plus").font(.system(size: 22, weight: .bold))
            }
            .widgetURL(URL(string: "veyamoney://add"))
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("Log expense", systemImage: "plus.circle.fill").font(.headline)
                Text("Tap to add a payment").font(.caption)
            }
            .widgetURL(URL(string: "veyamoney://add"))
        case .systemMedium:
            HStack(spacing: 10) {
                tile("Spent", symbol: "minus", color: WidgetTheme.blue, url: "veyamoney://add")
                tile("Money in", symbol: "arrow.down", color: WidgetTheme.green, url: "veyamoney://income")
                tile("Review", symbol: "tray.full", color: WidgetTheme.lime, url: "veyamoney://review")
            }
        default:
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(WidgetTheme.ink)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(Color.white))
                    .overlay(Circle().strokeBorder(WidgetTheme.ink, lineWidth: 2))
                Spacer(minLength: 0)
                Text("Log a payment")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(WidgetTheme.ink)
                Text("Veya Money")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(WidgetTheme.ink.opacity(0.7))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .widgetURL(URL(string: "veyamoney://add"))
        }
    }

    private func tile(_ title: String, symbol: String, color: Color, url: String) -> some View {
        Link(destination: URL(string: url)!) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(WidgetTheme.ink)
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(color))
                    .overlay(Circle().strokeBorder(WidgetTheme.ink, lineWidth: 2))
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WidgetTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(WidgetTheme.ink, lineWidth: 2))
        }
    }
}

struct QuickAddWidget: Widget {
    let kind = "QuickAdd"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: QuickAddProvider()) { _ in
            QuickAddView()
                .containerBackground(for: .widget) { WidgetTheme.blue }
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
    }
}
