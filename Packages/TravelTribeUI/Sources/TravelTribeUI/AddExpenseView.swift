import SwiftUI
import TTApplication
import TTDesignSystem
import TTDomain
import TTExpenseEngine
import TTFoundation

/// A form to add an expense. Demonstrates all four split methods; the split preview shows
/// each person's computed share live, so the user sees the exact division before saving.
struct AddExpenseView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    let tripID: TripID
    let baseCurrency: Currency
    let onAdd: (ExpenseDraft) -> Void

    @State private var title = ""
    @State private var amountText = ""
    @State private var category: ExpenseCategory = .meals
    @State private var payer: TravelerID
    @State private var participants: Set<TravelerID>
    @State private var splitKind: SplitKind = .equal
    @State private var percentages: [TravelerID: Int] = [:]

    private let roster: [TravelerID]

    init(tripID: TripID, baseCurrency: Currency, onAdd: @escaping (ExpenseDraft) -> Void) {
        self.tripID = tripID
        self.baseCurrency = baseCurrency
        self.onAdd = onAdd
        // Default payer/participants are filled in `.task` once the environment is known;
        // seed with placeholders the initializer can compute without it.
        let roster: [TravelerID] = []
        self.roster = roster
        _payer = State(initialValue: TravelerID.generate())
        _participants = State(initialValue: [])
    }

    enum SplitKind: String, CaseIterable, Identifiable {
        case equal = "Equal"
        case percentage = "Percentage"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Details") {
                    TextField("What was it for?", text: $title)
                    HStack {
                        Text(baseCurrency.code.rawValue)
                            .foregroundStyle(.secondary)
                        TextField("0.00", text: $amountText)
                            .keyboardType(.decimalPad)
                    }
                    Picker("Category", selection: $category) {
                        ForEach(ExpenseCategory.allCases, id: \.self) { cat in
                            Text("\(cat.emoji) \(cat.rawValue.capitalized)").tag(cat)
                        }
                    }
                }

                Section("Paid by") {
                    Picker("Paid by", selection: $payer) {
                        ForEach(members, id: \.self) { member in
                            Text(SampleRoster.name(for: member, currentUser: environment.currentUser.id)).tag(member)
                        }
                    }
                    .pickerStyle(.menu)
                }

                Section("Split") {
                    Picker("Method", selection: $splitKind) {
                        ForEach(SplitKind.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    ForEach(members, id: \.self) { member in
                        splitRow(member)
                    }
                }

                if let preview = splitPreview {
                    Section("Preview") {
                        ForEach(preview, id: \.traveler) { share in
                            HStack {
                                Text(SampleRoster.name(for: share.traveler, currentUser: environment.currentUser.id))
                                Spacer()
                                Text(Display.money(share.amount)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("New Expense")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add() }
                        .disabled(!canSave)
                }
            }
            .task { configureDefaults() }
        }
    }

    private var members: [TravelerID] {
        SampleRoster.members(currentUser: environment.currentUser.id)
    }

    @ViewBuilder
    private func splitRow(_ member: TravelerID) -> some View {
        switch splitKind {
        case .equal:
            Toggle(isOn: Binding(
                get: { participants.contains(member) },
                set: { isOn in
                    if isOn { participants.insert(member) } else { participants.remove(member) }
                }
            )) {
                Text(SampleRoster.name(for: member, currentUser: environment.currentUser.id))
            }
        case .percentage:
            HStack {
                Text(SampleRoster.name(for: member, currentUser: environment.currentUser.id))
                Spacer()
                TextField("0", value: Binding(
                    get: { percentages[member] ?? 0 },
                    set: { percentages[member] = $0 }
                ), format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 50)
                Text("%").foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Building

    private func configureDefaults() {
        payer = environment.currentUser.id
        participants = Set(members)
        if percentages.isEmpty {
            let even = 100 / max(members.count, 1)
            for member in members { percentages[member] = even }
        }
    }

    private var amountMoney: Money? {
        try? Money(decimalString: amountText, currency: baseCurrency)
    }

    private var method: SplitMethod? {
        switch splitKind {
        case .equal:
            let chosen = members.filter { participants.contains($0) }
            return chosen.isEmpty ? nil : .equal(participants: chosen)
        case .percentage:
            let shares = members.map {
                PercentageShare(traveler: $0, basisPoints: Int32((percentages[$0] ?? 0) * 100))
            }
            return .percentage(shares)
        }
    }

    private var splitPreview: [SplitShare]? {
        guard let amountMoney, let method else { return nil }
        return try? SplitCalculator.shares(total: amountMoney, method: method)
    }

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty && splitPreview != nil
    }

    private func add() {
        guard let amountMoney, let method else { return }
        let draft = ExpenseDraft(
            id: ExpenseID.generate(),
            tripID: tripID,
            title: title.trimmingCharacters(in: .whitespaces),
            originalAmount: amountMoney,
            paidBy: payer,
            method: method,
            incurredOn: currentDay,
            category: category,
            tripCurrency: baseCurrency,
            author: environment.currentUser.id
        )
        onAdd(draft)
        dismiss()
    }

    private var currentDay: CalendarDate {
        CalendarDate(instant: environment.clock.now, timeZoneIdentifier: TimeZone.current.identifier)
            ?? CalendarDate(year: 2027, month: 6, day: 12)!
    }
}
