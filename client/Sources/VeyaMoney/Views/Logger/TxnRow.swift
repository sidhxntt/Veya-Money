import SwiftUI

/// What a transaction looks like in a list.
struct TxnDisplay {
    var title: String
    var initial: String
    var personID: String? = nil
    var swatch: Swatch
    var dot: Color
    var subtitle: String
    var amount: String
    var amountColor: Color
}

extension AppStore {
    func display(_ t: Txn) -> TxnDisplay {
        let group = t.groupID.flatMap { groups[$0] }
        let subtitle: String
        let amount: String
        var color = Theme.ink
        var swatch = t.category.swatch
        switch t.kind {
        case .received:
            subtitle = "Paid you back" + (group.map { " · \($0.name)" } ?? "")
            amount = "+" + inr(t.total)
            color = Theme.green
            swatch = Theme.settledSwatch
        case .paidBack:
            subtitle = "You paid back" + (group.map { " · \($0.name)" } ?? "")
            amount = "−" + inr(t.total)
            swatch = Theme.settledSwatch
        case .income:
            let type = t.incomeType ?? .other
            subtitle = (t.status == .review ? "Money in · " : "\(type.label) · ") + "\(t.sourceLabel)" + (t.recurringID != nil ? " · monthly" : "")
            amount = "+" + inr(t.total)
            color = Theme.green
            swatch = Swatch(bg: type.color, fg: Theme.ink)
        case .refund:
            subtitle = "Refund · comes off \(t.category.label)"
            amount = "+" + inr(t.total)
            color = Theme.green
        case .transfer:
            subtitle = "Between your accounts · not counted"
            amount = inr(t.total)
            color = Theme.subtle
            swatch = Swatch(bg: Theme.chip, fg: Theme.ink)
        case .atm:
            subtitle = "Cash withdrawal · \(t.source)"
            amount = inr(t.total)
            color = Theme.subtle
            swatch = Swatch(bg: Theme.chip, fg: Theme.ink)
        case .expense:
            if t.notSpending {
                subtitle = "\(t.excludeReason ?? "Bill payment") · not counted"
                amount = "−" + inr(t.total)
                color = Theme.subtle
            } else if let group {
                subtitle = "Your share of \(inr(t.total)) · \(group.name)"
                amount = "−" + inr(t.share)
            } else if let emi = emiLabel(t) {
                subtitle = "\(emi) · \(t.sourceLabel)"
                amount = "−" + inr(t.share)
            } else {
                let parts = t.parts.isEmpty ? t.category.label : "\(t.parts.count) categories"
                subtitle = "\(t.sourceLabel) · \(timeLabel(t.minute)) · \(parts)" + (t.recurringID != nil ? " · monthly" : "")
                amount = "−" + inr(t.status == .review ? t.total : t.share)
            }
        }
        return TxnDisplay(title: t.title, initial: String(t.title.prefix(1)).uppercased(), personID: t.personID,
                          swatch: swatch, dot: Theme.sourceColor(t.source),
                          subtitle: subtitle, amount: amount, amountColor: color)
    }

    /// SF Symbol shown instead of initials for rows that aren't a shop or a person.
    func symbol(for t: Txn) -> String? {
        switch t.kind {
        case .income: return (t.incomeType ?? .other).symbol
        case .refund: return "arrow.uturn.backward"
        case .transfer: return "arrow.left.arrow.right"
        case .atm: return "banknote"
        default: return nil
        }
    }
}

struct TxnRow: View {
    @Environment(AppStore.self) private var store
    /// On the Till home (and other black screens) the row draws light on dark.
    @Environment(\.ember) private var emberStyle
    @Environment(\.till) private var till
    let txn: Txn

    private var ember: Bool { emberStyle || till }

    var body: some View {
        let d = store.display(txn)
        let amountColor = !ember ? d.amountColor
            : d.amountColor == Theme.ink ? Till.ink : d.amountColor == Theme.subtle ? Till.ink2 : Till.good
        Button {
            store.push(.transaction(txn.id))
        } label: {
            HStack(spacing: 12) {
                TxnIcon(txn: txn)
                VStack(alignment: .leading, spacing: 2) {
                    // A long shop name or source wraps (IN4) rather than being cut.
                    Text(d.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(ember ? Till.ink : Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(d.subtitle).font(.system(size: 12, weight: till ? .medium : .regular)).foregroundStyle(ember ? Till.ink2 : Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Text(d.amount).font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(amountColor)
            }
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Row icon

/// The same look as the Groups activity list: the category tile with a small badge in the corner.
/// Group shares show who paid; your own payments show where they were caught (SMS, email,
/// screenshot, cash…). Settle-ups keep the person's avatar.
struct TxnIcon: View {
    @Environment(AppStore.self) private var store
    @Environment(\.till) private var till
    let txn: Txn
    var size: CGFloat = 42

    /// What the badge sits on: the ground in Till's style.
    private var rim: Color { till ? Till.ground : Theme.card }

    var body: some View {
        Group {
            if txn.kind == .received || txn.kind == .paidBack, let personID = txn.personID {
                PersonAvatar(personID: personID, size: size, dot: txn.kind == .received ? Theme.groupsHeaderOwed : Theme.tabIdle)
            } else {
                tile
                    .overlay(alignment: .bottomTrailing) { badge.offset(x: 5, y: 5) }
                    .padding(.trailing, 4)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var tile: some View {
        switch txn.kind {
        case .expense:
            CategoryIcon(category: txn.parts.count > 1 ? (txn.parts.max { $0.amount < $1.amount }?.category ?? txn.category) : txn.category, size: size)
        case .income:
            IncomeIcon(type: txn.incomeType ?? .other, size: size)
        default:
            if till {
                LineIcon(symbol: store.symbol(for: txn) ?? "circle", size: size)
            } else {
            let shape = RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
            Image(systemName: store.symbol(for: txn) ?? "circle")
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(txn.kind == .refund ? txn.category.swatch.fg : Theme.ink)
                .frame(width: size, height: size)
                .background(shape.fill(txn.kind == .refund ? txn.category.swatch.bg : Theme.chip))
                .environment(\.colorScheme, txn.kind == .refund ? .light : .dark)
                .overlay(shape.strokeBorder(Theme.outlineColor, lineWidth: 1.25))
            }
        }
    }

    @ViewBuilder
    private var badge: some View {
        if let payer = groupPayer {
            PersonAvatar(personID: payer, size: 20)
        } else if let personID = txn.personID {
            PersonAvatar(personID: personID, size: 20)
        } else if till {
            // where it was caught, as a small white line glyph on the lifted ground
            Image(systemName: LineIcon.line(Self.sourceSymbol(txn.source)))
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Till.ink)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color(hex: 0x24242A)))
                .overlay(Circle().strokeBorder(rim, lineWidth: 2))
        } else {
            Image(systemName: Self.sourceSymbol(txn.source))
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Theme.sourceColor(txn.source)))
                .environment(\.colorScheme, .light)
                .overlay(Circle().strokeBorder(rim, lineWidth: 2))
        }
    }

    /// Who paid a group expense this row is your share of.
    private var groupPayer: String? {
        guard let expenseID = txn.groupExpenseID,
              let expense = store.groupExpenses.first(where: { $0.id == expenseID }) else { return nil }
        return expense.payers.first ?? expense.paidBy
    }

    static func sourceSymbol(_ source: String) -> String {
        switch source {
        // "Apple Pay": a card tap an older version logged.
        case "Card", "Apple Pay": return "creditcard.fill"
        case "Screenshot": return "photo.fill"
        case "Cash": return "banknote.fill"
        case "Bank": return "building.columns.fill"
        case "Bill scan": return "doc.viewfinder"
        case "Manual": return "pencil"
        case "UPI", "GPay", "PhonePe", "Paytm", "BHIM": return "qrcode"
        case "Email", "HDFC Email", "ICICI Email": return "envelope.fill"
        default: return source.hasSuffix("SMS") ? "message.fill" : "circle.fill"
        }
    }
}
