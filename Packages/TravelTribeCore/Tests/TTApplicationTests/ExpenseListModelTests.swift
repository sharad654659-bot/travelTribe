import Foundation
import Testing
import TTDomain
import TTExpenseEngine
import TTFoundation
import TTPermissions
import TTRepositoryInterfaces
import TTTestSupport

@testable import TTApplication

/// Exercises the expense view model end-to-end against the in-memory repository — no
/// simulator, no SwiftUI. This is the proof that the "pure view model" architecture pays
/// off: most of the Expenses feature's behaviour is verified here in milliseconds.
@MainActor
@Suite("Expense list model")
struct ExpenseListModelTests {

    private func makeContext(role: TripRole, me: TravelerID) -> PermissionContext {
        var ids = DeterministicIDs(seed: 900)
        let membership = Membership(
            id: ids.next(), tripID: ids.next(), travelerID: me, role: role,
            joinedAt: Date(timeIntervalSince1970: 1_800_000_000),
            metadata: RecordMetadata.created(by: me, at: Date(timeIntervalSince1970: 1_800_000_000))
        )
        return PermissionContext(membership: membership, tripIsArchived: false)
    }

    /// Subscribes the model to the repo, runs `body`, then waits briefly for the stream to
    /// deliver so assertions see the settled state.
    private func withRunningModel(
        _ model: ExpenseListModel,
        _ body: () async throws -> Void
    ) async rethrows {
        let task = Task { await model.start() }
        try await body()
        try? await Task.sleep(nanoseconds: 30_000_000)
        task.cancel()
    }

    @Test("Adding an expense produces rows, balances, and a settlement plan")
    func addExpenseFlows() async throws {
        var ids = DeterministicIDs(seed: 1)
        let trip: TripID = ids.next()
        let alice: TravelerID = ids.next()
        let bob: TravelerID = ids.next()
        let repo = InMemoryExpenseRepository(observing: trip)
        let model = ExpenseListModel(
            repo: repo, tripID: trip, members: [alice, bob],
            permissionContext: makeContext(role: .owner, me: alice)
        )

        await withRunningModel(model) {
            let draft = ExpenseDraft(
                id: ids.next(), tripID: trip, title: "Dinner",
                originalAmount: Money(minorUnits: 10_000, currency: .eur),
                paidBy: alice, method: .equal(participants: [alice, bob]),
                incurredOn: CalendarDate(year: 2027, month: 6, day: 12)!,
                tripCurrency: .eur, author: alice
            )
            await model.addExpense(draft, now: Date(timeIntervalSince1970: 1_800_000_000))
        }

        #expect(model.rows.count == 1)
        #expect(model.errorMessage == nil)

        // Bob owes Alice €50; the plan should say exactly that.
        #expect(model.settlementPlan.count == 1)
        let transfer = try #require(model.settlementPlan.first)
        #expect(transfer.from == bob)
        #expect(transfer.to == alice)
        #expect(transfer.amount == Money(minorUnits: 5_000, currency: .eur))
    }

    @Test("A guest cannot add expenses and gets a helpful message")
    func guestCannotAdd() async throws {
        var ids = DeterministicIDs(seed: 2)
        let trip: TripID = ids.next()
        let guest: TravelerID = ids.next()
        let repo = InMemoryExpenseRepository(observing: trip)
        let model = ExpenseListModel(
            repo: repo, tripID: trip, members: [guest],
            permissionContext: makeContext(role: .guest, me: guest)
        )

        let draft = ExpenseDraft(
            id: ids.next(), tripID: trip, title: "Snacks",
            originalAmount: Money(minorUnits: 500, currency: .eur),
            paidBy: guest, method: .equal(participants: [guest]),
            incurredOn: CalendarDate(year: 2027, month: 6, day: 12)!,
            tripCurrency: .eur, author: guest
        )
        await model.addExpense(draft, now: Date(timeIntervalSince1970: 1_800_000_000))

        #expect(model.errorMessage != nil)
        #expect(try await repo.expenses(tripID: trip).isEmpty)
    }

    @Test("Recording a settlement clears the balances")
    func settlementClearsBalances() async throws {
        var ids = DeterministicIDs(seed: 3)
        let trip: TripID = ids.next()
        let alice: TravelerID = ids.next()
        let bob: TravelerID = ids.next()
        let repo = InMemoryExpenseRepository(observing: trip)
        let model = ExpenseListModel(
            repo: repo, tripID: trip, members: [alice, bob],
            permissionContext: makeContext(role: .owner, me: alice)
        )

        await withRunningModel(model) {
            let draft = ExpenseDraft(
                id: ids.next(), tripID: trip, title: "Taxi",
                originalAmount: Money(minorUnits: 10_000, currency: .eur),
                paidBy: alice, method: .equal(participants: [alice, bob]),
                incurredOn: CalendarDate(year: 2027, month: 6, day: 12)!,
                tripCurrency: .eur, author: alice
            )
            await model.addExpense(draft, now: Date(timeIntervalSince1970: 1_800_000_000))

            let settlement = Settlement(
                id: ids.next(), tripID: trip, from: bob, to: alice,
                amount: Money(minorUnits: 5_000, currency: .eur),
                settledOn: CalendarDate(year: 2027, month: 6, day: 13)!,
                metadata: RecordMetadata.created(by: alice, at: Date(timeIntervalSince1970: 1_800_000_100))
            )
            await model.recordSettlement(settlement)
        }

        #expect(model.settlementPlan.isEmpty)
    }

    @Test("A multi-currency expense snapshots its converted amount")
    func multiCurrencyDraft() async throws {
        var ids = DeterministicIDs(seed: 4)
        let trip: TripID = ids.next()
        let alice: TravelerID = ids.next()
        let bob: TravelerID = ids.next()

        // Trip is in EUR; this expense was paid in USD.
        let rate = ExchangeRate(
            from: .usd, to: .eur, numerator: 9, denominator: 10,
            asOf: Date(timeIntervalSince1970: 1_800_000_000), source: .manualEntry
        )!
        let draft = ExpenseDraft(
            id: ids.next(), tripID: trip, title: "US hotel",
            originalAmount: Money(minorUnits: 10_000, currency: .usd),
            paidBy: alice, method: .equal(participants: [alice, bob]),
            incurredOn: CalendarDate(year: 2027, month: 6, day: 12)!,
            tripCurrency: .eur, rateToTripCurrency: rate, author: alice
        )

        let expense = try draft.build(now: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(expense.originalAmount == Money(minorUnits: 10_000, currency: .usd))
        // $100 at 0.9 → €90, snapshotted.
        #expect(expense.tripCurrencyAmount == Money(minorUnits: 9_000, currency: .eur))
        #expect(expense.ledgerAmount.currency.code == .eur)
    }

    @Test("A converted expense keeps balances summing to zero")
    func multiCurrencyBalancesReconcile() throws {
        // Regression: shares must be computed on the LEDGER (converted) amount. Splitting
        // the original $90 while crediting the payer €81 leaks €9, and the balances stop
        // summing to zero — which is exactly what visual testing caught.
        var ids = DeterministicIDs(seed: 6)
        let trip: TripID = ids.next()
        let a: TravelerID = ids.next()
        let b: TravelerID = ids.next()
        let c: TravelerID = ids.next()
        let d: TravelerID = ids.next()
        let party = [a, b, c, d]

        let rate = ExchangeRate(
            from: .usd, to: .eur, numerator: 9, denominator: 10,
            asOf: Date(timeIntervalSince1970: 1_800_000_000), source: .manualEntry
        )!
        let draft = ExpenseDraft(
            id: ids.next(), tripID: trip, title: "Airport transfer",
            originalAmount: Money(minorUnits: 9_000, currency: .usd),
            paidBy: a, method: .equal(participants: party),
            incurredOn: CalendarDate(year: 2027, month: 6, day: 12)!,
            tripCurrency: .eur, rateToTripCurrency: rate, author: a
        )
        let expense = try draft.build(now: Date(timeIntervalSince1970: 1_800_000_000))

        // Shares sum to the €81 ledger amount, not the $90 original.
        let shareSum = expense.shares.map(\.amount.minorUnits).reduce(0, +)
        #expect(shareSum == 8_100)

        let balances = try BalanceCalculator.balances(
            expenses: [expense], settlements: [], members: party
        )
        let net = balances.compactMap { $0.amount(in: .eur)?.minorUnits }.reduce(0, +)
        #expect(net == 0)
    }

    @Test("A cross-currency draft with no rate is rejected")
    func missingRateRejected() {
        var ids = DeterministicIDs(seed: 5)
        let trip: TripID = ids.next()
        let alice: TravelerID = ids.next()
        let draft = ExpenseDraft(
            id: ids.next(), tripID: trip, title: "No rate",
            originalAmount: Money(minorUnits: 10_000, currency: .usd),
            paidBy: alice, method: .equal(participants: [alice]),
            incurredOn: CalendarDate(year: 2027, month: 6, day: 12)!,
            tripCurrency: .eur, author: alice
        )
        #expect(throws: ExpenseDraft.DraftError.missingExchangeRate) {
            try draft.build(now: Date(timeIntervalSince1970: 1_800_000_000))
        }
    }
}
