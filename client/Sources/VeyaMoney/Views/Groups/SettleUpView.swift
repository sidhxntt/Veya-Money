import SwiftUI
import CoreImage.CIFilterBuiltins

struct SettleUpView: View {
    @Environment(AppStore.self) private var store
    let target: SettleTarget

    @State private var from: String?
    @State private var to: String?
    @State private var amountText = ""
    @State private var loaded = false

    private var group: FinGroup? { store.groups[target.groupID] }
    private var amount: Int { rupees(amountText) }
    private var paying: Bool { from == "me" }
    private var other: String? { paying ? to : from }

    var body: some View {
        let mine = store.myDebts(target.groupID)
        ScrollView {
            VStack(spacing: 14) {
                if from == nil || to == nil {
                    RichEmptyState(
                        animation: "EmptySettle", tint: Theme.groupsHeaderOwed, title: "Nothing to settle",
                        message: "Everyone's even with you in this group. When someone owes, you can pay or get paid by UPI from here.",
                        primary: ("Back to the group", { store.pop() }))
                } else {
                    if mine.count > 1 {
                        FlowLayout {
                            ForEach(mine, id: \.self) { debt in
                                let person = debt.from == "me" ? debt.to : debt.from
                                ChipButton(label: (debt.from == "me" ? "Pay " : "From ") + "\(store.name(person)) · \(store.inr(debt.amount))",
                                           selected: from == debt.from && to == debt.to) {
                                    from = debt.from
                                    to = debt.to
                                    amountText = String(debt.amount)
                                }
                            }
                        }
                    }
                    summaryCard
                    if paying { payCard } else { receiveCard }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        .almanacScreen("Settle up · \(group?.name ?? "")")
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let f = target.from, let t = target.to {
                from = f
                to = t
                amountText = String(target.amount ?? 0)
            } else if let first = mine.first {
                from = first.from
                to = first.to
                amountText = String(first.amount)
            }
        }
    }

    private var summaryCard: some View {
        let fromID = from ?? "me", toID = to ?? "me"
        return VStack(spacing: 14) {
            HStack(spacing: 14) {
                PersonAvatar(personID: fromID, size: 52)
                Image(systemName: "arrow.right").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.subtle)
                PersonAvatar(personID: toID, size: 52)
            }
            Text(paying ? "You pay \(store.name(toID))" : "\(store.name(fromID)) pays you")
                .font(Almanac.font(15, .medium)).foregroundStyle(Theme.body)
            VStack(spacing: 4) {
                Text("Amount (₹)").font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                TextField("0", text: $amountText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .font(Almanac.font(30, .bold))
                    .frame(width: 200, height: 56)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card)).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.outlineColor, lineWidth: 1.5))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card)).sticker(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var payCard: some View {
        let payee = to.map { store.upi($0) } ?? ""
        return WhiteCard {
            if payee.isEmpty {
                // No UPI ID to pay (a guest, the kitty, someone who hasn't added one): cash it is.
                Text(to.map { store.people[$0]?.name == "Kitty" ? "The kitty has no UPI ID. Hand the cash to whoever looks after it." : "\(store.name($0)) hasn\u{2019}t added a UPI ID yet. Pay in cash, or ask for their UPI ID." } ?? "")
                    .font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
            Text("Pay in your UPI app. Money goes bank to bank, never through us.")
                .font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                .fixedSize(horizontal: false, vertical: true)
            // Someone else changed this UPI ID lately: say who, before the money goes (GP6). Otherwise, whose phone
            // the ID came from and when, so an old or mistyped one is easier to spot (UP5).
            if let to, let change = SyncEngine.shared.contactChange(of: to, in: target.groupID) {
                Text("\(payee) \u{00B7} UPI ID changed by \(change.by) on \(change.at.formatted(.dateTime.day().month(.abbreviated))). Check it with \(store.name(to)) if you\u{2019}re unsure.")
                    .font(Almanac.font(13, .semibold)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let source = to.flatMap({ upiSource(for: $0, payee: payee) }) {
                Text("\(payee) \u{00B7} \(source)")
                    .font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // More than one UPI payment can carry: pay it in parts under the limit (UP6).
            let parts = UPIApp.parts(amount)
            if parts.count > 1, let first = parts.first {
                Text("UPI takes up to \(store.inr(UPIApp.paymentLimit)) in one payment. Pay this in \(parts.count) parts: record each one as it goes, and the rest stays owed.")
                    .font(Almanac.font(13, .medium)).foregroundStyle(Theme.body)
                    .fixedSize(horizontal: false, vertical: true)
                secondaryButton("Pay \(store.inr(first)) now \u{00B7} 1 of \(parts.count)") { amountText = String(first) }
            } else if amount > UPIApp.linkLimit {
                // Some apps stop a link to a personal UPI ID above ₹2,000 (UP1).
                Text("Above \(store.inr(UPIApp.linkLimit)), some UPI apps stop a payment link to a personal UPI ID. If yours does, pay by the UPI ID in the app.")
                    .font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(UPIApp.allCases) { app in
                    Button { pay(with: app) } label: {
                        HStack(spacing: 10) {
                            Text(app.initials)
                                .font(Almanac.font(12, .bold)).foregroundStyle(.white)
                                .frame(width: 30, height: 30)
                                .background(RoundedRectangle(cornerRadius: 9).fill(app.color))
                            Text(app.rawValue).font(Almanac.font(14, .semibold)).foregroundStyle(Theme.ink)
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 54)
                        .background(RoundedRectangle(cornerRadius: 16).stroke(Theme.border, lineWidth: 1.5))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if let other {
                secondaryButton("Copy UPI ID · \(store.upi(other))") { copy(store.upi(other)) }
            }
            }
            Button("I paid in cash. Record it") { record(method: "Cash") }
                .font(Almanac.font(14, .semibold))
                .foregroundStyle(Theme.olive)
                .frame(maxWidth: .infinity, minHeight: 46)
        }
    }

    private var receiveCard: some View {
        WhiteCard {
            Text("Help them pay you").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
            if store.settings.mainUPI.isEmpty {
                PrimaryButton(title: "Add your UPI ID") { store.push(.settingsProfile) }
            } else {
                PrimaryButton(title: "Show my UPI QR") { store.sheet = .myQR(target.groupID) }
                secondaryButton("Copy my UPI ID · \(store.settings.mainUPI)") { copy(store.settings.mainUPI) }
            }
            secondaryButton("Send WhatsApp reminder") {
                if let other { store.remind(groupID: target.groupID, personID: other, amount: amount) }
            }
            Button("Mark as received") { record(method: "UPI") }
                .font(Almanac.font(14, .semibold))
                .foregroundStyle(Theme.olive)
                .frame(maxWidth: .infinity, minHeight: 46)
        }
    }

    private func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Almanac.font(14, .semibold))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(Capsule().fill(Theme.chip)).overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
    }

    private func copy(_ text: String) {
        UIPasteboard.general.string = text
        store.showToast("UPI ID copied: \(text)")
    }

    /// "From their own app · 3 Dec" for the ID being paid, when the server says where it came from.
    private func upiSource(for person: String, payee: String) -> String? {
        guard let source = store.upiSources[target.groupID]?[person], Ledger.mainUPI(source.upi) == payee else { return nil }
        return source.line()
    }

    private func pay(with app: UPIApp) {
        guard amount > 0, let from, let to else { store.showToast("Enter an amount first"); return }
        let handoff = UPIHandoff(app: app, groupID: target.groupID, from: from, to: to, amount: amount)
        let payee = store.upi(to), name = store.name(to), note = group?.name ?? "Settle up", sum = amount
        Task {
            // The app's own link; if it doesn't open (not installed, or its link changed), the plain UPI link any UPI
            // app answers; if none does, the ID is copied to pay by hand (UP7).
            if let url = app.paymentURL(payee: payee, name: name, amount: sum, note: note), await UIApplication.shared.open(url) { return }
            if let plain = UPIApp.plainPaymentURL(payee: payee, name: name, amount: sum, note: note),
               await UIApplication.shared.open(plain) {
                store.showToast("\(app.rawValue) didn\u{2019}t open, so your other UPI app did.")
                return
            }
            UIPasteboard.general.string = payee
            store.showToast("No UPI app opened. \(payee) is copied: pay \(store.inr(sum)) in your UPI app.")
        }
        store.sheet = .upiHandoff(handoff)
    }

    private func record(method: String) {
        guard amount > 0, let from, let to else { store.showToast("Enter an amount first"); return }
        store.recordSettlement(groupID: target.groupID, from: from, to: to, amount: amount, method: method)
        store.pop()
    }
}

// MARK: - UPI handoff sheet

struct UPIHandoffSheet: View {
    @Environment(AppStore.self) private var store
    @DismissDrawer private var dismiss
    let handoff: UPIHandoff

    var body: some View {
        VStack(spacing: 16) {
            Text(handoff.app.initials)
                .font(Almanac.font(20, .bold)).foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .background(RoundedRectangle(cornerRadius: 20).fill(handoff.app.color))
                .padding(.top, 24)
            Text("Did the payment go through?").font(Almanac.font(20, .bold))
            Text("You were sent to \(handoff.app.rawValue) to pay \(store.name(handoff.to)) \(store.inr(handoff.amount)). Tap Yes once it\u{2019}s done; when the bank SMS for it comes in, it won\u{2019}t be logged twice.")
                .font(Almanac.font(15, .medium))
                .foregroundStyle(Theme.body)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
            // The link didn't fill the payment in, or the app refused it (often above ₹2,000 to a personal UPI ID):
            // pay by the ID in the app itself (UP1).
            if handoff.amount > UPIApp.linkLimit {
                Text("Didn\u{2019}t go through? Some apps stop a link above \(store.inr(UPIApp.linkLimit)) to a personal UPI ID.")
                    .font(Almanac.font(13, .medium))
                    .foregroundStyle(Theme.subtle)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
            }
            Button {
                let upi = store.upi(handoff.to)
                UIPasteboard.general.string = upi
                store.showToast("\(upi) copied. Pay \(store.inr(handoff.amount)) to \(store.name(handoff.to)).")
                if let home = handoff.app.homeURL { Task { _ = await UIApplication.shared.open(home) } }
            } label: {
                Text("Copy the UPI ID and open \(handoff.app.rawValue)")
                    .font(Almanac.font(15, .semibold))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Capsule().fill(Theme.chip)).overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
            }
            .buttonStyle(.plain)
            PrimaryButton(title: "Yes, I paid") {
                store.recordSettlement(groupID: handoff.groupID, from: handoff.from, to: handoff.to, amount: handoff.amount,
                                       method: handoff.app.rawValue)
                store.sheet = nil
                store.pop()
            }
            Button("Not yet") { dismiss() }
                .font(Almanac.font(15, .semibold))
                .frame(maxWidth: .infinity, minHeight: 50)
        }
        .padding(20)
        .fitsSheetToContent()
    }
}

// MARK: - My QR sheet

/// Your UPI QR in the app's sheet layout: the code on the group's card pattern (lime outside a group), then share, copy and Done.
struct MyQRSheet: View {
    @Environment(AppStore.self) private var store
    var groupID: String? = nil
    @State private var image: UIImage?

    /// The UPI link the QR holds. Built from parts, so a name with "&" or "+" in it ("Ravi & Sons") isn't cut short.
    static func payLink(upi: String, name: String) -> String {
        var parts = URLComponents()
        parts.scheme = "upi"
        parts.host = "pay"
        parts.queryItems = [URLQueryItem(name: "pa", value: upi), URLQueryItem(name: "pn", value: name), URLQueryItem(name: "cu", value: "INR")]
        // URLComponents leaves "+" as it is, and UPI apps read it as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.string ?? "upi://pay?pa=\(upi)&cu=INR"
    }

    var body: some View {
        let upi = store.settings.mainUPI
        let link = Self.payLink(upi: upi, name: store.settings.name)
        let text = "Pay \(store.settings.name) on UPI: \(upi)"
        ShareSheetLayout(title: "Scan to pay \(store.settings.name)",
                         subtitle: "Works with any UPI app",
                         secondary: (label: "Copy UPI ID", symbol: "doc.on.doc", action: {
                             UIPasteboard.general.string = upi
                             store.showToast("UPI ID copied: \(upi)")
                         })) {
            qrCard(link: link, upi: upi)
        } share: {
            if let image {
                // The QR as a picture, with your UPI ID as the caption.
                ShareLink(item: Image(uiImage: image), message: Text(text),
                          preview: SharePreview("Pay \(store.settings.name)", image: Image(uiImage: image))) {
                    ShareButtonLabel(title: "Share QR")
                }
                .buttonStyle(.plain)
            } else {
                ShareButtonLabel(title: "Share QR", enabled: false)
            }
        }
        .task {
            let renderer = ImageRenderer(content: qrCard(link: link, upi: upi).frame(width: 340).padding(12).background(Theme.bg))
            renderer.scale = 3
            image = renderer.uiImage
        }
    }

    private func qrCard(link: String, upi: String) -> some View {
        let outer = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return VStack(spacing: 12) {
            if let qr = QRCode.image(for: link) {
                Image(uiImage: qr)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 196, height: 196)
                    .padding(14)
                    // A QR code needs a white ground to scan, in any theme.
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.outlineColor, lineWidth: Theme.outline))
                    .accessibilityLabel("UPI QR code for \(upi)")
            }
            Text(upi)
                .font(Almanac.font(13, .semibold))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(Capsule().fill(Theme.card))
                .overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background {
            if let index = groupID.flatMap({ store.groups[$0]?.colorIndex }) {
                AlmanacTintFill(group: index).clipShape(outer)
            } else {
                outer.fill(Theme.highlight)
            }
        }
        .sticker(outer)
    }
}

/// A UPI link as a QR code. Each code is made once and kept (screens ask for it on every redraw, Pay on
/// every frame), with one Core Image context for all of them: making a context is the costly part.
@MainActor
enum QRCode {
    private static let context = CIContext()
    private static var made: [String: UIImage] = [:]

    static func image(for string: String) -> UIImage? {
        if let image = made[string] { return image }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cgImage = context.createCGImage(output, from: output.extent) else { return nil }
        let image = UIImage(cgImage: cgImage)
        // A handful of links at most (yours, a settle-up, a group invite); start over past that.
        if made.count >= 16 { made.removeAll() }
        made[string] = image
        return image
    }
}
