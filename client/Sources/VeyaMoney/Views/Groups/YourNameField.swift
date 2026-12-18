import SwiftUI

/// AC4: an account can end up with no name (Sign in with Apple shares it only the first time, and that first try can
/// fail after Apple's sheet). A group shows everyone by name, so making or joining one asks for it first, in the
/// Groups tab's own field look.
struct YourNameField: View {
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        let card = RoundedRectangle(cornerRadius: 22, style: .continuous)
        VStack(alignment: .leading, spacing: 6) {
            Text("Your name").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
            TextField("Aarav Kapoor", text: $text)
                .font(Almanac.font(17, .semibold))
                .textContentType(.name)
                .focused($focused)
                .submitLabel(.done)
                .padding(.horizontal, 14)
                .frame(minHeight: 50)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.outlineColor, lineWidth: focused ? 2 : 1.5))
            Text("So the people in the group know who you are.")
                .font(Almanac.font(13, .medium))
                .foregroundStyle(Theme.subtle)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card.fill(Theme.card))
        .sticker(card)
    }

    /// The account has no name yet.
    @MainActor static func needed(_ store: AppStore) -> Bool {
        store.settings.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
