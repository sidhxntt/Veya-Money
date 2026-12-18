import SwiftUI
import UniformTypeIdentifiers

/// Start a group: name and look, who's in it, and how it should work, with a live preview of
/// the card at the top and the create button pinned at the bottom. People you've been in a group with are
/// suggested and go straight in; everyone else joins from the invite link, which opens as soon as it's made.
struct NewGroupView: View {
    @Environment(AppStore.self) private var store
    @State private var name = ""
    @State private var colorIndex = 3
    @State private var members: Set<String>
    /// People typed by name who aren't on the app. They're made when the group is, so nothing is left behind if it isn't.
    @State private var typed: [String] = []
    @State private var tripMode = false
    @State private var simplify = true
    @State private var defaultSplit: SplitDefault = .equal
    @State private var budgetText = ""
    @State private var search = ""
    @FocusState private var nameFocused: Bool
    /// Moving over from Splitwise (R10): its CSV export, then the review before anything is made.
    @State private var importing = false
    @State private var review: ImportReview?
    @State private var importError: String?

    /// A Splitwise export read and waiting for its review.
    struct ImportReview: Identifiable {
        let id = UUID()
        var export: SplitwiseExport
        var name: String
    }

    /// `with`: someone already picked (from the People list).
    init(with person: String? = nil) {
        _members = State(initialValue: person.map { [$0] } ?? [])
    }

    private var cleanName: String { name.trimmingCharacters(in: .whitespaces) }

    /// Picked people in a steady order.
    private var picked: [String] { store.contacts.map(\.id).filter { members.contains($0) } }

    /// Everyone going in besides you: picked people, and those typed by name.
    private var count: Int { members.count + typed.count }
    /// A group holds 100 people, you included (GP10).
    private var full: Bool { count >= AppStore.maxGroupMembers - 1 }
    private func sayFull() { store.showToast("A group can have up to \(AppStore.maxGroupMembers) people, you included") }

    /// The account has no name yet (AC4): asked here, before the group is made.
    @State private var askName = false
    @State private var myName = ""
    private var cleanMyName: String { myName.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var missing: String? {
        cleanName.isEmpty ? "Name the group" : askName && cleanMyName.isEmpty ? "Add your name" : nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                preview
                if askName { section("You") { YourNameField(text: $myName) } }
                section("Name & look") { detailsCard }
                section("People", trailing: count == 0 ? "" : full ? "\(count) picked, the most" : "\(count) picked") { peopleCard }
                section("How it works") { optionsCard }
                splitwiseImport
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 24)
            .animation(.snappy, value: tripMode)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .almanacScreen("New group")
        .onAppear { if YourNameField.needed(store) { askName = true } }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText]) { result in
            readExport(result)
        }
        .drawer(item: $review) { review in
            SplitwiseReviewSheet(export: review.export, name: review.name, me: store.splitwiseMe(review.export)) { me, same, name in
                finishImport(review.export, me: me, same: same, name: name)
            }
            .environment(store)
        }
    }

    // MARK: Splitwise

    private var splitwiseImport: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { importing = true } label: {
                Label("Import a group from Splitwise", systemImage: "square.and.arrow.down")
                    .font(Almanac.font(15, .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Capsule().fill(Theme.card))
                    .sticker(Capsule())
            }
            .buttonStyle(.plain)
            Text(importError ?? "In Splitwise, open the group, then Export as spreadsheet, and pick that file here.")
                .font(Almanac.font(12, .medium))
                .foregroundStyle(importError == nil ? Theme.subtle : Theme.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func readExport(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // Saved again from Excel, Numbers or Sheets, it may not be UTF-8 any more (SW3).
        guard let data = try? Data(contentsOf: url), let text = SplitwiseExport.text(data) else {
            importError = "Couldn't read that file."
            return
        }
        do {
            let export = try SplitwiseExport.parse(text)
            importError = nil
            let file = url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "_", with: " ")
            review = ImportReview(export: export, name: cleanName.isEmpty ? (file.isEmpty ? "From Splitwise" : file) : cleanName)
        } catch SplitwiseExport.Failure.empty {
            importError = "Nothing in that file to bring in: it has no rows in rupees with money owed."
        } catch {
            importError = "That doesn't look like a Splitwise export. Use Export as spreadsheet in the Splitwise group."
        }
    }

    private func finishImport(_ export: SplitwiseExport, me: Int, same: [Int: SplitwiseExport.Same], name: String) {
        review = nil
        let id = store.importSplitwise(export, me: me, name: name, same: same)
        Task { @MainActor in
            // Once the drawer has slid away.
            try? await Task.sleep(for: .milliseconds(400))
            store.pop()
            store.push(.group(id))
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
                    Text(count == 0 ? "Just you so far" : "You + \(count) \(count == 1 ? "person" : "people")")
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
                if count + 1 > shown.count {
                    Text("+\(count + 1 - shown.count)")
                        .font(Almanac.font(11, .bold))
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Theme.card))
                        .overlay(Circle().strokeBorder(Theme.outlineColor, lineWidth: 2))
                }
            }
            .animation(.snappy, value: members)
            .animation(.snappy, value: typed)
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
        let known = store.knownPeople
        let wanted = search.trimmingCharacters(in: .whitespaces)
        let shown = wanted.isEmpty ? known : known.filter { $0.name.localizedCaseInsensitiveContains(wanted) }
        return VStack(alignment: .leading, spacing: 14) {
            if !known.isEmpty {
                Text("People you\u{2019}ve been in a group with").font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                if known.count > 8 {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.subtle)
                        TextField("Search", text: $search).font(Almanac.font(15, .medium)).autocorrectionDisabled()
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 42)
                    .background(Capsule().strokeBorder(Theme.softLine, lineWidth: 1.5))
                }
                FlowLayout(spacing: 8) {
                    ForEach(shown) { person in personChip(person.id) }
                }
                if shown.isEmpty {
                    Text("Nobody called \u{201C}\(wanted)\u{201D} in your People. Add them by name below, or send the link.")
                        .font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
                RowDivider()
            }
            byNameBlock
            RowDivider()
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "link")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 34, height: 34)
                    .overlay(Circle().strokeBorder(Theme.softLine, lineWidth: 1.5))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Or let people join with the group\u{2019}s link")
                        .font(Almanac.font(15, .semibold)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("You\u{2019}ll get it as soon as the group is made. Anyone with the link can join.")
                        .font(Almanac.font(12.5, .medium)).foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card.fill(Theme.card))
        .sticker(card)
    }

    /// People who aren't on the app: add them by name and they're full members from the start. The ones you've
    /// added by name before are offered again, so the same person isn't made twice.
    private var byNameBlock: some View {
        let before = store.contacts.filter { $0.accountID == nil }
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Not on Veya Money? Add them by name").font(Almanac.font(15, .semibold)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("They\u{2019}re in every split from the start. Send them their own link whenever you like, and their share becomes theirs when they join.")
                    .font(Almanac.font(12.5, .medium)).foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            AddByNameField(taken: members, typed: typed) { name, existing in
                guard !full else { return sayFull() }
                withAnimation(.snappy) {
                    if let existing { members.insert(existing) } else { typed.append(name) }
                }
            }
            if !before.isEmpty || !typed.isEmpty {
                FlowLayout(spacing: 8) {
                    ForEach(before) { person in personChip(person.id) }
                    ForEach(typed, id: \.self) { name in typedChip(name) }
                }
            }
        }
    }

    /// A name typed just now: tap to take it off.
    private func typedChip(_ name: String) -> some View {
        Button {
            withAnimation(.snappy) { typed.removeAll { $0 == name } }
        } label: {
            HStack(spacing: 7) {
                Text(name).font(Almanac.font(14, .bold))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(Theme.onHighlight)
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(Capsule().fill(Theme.highlight))
            .overlay(Capsule().strokeBorder(Theme.ink, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name), added by name")
        .accessibilityHint("Takes them off")
    }

    /// Avatar and name; picked people go lime with a tick.
    private func personChip(_ person: String) -> some View {
        let on = members.contains(person)
        return Button {
            if !on, full { return sayFull() }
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
                    .fixedSize(horizontal: false, vertical: true)
                Text(count == 0 ? "Just you" : "You + \(count)")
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
        if askName, YourNameField.needed(store) { store.settings.name = cleanMyName }
        // People typed by name are made now, as full members who haven't joined yet.
        let named: [String] = typed.map { store.addPerson(named: $0) }
        let id = store.createGroup(name: cleanName, colorIndex: colorIndex, members: picked + named, tripMode: tripMode,
                          budget: tripMode && rupees(budgetText) > 0 ? rupees(budgetText) : nil,
                          simplify: simplify, defaultSplit: defaultSplit)
        store.pop()
        store.push(.group(id))
        // The way in for everyone else.
        guard AppConfig.shared.invites else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            store.sheet = .inviteQR(id)
        }
    }
}
