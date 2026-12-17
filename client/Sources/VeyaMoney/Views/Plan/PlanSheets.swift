import SwiftUI

/// Shared layout for form sheets: header, fields, primary button, cancel.
struct SheetForm<Fields: View>: View {
    @Environment(\.dismiss) private var dismiss
    var title: String
    var subtitle: String? = nil
    var primary: String
    var enabled: Bool
    var error: String? = nil
    var onSave: () -> Void
    var secondary: (label: String, action: () -> Void)? = nil
    @ViewBuilder var fields: Fields

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
                SheetHeader(title: title, subtitle: subtitle)
                fields
                if let error, !error.isEmpty {
                    Text(error).font(Knead.font(12)).foregroundStyle(Theme.red)
                }
                PrimaryButton(title: primary, enabled: enabled, hint: PrimaryButton.fillHint) {
                    onSave()
                    dismiss()
                }
                if let secondary {
                    Button {
                        secondary.action()
                        dismiss()
                    } label: {
                        Text(secondary.label)
                            .font(Knead.font(15, .semibold))
                            .foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Capsule().stroke(Color.white.opacity(0.1), lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                }
                Button("Cancel") { dismiss() }
                    .font(Knead.font(15, .semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .padding(20)
        .fitsSheetToContent()
    }
}

struct SheetTextField: View {
    var label: String
    @Binding var text: String
    var placeholder: String = ""
    var numeric = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(Knead.font(13)).foregroundStyle(Theme.subtle)
            TextField(placeholder, text: $text)
                .keyboardType(numeric ? .numberPad : .default)
                .font(Knead.font(16))
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.card)).overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
        }
    }
}

// MARK: - Bill / subscription

struct AddBillSheet: View {
    @Environment(AppStore.self) private var store
    let isSubscription: Bool
    @State private var name = ""
    @State private var amountText = ""
    @State private var day = 20

    var body: some View {
        let amount = rupees(amountText)
        let valid = !name.trimmingCharacters(in: .whitespaces).isEmpty && amount > 0
        SheetForm(title: isSubscription ? "Add subscription" : "Add bill",
                  subtitle: isSubscription ? "Tracked every month" : "You'll get a reminder 3 days before",
                  primary: isSubscription ? "Add subscription" : "Add bill", enabled: valid,
                  error: (!name.isEmpty || !amountText.isEmpty) && !valid ? "Add a name and an amount" : nil,
                  onSave: {
                      let clean = name.trimmingCharacters(in: .whitespaces)
                      if isSubscription { store.addSubscription(name: clean, amount: amount, renewsDay: day) }
                      else { store.addBill(name: clean, amount: amount, due: day) }
                  }) {
            SheetTextField(label: "Name", text: $name, placeholder: isSubscription ? "YouTube Premium" : "Water bill")
            SheetTextField(label: "Amount (₹)", text: $amountText, placeholder: "0", numeric: true)
            StepperRow(label: isSubscription ? "Renews on" : "Due on", value: "\(day) \(store.monthShort)",
                       minus: { day = max(1, day - 1) }, plus: { day = min(30, day + 1) })
        }
    }
}

// MARK: - Budget

struct BudgetSheet: View {
    @Environment(AppStore.self) private var store
    let existing: Category?
    @State private var category: Category = .food
    @State private var limitText = "3000"
    @State private var loaded = false

    var body: some View {
        let limit = rupees(limitText)
        let spent = store.categorySpend[category] ?? 0
        let free = Category.allCases.filter { store.budgets[$0] == nil || $0 == category }
        let hasBudget = existing.map { store.budgets[$0] != nil } ?? false
        SheetForm(title: existing == nil ? "New budget" : "\(category.label) budget",
                  subtitle: "Spent so far this month: \(store.inr(spent))",
                  primary: "Save budget", enabled: limit > 0,
                  onSave: { store.setBudget(category, limit: limit) },
                  secondary: hasBudget ? existing.map { cat -> (label: String, action: () -> Void) in (label: "Remove budget", action: { store.removeBudget(cat) }) } : nil) {
            if existing == nil {
                Text("Category").font(Knead.font(13)).foregroundStyle(Theme.subtle)
                ChipPicker(options: free.map { ($0, $0.label) }, selection: $category)
            }
            StepperRow(label: "Monthly limit", value: store.inr(limit),
                       minus: { limitText = String(max(500, limit - 500)) },
                       plus: { limitText = String(limit + 500) })
            SheetTextField(label: "Or type a limit (₹)", text: $limitText, placeholder: "3000", numeric: true)
            if let average = store.averageSpend(category), average > 0 {
                let rounded = (average + 99) / 100 * 100
                HStack(spacing: 10) {
                    Text("You usually spend about \(store.inr(average)) a month here")
                        .font(Knead.font(12)).foregroundStyle(Theme.body)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    SmallButton(title: "Use \(store.inr(rounded))", style: .outline, height: 30) { limitText = String(rounded) }
                }
            }
            if let bucketID = store.plan?.mapping[category], let bucket = store.bucket(bucketID) {
                let others = store.categories(in: bucketID).filter { $0 != category }.reduce(0) { $0 + (store.budgets[$1] ?? 0) }
                let room = store.target(bucket) - others
                Text(room >= limit
                     ? "Counts in \(bucket.name). \(store.inr(room - limit)) of it is left without a budget."
                     : "Counts in \(bucket.name), which only has \(store.inr(max(0, room))) left for budgets.")
                    .font(Knead.font(12)).foregroundStyle(room >= limit ? Theme.subtle : Theme.warn)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let existing {
                category = existing
                // No budget yet: start from what's usually spent, rounded up to the next ₹100.
                limitText = String(store.budgets[existing] ?? store.averageSpend(existing).flatMap { $0 > 0 ? ($0 + 99) / 100 * 100 : nil } ?? 3000)
            } else {
                category = Category.allCases.first { store.budgets[$0] == nil } ?? .other
            }
        }
    }
}

// MARK: - Lent / borrowed

struct LentSheet: View {
    @Environment(AppStore.self) private var store
    @State private var direction: LentDirection = .lent
    @State private var name = ""
    @State private var amountText = ""

    var body: some View {
        let amount = rupees(amountText)
        let valid = !name.trimmingCharacters(in: .whitespaces).isEmpty && amount > 0
        SheetForm(title: "Money lent or borrowed", subtitle: "Outside of any group", primary: "Save", enabled: valid,
                  error: (!name.isEmpty || !amountText.isEmpty) && !valid ? "Add a name and an amount" : nil,
                  onSave: { store.addLent(name: name.trimmingCharacters(in: .whitespaces), amount: amount, direction: direction) }) {
            Text("Direction").font(Knead.font(13)).foregroundStyle(Theme.subtle)
            ChipPicker(options: [(LentDirection.lent, "I lent money"), (LentDirection.borrowed, "I borrowed money")], selection: $direction)
            SheetTextField(label: "Person", text: $name, placeholder: "Rohan")
            SheetTextField(label: "Amount (₹)", text: $amountText, placeholder: "0", numeric: true)
        }
    }
}

// MARK: - Goals

struct ContributeSheet: View {
    @Environment(AppStore.self) private var store
    let goalID: String
    @State private var amountText = ""

    var body: some View {
        let goal = store.goals.first { $0.id == goalID }
        let amount = rupees(amountText)
        let schedule = goal.flatMap { store.goalSchedule($0) }
        let quick = [schedule.map { max(0, $0.perMonth - $0.thisMonth) } ?? 0, 500, 1000, 2000, 5000].filter { $0 > 0 }
        SheetForm(title: "Add to \(goal?.name ?? "goal")",
                  subtitle: goal.map { "\(store.inr($0.saved)) of \(store.inr($0.target)) saved" },
                  primary: "Add money", enabled: amount > 0 && goal != nil,
                  onSave: { store.addToGoal(goalID, amount: amount) }) {
            SheetTextField(label: "Amount (₹)", text: $amountText, placeholder: "0", numeric: true)
            Text("Quick amounts").font(Knead.font(13)).foregroundStyle(Theme.subtle)
            FlowLayout {
                ForEach(Array(Set(quick)).sorted(), id: \.self) { value in
                    ChipButton(label: store.inr(value), selected: amount == value) { amountText = String(value) }
                }
            }
            if let schedule, schedule.perMonth > schedule.thisMonth {
                Text("\(store.inr(schedule.perMonth - schedule.thisMonth)) more this month keeps it on track for \(Planner.monthYear(schedule.date)).")
                    .font(Knead.font(12)).foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("This money moves in your own bank or UPI app. Adding it here counts it as saved this month.")
                .font(Knead.font(12)).foregroundStyle(Theme.subtle)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Income

struct IncomeSheet: View {
    @Environment(AppStore.self) private var store
    let incomeID: String?
    @State private var name = ""
    @State private var amountText = ""
    @State private var day = 1
    @State private var frequency: IncomeFrequency = .monthly
    /// The month quarterly or yearly money lands in, 1 to 12.
    @State private var month = Calendar(identifier: .gregorian).component(.month, from: Date())
    @State private var loaded = false

    var body: some View {
        let amount = rupees(amountText)
        let clean = name.trimmingCharacters(in: .whitespaces)
        let valid = !clean.isEmpty && amount > 0
        let remove: (label: String, action: () -> Void)? = incomeID.map { id in (label: "Remove income", action: { store.deleteIncome(id) }) }
        SheetForm(title: incomeID == nil ? "Add income" : "Edit income",
                  subtitle: "Take-home pay, after tax",
                  primary: incomeID == nil ? "Add income" : "Save", enabled: valid,
                  error: (!name.isEmpty || !amountText.isEmpty) && !valid ? "Add a name and an amount" : nil,
                  onSave: { store.saveIncome(id: incomeID, name: clean, amount: amount, day: day, frequency: frequency, month: month) },
                  secondary: remove) {
            SheetTextField(label: "Name", text: $name, placeholder: "Salary")
            SheetTextField(label: "Amount (₹)", text: $amountText, placeholder: "0", numeric: true)
            Text("How often").font(Knead.font(13)).foregroundStyle(Theme.subtle)
            ChipPicker(options: IncomeFrequency.allCases.map { ($0, $0.rawValue) }, selection: $frequency)
            if frequency.landsInSomeMonths {
                StepperRow(label: frequency == .quarterly ? "First lands in" : "Lands in", value: Planner.monthNames[month - 1],
                           minus: { month = month == 1 ? 12 : month - 1 }, plus: { month = month == 12 ? 1 : month + 1 })
            }
            if frequency != .weekly && frequency != .fortnightly {
                StepperRow(label: "Usually lands on the", value: Planner.ordinalDay(day),
                           minus: { day = max(1, day - 1) }, plus: { day = min(31, day + 1) })
            }
            if (frequency == .weekly || frequency == .fortnightly) && amount > 0 {
                Text("About \(store.inr(amount * (frequency == .weekly ? 52 : 26) / 12)) a month.").font(Knead.font(12)).foregroundStyle(Theme.subtle)
            }
            if frequency.landsInSomeMonths {
                Text("Counted only in the month\(frequency == .quarterly ? "s" : "") it lands, not spread over the year.")
                    .font(Knead.font(12)).foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            guard let income = store.planner.incomes.first(where: { $0.id == incomeID }) else { return }
            name = income.name
            amountText = String(income.amount)
            day = income.day
            frequency = income.frequency
            if let lands = income.month, (1...12).contains(lands) { month = lands }
        }
    }
}

// MARK: - EMI

struct EMISheet: View {
    @Environment(AppStore.self) private var store
    let emiID: String?
    @State private var name = ""
    @State private var amountText = ""
    @State private var day = 5
    @State private var monthsLeft = 12
    @State private var loaded = false

    var body: some View {
        let amount = rupees(amountText)
        let clean = name.trimmingCharacters(in: .whitespaces)
        let valid = !clean.isEmpty && amount > 0
        let remove: (label: String, action: () -> Void)? = emiID.map { id in (label: "Remove EMI", action: { store.deleteEMI(id) }) }
        SheetForm(title: emiID == nil ? "Add an EMI" : "Edit EMI",
                  subtitle: "A loan you pay back in fixed monthly amounts",
                  primary: emiID == nil ? "Add EMI" : "Save", enabled: valid,
                  error: (!name.isEmpty || !amountText.isEmpty) && !valid ? "Add a name and an amount" : nil,
                  onSave: { store.saveEMI(id: emiID, name: clean, amount: amount, day: day, monthsLeft: monthsLeft) },
                  secondary: remove) {
            SheetTextField(label: "What's the loan for?", text: $name, placeholder: "Bike loan")
            SheetTextField(label: "EMI (₹ a month)", text: $amountText, placeholder: "0", numeric: true)
            StepperRow(label: "Due on the", value: Planner.ordinalDay(day),
                       minus: { day = max(1, day - 1) }, plus: { day = min(28, day + 1) })
            StepperRow(label: "EMIs left", value: "\(monthsLeft)",
                       minus: { monthsLeft = max(1, monthsLeft - 1) }, plus: { monthsLeft = min(360, monthsLeft + 1) })
            if amount > 0 {
                Text("About \(store.inr(amount * monthsLeft)) still to pay. Interest isn't split out.")
                    .font(Knead.font(12)).foregroundStyle(Theme.subtle)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            guard let emi = store.planner.emis.first(where: { $0.id == emiID }) else { return }
            name = emi.name
            amountText = String(emi.amount)
            day = emi.day
            monthsLeft = max(1, emi.monthsLeft)
        }
    }
}

// MARK: - Rule

struct RuleSheet: View {
    @Environment(AppStore.self) private var store
    @State private var match = ""
    @State private var category: Category = .food
    @State private var groupID = ""
    @State private var autoConfirm = false

    var body: some View {
        let valid = match.trimmingCharacters(in: .whitespaces).count > 1
        SheetForm(title: "New rule", subtitle: "When a payment's name contains…", primary: "Save rule", enabled: valid,
                  onSave: { store.addRule(match: match.trimmingCharacters(in: .whitespaces), category: category,
                                          groupID: groupID.isEmpty ? nil : groupID, autoConfirm: autoConfirm) }) {
            SheetTextField(label: "Merchant contains", text: $match, placeholder: "Rapido")
            Text("Set category").font(Knead.font(13)).foregroundStyle(Theme.subtle)
            ChipPicker(options: Category.allCases.map { ($0, $0.label) }, selection: $category)
            Text("Suggest a group").font(Knead.font(13)).foregroundStyle(Theme.subtle)
            ChipPicker(options: [("", "None")] + store.orderedGroups.map { ($0.id, $0.name) }, selection: $groupID)
            ToggleRow(label: "Skip review", subtitle: groupID.isEmpty ? "Log matching payments straight away" : "Split matching payments straight away",
                      isOn: $autoConfirm)
        }
    }
}
