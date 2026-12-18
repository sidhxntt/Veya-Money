import SwiftUI

/// "Add someone by name": for a person who isn't on the app. They become a full member of the group and can join
/// later from their own invite link. When the name is already someone you know, it asks "Same Rahul?" first, so one
/// person doesn't become two; when someone of that name is already here, it checks you mean another.
struct AddByNameField: View {
    @Environment(AppStore.self) private var store
    /// People already picked or already in the group.
    var taken: Set<String> = []
    /// Names typed here already and not made into people yet (a group that isn't created).
    var typed: [String] = []
    var placeholder = "Add someone by name"
    /// The name to add, and who it is when it's someone you already know (nil: a new person).
    var onAdd: (_ name: String, _ existing: String?) -> Void

    @State private var name = ""
    /// The person the typed name matched, and whether they're already here.
    @State private var match: Person?
    @State private var matchTaken = false
    @State private var asked = ""
    @FocusState private var focused: Bool

    /// The name as the group will keep it: nothing until it has a letter or a number (GP11).
    private var clean: String { AppStore.memberName(name) ?? "" }
    private var ready: Bool { !clean.isEmpty }

    var body: some View {
        HStack(spacing: 8) {
            TextField(placeholder, text: $name)
                .font(Almanac.font(15, .medium))
                .foregroundStyle(Theme.ink)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($focused)
                .onSubmit(add)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(Capsule().strokeBorder(Theme.softLine, lineWidth: 1.5))
            Button(action: add) {
                Text("Add")
                    .font(Almanac.font(14, .semibold))
                    .foregroundStyle(ready ? Theme.onInk : Theme.subtle)
                    .padding(.horizontal, 18)
                    .frame(height: 44)
                    .background(Capsule().fill(ready ? Theme.ink : Theme.chip))
            }
            .buttonStyle(.plain)
            .disabled(!ready)
            .accessibilityLabel("Add \(clean.isEmpty ? "someone" : clean)")
        }
        .confirmationDialog(matchTaken ? "\(asked) is already here" : "Same \(asked)?",
                            isPresented: Binding(get: { match != nil }, set: { if !$0 { match = nil } }),
                            titleVisibility: .visible) {
            if let person = match {
                if !matchTaken { Button("Yes, the same \(person.name)") { finish(existing: person.id) } }
                Button(matchTaken ? "Add another \(asked)" : "No, someone else") { finish(existing: nil) }
            }
            Button("Cancel", role: .cancel) { match = nil }
        } message: {
            if let person = match {
                Text(matchTaken ? "Someone called \(person.name) is already picked. Add another person with the same name?"
                     : "You know a \(person.name) \(store.whereKnown(person)). Is this the same person, or someone else with the same name?")
            }
        }
    }

    private func add() {
        guard ready else { return }
        asked = clean
        let key = AppStore.nameKey(clean)
        // Someone of this name is already here: check before making a second.
        if let here = taken.compactMap({ store.people[$0] }).first(where: { AppStore.nameKey($0.name) == key }) {
            matchTaken = true
            match = here
        } else if typed.contains(where: { AppStore.nameKey($0) == key }) {
            store.showToast("\(clean) is already added")
        } else if let known = store.contact(named: clean, excluding: taken) {
            matchTaken = false
            match = known
        } else {
            finish(existing: nil)
        }
    }

    private func finish(existing: String?) {
        let typedName = asked.isEmpty ? clean : asked
        match = nil
        guard !typedName.isEmpty else { return }
        onAdd(typedName, existing)
        name = ""
        asked = ""
    }
}

/// Joining someone else's group with the code from their invite, or the whole link pasted: an alert asks for it,
/// then the join sheet opens as if the link had been tapped. The caller draws the button (the chip beside the
/// Groups card's name). The other way in is the Create a group drawer (`StartGroupSheet`).
struct InviteCodeEntry<Label: View>: View {
    @Environment(AppStore.self) private var store
    @ViewBuilder var label: Label
    @State private var asking = false
    @State private var text = ""

    var body: some View {
        Button {
            text = ""
            asking = true
        } label: {
            label
        }
        .buttonStyle(.plain)
        .alert("Join a group with a code", isPresented: $asking) {
            TextField("Code or link", text: $text)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            Button("Join") { join() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Someone invited you to their group? Type the 8-character code they sent you, or paste the whole invite link.")
        }
    }

    private func join() {
        guard let code = AppStore.inviteCode(from: text) else {
            store.showToast("That doesn\u{2019}t look like an invite code")
            return
        }
        // Once the alert has gone.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            store.sheet = .joinGroup(code)
        }
    }
}

/// What Create a group opens: make a new group, or join someone's with the code from their invite. The code is typed
/// right here, and the join sheet takes over this drawer.
struct StartGroupSheet: View {
    @Environment(AppStore.self) private var store
    @DismissDrawer private var dismiss
    @State private var joining = false
    @State private var text = ""
    @State private var wrong = false
    @FocusState private var focused: Bool

    private var code: String? { AppStore.inviteCode(from: text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SheetHeader(title: "Start a group", subtitle: "Make a new one, or join one someone has made.")
                .padding(.bottom, 6)

            option("plus", "Create a new group", "Name it, pick who\u{2019}s in, and send them the link") {
                store.sheet = nil
                store.push(.newGroup)
            }

            if joining {
                joinCard
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else {
                option("ticket", "Join with a code", "Someone sent you an invite? Type its code, or paste the link") {
                    withAnimation(.snappy) { joining = true }
                    focused = true
                }
            }

            Button("Cancel") { dismiss() }
                .font(Almanac.font(15, .semibold))
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 48)
        }
        .padding(20)
        .fitsSheetToContent()
        .sensoryFeedback(.error, trigger: wrong)
    }

    private var card: RoundedRectangle { RoundedRectangle(cornerRadius: 22, style: .continuous) }

    private func option(_ symbol: String, _ title: String, _ subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.onHighlight)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.highlight))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Almanac.font(16, .semibold)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(subtitle).font(Almanac.font(12.5, .medium)).foregroundStyle(Theme.subtle)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.tabIdle)
                    .accessibilityHidden(true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(card.fill(Theme.card))
            .sticker(card)
            .contentShape(card)
        }
        .buttonStyle(.plain)
    }

    /// The code, typed or pasted, and Join.
    private var joinCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Join a group with a code").font(Almanac.font(16, .semibold)).foregroundStyle(Theme.ink)
            Text("Someone invited you to their group? Type the 8-character code they sent you, or paste the whole invite link.")
                .font(Almanac.font(12.5, .medium)).foregroundStyle(Theme.subtle)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Code or link", text: $text)
                .font(Almanac.font(17, .semibold))
                .foregroundStyle(Theme.ink)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .submitLabel(.join)
                .focused($focused)
                .onSubmit(join)
                .padding(.horizontal, 16)
                .frame(minHeight: 50)
                .background(Capsule().fill(Theme.chip))
                .overlay(Capsule().strokeBorder(wrong ? Theme.red : Color.clear, lineWidth: 1.5))
                .onChange(of: text) { _, _ in wrong = false }
            if wrong {
                Text("That doesn\u{2019}t look like an invite code")
                    .font(Almanac.font(12.5, .medium)).foregroundStyle(Theme.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            PrimaryButton(title: "Join group", enabled: code != nil) { join() }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card.fill(Theme.card))
        .sticker(card)
    }

    private func join() {
        guard let code else {
            wrong = true
            return
        }
        // The join sheet takes this drawer's place.
        store.sheet = .joinGroup(code)
    }
}
