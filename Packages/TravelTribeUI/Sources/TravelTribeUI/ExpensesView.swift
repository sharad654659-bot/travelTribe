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
    let tripID: TripID
    let baseCurrency: Currency

    @State private var model: ExpenseListModel?
    @State private var showingAdd = false

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    List {
                        balancesSection(model)
                        settlementSection(model)
                        expensesSection(model)
                    }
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
            let model = ExpenseListModel(
                repo: repo,
                tripID: tripID,
                members: SampleRoster.members(currentUser: environment.currentUser.id),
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
                    BalanceRowView(balance: balance, currentUser: environment.currentUser.id)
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
                        Text(SampleRoster.name(for: transfer.from, currentUser: environment.currentUser.id))
                        Image(systemName: "arrow.right")
                            .foregroundStyle(.secondary)
                        Text(SampleRoster.name(for: transfer.to, currentUser: environment.currentUser.id))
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
                ExpenseRowView(row: row, currentUser: environment.currentUser.id)
            }
        }
    }
}

private struct BalanceRowView: View {
    let balance: BalanceRow
    let currentUser: TravelerID

    var body: some View {
        HStack {
            TTAvatar(
                emoji: nil,
                initials: SampleRoster.initials(for: balance.traveler, currentUser: currentUser)
            )
            Text(SampleRoster.name(for: balance.traveler, currentUser: currentUser))
            Spacer()
            VStack(alignment: .trailing) {
                ForEach(Array(balance.amounts.enumerated()), id: \.offset) { _, amount in
                    Text(Display.signedMoney(amount))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.balance(isPositive: amount.isPositive))
                }
            }
        }
    }
}

private struct ExpenseRowView: View {
    let row: ExpenseRow
    let currentUser: TravelerID

    var body: some View {
        HStack {
            Text(row.category.emoji).font(.title2)
            VStack(alignment: .leading) {
                Text(row.title).font(.body.weight(.medium))
                Text("Paid by \(SampleRoster.name(for: row.paidBy, currentUser: currentUser)) · \(Display.shortDate(row.day))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(Display.money(row.amount))
                .font(.body.weight(.semibold))
        }
    }
}
