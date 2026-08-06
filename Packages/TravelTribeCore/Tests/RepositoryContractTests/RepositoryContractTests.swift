import Foundation
import Testing
import TTDomain
import TTFoundation
import TTRepositoryInterfaces
import TTTestSupport

/// A generic conformance suite that any `ExpenseRepository` implementation must pass.
///
/// It runs against the in-memory fake now. When the SwiftData implementation is written
/// (once Xcode is set up), it is dropped into the same suite and must pass unchanged —
/// which converts "does the persistence layer behave?" from a manual question into a
/// mechanical one, written before an iOS SDK even exists.
@Suite("Expense repository contract")
struct ExpenseRepositoryContractTests {

    private func makeRepo() -> any ExpenseRepository { InMemoryExpenseRepository() }

    private func ids() -> DeterministicIDs { DeterministicIDs(seed: 42) }

    private func sampleExpense(tripID: TripID, ids: inout DeterministicIDs) -> Expense {
        let payer: TravelerID = ids.next()
        let other: TravelerID = ids.next()
        let amount = Money(minorUnits: 10_000, currency: .eur)
        return Expense(
            id: ids.next(),
            tripID: tripID,
            title: "Dinner",
            originalAmount: amount,
            tripCurrencyAmount: amount,
            paidBy: payer,
            method: .equal(participants: [payer, other]),
            shares: [
                SplitShare(traveler: payer, amount: Money(minorUnits: 5_000, currency: .eur), basis: .equal(weight: 1)),
                SplitShare(traveler: other, amount: Money(minorUnits: 5_000, currency: .eur), basis: .equal(weight: 1)),
            ],
            incurredOn: CalendarDate(year: 2027, month: 6, day: 12)!,
            metadata: RecordMetadata.created(by: payer, at: Date(timeIntervalSince1970: 1_800_000_000))
        )
    }

    @Test("An upserted expense can be read back")
    func upsertAndRead() async throws {
        var ids = ids()
        let tripID: TripID = ids.next()
        let repo = makeRepo()
        let expense = sampleExpense(tripID: tripID, ids: &ids)

        try await repo.upsert(expense)
        let loaded = try await repo.expenses(tripID: tripID)
        #expect(loaded.count == 1)
        #expect(loaded.first?.id == expense.id)
    }

    @Test("Expenses are scoped to their trip")
    func scopedToTrip() async throws {
        var ids = ids()
        let tripA: TripID = ids.next()
        let tripB: TripID = ids.next()
        let repo = makeRepo()

        let expense = sampleExpense(tripID: tripA, ids: &ids)
        try await repo.upsert(expense)
        #expect(try await repo.expenses(tripID: tripB).isEmpty)
        #expect(try await repo.expenses(tripID: tripA).count == 1)
    }

    @Test("A soft-deleted expense disappears from reads")
    func softDelete() async throws {
        var ids = ids()
        let tripID: TripID = ids.next()
        let repo = makeRepo()
        let expense = sampleExpense(tripID: tripID, ids: &ids)

        try await repo.upsert(expense)
        try await repo.softDeleteExpense(
            id: expense.id, by: expense.paidBy, at: Date(timeIntervalSince1970: 1_800_000_100)
        )
        #expect(try await repo.expenses(tripID: tripID).isEmpty)
    }

    @Test("A stale upsert does not clobber a newer record")
    func mergeKeepsNewer() async throws {
        var ids = ids()
        let tripID: TripID = ids.next()
        let repo = makeRepo()
        var expense = sampleExpense(tripID: tripID, ids: &ids)

        expense.metadata.lamport = 5
        expense.title = "Newer"
        try await repo.upsert(expense)

        var stale = expense
        stale.metadata.lamport = 2
        stale.title = "Older"
        try await repo.upsert(stale)

        #expect(try await repo.expenses(tripID: tripID).first?.title == "Newer")
    }

    @Test("The ledger stream delivers expenses and settlements together")
    func ledgerStream() async throws {
        var ids = ids()
        let tripID: TripID = ids.next()
        let repo = InMemoryExpenseRepository(observing: tripID)
        let expense = sampleExpense(tripID: tripID, ids: &ids)

        // Subscribe, then mutate, and read the first non-empty snapshot.
        let task = Task {
            for await ledger in repo.observeLedger(tripID: tripID) where !ledger.expenses.isEmpty {
                return ledger
            }
            return TripLedger(tripID: tripID, expenses: [], settlements: [])
        }
        // Give the subscription a moment, then write.
        try await Task.sleep(nanoseconds: 10_000_000)
        try await repo.upsert(expense)

        let ledger = await task.value
        #expect(ledger.expenses.count == 1)
    }
}

@Suite("Traveler repository contract")
struct TravelerRepositoryContractTests {

    private func makeRepo() -> any TravelerRepository { InMemoryTravelerRepository() }

    private func sampleTraveler(ids: inout DeterministicIDs, displayName: String = "Alex") -> Traveler {
        let id: TravelerID = ids.next()
        return Traveler(
            id: id,
            displayName: displayName,
            metadata: RecordMetadata.created(by: id, at: Date(timeIntervalSince1970: 1_800_000_000))
        )
    }

    @Test("An upserted traveler can be read back")
    func upsertAndRead() async throws {
        var ids = DeterministicIDs(seed: 61)
        let repo = makeRepo()
        let traveler = sampleTraveler(ids: &ids)

        try await repo.upsert(traveler)
        let loaded = try await repo.traveler(id: traveler.id)
        #expect(loaded?.id == traveler.id)
        #expect(loaded?.displayName == "Alex")
    }

    @Test("A stale upsert does not clobber a newer record")
    func mergeKeepsNewer() async throws {
        var ids = DeterministicIDs(seed: 62)
        let repo = makeRepo()
        var traveler = sampleTraveler(ids: &ids)

        traveler.metadata.lamport = 5
        traveler.displayName = "Newer"
        try await repo.upsert(traveler)

        var stale = traveler
        stale.metadata.lamport = 2
        stale.displayName = "Older"
        try await repo.upsert(stale)

        #expect(try await repo.traveler(id: traveler.id)?.displayName == "Newer")
    }

    @Test("A soft-deleted traveler disappears from reads")
    func softDelete() async throws {
        var ids = DeterministicIDs(seed: 63)
        let repo = makeRepo()
        var traveler = sampleTraveler(ids: &ids)

        try await repo.upsert(traveler)
        traveler.metadata.markDeleted(by: traveler.id, at: Date(timeIntervalSince1970: 1_800_000_100))
        try await repo.upsert(traveler)

        #expect(try await repo.traveler(id: traveler.id) == nil)
    }

    @Test("Observing a traveler delivers updates")
    func observeStream() async throws {
        var ids = DeterministicIDs(seed: 64)
        let repo = InMemoryTravelerRepository()
        let traveler = sampleTraveler(ids: &ids)

        let task = Task {
            for await snapshot in repo.observeTraveler(id: traveler.id) where snapshot != nil {
                return snapshot
            }
            return nil
        }
        try await Task.sleep(nanoseconds: 10_000_000)
        try await repo.upsert(traveler)

        let observed = await task.value
        #expect(observed?.id == traveler.id)
    }
}

@Suite("Mutation outbox contract")
struct MutationOutboxContractTests {

    @Test("Mutations are returned oldest-first by logical clock")
    func orderedByLamport() async throws {
        var ids = DeterministicIDs(seed: 7)
        let outbox = InMemoryMutationOutbox()

        func mutation(lamport: UInt64) -> Mutation {
            let author: TravelerID = ids.next()
            return Mutation(
                id: ids.next(), entityKind: .expense, entityID: "e\(lamport)",
                operation: .upsert, payload: Data(), lamport: lamport,
                createdAt: Date(timeIntervalSince1970: 1_800_000_000),
                lastModifiedBy: author.uuidString
            )
        }

        try await outbox.enqueue(mutation(lamport: 3))
        try await outbox.enqueue(mutation(lamport: 1))
        try await outbox.enqueue(mutation(lamport: 2))

        let pending = try await outbox.pending(limit: 10)
        #expect(pending.map(\.lamport) == [1, 2, 3])
        #expect(try await outbox.pendingCount() == 3)
    }

    @Test("Acknowledged mutations are removed")
    func acknowledge() async throws {
        var ids = DeterministicIDs(seed: 8)
        let outbox = InMemoryMutationOutbox()
        let author: TravelerID = ids.next()
        let first = Mutation(id: ids.next(), entityKind: .trip, entityID: "t1",
                             operation: .upsert, payload: Data(), lamport: 1,
                             createdAt: Date(timeIntervalSince1970: 1_800_000_000),
                             lastModifiedBy: author.uuidString)
        let second = Mutation(id: ids.next(), entityKind: .trip, entityID: "t2",
                              operation: .upsert, payload: Data(), lamport: 2,
                              createdAt: Date(timeIntervalSince1970: 1_800_000_000),
                              lastModifiedBy: author.uuidString)
        try await outbox.enqueue(first)
        try await outbox.enqueue(second)

        try await outbox.acknowledge([first.id])
        let pending = try await outbox.pending(limit: 10)
        #expect(pending.map(\.id) == [second.id])
    }
}
