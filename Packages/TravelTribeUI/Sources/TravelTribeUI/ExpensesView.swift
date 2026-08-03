import SwiftUI
import TTApplication
import TTDesignSystem
import TTDomain
import TTExpenseEngine
import TTFoundation
import TTPermissions

/// The expense screen: a live list, per-person balances, and the suggested settle-up plan.
/// All arithmetic comes from `ExpenseListModel`; this view only presents it.
struct ExpensesView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(TribeModel.self) private var tribe
    let tripID: TripID
    let baseCurrency: Currency

    @State private var model: ExpenseListModel?
    @State private var showingAdd = false

    var body: some View {
        // No NavigationStack here: this view lives inside the trip's TabView, which is
        // already inside the trip-list navigation stack. Wrapping it again swallowed the
        // toolbar so the "+" never appeared. The title and toolbar attach to that shared
        // outer stack instead.
        Group {
            if let model {
                List {
                    balancesSection(model)
                    settlementSection(model)
                    expensesSection(model)
                }
                .scrollContentBackground(.hidden)
                .background(TTTheme.background)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("Expenses")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showingAdd = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add expense")
            }
        }
        .sheet(isPresented: $showingAdd) {
            if let model {
                AddExpenseView(tripID: tripID, baseCurrency: baseCurrency) { draft in
                    Task { await model.addExpense(draft, now: environment.clock.now) }
                }
            }
        }
        .task {
            let repo = environment.expenseRepository(for: tripID)
            let membership = Membership(
                id: MembershipID.generate(),
                tripID: tripID,
                travelerID: environment.currentUser.id,
                role: .owner,
                joinedAt: environment.clock.now,
                metadata: RecordMetadata.created(by: environment.currentUser.id, at: environment.clock.now)
            )
            let members = tribe.memberIDs.isEmpty ? [environment.currentUser.id] : tribe.memberIDs
            let model = ExpenseListModel(
                repo: repo,
                tripID: tripID,
                members: members,
                permissionContext: PermissionContext(membership: membership, tripIsArchived: false)
            )
            self.model = model
            await model.start()
        }
    }

    @ViewBuilder
    private func balancesSection(_ model: ExpenseListModel) -> some View {
        if !model.balances.isEmpty {
            Section("Balances") {
                ForEach(model.balances) { balance in
                    BalanceRowView(balance: balance, tribe: tribe)
                        .listRowBackground(TTTheme.chrome)
                }
            }
        }
    }

    @ViewBuilder
    private func settlementSection(_ model: ExpenseListModel) -> some View {
        if model.settlementPlan.isEmpty {
            Section("Settle up") {
                Label("Everyone's settled up", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(TTTheme.success)
            }
        } else {
            Section("Suggested settle up") {
                ForEach(Array(model.settlementPlan.enumerated()), id: \.offset) { _, transfer in
                    HStack {
                        Text(tribe.name(for: transfer.from))
                        Image(systemName: "arrow.right")
                            .foregroundStyle(.secondary)
                        Text(tribe.name(for: transfer.to))
                        Spacer()
                        Text(Display.money(transfer.amount))
                            .font(.body.weight(.semibold))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func expensesSection(_ model: ExpenseListModel) -> some View {
        Section("Expenses") {
            if model.rows.isEmpty {
                Text("No expenses yet. Tap + to add one.")
                    .foregroundStyle(.secondary)
            }
            ForEach(model.rows) { row in
                ExpenseRowView(row: row, tribe: tribe)
            }
        }
    }
}

private struct BalanceRowView: View {
    let balance: BalanceRow
    let tribe: TribeModel

    static let successOnChrome = Color(red: 0.67, green: 0.74, blue: 0.65)
    static let dangerOnChrome = Color(red: 0.95, green: 0.71, blue: 0.65)

    var body: some View {
        HStack {
            TTAvatar(
                emoji: tribe.emoji(for: balance.traveler),
                initials: tribe.initials(for: balance.traveler)
            )
            Text(tribe.name(for: balance.traveler))
                .foregroundStyle(TTTheme.onChrome)
            Spacer()
            VStack(alignment: .trailing) {
                ForEach(Array(balance.amounts.enumerated()), id: \.offset) { _, amount in
                    Text(Display.signedMoney(amount))
                        .font(TTTheme.Typography.body)
                        // Success/danger are tuned for light surfaces; these lightened
                        // variants keep the balance legible against the chrome row.
                        .foregroundStyle(amount.isPositive ? Self.successOnChrome : Self.dangerOnChrome)
                }
            }
        }
    }
}

private struct ExpenseRowView: View {
    let row: ExpenseRow
    let tribe: TribeModel

    var body: some View {
        HStack {
            Text(row.category.emoji).font(.title2)
            VStack(alignment: .leading) {
                Text(row.title).font(.body.weight(.medium))
                Text("Paid by \(tribe.name(for: row.paidBy)) · \(Display.shortDate(row.day))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(Display.money(row.amount))
                .font(.body.weight(.semibold))
        }
    }
}
