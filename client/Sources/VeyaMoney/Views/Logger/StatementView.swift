import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Statement

/// A month as a statement: every logged row in date order with money out and money in,
/// totals at the top, and the whole thing exportable as a CSV file.
struct StatementView: View {
    enum Filter: String, CaseIterable, Hashable {
        case all = "All"
        case out = "Money out"
        case moneyIn = "Money in"
    }

    @Environment(AppStore.self) private var store
    let monthsAgo: Int
    @State private var filter: Filter = .all

    var body: some View {
        let lines = store.statementLines(monthsAgo: monthsAgo)
        let shown = lines.filter { line in
            switch filter {
            case .all: return true
            case .out: return line.out != nil
            case .moneyIn: return line.moneyIn != nil
            }
        }
        let days = Dictionary(grouping: shown, by: \.txn.day).sorted { $0.key < $1.key }
        ScrollView {
            VStack(spacing: 18) {
                summary(lines)
                SegmentedPills(options: Filter.allCases.map { ($0, $0.rawValue) }, selection: $filter.animation(.snappy), height: 38)
                if days.isEmpty {
                    RichEmptyState(
                        animation: "EmptyStatement", tint: Till.toneColor, title: "Nothing here",
                        message: "No \(filter == .moneyIn ? "money in" : "payments") logged in \(store.monthFullName(ago: monthsAgo)) yet. Once there is, it's listed here day by day, ready to export.")
                } else {
                    FormCard {
                        ForEach(days, id: \.key) { entry in
                            Text(store.dayLabel(entry.key, monthsAgo: monthsAgo).uppercased())
                                .font(.system(size: 12, weight: .semibold))
                                .tracking(0.5)
                                .foregroundStyle(Till.ink2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 14)
                                .padding(.bottom, 2)
                            ForEach(entry.value) { line in
                                StatementRow(line: line)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        .tillScreen("Statement")
    }

    private func summary(_ lines: [StatementLine]) -> some View {
        let moneyOut = lines.compactMap(\.out).reduce(0, +)
        let moneyIn = lines.compactMap(\.moneyIn).reduce(0, +)
        let notCounted = lines.filter { !$0.counted && ($0.out != nil) }.compactMap(\.out).reduce(0, +)
        let csv = store.statementCSV(monthsAgo: monthsAgo)
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(store.monthTitle(ago: monthsAgo))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Till.ink)
                Text("\(store.statementPeriod(monthsAgo: monthsAgo)) · \(lines.count) entr\(lines.count == 1 ? "y" : "ies")")
                    .font(.system(size: 13))
                    .foregroundStyle(Till.ink2)
            }
            HStack(spacing: 8) {
                total("Money out", "−" + store.inr(moneyOut), color: Till.ink)
                total("Money in", "+" + store.inr(moneyIn), color: Till.good)
                total("Net", (moneyIn >= moneyOut ? "+" : "−") + store.inr(abs(moneyIn - moneyOut)),
                      color: moneyIn >= moneyOut ? Till.good : Till.bad)
            }
            if notCounted > 0 {
                Text("\(store.inr(notCounted)) of money out isn't counted as spending (card bills, transfers, ATM cash, reimbursed).")
                    .font(.system(size: 12))
                    .foregroundStyle(Till.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ShareLink(item: csv, preview: SharePreview(csv.name, image: Image(systemName: "doc.text"))) {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.arrow.up").font(.system(size: 14, weight: .semibold))
                    Text("Export as CSV").font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(Till.ground)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Capsule().fill(Till.ink))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Till.tile))
        .sticker(shape)
    }

    private func total(_ label: String, _ value: String, color: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(Till.ink2)
            Text(value)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(shape.fill(Till.tile))
        .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
    }
}

private struct StatementRow: View {
    @Environment(AppStore.self) private var store
    let line: StatementLine

    var body: some View {
        Button {
            store.push(.transaction(line.txn.id))
        } label: {
            HStack(spacing: 12) {
                TxnIcon(txn: line.txn, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.txn.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Till.ink).fixedSize(horizontal: false, vertical: true)
                    Text(line.detail).font(.system(size: 12)).foregroundStyle(Till.ink2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    if let out = line.out {
                        Text("−" + store.inr(out))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(line.counted ? Till.ink : Till.ink2)
                    }
                    if let moneyIn = line.moneyIn {
                        Text("+" + store.inr(moneyIn))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Till.good)
                    }
                    Text(line.type).font(.system(size: 11)).foregroundStyle(Till.ink2)
                }
            }
            .frame(minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Link

/// "Statement · export as CSV", for the bottom of a month's screens.
struct StatementLink: View {
    @Environment(AppStore.self) private var store
    let monthsAgo: Int

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Button {
            store.push(.statement(monthsAgo))
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "doc.text")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Till.ink)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(0.08)))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Statement").font(.system(size: 15, weight: .semibold)).foregroundStyle(Till.ink)
                    Text("Every entry for \(store.monthFullName(ago: monthsAgo)) · export as CSV")
                        .font(.system(size: 12)).foregroundStyle(Till.ink2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Till.ink)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(shape.fill(Till.tile))
            .sticker(shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Statement data

/// One row of the statement.
struct StatementLine: Identifiable {
    let txn: Txn
    /// "Spending", "Money in", "Refund", "Paid you back"…
    let type: String
    let detail: String
    /// What left your pocket (your share for group bills), or nil.
    let out: Int?
    let moneyIn: Int?
    /// Whether it's in your spending totals.
    let counted: Bool
    var id: String { txn.id }
}

/// The statement as a .csv file for the share sheet.
struct StatementCSV: Transferable {
    let name: String
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { file in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(file.name)
            try file.text.write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
    }
}

extension AppStore {
    /// Every logged row of a month, oldest first.
    func statementLines(monthsAgo: Int) -> [StatementLine] {
        txns.filter { $0.monthsAgo == monthsAgo && $0.status == .logged }
            .sorted { $0.sortKey < $1.sortKey }
            .map(statementLine)
    }

    func statementLine(_ t: Txn) -> StatementLine {
        let group = t.groupID.flatMap { groups[$0]?.name }
        switch t.kind {
        case .expense:
            var detail = [t.parts.isEmpty ? t.category.label : t.parts.map(\.category.label).joined(separator: " + "), t.source]
            if let group { detail.append("your share of \(inr(t.total)) in \(group)") }
            if t.notSpending { detail.append(t.excludeReason ?? "not counted") }
            return StatementLine(txn: t, type: "Spending", detail: detail.joined(separator: " · "),
                                 out: group != nil ? t.share : t.total, moneyIn: nil, counted: isCounted(t))
        case .income:
            return StatementLine(txn: t, type: (t.incomeType ?? .other).label, detail: "Money in · \(t.source)",
                                 out: nil, moneyIn: t.total, counted: false)
        case .refund:
            return StatementLine(txn: t, type: "Refund", detail: "Comes off \(t.category.label) · \(t.source)",
                                 out: nil, moneyIn: t.total, counted: false)
        case .received:
            return StatementLine(txn: t, type: "Paid you back", detail: [group, t.source].compactMap { $0 }.joined(separator: " · "),
                                 out: nil, moneyIn: t.total, counted: false)
        case .paidBack:
            return StatementLine(txn: t, type: "You paid back", detail: [group, t.source].compactMap { $0 }.joined(separator: " · "),
                                 out: t.total, moneyIn: nil, counted: false)
        case .transfer:
            return StatementLine(txn: t, type: "Transfer", detail: "Between your accounts · \(t.source)",
                                 out: t.total, moneyIn: nil, counted: false)
        case .atm:
            return StatementLine(txn: t, type: "Cash withdrawal", detail: "ATM · \(t.source)",
                                 out: t.total, moneyIn: nil, counted: false)
        }
    }

    /// "1 – 12 Nov 2026" for this month, "1 – 31 Oct 2026" for an earlier one.
    func statementPeriod(monthsAgo: Int) -> String {
        let last = monthsAgo == 0 ? today : daysInMonth(ago: monthsAgo)
        let year = Calendar.india.component(.year, from: date(day: 1, monthsAgo: monthsAgo))
        return "1 – \(last) \(shortMonthName(ago: monthsAgo)) \(year)"
    }

    /// The statement as CSV: one line per row, money out and in in separate columns.
    func statementCSV(monthsAgo: Int) -> StatementCSV {
        func cell(_ text: String) -> String { "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_IN")
        formatter.timeZone = IndiaTime.zone
        formatter.dateFormat = "dd MMM yyyy"
        var rows = [["Date", "Time", "Description", "Type", "Category", "Paid with / source", "Group", "Total amount",
                     "Money out", "Money in", "Counted as spending", "Note"].map(cell).joined(separator: ",")]
        for line in statementLines(monthsAgo: monthsAgo) {
            let t = line.txn
            let category: String
            switch t.kind {
            case .expense: category = t.parts.isEmpty ? t.category.label : t.parts.map { "\($0.category.label) \($0.amount)" }.joined(separator: " + ")
            case .refund: category = t.category.label
            case .income: category = (t.incomeType ?? .other).label
            default: category = ""
            }
            let fields = [
                formatter.string(from: date(day: t.day, monthsAgo: t.monthsAgo)),
                timeLabel(t.minute),
                t.title,
                line.type,
                category,
                t.source,
                t.groupID.flatMap { groups[$0]?.name } ?? "",
                String(t.total),
                line.out.map(String.init) ?? "",
                line.moneyIn.map(String.init) ?? "",
                line.counted ? "Yes" : "No",
                t.note,
            ]
            rows.append(fields.map(cell).joined(separator: ","))
        }
        let lines = statementLines(monthsAgo: monthsAgo)
        let out = lines.compactMap(\.out).reduce(0, +)
        let moneyIn = lines.compactMap(\.moneyIn).reduce(0, +)
        let spent = monthTotal(ago: monthsAgo)
        rows.append("")
        rows.append([cell("Total"), "", "", "", "", "", "", "", cell(String(out)), cell(String(moneyIn)), "", ""].joined(separator: ","))
        rows.append([cell("Counted as spending"), "", "", "", "", "", "", "", cell(String(spent)), "", "", ""].joined(separator: ","))
        let name = "Veya-Money-statement-\(monthFullName(ago: monthsAgo))-\(Calendar.india.component(.year, from: date(day: 1, monthsAgo: monthsAgo))).csv"
        return StatementCSV(name: name, text: rows.joined(separator: "\n"))
    }
}
