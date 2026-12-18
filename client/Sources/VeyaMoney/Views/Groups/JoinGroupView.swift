import SwiftUI

/// Opened from an invite link (veyamoney://invite/CODE or https://<domain>/invite/CODE): the group, then
/// "which one is you?" from the people nobody has joined as yet, or join as someone new.
struct JoinGroupSheet: View {
    @Environment(AppStore.self) private var store
    @DismissDrawer private var dismiss
    let code: String
    @State private var preview: SyncEngine.InvitePreview?
    @State private var failed: String?
    /// The person you say you are; nil joins as someone new.
    @State private var pick: String?
    @State private var joining = false
    /// The account has no name yet (AC4): asked before joining, as the group shows everyone by name.
    @State private var askName = false
    @State private var myName = ""
    private var nameReady: Bool { !askName || !myName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let preview, let mine = preview.forMember, !preview.alreadyMember {
                // A personal invite: made for one person, so there's nothing to pick.
                SheetHeader(title: "Join \(preview.groupName)",
                            subtitle: "\(preview.invitedBy ?? "Someone") added you as \u{201C}\(mine.name)\u{201D}. Is this you?")
                personalCard(preview, mine)
                if askName { YourNameField(text: $myName) }
                PrimaryButton(title: joining ? "Joining\u{2026}" : "Yes, that\u{2019}s me", enabled: !joining && nameReady) { join(preview) }
            } else if let preview {
                SheetHeader(title: "Join \(preview.groupName)",
                            subtitle: preview.alreadyMember ? "You\u{2019}re already in this group." : "Pick who you are, so your share of what\u{2019}s been added comes with you.")
                card(preview)
                if preview.alreadyMember {
                    PrimaryButton(title: "Open the group") { open(preview.groupID) }
                } else {
                    if askName { YourNameField(text: $myName) }
                    PrimaryButton(title: joining ? "Joining\u{2026}" : "Join group", enabled: !joining && nameReady) { join(preview) }
                }
            } else if let failed {
                SheetHeader(title: "Can\u{2019}t open this invite", subtitle: failed)
                PrimaryButton(title: "Try again") { Task { await load() } }
            } else {
                SheetHeader(title: "Opening the invite\u{2026}")
                ProgressView().tint(Theme.ink).frame(maxWidth: .infinity, minHeight: 120)
            }
            Button("Cancel") { dismiss() }
                .font(Almanac.font(15, .semibold))
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .padding(20)
        .fitsSheetToContent()
        .task { await load() }
        .onAppear { if YourNameField.needed(store) { askName = true } }
        // Answered, one way or the other: the invite isn't waiting any more.
        .onDisappear { if PendingInvite.code == code { PendingInvite.code = nil } }
    }

    private func card(_ preview: SyncEngine.InvitePreview) -> some View {
        let outer = RoundedRectangle(cornerRadius: 26, style: .continuous)
        let open = preview.members.filter { !$0.claimed }
        return VStack(alignment: .leading, spacing: 12) {
            Text(open.isEmpty ? "Everyone here has joined" : "Which one is you?")
                .font(Almanac.font(15, .semibold))
                .foregroundStyle(Theme.ink)
            FlowLayout(spacing: 8) {
                // Two places of one name each say what tells them apart (GP11).
                ForEach(open) { member in
                    chip(member.hint.map { "\(member.name) \u{00B7} \($0)" } ?? member.name, on: pick == member.id) { pick = member.id }
                }
                chip("I\u{2019}m not on the list", on: pick == nil) { pick = nil }
            }
            .disabled(preview.alreadyMember)
            let joined = preview.members.filter(\.claimed).map(\.name)
            if !joined.isEmpty {
                Text("Already in: \(joined.joined(separator: ", "))")
                    .font(Almanac.font(13, .medium))
                    .foregroundStyle(Theme.ink.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AlmanacTintFill(group: preview.colorIndex).clipShape(outer))
        .sticker(outer)
    }

    /// The place a personal invite is for: what joining does, and what to do if it reached the wrong person.
    private func personalCard(_ preview: SyncEngine.InvitePreview, _ mine: SyncEngine.InvitePreview.Member) -> some View {
        let outer = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return VStack(alignment: .leading, spacing: 10) {
            Text("You\u{2019}ll join as")
                .font(Almanac.font(13, .medium))
                .foregroundStyle(Theme.ink.opacity(0.75))
            Text(mine.name)
                .font(Almanac.font(22, .bold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text("Your share of what\u{2019}s been added comes with you, and everyone sees your own name from then on. This link works once.")
                .font(Almanac.font(13, .medium))
                .foregroundStyle(Theme.ink.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
            Text("Not you? Cancel, and let \(preview.invitedBy ?? "whoever sent it") know.")
                .font(Almanac.font(13, .semibold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AlmanacTintFill(group: preview.colorIndex).clipShape(outer))
        .sticker(outer)
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Almanac.font(14, .semibold))
                .foregroundStyle(on ? Theme.onInk : Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(Capsule().fill(on ? Theme.ink : Theme.card))
                .overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func load() async {
        failed = nil
        do {
            let loaded = try await SyncEngine.shared.invite(code)
            // A personal invite joins as the person it was made for.
            if let mine = loaded.forMember { pick = mine.id }
            preview = loaded
        } catch { failed = SyncEngine.describe(error) }
    }

    private func join(_ preview: SyncEngine.InvitePreview) {
        joining = true
        Task { @MainActor in
            defer { joining = false }
            do {
                // The name goes to the server first: joining puts the account's own name in the group.
                if askName, YourNameField.needed(store) {
                    store.settings.name = myName.trimmingCharacters(in: .whitespacesAndNewlines)
                    await SyncEngine.shared.saveNow()
                }
                let groupID = try await SyncEngine.shared.acceptInvite(code, as: pick)
                store.showToast("You joined \(preview.groupName)")
                open(groupID.isEmpty ? preview.groupID : groupID)
            } catch {
                store.showToast(SyncEngine.describe(error))
            }
        }
    }

    private func open(_ groupID: String) {
        dismiss()
        Task { @MainActor in
            // Just after signing in the account may still be loading: give the group a moment to arrive.
            for _ in 0..<40 where store.groups[groupID] == nil { try? await Task.sleep(for: .milliseconds(150)) }
            store.goTab(.groups)
            guard store.groups[groupID] != nil else { return }
            store.selectedGroupID = groupID
            store.push(.group(groupID))
        }
    }
}
