import Lottie
import SwiftUI

/// A row in an empty state's preview card: what a real item will look like.
struct EmptyExample: Hashable {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    var amount: String = ""
    var moneyIn = false
}

/// One step in an empty state's "how it works" card.
struct EmptyStep: Hashable {
    let symbol: String
    let title: String
    let detail: String
}

/// The app's empty state: a character on a soft blob of colour, what will show up here, one or two
/// actions, then a card that either previews example rows or explains the steps.
struct RichEmptyState<Extra: View>: View {
    var animation: String
    var tint: Color
    var title: String
    var message: String
    var primary: (title: String, action: () -> Void)? = nil
    var secondary: (title: String, action: () -> Void)? = nil
    var cardTitle: String = ""
    var examples: [EmptyExample] = []
    var steps: [EmptyStep] = []
    /// Anything that belongs under the card, like the Logger's auto-logging sources.
    @ViewBuilder var extra: () -> Extra

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle().fill(tint.opacity(0.35)).frame(width: 170, height: 170)
                Circle().strokeBorder(Theme.ink.opacity(0.12), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                    .frame(width: 196, height: 196)
                LottieView(animation: .named(animation))
                    .resizable()
                    .looping()
                    .frame(width: 150, height: 150)
            }
            .frame(height: 200)
            .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text(title).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
                Text(message)
                    .font(.system(size: 14)).foregroundStyle(Theme.subtle)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)

            if primary != nil || secondary != nil {
                HStack(spacing: 10) {
                    if let primary { SmallButton(title: primary.title, style: .dark, height: 42, action: primary.action) }
                    if let secondary { SmallButton(title: secondary.title, style: .outline, height: 42, action: secondary.action) }
                }
            }

            if !examples.isEmpty { previewCard }
            if !steps.isEmpty { stepsCard }
            extra()
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .padding(.bottom, 24)
    }

    /// Example rows, tagged so nobody mistakes them for real data.
    private var previewCard: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(cardTitle).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("Example")
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(Capsule().fill(tint.opacity(0.5)))
                    .overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: 1))
            }
            .padding(.bottom, 6)
            ForEach(examples, id: \.self) { row in
                HStack(spacing: 12) {
                    Image(systemName: row.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 38, height: 38)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(row.tint))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.outlineColor, lineWidth: 1.25))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title).font(.system(size: 14, weight: .semibold))
                        Text(row.detail).font(.system(size: 12)).foregroundStyle(Theme.subtle)
                    }
                    Spacer()
                    if !row.amount.isEmpty {
                        Text(row.amount).font(.system(size: 14, weight: .bold))
                            .foregroundStyle(row.moneyIn ? Theme.green : Theme.ink)
                    }
                }
                .padding(.vertical, 10)
                if row != examples.last { RowDivider() }
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(16)
        .background(shape.fill(Theme.card))
        .sticker(shape)
        .opacity(0.9)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(cardTitle), examples")
    }

    /// Numbered steps, the last one filled in full colour.
    private var stepsCard: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            Text(cardTitle).font(.system(size: 13, weight: .semibold)).padding(.bottom, 6)
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(spacing: 12) {
                    ZStack(alignment: .bottomTrailing) {
                        Image(systemName: step.symbol)
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(tint.opacity(index == steps.count - 1 ? 0.9 : 0.4)))
                            .overlay(Circle().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
                        Text("\(index + 1)")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(Theme.onInk)
                            .frame(width: 16, height: 16)
                            .background(Circle().fill(Theme.ink))
                            .offset(x: 3, y: 3)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title).font(.system(size: 14, weight: .semibold))
                        Text(step.detail).font(.system(size: 12)).foregroundStyle(Theme.subtle)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }
                .padding(.vertical, 10)
                if index < steps.count - 1 { RowDivider() }
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(16)
        .background(shape.fill(Theme.card))
        .sticker(shape)
    }
}

extension RichEmptyState where Extra == EmptyView {
    init(animation: String, tint: Color, title: String, message: String,
         primary: (title: String, action: () -> Void)? = nil, secondary: (title: String, action: () -> Void)? = nil,
         cardTitle: String = "", examples: [EmptyExample] = [], steps: [EmptyStep] = []) {
        self.init(animation: animation, tint: tint, title: title, message: message, primary: primary, secondary: secondary,
                  cardTitle: cardTitle, examples: examples, steps: steps, extra: { EmptyView() })
    }
}
