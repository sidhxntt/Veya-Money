import SwiftUI

/// Everyone on the app you've been in a group with, from any group, even one that's gone: each person once, however
/// many groups you share. Tap someone for those groups and to start another with them. Someone added to a group by
/// name isn't here until they've got the app and joined: until then they're only in that group's own list.
struct PeopleView: View {
    @Environment(AppStore.self) private var store
    @State private var open: String?
    @State private var search = ""

    private func matching(_ name: String) -> Bool {
        let wanted = search.trimmingCharacters(in: .whitespaces)
        return wanted.isEmpty || name.localizedCaseInsensitiveContains(wanted)
    }

    var body: some View {
        let known = store.knownPeople
        let nets = Dictionary(store.balancesAcrossGroups().map { ($0.person, $0.net) }) { first, _ in first }
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if known.isEmpty {
                    nobody
                } else {
                    if known.count > 8 { searchField }
                    list("On Veya Money", count: known.count) {
                        ForEach(known.filter { matching($0.name) }) { person in
                            row(person, net: nets[person.id] ?? 0)
                        }
                    }
                }
                if AppConfig.shared.invites {
                    InviteCodeEntry()
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(card.fill(Theme.card))
                        .sticker(card)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .almanacScreen("People")
        .sensoryFeedback(.selection, trigger: open)
    }

    // MARK: Pieces

    private var card: RoundedRectangle { RoundedRectangle(cornerRadius: 22, style: .continuous) }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.subtle)
            TextField("Search people", text: $search).font(Almanac.font(16, .medium)).autocorrectionDisabled()
        }
        .padding(.horizontal, 16)
        .frame(height: 48)
        .background(Capsule().fill(Theme.card))
        .overlay(Capsule().strokeBorder(Theme.outlineColor, lineWidth: 1))
    }

    private func list<Content: View>(_ title: String, count: Int, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(title)
                Spacer()
                Text("\(count)").font(Almanac.font(12, .semibold)).foregroundStyle(Theme.subtle)
            }
            .padding(.horizontal, 4)
            VStack(spacing: 0) { content() }
                .padding(.horizontal, 18)
                .padding(.vertical, 6)
                .background(card.fill(Theme.card))
                .sticker(card)
        }
    }

    private func row(_ person: Person, net: Int) -> some View {
        let groups = store.sharedGroups(with: person.id)
        let isOpen = open == person.id
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy) { open = isOpen ? nil : person.id }
            } label: {
                HStack(spacing: 12) {
                    PersonAvatar(personID: person.id, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(person.name).font(Almanac.font(16, .semibold)).foregroundStyle(Theme.ink)
                        Text(groups.isEmpty ? "No group together now" : groups.map(\.name).joined(separator: ", "))
                            .font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 8)
                    if net != 0 {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(store.inr(abs(net))).font(Almanac.font(15, .semibold)).monospacedDigit()
                                .foregroundStyle(net > 0 ? Theme.green : Theme.red)
                            Text(net > 0 ? "owes you" : "you owe").font(Almanac.font(11.5, .medium)).foregroundStyle(Theme.subtle)
                        }
                    }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.subtle)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .frame(minHeight: 66)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint(isOpen ? "Hides your groups together" : "Shows your groups together")
            if isOpen {
                FlowLayout(spacing: 8) {
                    ForEach(groups) { group in
                        chip(group.name, symbol: "chevron.right", filled: false) { store.push(.group(group.id)) }
                    }
                    chip("New group with \(person.name.split(separator: " ").first.map(String.init) ?? person.name)", symbol: "plus", filled: true) {
                        store.push(.newGroupWith(person.id))
                    }
                }
                .padding(.bottom, 14)
                .transition(.opacity)
            }
        }
    }

    private func chip(_ title: String, symbol: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).font(Almanac.font(13.5, .semibold)).lineLimit(1)
                Image(systemName: symbol).font(.system(size: 10.5, weight: .bold))
            }
            .foregroundStyle(filled ? Theme.onHighlight : Theme.ink)
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background(Capsule().fill(filled ? Theme.highlight : Theme.chip))
        }
        .buttonStyle(.plain)
    }

    private var nobody: some View {
        VStack(spacing: 8) {
            Image(systemName: "person.2")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Theme.ink)
                .frame(width: 64, height: 64)
                .overlay(Circle().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
                .padding(.bottom, 8)
            Text("Nobody here yet").font(Almanac.font(22, .bold)).foregroundStyle(Theme.ink)
            Text("Make a group and send its link. Everyone who gets the app and joins stays in this list, ready for the next one.")
                .font(Almanac.font(14, .medium)).foregroundStyle(Theme.subtle)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 12)
            SmallButton(title: "Create a group", style: .dark, height: 44) { store.push(.newGroup) }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .containerRelativeFrame(.vertical, alignment: .center) { length, _ in max(0, length - 60) }
    }
}
