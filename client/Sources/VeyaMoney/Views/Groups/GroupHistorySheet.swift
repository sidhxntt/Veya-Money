import SwiftUI

/// A group's history from the server (R6) and its recently deleted expenses, each with Restore (R5).
struct GroupHistorySheet: View {
    @Environment(AppStore.self) private var store
    let groupID: String
    @State private var events: [GroupEventLine] = []
    @State private var deleted: [DeletedItem] = []
    @State private var loading = true
    @State private var failed = false
    @State private var restoring: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SheetHeader(title: "History", subtitle: store.groups[groupID].map { "Who added, changed or deleted what in \($0.name)" })
                if loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 30)
                } else if failed {
                    HistoryNote(text: "Couldn't load the history. Check your connection and try again.")
                } else {
                    if !deleted.isEmpty {
                        SectionLabel("Recently deleted")
                        HistoryCard {
                            ForEach(deleted) { item in
                                DeletedRow(item: item, restoring: restoring == item.id) { restore(item) }
                                if item.id != deleted.last?.id { RowDivider() }
                            }
                        }
                        HistoryNote(text: "Deleted expenses and settle-ups can be brought back for 30 days, by anyone in the group.")
                    }
                    SectionLabel("Changes")
                    if events.isEmpty { HistoryNote(text: "Nothing yet.") }
                    HistoryCard {
                        ForEach(events) { event in
                            EventRow(event: event)
                            if event.id != events.last?.id { RowDivider() }
                        }
                    }
                }
            }
            .padding(20)
        }
        .task { await load() }
    }

    private func load() async {
        do {
            async let history = SyncEngine.shared.groupHistory(groupID)
            async let gone = SyncEngine.shared.deletedExpenses(groupID)
            (events, deleted) = try await (history, gone)
            failed = false
        } catch {
            failed = true
        }
        loading = false
    }

    private func restore(_ item: DeletedItem) {
        restoring = item.id
        Task {
            do {
                if item.settleUp {
                    try await SyncEngine.shared.restoreSettlement(groupID, item.id)
                } else {
                    try await SyncEngine.shared.restoreExpense(groupID, item.id)
                }
                store.showToast("\(item.title) is back")
                await load()
            } catch {
                store.showToast("Couldn't bring \(item.title) back. Try again in a moment.")
            }
            restoring = nil
        }
    }
}

/// Groups you deleted in the last 30 days, with Restore (R5).
struct DeletedGroupsSheet: View {
    @Environment(AppStore.self) private var store
    @State private var groups: [DeletedItem] = []
    @State private var loading = true
    @State private var restoring: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SheetHeader(title: "Recently deleted groups", subtitle: "Groups you made and deleted in the last 30 days")
                if loading {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 30)
                } else if groups.isEmpty {
                    HistoryNote(text: "None. A group you delete can be brought back here for 30 days, for everyone in it.")
                } else {
                    HistoryCard {
                        ForEach(groups) { item in
                            DeletedRow(item: item, restoring: restoring == item.id) { restore(item) }
                            if item.id != groups.last?.id { RowDivider() }
                        }
                    }
                    // Empty it for good: nobody can bring these back after.
                    ConfirmPop(label: groups.count == 1 ? "Delete for good" : "Delete all for good",
                               confirmLabel: groups.count == 1 ? "Delete" : "Delete all") {
                        await deleteAll()
                    }
                    .padding(.top, 8)
                    HistoryNote(text: "Deleted for good, they can\u{2019}t be brought back, by you or anyone in them.")
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(20)
        }
        .task {
            groups = (try? await SyncEngine.shared.deletedGroups()) ?? []
            loading = false
        }
    }

    /// Empties Recently deleted. The list goes once the pill has said so.
    private func deleteAll() async -> Bool {
        do {
            try await SyncEngine.shared.purgeDeletedGroups()
        } catch {
            store.showToast("Couldn\u{2019}t delete them. Try again in a moment.")
            return false
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            withAnimation(.snappy) { groups = [] }
        }
        return true
    }

    private func restore(_ item: DeletedItem) {
        restoring = item.id
        Task {
            do {
                try await SyncEngine.shared.restoreGroup(item.id)
                groups.removeAll { $0.id == item.id }
                store.showToast("\(item.title) is back, for everyone in it")
            } catch {
                store.showToast("Couldn't bring \(item.title) back. Try again in a moment.")
            }
            restoring = nil
        }
    }
}

/// One expense's edit history on its screen: added, edited, deleted, brought back, and by whom (R6).
struct ExpenseHistoryCard: View {
    let groupID: String
    let expenseID: String
    /// The expense as shown: when it changes (an edit synced), the history loads again.
    let version: GroupExpense
    @State private var events: [GroupEventLine] = []

    var body: some View {
        Group {
            if !events.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("History")
                    HistoryCard {
                        ForEach(events) { event in
                            EventRow(event: event)
                            if event.id != events.last?.id { RowDivider() }
                        }
                    }
                }
            }
        }
        .task(id: version) {
            events = (try? await SyncEngine.shared.groupHistory(groupID, expenseID: expenseID)) ?? events
        }
    }
}

private struct HistoryCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, 16)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.card))
            .sticker(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

private struct HistoryNote: View {
    let text: String
    var body: some View {
        Text(text).font(Almanac.font(13, .medium)).foregroundStyle(Theme.subtle)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct EventRow: View {
    let event: GroupEventLine
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(event.text).font(Almanac.font(15, .semibold)).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let date = event.date {
                Text(date.formatted(date: .abbreviated, time: .shortened)).font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
    }
}

private struct DeletedRow: View {
    @Environment(AppStore.self) private var store
    let item: DeletedItem
    let restoring: Bool
    let restore: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(Almanac.font(15, .semibold)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(store.inr(item.amount) + (item.deletedAt.map { " · deleted \($0.formatted(date: .abbreviated, time: .omitted))" } ?? ""))
                    .font(Almanac.font(12, .medium)).foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if restoring {
                ProgressView()
            } else {
                SmallButton(title: "Restore", style: .outline, height: 32, action: restore)
            }
        }
        .padding(.vertical, 12)
    }
}
