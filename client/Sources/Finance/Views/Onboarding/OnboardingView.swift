import SwiftUI

/// UserDefaults key that records whether onboarding has been completed.
let onboardingDoneKey = "didOnboard"

/// First-run flow: sign in, then name, avatar, age, phone and UPI ID.
struct OnboardingView: View {
    @Environment(AppStore.self) private var store
    var onFinish: () -> Void

    enum Step: Int, Comparable {
        case signIn, name, gender, age, phone, upi
        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    @State private var step: Step = .signIn
    @State private var provider: String?
    @State private var signingIn: String?
    @State private var first = ""
    @State private var last = ""
    @State private var email = ""
    @State private var gender: Gender?
    @State private var age = 25
    @State private var ageSkipped = false
    @State private var phone = ""
    @State private var upi = ""
    @State private var upiState: UPIState = .idle
    @State private var upiSkipped = false
    /// Which amount the sign-in screen's dot board shows.
    @State private var boardAt = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum UPIState { case idle, verifying, verified, invalid }

    var body: some View {
        ZStack {
            Till.ground.ignoresSafeArea()
            switch step {
            case .signIn:
                signInScreen.transition(.opacity)
            case .name, .gender, .age, .phone, .upi:
                stepScreen.transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: step)
        .preferredColorScheme(.dark)
    }

    private func go(_ next: Step) {
        withAnimation(.easeInOut(duration: 0.35)) { step = next }
    }

    // MARK: - Sign in

    /// Sign in, the first screen: the app's black under the glyph smoke, a glass chain arched over a dot
    /// board travelling through a few amounts, then the words and the two ways in, Apple on the black pill.
    private var signInScreen: some View {
        let ground = Till.ground
        return ZStack(alignment: .top) {
            GlyphSmoke(tone: .white, ink: .white.opacity(0.32), ground: ground, shade: 0) {
                Color.clear
            }
            .ignoresSafeArea()

            // the glass chain, every payment a link, arched over the dot board
            GlassChain()
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Veya Money").font(Almanac.font(19, .bold)).tracking(-0.57)
                        .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                    Spacer()
                }
                .frame(height: 44)
                .padding(.top, 6)

                Spacer(minLength: 12)

                DotAmount(accounts: [.init(label: "Logged itself today", text: "₹842"),
                                     .init(label: "Owed to you", text: "₹2,450"),
                                     .init(label: "Spent in November", text: "₹37,750")],
                          index: boardAt, tone: .white, caption: "",
                          showsGrid: false, showsPips: false, showsCount: false, labelUnder: true)
                    .allowsHitTesting(false)
                    // a little lower, clear of the chain arched over it
                    .offset(y: 32)

                Spacer(minLength: 12)

                VStack(alignment: .leading, spacing: 0) {
                    Text("Sign in")
                        .font(Almanac.font(15, .semibold))
                        .opacity(0.72)
                    Text("Let\u{2019}s get you set up.")
                        .font(Almanac.font(37, .bold))
                        .tracking(-0.028 * 37)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                    Text("Sign in to sync your logs and groups across devices.")
                        .font(Almanac.font(16, .medium))
                        .lineSpacing(5)
                        .opacity(0.82)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 14)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 4)

                VStack(spacing: 12) {
                    Button { signIn("apple") } label: {
                        HStack(spacing: 10) {
                            if signingIn == "apple" { ProgressView().tint(.white) } else {
                                Image(systemName: "apple.logo").font(.system(size: 19, weight: .semibold))
                            }
                            Text(signingIn == "apple" ? "Signing in\u{2026}" : "Continue with Apple")
                        }
                        .font(Almanac.font(17, .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(Capsule().fill(Color(hex: 0x141414)))
                        .overlay(Capsule().strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.12), location: 0),
                                                                               .init(color: .clear, location: 0.08)],
                                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
                    }
                    .buttonStyle(TillPress(scale: 0.97))

                    Button { signIn("google") } label: {
                        HStack(spacing: 10) {
                            if signingIn == "google" { ProgressView().tint(Color(hex: 0x141414)) } else {
                                Image("GoogleLogo").resizable().frame(width: 20, height: 20)
                            }
                            Text(signingIn == "google" ? "Signing in\u{2026}" : "Continue with Google")
                        }
                        .font(Almanac.font(17, .semibold))
                        .foregroundStyle(Color(hex: 0x141414))
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(Capsule().fill(.white))
                    }
                    .buttonStyle(TillPress(scale: 0.97))

                    Text("By continuing you agree to the Terms and Privacy Policy.\nWe never ask for bank logins.")
                        .font(Almanac.font(12, .medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }
                .padding(.top, 28)
                .disabled(signingIn != nil)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
        }
        // the board travels through its amounts, one every 3.4 s
        .task {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3.4))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.55, dampingFraction: 0.78)) { boardAt = (boardAt + 1) % 3 }
            }
        }
    }

    /// Prototype sign-in: both buttons sign in to the backend's demo account (see SyncEngine), load its
    /// data, and fill in the name from it. Real Apple / Google sign-in comes later.
    private func signIn(_ which: String) {
        guard signingIn == nil else { return }
        signingIn = which
        Task { @MainActor in
            let ok = await SyncEngine.shared.signIn()
            signingIn = nil
            guard ok else {
                if case .failed(let message) = SyncEngine.shared.phase { store.showToast(message) }
                return
            }
            provider = which
            let names = store.settings.name.split(separator: " ").map(String.init)
            if first.isEmpty { first = names.first ?? "" }
            if last.isEmpty { last = names.dropFirst().joined(separator: " ") }
            if phone.isEmpty {
                phone = String(store.settings.phone.filter(\.isNumber).suffix(10))
            }
            if upi.isEmpty { upi = store.settings.upi }
            go(.name)
        }
    }

    // MARK: - Steps

    private var stepIndex: Int { step.rawValue - Step.name.rawValue + 1 }
    private var stepCount: Int { Step.upi.rawValue - Step.name.rawValue + 1 }

    /// A profile step: the app's black under the glyph smoke, the step's bars at the top, what you're
    /// entering shown big in the middle (it steps aside while typing), then the question, its controls
    /// and the buttons on a plain black sheet.
    private var stepScreen: some View {
        ZStack(alignment: .top) {
            // The app's black under the same glyph smoke as sign-in.
            GlyphSmoke(tone: .white, ink: .white.opacity(0.32), ground: Till.ground, shade: 0) { Color.clear }
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Back, progress and count.
                HStack(spacing: 14) {
                    Button { go(Step(rawValue: step.rawValue - 1) ?? .signIn) } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(.white.opacity(0.16)))
                            .overlay(Circle().strokeBorder(.white.opacity(0.2), lineWidth: 0.5))
                    }
                    .buttonStyle(TillPress(scale: 0.92))
                    .accessibilityLabel("Back")
                    HStack(spacing: 6) {
                        ForEach(1...stepCount, id: \.self) { i in
                            Capsule()
                                .fill(i <= stepIndex ? Color.white : Color.white.opacity(0.26))
                                .frame(height: 4)
                        }
                    }
                    .animation(.spring(response: 0.4, dampingFraction: 0.8), value: stepIndex)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Step \(stepIndex) of \(stepCount)")
                    Text("\(stepIndex)/\(stepCount)")
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.8))
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)

                // What you're entering, in dots on a pool of this step's Groups card colour. One board
                // for all five steps, so it relights from one answer to the next.
                DotDigits(text: readout.text, label: readout.label, tone: Color(hex: stepTint.color))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                // The question sits on a plain black sheet.
                VStack(alignment: .leading, spacing: 16) {
                    stepContent
                    stepButtons.padding(.top, 6)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.top, 28)
                .padding(.bottom, 10)
                .background(alignment: .top) {
                    UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous)
                        .fill(Till.ground)
                        .ignoresSafeArea(edges: .bottom)
                }
            }
        }
    }

    /// Each step's light is one of the Groups cards' colours, in their order: Air, Moon, Tide,
    /// Daylight, Wind.
    private var stepTint: Almanac.Tint {
        switch step {
        case .signIn, .name: return Almanac.tints[0]
        case .gender: return Almanac.tints[1]
        case .age: return Almanac.tints[2]
        case .phone: return Almanac.tints[3]
        case .upi: return Almanac.tints[4]
        }
    }

    /// What the board shows for this step, and the line under it.
    private var readout: (text: String, label: String) {
        switch step {
        case .signIn, .name:
            let name = first.trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? ("Hi", "Your first name") : (name, "Nice to meet you")
        case .gender:
            switch gender {
            case .male: return ("Male", "Sets your profile picture")
            case .female: return ("Female", "Sets your profile picture")
            case .nonbinary: return ("Non-binary", "Sets your profile picture")
            case .unspecified: return ("Private", "Prefer not to say")
            case nil: return ("?", "Pick one below")
            }
        case .age:
            return (String(age), "Years old")
        case .phone:
            // Ten cells waiting to light, in two fives on one line.
            let digits = Array(phone.filter(\.isNumber).prefix(10)) + Array(repeating: Character(" "), count: 10)
            return (String(digits[0..<5]) + " " + String(digits[5..<10]), "+91 \u{00B7} Mobile")
        case .upi:
            let label = upiState == .verified ? "Verified \u{00B7} \(fullName)" : upiState == .verifying ? "Checking\u{2026}" : "UPI ID"
            return (upi.isEmpty ? "@" : upi, label)
        }
    }

    /// The question: a label, the line in the app's Bold, and a quieter line under it.
    private func question(_ label: String, _ title: String, _ hint: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(Almanac.font(15, .semibold)).opacity(0.72)
            Text(title)
                .font(Almanac.font(34, .bold))
                .tracking(-0.028 * 34)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            Text(hint)
                .font(Almanac.font(15, .medium))
                .lineSpacing(4)
                .opacity(0.82)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .name:
            question("Your name", "What should we call you?",
                     provider == nil ? "This is how friends will see you in groups."
                        : "We picked this up from your \(provider == "apple" ? "Apple ID" : "Google account"). Change it if you like.")
            HStack(spacing: 10) {
                OnboardingField(label: "First name", text: $first, placeholder: "Aarav", content: .givenName)
                OnboardingField(label: "Last name", text: $last, placeholder: "Kapoor", content: .familyName)
            }
            if !email.isEmpty {
                Text("Signed in as \(email)")
                    .font(Almanac.font(12, .semibold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(.white.opacity(0.08)))
            }
        case .gender:
            question("Your picture", "Which one is you?", "This sets your profile picture. You can change it any time.")
            VStack(spacing: 8) {
                ForEach([Gender.male, .female, .nonbinary, .unspecified], id: \.self) { option in
                    let on = gender == option
                    Button {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { gender = option }
                    } label: {
                        HStack {
                            Text(option.label).font(Almanac.font(16, .semibold))
                            Spacer()
                            ZStack {
                                Circle().strokeBorder(on ? Till.ground : .white.opacity(0.5), lineWidth: 2)
                                Circle().fill(Till.ground).frame(width: 10, height: 10).scaleEffect(on ? 1 : 0.01)
                            }
                            .frame(width: 22, height: 22)
                        }
                        .foregroundStyle(on ? Till.ground : .white)
                        .padding(.horizontal, 16)
                        .frame(height: 50)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(on ? .white : .white.opacity(0.08)))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(on ? 0 : 0.14), lineWidth: 1))
                    }
                    .buttonStyle(TillPress(scale: 0.98))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        case .age:
            question("Your age", "How old are you?",
                     "Slide to your age. It changes what a good money plan looks like, so we use it to tailor yours. Only you see it.")
            AgeRuler(age: $age, tint: Color(hex: stepTint.color))
                .environment(\.ember, true)
        case .phone:
            question("Your number", "What\u{2019}s your number?", "Friends can find you and add you to groups with it.")
            HStack(spacing: 8) {
                Text("+91")
                    .font(Almanac.font(17, .bold))
                    .padding(.horizontal, 16)
                    .frame(height: 54)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 1))
                TextField("", text: Binding(get: { formattedPhone }, set: { setPhone($0) }),
                          prompt: Text("98765 43210").foregroundStyle(.white.opacity(0.45)))
                    .keyboardType(.numberPad)
                    .textContentType(.telephoneNumber)
                    .font(Almanac.font(19, .semibold))
                    .padding(.horizontal, 16)
                    .frame(height: 54)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 1))
            }
            .tint(.white)
            if let message = phoneMessage {
                Text(message.text).font(Almanac.font(13, .semibold)).opacity(0.86)
            }
        case .upi:
            question("Getting paid", "Where should friends pay you?",
                     "Money goes straight to your bank. We only use your UPI ID to fill in payment links.")
            HStack(spacing: 8) {
                TextField("", text: Binding(get: { upi }, set: { upi = $0.trimmingCharacters(in: .whitespaces); upiState = .idle }),
                          prompt: Text("name@bank").foregroundStyle(.white.opacity(0.45)))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(Almanac.font(17, .semibold))
                    .padding(.horizontal, 16)
                    .frame(height: 54)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 1))
                    .tint(.white)
                Button(action: verifyUPI) {
                    Text(upiState == .verified ? "Verified" : upiState == .verifying ? "Checking\u{2026}" : "Verify")
                        .font(Almanac.font(15, .semibold))
                        .foregroundStyle(Till.ground)
                        .padding(.horizontal, 18)
                        .frame(height: 54)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white))
                }
                .buttonStyle(TillPress(scale: 0.96))
            }
            if let status = upiStatus, upiState != .verified {
                Text(status.text).font(Almanac.font(13, .semibold)).opacity(0.86)
            }
            if !upiSuggestions.isEmpty {
                HStack(spacing: 8) {
                    ForEach(upiSuggestions, id: \.self) { suggestion in
                        Button {
                            upi = suggestion
                            upiState = .idle
                        } label: {
                            Text(suggestion)
                                .font(Almanac.font(13, .semibold))
                                .lineLimit(1)
                                .padding(.horizontal, 14)
                                .frame(height: 34)
                                .background(Capsule().fill(.white.opacity(0.08)))
                                .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 1))
                        }
                        .buttonStyle(TillPress(scale: 0.96))
                    }
                }
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var stepButtons: some View {
        HStack(spacing: 10) {
            if step == .upi {
                secondaryButton("Add it later") {
                    upiSkipped = true
                    upi = ""
                    upiState = .idle
                    finish()
                }
            } else if step == .age {
                secondaryButton("Rather not say") {
                    ageSkipped = true
                    go(.phone)
                }
            }
            Button(action: next) {
                HStack(spacing: 8) {
                    Text(step == .upi ? "Finish setup" : "Next")
                    Image(systemName: "arrow.right").font(.system(size: 15, weight: .bold))
                }
                .font(Almanac.font(17, .semibold))
                .foregroundStyle(Till.ground)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(Capsule().fill(.white))
                .opacity(canContinue ? 1 : 0.45)
                .animation(.easeOut(duration: 0.2), value: canContinue)
            }
            .buttonStyle(TillPress(scale: 0.97))
            .layoutPriority(1)
        }
    }

    private func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Almanac.font(16, .semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(Capsule().fill(.white.opacity(0.1)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 1))
        }
        .buttonStyle(TillPress(scale: 0.97))
    }

    private var canContinue: Bool {
        switch step {
        case .name: return !first.trimmingCharacters(in: .whitespaces).isEmpty
        case .gender: return gender != nil
        case .age: return LifeStage.ages.contains(age)
        case .phone: return phoneValid
        case .upi: return upiState == .verified
        default: return false
        }
    }

    private func next() {
        guard canContinue else {
            switch step {
            case .name: store.showToast("Enter your first name")
            case .gender: store.showToast("Pick one option")
            case .phone: store.showToast("Enter a valid 10-digit mobile number")
            case .upi: store.showToast(upi.isEmpty ? "Enter your UPI ID" : "Tap Verify first")
            default: break
            }
            return
        }
        if step == .age { ageSkipped = false }
        if let following = Step(rawValue: step.rawValue + 1) { go(following) } else { finish() }
    }

    // MARK: Phone

    private var phoneValid: Bool {
        phone.count == 10 && ["6", "7", "8", "9"].contains(phone.first.map { String($0) } ?? "")
    }

    private var formattedPhone: String {
        phone.count > 5 ? String(phone.prefix(5)) + " " + String(phone.dropFirst(5)) : phone
    }

    private func setPhone(_ value: String) {
        var digits = value.filter(\.isNumber)
        if digits.count > 10 && digits.hasPrefix("91") { digits = String(digits.dropFirst(2)) }
        phone = String(digits.prefix(10))
    }

    private var phoneMessage: (text: String, color: Color)? {
        if phone.count == 10 && !phoneValid { return ("Indian mobile numbers start with 6, 7, 8 or 9", Color(hex: 0x7A0F0F)) }
        if phoneValid { return ("Looks good", Color(hex: 0x0B5A37)) }
        if !phone.isEmpty {
            let left = 10 - phone.count
            return ("\(left) more digit\(left == 1 ? "" : "s")", Theme.ink)
        }
        return nil
    }

    // MARK: UPI

    private var upiSuggestions: [String] {
        let base = first.lowercased().filter(\.isLetter)
        var out: [String] = []
        if !phone.isEmpty { out += [phone + "@ybl", phone + "@paytm"] }
        if !base.isEmpty {
            let surname = last.lowercased().filter(\.isLetter)
            out.append(base + (surname.isEmpty ? "" : "." + surname) + "@okhdfc")
        }
        return Array(out.prefix(2))
    }

    private var upiStatus: (text: String, bg: Color, fg: Color)? {
        switch upiState {
        case .verified: return ("✓ Verified · \(fullName)", Theme.lime, Color(hex: 0x0B5A37))
        case .invalid: return ("That doesn\u{2019}t look like a UPI ID. It should be like name@bank", .white, Color(hex: 0x7A0F0F))
        case .verifying: return ("Checking with your bank…", .white, Theme.ink)
        case .idle: return nil
        }
    }

    private func verifyUPI() {
        guard upiState != .verified, upiState != .verifying else { return }
        let valid = upi.range(of: #"^[a-zA-Z0-9.\-_]{2,256}@[a-zA-Z]{2,64}$"#, options: .regularExpression) != nil
        guard valid else { upiState = .invalid; return }
        upiState = .verifying
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            if upiState == .verifying {
                upiState = .verified
                upiSkipped = false
            }
        }
    }

    private var fullName: String {
        "\(first) \(last)".trimmingCharacters(in: .whitespaces)
    }

    private func finish() {
        if !fullName.isEmpty { store.settings.name = fullName }
        store.settings.gender = gender ?? .unspecified
        store.setAge(ageSkipped ? nil : age)
        if phoneValid { store.settings.phone = "+91 " + formattedPhone }
        if !upiSkipped && !upi.isEmpty { store.settings.upi = upi }
        onFinish()
    }
}

// MARK: - Pieces

/// White panel pinned to the bottom with an outlined top edge.
private struct OnboardingField: View {
    var label: String
    @Binding var text: String
    var placeholder: String
    var content: UITextContentType

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(Almanac.font(13, .semibold)).foregroundStyle(.white.opacity(0.72))
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(.white.opacity(0.45)))
                .textContentType(content)
                .font(Almanac.font(17, .medium))
                .foregroundStyle(.white)
                .tint(.white)
                .padding(.horizontal, 16)
                .frame(height: 54)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 1))
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Sign-in collage
