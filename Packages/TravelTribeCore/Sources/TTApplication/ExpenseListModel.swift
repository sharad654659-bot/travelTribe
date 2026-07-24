import Foundation
import Observation
import TTDomain
import TTExpenseEngine
import TTFoundation
import TTPermissions
import TTRepositoryInterfaces

// This file — and this whole target — must never `import SwiftUI`. Keeping view models
// free of SwiftUI is what lets them be unit-tested with no simulator. `scripts/verify.sh`
// enforces it.

/// A row ready to render in the expense list.
public struct ExpenseRow: Sendable, Identifiable, Equatable {
    public let id: ExpenseID
    public let title: String
    public let amount: Money
    public let paidBy: TravelerID
    public let category: ExpenseCategory
    public let day: CalendarDate
    public let canEdit: Bool

    public init(
        id: ExpenseID, title: String, amount: Money, paidBy: TravelerID,
        category: ExpenseCategory, day: CalendarDate, canEdit: Bool
    ) {
        self.id = id
        self.title = title
        self.amount = amount
        self.paidBy = paidBy
        self.category = category
        self.day = day
        self.canEdit = canEdit
    }
}

/// A balance ready to render: whom, and how much they owe or are owed, per currency.
public struct BalanceRow: Sendable, Identifiable, Equatable {
    public let id: TravelerID
    public let amounts: [Money]   // sorted by currency; positive = owed, negative = owes
    public var traveler: TravelerID { id }

    public init(id: TravelerID, amounts: [Money]) {
        self.id = id
        self.amounts = amounts
    }
}

/// Drives the expense screen: the list, the live balances, and the settlement plan.
///
/// `@Observable` (which this toolchain supports) plus `@MainActor`, importing no SwiftUI,
/// so a test can drive it against `InMemoryExpenseRepository` and assert on `rows`,
/// `balances`, and `settlementPlan` directly — which is most of the feature's behaviour,
/// verified with no simulator.
@Observable
@MainActor
public final class ExpenseListModel {
    public private(set) var rows: [ExpenseRow] = []
    public private(set) var balances: [BalanceRow] = []
    public private(set) var settlementPlan: [Transfer] = []
    public private(set) var totalsByCurrency: [Money] = []
    public private(set) var errorMessage: String?

    private let repo: any ExpenseRepository
    private let tripID: TripID
    private let members: [TravelerID]
    private let permissionContext: PermissionContext
    private let strategy: SettlementStrategy

    public init(
        repo: any ExpenseRepository,
        tripID: TripID,
        members: [TravelerID],
        permissionContext: PermissionContext,
        strategy: SettlementStrategy = .minimizeTransfers
    ) {
        self.repo = repo
        self.tripID = tripID
        self.members = members
        self.permissionContext = permissionContext
        self.strategy = strategy
    }

    /// Subscribes to the ledger and recomputes on every change. Runs until cancelled.
    public func start() async {
        for await ledger in repo.observeLedger(tripID: tripID) {
            recompute(ledger)
        }
    }

    /// Adds an expense, computing and storing its split first.
    ///
    /// Permission is checked here, at the use-case boundary, using the *same* evaluator
    /// the UI uses to enable the button — so the two can never disagree.
    public func addExpense(_ draft: ExpenseDraft, now: Date) async {
        do {
            try Permissions.require(.createExpense, in: permissionContext)
            let expense = try draft.build(now: now)
            try await repo.upsert(expense)
            errorMessage = nil
        } catch let error as PermissionError {
            errorMessage = "You don't have permission to add expenses (\(error.reason))."
        } catch let error as SplitError {
            errorMessage = Self.describe(error)
        } catch {
            errorMessage = "Couldn't save the expense."
        }
    }

    /// Records a settlement between two members.
    public func recordSettlement(_ settlement: Settlement) async {
        do {
            try Permissions.require(
                .recordSettlement(from: settlement.from, to: settlement.to),
                in: permissionContext
            )
            try await repo.upsert(settlement)
            errorMessage = nil
        } catch let error as PermissionError {
            errorMessage = "You can't record that settlement (\(error.reason))."
        } catch {
            errorMessage = "Couldn't record the settlement."
        }
    }

    // MARK: - Recomputation

    private func recompute(_ ledger: TripLedger) {
        let canEditAny = Permissions.has(.expenseEditAny, role: permissionContext.role)
        let me = permissionContext.travelerID

        rows = ledger.expenses.map { expense in
            let mine = expense.paidBy == me
            return ExpenseRow(
                id: expense.id,
                title: expense.title,
                amount: expense.originalAmount,
                paidBy: expense.paidBy,
                category: expense.category,
                day: expense.incurredOn,
                canEdit: canEditAny || (mine && Permissions.has(.expenseEditOwn, role: permissionContext.role))
            )
        }

        do {
            let netBalances = try BalanceCalculator.balances(
                expenses: ledger.expenses, settlements: ledger.settlements, members: members
            )
            balances = netBalances.map { balance in
                let amounts = balance.activeCurrencies.compactMap { balance.amount(in: $0) }
                return BalanceRow(id: balance.traveler, amounts: amounts)
            }
            switch strategy {
            case .minimizeTransfers:
                settlementPlan = SettlementPlanner.minimizingPlan(balances: netBalances)
            case .pairwiseNet:
                settlementPlan = SettlementPlanner.pairwisePlan(
                    expenses: ledger.expenses, settlements: ledger.settlements
                )
            }

            var bag = MoneyBag()
            for expense in ledger.expenses { bag.add(expense.ledgerAmount) }
            totalsByCurrency = bag.amounts
        } catch {
            errorMessage = "Couldn't compute balances."
        }
    }

    private static func describe(_ error: SplitError) -> String {
        switch error {
        case .noParticipants:
            "Choose at least one person to split with."
        case .percentagesDoNotSumTo100(let off):
            "Percentages are off by \(Double(off) / 100)%."
        case .doesNotSumToTotal(let remaining):
            "\(remaining.decimalString) \(remaining.currency.code) still needs assigning."
        case .negativeShare:
            "Shares can't be negative."
        case .emptyLineItem:
            "Every item needs at least one person."
        case .currencyMismatch:
            "All parts of an expense must use the same currency."
        case .arithmeticOverflow:
            "That amount is too large."
        }
    }
}
