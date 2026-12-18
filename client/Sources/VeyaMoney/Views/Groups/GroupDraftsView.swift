import SwiftUI

/// SV4: group expenses the server turned down, each with the reason, in the Activity day cards' look. "Edit" opens
/// it as it was typed; "Discard" asks first. One whose group is gone can only be discarded.
struct GroupDraftsCard: View {
    @Environment(AppStore.self) private var store
    let drafts: [GroupDraft]
    /// On the list of every draft: each row names its group.
    var showGroup = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(drafts.count == 1 ? "Not saved" : "\(drafts.count) not saved")
            VStack(spacing: 0) {
                ForEach(drafts) { draft in
                    row(draft)
                    if draft.id != drafts.last?.id { RowDivider() }
                }
            }
            .padding(.horizontal, 16)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.card))
            .sticker(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func row(_ draft: GroupDraft) -> some View {
        let groupThere = store.groups[draft.expense.groupID] != nil
        let place = showGroup ? (groupThere ? " in \(store.groups[draft.expense.groupID]?.name ?? draft.groupName)" : " in \(draft.groupName), which is gone") : ""
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Theme.warn)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.warn.opacity(0.14)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(draft.expense.title.isEmpty ? "An expense" : draft.expense.title)
                        .font(Almanac.font(15, .semibold)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(store.inr(draft.expense.amount))\(place). \(draft.reason)")
                        .font(Almanac.font(12.5, .medium)).foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                if groupThere {
                    SmallButton(title: "Edit and save", style: .lime) { store.push(.groupDraft(draft.id)) }
                }
                SmallButton(title: "Discard", style: .outline) {
                    store.ask("Discard this expense?", "\(draft.expense.title), \(store.inr(draft.expense.amount)). It was never saved to the group, so nobody else sees it.",
                              action: "Discard") {
                        store.discardDraft(draft.id)
                    }
                }
            }
            .padding(.leading, 52)
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .contain)
    }
}

/// Every turned-down expense, from the Groups tab: for those whose group is gone too.
struct GroupDraftsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if store.groupDrafts.isEmpty {
                    EmptyState(systemImage: "checkmark", title: "Nothing waiting", message: "Every expense you added has been saved to its group.")
                } else {
                    Text("The group didn\u{2019}t take these. Each says why. Change what it says and save again, or discard it.")
                        .font(Almanac.font(13.5, .medium)).foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    GroupDraftsCard(drafts: store.groupDrafts, showGroup: true)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .almanacScreen("Not saved")
    }
}
