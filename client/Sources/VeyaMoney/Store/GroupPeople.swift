import Foundation

/// People who aren't on the app. They're added to a group by name and are full members from then on: offered on
/// every expense, with one balance. They join later, if ever, from an invite link made for them, and their place
/// and history become theirs. A name is never what matches someone to their place: the link is.
///
/// A link belongs to one group, and a personal link to one person's place in one group. Joining through it joins
/// that group and nothing else: the same person added by name to two groups needs each group's link.
extension AppStore {
    /// A name as it's compared: spaces tidied, case and accents ignored.
    static func nameKey(_ name: String) -> String {
        tidyName(name).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// A typed name with the spaces round it gone and one space between its words.
    static func tidyName(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Someone you already know by this name: from People, or added by name before. One-off guests, the kitty and
    /// you don't count. `excluding`: people who can't be the answer (already picked, already in the group).
    func contact(named name: String, excluding: Set<String> = []) -> Person? {
        let key = Self.nameKey(name)
        guard !key.isEmpty else { return nil }
        return contacts.first { !excluding.contains($0.id) && Self.nameKey($0.name) == key }
    }

    /// Whether this person has joined this group with their own account. Joining is per group: someone who joined
    /// one group from its link is still only a name in another until they open that group's link too.
    func hasJoined(_ personID: String, in groupID: String) -> Bool {
        if personID == "me" { return true }
        guard hasApp(personID) else { return false }
        return !(notJoinedIn[groupID]?.contains(personID) ?? false)
    }

    /// Whether this person has the app at all: they've joined at least one group you're in, or were in one.
    func hasApp(_ personID: String) -> Bool {
        personID == "me" || people[personID]?.accountID != nil
    }

    /// Where you already know this person from, for "Same Rahul?": a group they're in, or People.
    func whereKnown(_ person: Person) -> String {
        if let group = orderedGroups.first(where: { $0.members.contains(person.id) }) { return "in \(group.name)" }
        return person.accountID != nil ? "in your People" : "from before"
    }

    /// A new person who isn't on the app. Nothing shows until they're added to a group.
    @discardableResult
    func addPerson(named name: String) -> String {
        let clean = Self.memberName(name) ?? ""
        let id = nextID("p")
        people[id] = Person(id: id, name: clean.isEmpty ? "Someone" : clean, initials: SyncEngine.initials(clean), upi: "")
        return id
    }

    /// Adds someone to a group by name, as a full member: `existing` (someone you already know) or a new person.
    @discardableResult
    func addByName(_ name: String, as existing: String? = nil, to groupID: String) -> String {
        let id = existing ?? addPerson(named: name)
        if let group = groups[groupID], !group.members.contains(id) { addMember(id, to: groupID) }
        return id
    }

    /// Whether a typed UPI ID looks like one ("name@bank"), by the same pattern the server and your profile use
    /// (GP11). Empty is fine: it clears it.
    static func looksLikeUPI(_ text: String) -> Bool {
        let upi = text.trimmingCharacters(in: .whitespaces)
        if upi.isEmpty { return true }
        return upi.range(of: #"^[\w.\-]{2,256}@[a-zA-Z][a-zA-Z0-9.\-]{1,63}$"#, options: .regularExpression) != nil
    }

    /// The most people one group holds, as the server counts them: you, everyone added, and the kitty (GP10).
    static let maxGroupMembers = 100

    /// A name as a group keeps it (GP11): spaces tidied, hidden characters gone, 60 characters at most. Nil when
    /// nothing readable is left (no letter or number), so it's asked for again rather than sent and turned down.
    static func memberName(_ name: String) -> String? {
        // Line breaks become spaces first (`tidyName`), then whatever can't be seen goes.
        let visible = String(String.UnicodeScalarView(tidyName(name).unicodeScalars.filter { scalar in
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator: return false
            default: return true
            }
        }))
        let tidy = String(tidyName(visible).prefix(60)).trimmingCharacters(in: .whitespaces)
        guard tidy.unicodeScalars.contains(where: { CharacterSet.alphanumerics.contains($0) }) else { return nil }
        return tidy
    }

    /// A UPI ID for someone who isn't on the app, so you can pay them. People with the app set their own.
    @discardableResult
    func setUPI(_ text: String, for personID: String) -> Bool {
        let upi = text.trimmingCharacters(in: .whitespaces)
        guard personID != "me", people[personID] != nil, !hasApp(personID) else { return false }
        guard Self.looksLikeUPI(upi) else {
            showToast("A UPI ID looks like name@bank")
            return false
        }
        people[personID]?.upi = upi
        showToast(upi.isEmpty ? "UPI ID removed" : "UPI ID saved for \(name(personID))")
        return true
    }

    // MARK: One-off guests become members

    /// One-off guests with money in this group, by name: the same name typed on several expenses is one person.
    func guestsToMerge(_ groupID: String) -> [(name: String, ids: [String])] {
        let ids = participants(groupID).filter { !isKitty($0) && people[$0]?.isGuest == true }
        var order: [String] = []
        var byName: [String: [String]] = [:]
        for id in ids {
            let key = Self.nameKey(name(id))
            if byName[key] == nil { order.append(key) }
            byName[key, default: []].append(id)
        }
        return order.compactMap { key in
            guard let ids = byName[key], let first = ids.first else { return nil }
            return (name: name(first), ids: ids)
        }
    }

    /// Makes one-off guests of the same name one full member of the group. Everything they paid, owe and settled
    /// moves to one person, so they have one balance and are offered on the next expense.
    func makeMember(guests ids: [String], in groupID: String) {
        guard let keep = ids.first, groups[groupID] != nil, people[keep] != nil else { return }
        let others = Set(ids.dropFirst())
        if !others.isEmpty {
            for index in groupExpenses.indices where groupExpenses[index].groupID == groupID {
                var e = groupExpenses[index]
                if others.contains(e.paidBy) { e.paidBy = keep }
                for i in e.payments.indices where others.contains(e.payments[i].person) { e.payments[i].person = keep }
                var splits: [String: Int] = [:]
                for (person, amount) in e.splits { splits[others.contains(person) ? keep : person, default: 0] += amount }
                e.splits = splits
                for i in e.items.indices {
                    var seen: Set<String> = []
                    e.items[i].people = e.items[i].people.map { others.contains($0) ? keep : $0 }.filter { seen.insert($0).inserted }
                }
                if e != groupExpenses[index] { groupExpenses[index] = e }
            }
            for index in settlements.indices where settlements[index].groupID == groupID {
                if others.contains(settlements[index].from) { settlements[index].from = keep }
                if others.contains(settlements[index].to) { settlements[index].to = keep }
            }
            // Money from someone to themselves means nothing.
            settlements.removeAll { $0.groupID == groupID && $0.from == $0.to }
            for id in others { people[id] = nil }
        }
        people[keep]?.isGuest = false
        updateGroup(groupID) { if !$0.members.contains(keep) { $0.members.append(keep) } }
        showToast("\(name(keep)) is in \(groups[groupID]?.name ?? "the group") now")
    }

    // MARK: Invites and codes

    /// An invite code from what was typed or pasted: the code itself, or the link it came in.
    static func inviteCode(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Codes never use O, I, 0 or 1 (they read alike), so one with any of them is a typing slip: it isn't
        // sent, and doesn't count towards the tries allowed.
        let valid = { (code: String) -> Bool in (6...12).contains(code.count) && !code.contains(where: { "OI01".contains($0) }) }
        // A whole message was pasted, with words after the link: the code is what follows "/invite/".
        if let range = trimmed.range(of: "/invite/", options: [.caseInsensitive, .backwards]) {
            let code = String(trimmed[range.upperBound...].prefix(while: { $0.isLetter || $0.isNumber })).uppercased()
            if valid(code) { return code }
        }
        let last = trimmed.split(whereSeparator: { $0 == "/" || $0 == " " || $0 == "\n" }).last.map(String.init) ?? trimmed
        let code = last.uppercased().filter { $0.isLetter || $0.isNumber }
        return valid(code) ? code : nil
    }

    /// The message that goes with someone's own invite link.
    func personalInviteMessage(group groupID: String, person personID: String, link: String) -> String {
        let first = name(personID).split(separator: " ").first.map(String.init) ?? name(personID)
        return "Hi \(first), I\u{2019}ve added you to \"\(groups[groupID]?.name ?? "my group")\" on Veya Money so we can split expenses. "
            + "This link is just for you: \(link)"
    }

    /// Shares someone's own invite link: made on the server, then the share sheet opens with the message written.
    func invite(_ personID: String, to groupID: String) {
        guard AppConfig.shared.invites else { return showToast("Invites are paused for a moment. Try again later.") }
        Task { @MainActor in
            do {
                let link = try await SyncEngine.shared.personalInviteLink(group: groupID, person: personID)
                ShareOut.text(personalInviteMessage(group: groupID, person: personID, link: link))
            } catch {
                showToast(SyncEngine.describe(error))
            }
        }
    }

    /// The group's owner puts a place back to "not joined yet" when the wrong person joined as it.
    func undoJoin(_ personID: String, in groupID: String) {
        Task { @MainActor in
            do {
                try await SyncEngine.shared.undoJoin(group: groupID, person: personID)
                showToast("\(name(personID)) is back to not joined. Send them a new link.")
            } catch {
                showToast(SyncEngine.describe(error))
            }
        }
    }
}
