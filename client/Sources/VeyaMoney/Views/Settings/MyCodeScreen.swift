import SwiftUI
import UIKit

/// Your code: the screen the memoji on Profile opens, in the pay screen's style. Your UPI QR sits on a
/// blue blob that breathes and wobbles when you poke it; your name and picture are under it; your UPI ID
/// runs up the right edge of the phone, turned 90°. The white disc shares the QR, the black one copies
/// the ID. Anyone can scan it in any UPI app and pay you any amount.
struct MyCodeScreen: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced

    @State private var engine = PayEngine()
    @State private var grabbing = false
    @State private var copied = false
    @State private var qr: UIImage?

    private let tone = Till.toneColor
    private let ground = Color(hex: 0x0B0B0D)
    private let paper = Color(hex: 0xF6F6F4)
    private let dim = Color(hex: 0x8B8B93)

    /// Where the blob sits, and how much bigger than the pay screen's it is, so it peeks round the QR.
    private static let cx = 125.0, cy = 392.0, grow = 1.3
    private static let qrSide = 176.0

    private var shape: [[Double]] {
        PayShapes.all[0].map {
            [$0[0] * Self.grow + Self.cx - PayEngine.bx, $0[1] * Self.grow + Self.cy - PayEngine.by, $0[2] * Self.grow]
        }
    }
    private var upi: String { store.settings.mainUPI }
    private var name: String { store.settings.name.isEmpty ? "you" : store.settings.name }
    private var link: String {
        var c = URLComponents()
        c.scheme = "upi"
        c.host = "pay"
        c.queryItems = [URLQueryItem(name: "pa", value: upi), URLQueryItem(name: "pn", value: store.settings.name),
                        URLQueryItem(name: "cu", value: "INR")]
        return c.url?.absoluteString ?? ""
    }

    var body: some View {
        GeometryReader { geo in
            let fit = min(geo.size.width / PayEngine.w, geo.size.height / PayEngine.h)
            // Only the blob and the code riding it change from frame to frame, so only they sit in the
            // timeline; the rest is laid out once, under and over them in the same order as before.
            ZStack(alignment: .topLeading) {
                under
                TimelineView(.animation) { timeline in
                    let now = timeline.date.timeIntervalSinceReferenceDate
                    let _ = engine.step(now: now, shape: shape, grow: 1, landed: false, swung: false, textWidth: 500,
                                        reduced: reduced, idle: !grabbing)
                    moving(now)
                }
                over
            }
            .frame(width: PayEngine.w, height: PayEngine.h, alignment: .topLeading)
            .clipped()
            .scaleEffect(fit)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .background(ground.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sensoryFeedback(.success, trigger: copied) { _, new in new }
        .task(id: link) { qr = upi.isEmpty ? nil : QRCode.image(for: link) }
    }

    /// Under the blob: the way out, and the two big words.
    private var under: some View {
        ZStack(alignment: .topLeading) {
            // the way out, and what this is
            HStack(spacing: 10) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(paper)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6))
                }
                .buttonStyle(PayPress(scale: 0.9))
                .accessibilityLabel("Close")
                HStack(spacing: 7) {
                    PayMark().fill(tone).frame(width: 18, height: 14)
                    Text("your code").font(.system(size: 17, weight: .semibold)).tracking(-0.5)
                }
                .foregroundStyle(paper)
                Spacer()
                Text("any amount")
                    .font(.system(size: 13))
                    .foregroundStyle(dim)
            }
            .frame(width: PayEngine.w - 36)
            .offset(x: 16, y: 54)

            // two stacked words, like the pay screen's switch
            VStack(alignment: .leading, spacing: 0) {
                Text("scan")
                    .foregroundStyle(paper)
                Text("to pay")
                    .foregroundStyle(paper.opacity(0.24))
            }
            .font(.system(size: 60))
            .tracking(-3)
            .offset(x: 17, y: 98)
            .accessibilityElement(children: .combine)

        }
        .frame(width: PayEngine.w, height: PayEngine.h, alignment: .topLeading)
    }

    /// What moves: the blob, the spot you grab it by, and the code riding it.
    private func moving(_ now: Double) -> some View {
        ZStack(alignment: .topLeading) {
            // the blob
            Canvas { ctx, _ in
                _ = now
                ctx.fill(engine.flood, with: .color(tone), style: FillStyle(eoFill: true))
            }
            .frame(width: PayEngine.w, height: PayEngine.h)
            .allowsHitTesting(false)

            // poke it, pull it (round the code)
            Circle()
                .fill(.clear)
                .contentShape(Circle())
                .frame(width: 280, height: 280)
                .offset(x: Self.cx - 140, y: Self.cy - 140)
                .gesture(blobGesture)
                .accessibilityHidden(true)

            code
                .frame(width: Self.qrSide, height: Self.qrSide)
                // rides the blob a little as it breathes and wobbles
                .offset(x: Self.cx - Self.qrSide / 2 + (engine.monoOffset.width - (Self.cx - PayEngine.bx)) * 0.3,
                        y: Self.cy - Self.qrSide / 2 + (engine.monoOffset.height - (Self.cy - PayEngine.by)) * 0.3)

        }
        .frame(width: PayEngine.w, height: PayEngine.h, alignment: .topLeading)
    }

    /// Over the blob: you, your UPI ID up the edge, and the discs.
    private var over: some View {
        ZStack(alignment: .topLeading) {
            // you
            HStack(spacing: 10) {
                Avatar(text: store.settings.initials, swatch: store.swatch(person: "me"), size: 42,
                       gender: store.settings.gender)
                VStack(alignment: .leading, spacing: 5) {
                    // A long name or UPI ID wraps (IN4).
                    Text(name.lowercased())
                        .font(.system(size: 26, weight: .medium))
                        .tracking(-0.9)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(upi.isEmpty ? "no upi id yet" : "upi · \(upi)")
                        .font(.system(size: 13.5))
                        .foregroundStyle(dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(paper)
            .frame(width: 250, alignment: .leading)
            .offset(x: 20, y: 540)
            .accessibilityElement(children: .combine)

            // your UPI ID, up the right edge
            if !upi.isEmpty {
                let size = handleSize
                Button(action: copy) {
                    Text(upi)
                        .font(.system(size: size, weight: .medium))
                        .tracking(-size * 0.02)
                        .foregroundStyle(tone)
                        .fixedSize()
                        .frame(height: size, alignment: .center)
                }
                .buttonStyle(PayPress(scale: 0.97))
                .rotationEffect(.degrees(-90), anchor: .topLeading)
                .offset(x: 391 - size, y: 778)
                .accessibilityLabel("Copy your UPI ID, \(upi)")
            }

            // beside the discs
            VStack(alignment: .leading, spacing: 5) {
                Text(copied ? "copied" : "share or\ncopy")
                    .font(.system(size: 19, weight: .medium))
                    .tracking(-0.57)
                    .foregroundStyle(paper)
                Text(copied ? "paste it anywhere" : "any upi app")
                    .font(.system(size: 13))
                    .foregroundStyle(dim)
            }
            .offset(x: 230, y: 680)
            .opacity(upi.isEmpty ? 0 : 1)

            discs
                .offset(x: 20, y: 666)
        }
        .frame(width: PayEngine.w, height: PayEngine.h, alignment: .topLeading)
    }

    /// The QR on white, or a way to add your UPI ID.
    @ViewBuilder
    private var code: some View {
        if let qr {
            Image(uiImage: qr)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Color.white))
                .accessibilityLabel("Your UPI QR code for \(upi)")
        } else {
            Button {
                dismiss()
                store.push(.settingsProfile)
            } label: {
                VStack(spacing: 6) {
                    Text("add your\nupi id")
                        .font(.system(size: 24, weight: .medium))
                        .tracking(-0.8)
                        .multilineTextAlignment(.center)
                    Text("in edit profile")
                        .font(.system(size: 13))
                        .opacity(0.72)
                }
                .foregroundStyle(Till.ink)
                .frame(width: Self.qrSide, height: Self.qrSide)
            }
            .buttonStyle(PayPress(scale: 0.95))
        }
    }

    /// The white disc shares the QR; the black one copies the ID.
    private var discs: some View {
        HStack(spacing: 12) {
            Group {
                if let qr {
                    ShareLink(item: Image(uiImage: qr), message: Text("Pay \(name) on UPI: \(upi)"),
                              preview: SharePreview("Pay \(name)", image: Image(uiImage: qr))) {
                        shareFace
                    }
                } else {
                    shareFace.opacity(0.35)
                }
            }
            .buttonStyle(PayPress(scale: 0.9))
            .accessibilityLabel("Share your UPI QR")

            Button(action: copy) {
                ZStack {
                    Text("copy")
                        .opacity(copied ? 0 : 1)
                    Image(systemName: "checkmark")
                        .font(.system(size: 22, weight: .light))
                        .opacity(copied ? 1 : 0)
                        .scaleEffect(copied ? 1 : 0.5)
                }
                .font(.system(size: 18))
                .tracking(-0.36)
                .foregroundStyle(paper)
                .frame(width: 92, height: 92)
                .background(Circle().fill(Color(hex: 0x1E1E23)))
                .animation(.spring(response: 0.4, dampingFraction: 0.6), value: copied)
            }
            .buttonStyle(PayPress(scale: 0.9))
            .disabled(upi.isEmpty)
            .opacity(upi.isEmpty ? 0.35 : 1)
            .accessibilityLabel(copied ? "Copied" : "Copy your UPI ID")
        }
    }

    private var shareFace: some View {
        Image(systemName: "arrow.up.right")
            .font(.system(size: 26, weight: .light))
            .foregroundStyle(ground)
            .frame(width: 92, height: 92)
            .background(Circle().fill(Color.white))
    }

    /// The ID is fitted to the edge: as big as fits in about 640 points, never more than 110.
    private var handleSize: Double {
        let w = (upi as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 100, weight: .medium)]).width
        return min(110, 640 / max(1, w / 100))
    }

    private func copy() {
        guard !upi.isEmpty else { return }
        UIPasteboard.general.string = upi
        Blip.shared.play([.init(f: 880, d: 0.045, g: 0.035), .init(f: 1320, d: 0.05, g: 0.03, at: 0.07)])
        copied = true
        engine.poke(Self.cx + 40, Self.cy + 80, 90)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1800))
            copied = false
        }
    }

    private var blobGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let x = value.location.x + Self.cx - 140, y = value.location.y + Self.cy - 140
                if !grabbing {
                    grabbing = true
                    engine.grab(x, y, shape: shape)
                    Blip.shared.play([.init(f: 300, to: 170, d: 0.055, g: 0.05)])
                } else {
                    engine.pull.x = x
                    engine.pull.y = y
                }
            }
            .onEnded { _ in
                grabbing = false
                let far = hypot(engine.pull.x - engine.pull.gx, engine.pull.y - engine.pull.gy)
                engine.pull.on = false
                if far > 24 { Blip.shared.play([.init(f: 210, to: 330, d: 0.05, g: 0.04)]) }
            }
    }
}
