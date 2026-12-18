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

    private var clean: String { AppStore.tidyName(name) }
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

/// "Have an invite code?": for when the link someone sent is hard to find again. Type the code, or paste the whole
/// link, and the join sheet opens as if the link had been tapped. A row with its words (New group, People), or
/// `compact`: the round ticket button in the Groups tab's header.
struct InviteCodeEntry: View {
    @Environment(AppStore.self) private var store
    var compact = false
    @State private var asking = false
    @State private var text = ""

    var body: some View {
        Group {
            if compact {
                IconCircleButton(systemName: "ticket", label: "Join a group with an invite code") { ask() }
            } else {
                row
            }
        }
        .alert("Join with a code", isPresented: $asking) {
            TextField("Code or link", text: $text)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            Button("Join") { join() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The 8 characters at the end of an invite link, or the whole link.")
        }
    }

    private func ask() {
        text = ""
        asking = true
    }

    private var row: some View {
        Button {
            ask()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "ticket")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 34, height: 34)
                    .overlay(Circle().strokeBorder(Theme.softLine, lineWidth: 1.5))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Have an invite code?")
                        .font(Almanac.font(15, .semibold)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Join a group someone made: type its code, or paste the link they sent.")
                        .font(Almanac.font(12.5, .medium)).foregroundStyle(Theme.subtle)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.subtle)
                    .padding(.top, 10)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
