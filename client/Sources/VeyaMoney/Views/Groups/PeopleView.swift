import SwiftUI

/// Everyone you've been in a group with, from any group, even one that's gone. Tap someone for the groups you share
/// and to start another with them. Under them, people added to a group by name who haven't opened its link yet.
struct PeopleView: View {
    @Environment(AppStore.self) private var store
    @State private var open: String?
    @State private var search = ""

    /// Someone in one of your groups who hasn't joined yet, and the group to send them the link of.
    private struct Waiting: Identifiable {
        let person: Person
        let group: FinGroup
        var id: String { person.id }
    }

    private var waiting: [Waiting] {
        var seen: Set<String> = []
        return store.orderedGroups.flatMap { group in
            group.members.compactMap { id -> Waiting? in
                guard id != "me", let person = store.people[id], person.accountID == nil, !person.isGuest, seen.insert(id).inserted else { return nil }
                return Waiting(person: person, group: group)
            }
        }
    }

    private func matching(_ name: String) -> Bool {
        let wanted = search.trimmingCharacters(in: .whitespaces)
        return wanted.isEmpty || name.localizedCaseInsensitiveContains(wanted)
    }

    var body: some View {
        let known = store.knownPeople
        let waiting = self.waiting
        let nets = Dictionary(store.balancesAcrossGroups().map { ($0.person, $0.net) }) { first, _ in first }
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if known.isEmpty && waiting.isEmpty {
                    nobody
                } else {
                    if known.count + waiting.count > 8 { searchField }
                    if !known.isEmpty {
                        list("On Veya Money", count: known.count) {
                            ForEach(known.filter { matching($0.name) }) { person in
                                row(person, net: nets[person.id] ?? 0)
                            }
                        }
                    }
                    if !waiting.isEmpty {
                        list("Not joined yet", count: waiting.count) {
                            ForEach(waiting.filter { matching($0.person.name) }) { item in waitingRow(item) }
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

    private func waitingRow(_ item: Waiting) -> some View {
        HStack(spacing: 12) {
            PersonAvatar(personID: item.person.id, size: 42).opacity(0.7)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.person.name).font(Almanac.font(16, .semibold)).foregroundStyle(Theme.ink)
                Text("In \(item.group.name)").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if AppConfig.shared.invites {
                // Their own link: it works once, for them.
                chip("Invite", symbol: "link", filled: true) { store.invite(item.person.id, to: item.group.id) }
            }
        }
        .frame(minHeight: 66)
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
            Text("Make a group and send its link. Everyone who joins stays in this list, ready for the next one.")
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
