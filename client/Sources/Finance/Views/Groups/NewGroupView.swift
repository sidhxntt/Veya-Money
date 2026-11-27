import SwiftUI

/// Start a group: name and look, who's in it, and how it should work, with a live preview of
/// the card at the top and the create button pinned at the bottom.
struct NewGroupView: View {
    @Environment(AppStore.self) private var store
    @State private var name = ""
    @State private var colorIndex = 3
    @State private var members: Set<String> = []
    /// People added by name who aren't in your contacts.
    @State private var newPeople: [String] = []
    @State private var tripMode = false
    @State private var simplify = true
    @State private var defaultSplit: SplitDefault = .equal
    @State private var budgetText = ""
    @State private var showNewPerson = false
    @State private var newPersonName = ""
    @FocusState private var nameFocused: Bool

    private var cleanName: String { name.trimmingCharacters(in: .whitespaces) }

    /// Picked people in a steady order: contacts first, then anyone added by name.
    private var picked: [String] {
        store.contacts.map(\.id).filter { members.contains($0) } + newPeople.filter { members.contains($0) }
    }

    private var missing: String? {
        cleanName.isEmpty ? "Name the group" : members.isEmpty ? "Add at least one person" : nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                preview
                section("Name & look") { detailsCard }
                section("People", trailing: members.isEmpty ? "" : "\(members.count) added") { peopleCard }
                section("How it works") { optionsCard }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 24)
            .animation(.snappy, value: tripMode)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .almanacScreen("New group")
        .alert("Add someone", isPresented: $showNewPerson) {
            TextField("Their name", text: $newPersonName)
            Button("Add") { addNewPerson() }
            Button("Cancel", role: .cancel) { newPersonName = "" }
        } message: {
            Text("For someone who isn't in your contacts yet.")
        }
    }

    // MARK: Preview

    /// The card as it'll look on the Groups tab, updating as you fill things in.
    private var preview: some View {
        let outer = RoundedRectangle(cornerRadius: 24, style: .continuous)
        let label = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let shown = Array((["me"] + picked).prefix(6))
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(cleanName.isEmpty ? "Your new group" : cleanName)
                        .font(Almanac.font(15, .bold)).tracking(-0.2)
                        .foregroundStyle(cleanName.isEmpty ? Theme.subtle : Theme.ink)
                    Text(members.isEmpty ? "Just you so far" : "You + \(members.count) \(members.count == 1 ? "person" : "people")")
                        .font(Almanac.font(12, .semibold))
                        .foregroundStyle(Theme.subtle)
                }
                .padding(.horizontal, 12)
                .padding(.top, 7)
                .padding(.bottom, 8)
                .background(label.fill(Theme.card))
                .overlay(label.strokeBorder(Theme.outlineColor, lineWidth: 1.5))
                Spacer()
                HStack(spacing: 5) {
                    if tripMode { badge(InsightsPage.trip.symbol) }
                    if simplify { badge(InsightsPage.simplify.symbol) }
                }
            }
            Spacer(minLength: 16)
            HStack(spacing: -9) {
                ForEach(shown, id: \.self) { person in
                    PersonAvatar(personID: person, size: 32)
                        .transition(.scale.combined(with: .opacity))
                }
                if members.count + 1 > shown.count {
                    Text("+\(members.count + 1 - shown.count)")
                        .font(Almanac.font(11, .bold))
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Theme.card))
                        .overlay(Circle().strokeBorder(Theme.outlineColor, lineWidth: 2))
                }
            }
            .animation(.snappy, value: members)
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 150)
        .background(AlmanacTintFill(group: colorIndex).clipShape(outer))
        .sticker(outer)
        .animation(.snappy, value: colorIndex)
        .accessibilityElement(children: .combine)
    }

    private func badge(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Theme.onHighlight)
            .frame(width: 30, height: 30)
            .background(Circle().fill(Theme.highlight))
            .overlay(Circle().strokeBorder(Theme.outlineColor, lineWidth: 1.5))
            .transition(.scale.combined(with: .opacity))
    }

    // MARK: Name & look

    private var detailsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Group name").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                TextField("Coorg weekend, Flat 302, Office lunch…", text: $name)
                    .font(Almanac.font(17, .semibold))
                    .focused($nameFocused)
                    .submitLabel(.done)
                    .padding(.horizontal, 14)
                    .frame(height: 50)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Theme.outlineColor, lineWidth: nameFocused ? 2 : 1.5))
            }
            .padding(.vertical, 16)
            RowDivider()
            VStack(alignment: .leading, spacing: 10) {
                Text("Card background").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                ColorSwatchPicker(selection: colorIndex) { index in colorIndex = index }
            }
            .padding(.vertical, 16)
        }
        .padding(.horizontal, 20)
        .background(card.fill(Theme.card))
        .sticker(card)
    }

    // MARK: People

    private var peopleCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            FlowLayout(spacing: 8) {
                ForEach(store.contacts.map(\.id) + newPeople, id: \.self) { person in
                    personChip(person)
                }
                Button {
                    showNewPerson = true
                } label: {
                    Label("Someone new", systemImage: "plus")
                        .font(Almanac.font(13, .semibold))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .background(Capsule().strokeBorder(Theme.tabIdle, style: StrokeStyle(lineWidth: 1.5, dash: [4])))
                }
                .buttonStyle(.plain)
            }
            if store.contacts.count > 1 {
                Button(members.count == store.contacts.count + newPeople.count ? "Clear all" : "Add everyone") {
                    withAnimation(.snappy) {
                        if members.count == store.contacts.count + newPeople.count {
                            members = []
                        } else {
                            members = Set(store.contacts.map(\.id) + newPeople)
                        }
                    }
                }
                .font(Almanac.font(13, .semibold))
                .foregroundStyle(Theme.ink)
                .underline()
                .buttonStyle(.plain)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card.fill(Theme.card))
        .sticker(card)
    }

    /// Avatar and name; picked people go lime with a tick.
    private func personChip(_ person: String) -> some View {
        let on = members.contains(person)
        return Button {
            withAnimation(.snappy) {
                if on { members.remove(person) } else { members.insert(person) }
            }
        } label: {
            HStack(spacing: 7) {
                PersonAvatar(personID: person, size: 28)
                Text(store.name(person)).font(Almanac.font(14, on ? .bold : .medium))
                if on {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                }
            }
            .foregroundStyle(on ? Theme.onHighlight : Theme.ink)
            .padding(.leading, 6)
            .padding(.trailing, 12)
            .frame(height: 40)
            .background(Capsule().fill(on ? Theme.highlight : Theme.card))
            .overlay(Capsule().strokeBorder(on ? Theme.ink : Theme.softLine, lineWidth: on ? 2 : 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(store.name(person))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func addNewPerson() {
        let trimmed = newPersonName.trimmingCharacters(in: .whitespaces)
        newPersonName = ""
        guard !trimmed.isEmpty else { return }
        let id = store.addGuest(named: trimmed)
        withAnimation(.snappy) {
            newPeople.append(id)
            members.insert(id)
        }
    }

    // MARK: How it works

    private var optionsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            ToggleRow(label: "Simplify debts",
                      subtitle: "Combine balances so the group needs fewer payments to settle",
                      isOn: $simplify)
            RowDivider()
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Default split").font(Almanac.font(15, .medium)).foregroundStyle(Theme.ink)
                    Text("How new expenses are split, unless you change it").font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                }
                SegmentedPills(options: SplitDefault.allCases.map { ($0, $0.rawValue) }, selection: $defaultSplit,
                               height: 32, fontSize: 12)
            }
            .padding(.vertical, 14)
            RowDivider()
            ToggleRow(label: "Trip mode",
                      subtitle: "Trip pace, a budget and a shareable trip wrap in Insights",
                      isOn: $tripMode)
            if tripMode {
                RowDivider()
                InputRow(label: "Trip budget (₹)", text: $budgetText, placeholder: "Optional, e.g. 40000", keyboard: .numberPad)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 4)
        .background(card.fill(Theme.card))
        .sticker(card)
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        let panel = UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26, style: .continuous)
        return VStack(spacing: 8) {
            HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(missing ?? "Ready to go")
                    .font(Almanac.font(12, .medium))
                    .foregroundStyle(missing == nil ? Theme.subtle : Theme.red)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(members.isEmpty ? "Just you" : "You + \(members.count)")
                    .font(Almanac.font(18, .bold)).tracking(-0.3)
                    .foregroundStyle(Theme.ink)
            }
            .frame(width: 124, alignment: .leading)
            PrimaryButton(title: "Create group", enabled: missing == nil) { create() }
            }
            if missing != nil { FormHint() }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 8)
        .background(
            panel.fill(Theme.card)
                .overlay(panel.stroke(Theme.outlineColor, lineWidth: Theme.outline))
                .padding(.horizontal, -Theme.outline)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    // MARK: Pieces

    private var card: RoundedRectangle { RoundedRectangle(cornerRadius: 22, style: .continuous) }

    private func section<Content: View>(_ title: String, trailing: String = "", @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(title)
                Spacer()
                if !trailing.isEmpty {
                    Text(trailing).font(Almanac.font(12, .semibold)).foregroundStyle(Theme.subtle)
                }
            }
            .padding(.horizontal, 4)
            content()
        }
    }

    private func create() {
        guard missing == nil else { return }
        store.createGroup(name: cleanName, colorIndex: colorIndex, members: picked, tripMode: tripMode,
                          budget: tripMode && rupees(budgetText) > 0 ? rupees(budgetText) : nil,
                          simplify: simplify, defaultSplit: defaultSplit)
        store.pop()
    }
}
