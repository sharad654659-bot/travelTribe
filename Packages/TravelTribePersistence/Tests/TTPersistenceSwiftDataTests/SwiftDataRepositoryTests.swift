import Foundation
import Supabase
import Testing
import TTDomain
import TTFoundation
import TTRepositoryInterfaces
import TTTestSupport

@testable import TTPersistenceSwiftData

/// Runs the same expectations as the in-memory `RepositoryContractTests` against the real
/// SwiftData implementation. Because the persistence layer cannot be tested without the
/// SDK, this suite is the acceptance gate that the untestable-elsewhere mapping and actor
/// code actually behaves. Uses an in-memory store so nothing touches disk.
@Suite("SwiftData expense repository")
struct SwiftDataExpenseRepositoryTests {

    private func makeContainer() throws -> PersistenceContainer {
        try PersistenceContainer(inMemory: true)
    }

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

    @Test("An upserted expense round-trips through SwiftData intact")
    func upsertAndReadBack() async throws {
        var ids = DeterministicIDs(seed: 1)
        let tripID: TripID = ids.next()
        let repo = try makeContainer().expenseRepository()
        let expense = sampleExpense(tripID: tripID, ids: &ids)

        try await repo.upsert(expense)
        let loaded = try await repo.expenses(tripID: tripID)

        #expect(loaded.count == 1)
        // The whole value survived encode → store → decode, shares and all.
        #expect(loaded.first == expense)
    }

    @Test("Expenses are scoped to their trip")
    func scopedToTrip() async throws {
        var ids = DeterministicIDs(seed: 2)
        let tripA: TripID = ids.next()
        let tripB: TripID = ids.next()
        let repo = try makeContainer().expenseRepository()

        try await repo.upsert(sampleExpense(tripID: tripA, ids: &ids))
        #expect(try await repo.expenses(tripID: tripB).isEmpty)
        #expect(try await repo.expenses(tripID: tripA).count == 1)
    }

    @Test("A soft-deleted expense disappears from reads")
    func softDelete() async throws {
        var ids = DeterministicIDs(seed: 3)
        let tripID: TripID = ids.next()
        let repo = try makeContainer().expenseRepository()
        let expense = sampleExpense(tripID: tripID, ids: &ids)

        try await repo.upsert(expense)
        try await repo.softDeleteExpense(
            id: expense.id, by: expense.paidBy, at: Date(timeIntervalSince1970: 1_800_000_100)
        )
        #expect(try await repo.expenses(tripID: tripID).isEmpty)
    }

    @Test("A stale upsert does not clobber a newer record")
    func mergeKeepsNewer() async throws {
        var ids = DeterministicIDs(seed: 4)
        let tripID: TripID = ids.next()
        let repo = try makeContainer().expenseRepository()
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

    @Test("Settlements are stored alongside expenses")
    func settlements() async throws {
        var ids = DeterministicIDs(seed: 5)
        let tripID: TripID = ids.next()
        let from: TravelerID = ids.next()
        let to: TravelerID = ids.next()
        let repo = try makeContainer().expenseRepository()

        let settlement = Settlement(
            id: ids.next(), tripID: tripID, from: from, to: to,
            amount: Money(minorUnits: 5_000, currency: .eur),
            settledOn: CalendarDate(year: 2027, month: 6, day: 13)!,
            metadata: RecordMetadata.created(by: from, at: Date(timeIntervalSince1970: 1_800_000_000))
        )
        try await repo.upsert(settlement)
        #expect(try await repo.settlements(tripID: tripID).count == 1)
    }
}

@Suite("SwiftData trip repository")
struct SwiftDataTripRepositoryTests {

    private func sampleTrip(ids: inout DeterministicIDs, name: String = "Italy", archived: Bool = false) -> Trip {
        let owner: TravelerID = ids.next()
        var trip = Trip(
            id: ids.next(),
            name: name,
            dateRange: CalendarDateRange(
                start: CalendarDate(year: 2027, month: 6, day: 10)!,
                end: CalendarDate(year: 2027, month: 6, day: 20)!
            )!,
            homeTimeZoneID: "Europe/Rome",
            baseCurrency: .eur,
            metadata: RecordMetadata.created(by: owner, at: Date(timeIntervalSince1970: 1_800_000_000))
        )
        trip.isArchived = archived
        return trip
    }

    @Test("A trip round-trips and can be fetched by id")
    func roundTrip() async throws {
        var ids = DeterministicIDs(seed: 10)
        let repo = try PersistenceContainer(inMemory: true).tripRepository()
        let trip = sampleTrip(ids: &ids)

        try await repo.upsert(trip)
        #expect(try await repo.trip(id: trip.id) == trip)
    }

    @Test("Archived trips are excluded unless explicitly requested")
    func archivedFilter() async throws {
        var ids = DeterministicIDs(seed: 11)
        let repo = try PersistenceContainer(inMemory: true).tripRepository()
        let active = sampleTrip(ids: &ids, name: "Active")
        let archived = sampleTrip(ids: &ids, name: "Archived", archived: true)

        try await repo.upsert(active)
        try await repo.upsert(archived)

        #expect(try await repo.trips(matching: TripQuery(includeArchived: false)).count == 1)
        #expect(try await repo.trips(matching: TripQuery(includeArchived: true)).count == 2)
    }

    @Test("The observe stream delivers the current trips")
    func observeStream() async throws {
        var ids = DeterministicIDs(seed: 12)
        let repo = try PersistenceContainer(inMemory: true).tripRepository()
        let trip = sampleTrip(ids: &ids)
        try await repo.upsert(trip)

        let task = Task {
            for await trips in repo.observeTrips(matching: TripQuery()) where !trips.isEmpty {
                return trips
            }
            return []
        }
        let delivered = await task.value
        #expect(delivered.contains { $0.id == trip.id })
    }
}

@Suite("SwiftData suggestion repository")
struct SwiftDataSuggestionRepositoryTests {

    private func sampleSuggestion(tripID: TripID, ids: inout DeterministicIDs) -> Suggestion {
        let author: TravelerID = ids.next()
        return Suggestion(
            id: ids.next(),
            tripID: tripID,
            authorID: author,
            kind: .restaurant,
            title: "Trattoria da Enzo",
            details: "Great pasta",
            estimatedDuration: 5_400,
            metadata: RecordMetadata.created(by: author, at: Date(timeIntervalSince1970: 1_800_000_000))
        )
    }

    @Test("A suggestion round-trips through SwiftData intact")
    func upsertAndReadBack() async throws {
        var ids = DeterministicIDs(seed: 20)
        let tripID: TripID = ids.next()
        let repo = try PersistenceContainer(inMemory: true).suggestionRepository()
        let suggestion = sampleSuggestion(tripID: tripID, ids: &ids)

        try await repo.upsert(suggestion)
        let loaded = try await repo.suggestions(tripID: tripID)

        #expect(loaded.count == 1)
        #expect(loaded.first == suggestion)
    }

    @Test("Suggestions are scoped to their trip")
    func scopedToTrip() async throws {
        var ids = DeterministicIDs(seed: 21)
        let tripA: TripID = ids.next()
        let tripB: TripID = ids.next()
        let repo = try PersistenceContainer(inMemory: true).suggestionRepository()

        try await repo.upsert(sampleSuggestion(tripID: tripA, ids: &ids))
        #expect(try await repo.suggestions(tripID: tripB).isEmpty)
        #expect(try await repo.suggestions(tripID: tripA).count == 1)
    }

    @Test("A vote round-trips and is scoped to its suggestion's trip, resolved automatically")
    func voteResolvesTripIDViaSuggestion() async throws {
        var ids = DeterministicIDs(seed: 22)
        let tripID: TripID = ids.next()
        let repo = try PersistenceContainer(inMemory: true).suggestionRepository()
        let suggestion = sampleSuggestion(tripID: tripID, ids: &ids)
        try await repo.upsert(suggestion)

        let voter: TravelerID = ids.next()
        let vote = Vote(
            id: ids.next(), suggestionID: suggestion.id, travelerID: voter, value: .up,
            metadata: RecordMetadata.created(by: voter, at: Date(timeIntervalSince1970: 1_800_000_000))
        )
        try await repo.upsert(vote)

        let loaded = try await repo.votes(tripID: tripID)
        #expect(loaded.count == 1)
        #expect(loaded.first?.value == .up)
    }

    @Test("Voting on a suggestion that doesn't exist locally fails rather than orphaning a row")
    func voteOnMissingSuggestionFails() async throws {
        var ids = DeterministicIDs(seed: 23)
        let repo = try PersistenceContainer(inMemory: true).suggestionRepository()
        let ghostSuggestion: SuggestionID = ids.next()
        let voter: TravelerID = ids.next()
        let vote = Vote(
            id: ids.next(), suggestionID: ghostSuggestion, travelerID: voter, value: .up,
            metadata: RecordMetadata.created(by: voter, at: Date(timeIntervalSince1970: 1_800_000_000))
        )
        await #expect(throws: (any Error).self) {
            try await repo.upsert(vote)
        }
    }

    @Test("A comment round-trips and is scoped to its suggestion's trip")
    func commentResolvesTripIDViaSuggestion() async throws {
        var ids = DeterministicIDs(seed: 24)
        let tripID: TripID = ids.next()
        let repo = try PersistenceContainer(inMemory: true).suggestionRepository()
        let suggestion = sampleSuggestion(tripID: tripID, ids: &ids)
        try await repo.upsert(suggestion)

        let author: TravelerID = ids.next()
        let comment = Comment(
            id: ids.next(), suggestionID: suggestion.id, authorID: author, body: "Count me in!",
            metadata: RecordMetadata.created(by: author, at: Date(timeIntervalSince1970: 1_800_000_000))
        )
        try await repo.upsert(comment)

        let loaded = try await repo.comments(tripID: tripID)
        #expect(loaded.count == 1)
        #expect(loaded.first?.body == "Count me in!")
    }

    @Test("A stale suggestion upsert does not clobber a newer one")
    func mergeKeepsNewer() async throws {
        var ids = DeterministicIDs(seed: 25)
        let tripID: TripID = ids.next()
        let repo = try PersistenceContainer(inMemory: true).suggestionRepository()
        var suggestion = sampleSuggestion(tripID: tripID, ids: &ids)

        suggestion.metadata.lamport = 5
        suggestion.title = "Newer"
        try await repo.upsert(suggestion)

        var stale = suggestion
        stale.metadata.lamport = 2
        stale.title = "Older"
        try await repo.upsert(stale)

        #expect(try await repo.suggestions(tripID: tripID).first?.title == "Newer")
    }
}

@Suite("SwiftData traveler repository")
struct SwiftDataTravelerRepositoryTests {

    private func sampleTraveler(ids: inout DeterministicIDs, displayName: String = "Alex") -> Traveler {
        let id: TravelerID = ids.next()
        return Traveler(
            id: id, displayName: displayName,
            metadata: RecordMetadata.created(by: id, at: Date(timeIntervalSince1970: 1_800_000_000))
        )
    }

    @Test("A traveler round-trips and can be fetched by id")
    func roundTrip() async throws {
        var ids = DeterministicIDs(seed: 30)
        let repo = try PersistenceContainer(inMemory: true).travelerRepository()
        let traveler = sampleTraveler(ids: &ids)

        try await repo.upsert(traveler)
        #expect(try await repo.traveler(id: traveler.id) == traveler)
    }

    @Test("A stale upsert does not clobber a newer record")
    func mergeKeepsNewer() async throws {
        var ids = DeterministicIDs(seed: 31)
        let repo = try PersistenceContainer(inMemory: true).travelerRepository()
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

    @Test("Observing a traveler delivers updates")
    func observeStream() async throws {
        var ids = DeterministicIDs(seed: 32)
        let repo = try PersistenceContainer(inMemory: true).travelerRepository()
        let traveler = sampleTraveler(ids: &ids)
        try await repo.upsert(traveler)

        let task = Task {
            for await observed in repo.observeTraveler(id: traveler.id) where observed != nil {
                return observed
            }
            return nil
        }
        let delivered = await task.value
        #expect(delivered?.id == traveler.id)
    }
}

/// Pure, network-free coverage of the one part of `SupabaseSyncEngine` with real logic:
/// which Postgres table a mutation targets, and which columns its wire row carries.
@Suite("Supabase sync engine wire row")
struct SupabaseSyncEngineWireRowTests {

    private func mutation(
        kind: EntityKind, tripID: String? = nil, deletedAt: Date? = nil,
        extraColumns: [String: String] = [:]
    ) -> Mutation {
        var ids = DeterministicIDs(seed: 50)
        let author: TravelerID = ids.next()
        return Mutation(
            id: ids.next(), entityKind: kind, entityID: "e1", operation: .upsert,
            payload: Data(#"{"title":"Dinner"}"#.utf8), lamport: 3,
            createdAt: Date(timeIntervalSince1970: 1_800_000_000), tripID: tripID,
            lastModifiedBy: author.uuidString, deletedAt: deletedAt, extraColumns: extraColumns
        )
    }

    @Test("Every entity kind maps to its own table")
    func tableNames() {
        #expect(SupabaseSyncEngine.tableName(for: .trip) == "trips")
        #expect(SupabaseSyncEngine.tableName(for: .membership) == "memberships")
        #expect(SupabaseSyncEngine.tableName(for: .traveler) == "profiles")
        #expect(SupabaseSyncEngine.tableName(for: .itineraryItem) == "itinerary_items")
        #expect(SupabaseSyncEngine.tableName(for: .suggestion) == "suggestions")
        #expect(SupabaseSyncEngine.tableName(for: .vote) == "votes")
        #expect(SupabaseSyncEngine.tableName(for: .comment) == "comments")
        #expect(SupabaseSyncEngine.tableName(for: .expense) == "expenses")
        #expect(SupabaseSyncEngine.tableName(for: .settlement) == "settlements")
        #expect(SupabaseSyncEngine.tableName(for: .chatMessage) == "chat_messages")
    }

    @Test("The row carries id, payload, lamport, and last_modified_by unconditionally")
    func commonColumns() {
        let m = mutation(kind: .expense, tripID: "trip-1")
        let row = SupabaseSyncEngine.wireRow(for: m)
        #expect(row["id"]?.stringValue == "e1")
        #expect(row["lamport"]?.intValue == 3)
        #expect(row["last_modified_by"]?.stringValue == m.lastModifiedBy)
        #expect(row["payload"]?.objectValue?["title"]?.stringValue == "Dinner")
    }

    @Test("trip_id is included when present, omitted for trip/traveler mutations")
    func tripIDColumn() {
        #expect(SupabaseSyncEngine.wireRow(for: mutation(kind: .expense, tripID: "trip-1"))["trip_id"]?.stringValue == "trip-1")
        #expect(SupabaseSyncEngine.wireRow(for: mutation(kind: .trip))["trip_id"] == nil)
        #expect(SupabaseSyncEngine.wireRow(for: mutation(kind: .traveler))["trip_id"] == nil)
    }

    @Test("deleted_at is included only when the record is deleted")
    func deletedAtColumn() {
        let deleted = mutation(kind: .expense, tripID: "trip-1", deletedAt: Date(timeIntervalSince1970: 1_800_000_100))
        #expect(SupabaseSyncEngine.wireRow(for: deleted)["deleted_at"]?.stringValue != nil)
        #expect(SupabaseSyncEngine.wireRow(for: mutation(kind: .expense, tripID: "trip-1"))["deleted_at"] == nil)
    }

    @Test("extraColumns (e.g. traveler_id, suggestion_id) are carried through")
    func extraColumnsPassThrough() {
        let m = mutation(kind: .membership, tripID: "trip-1", extraColumns: ["traveler_id": "alex-1"])
        #expect(SupabaseSyncEngine.wireRow(for: m)["traveler_id"]?.stringValue == "alex-1")
    }
}

/// Runs the same expectations `MutationOutboxContractTests` (in `RepositoryContractTests`,
/// against `InMemoryMutationOutbox`) runs, here against the real SwiftData implementation —
/// the same acceptance-gate pattern every other SwiftData suite in this file follows.
@Suite("SwiftData mutation outbox")
struct SwiftDataMutationOutboxTests {

    private func mutation(ids: inout DeterministicIDs, lamport: UInt64) -> Mutation {
        let author: TravelerID = ids.next()
        return Mutation(
            id: ids.next(), entityKind: .expense, entityID: "e\(lamport)",
            operation: .upsert, payload: Data(), lamport: lamport,
            createdAt: Date(timeIntervalSince1970: 1_800_000_000),
            lastModifiedBy: author.uuidString
        )
    }

    @Test("Mutations are returned oldest-first by logical clock")
    func orderedByLamport() async throws {
        var ids = DeterministicIDs(seed: 40)
        let outbox = try PersistenceContainer(inMemory: true).mutationOutbox()

        try await outbox.enqueue(mutation(ids: &ids, lamport: 3))
        try await outbox.enqueue(mutation(ids: &ids, lamport: 1))
        try await outbox.enqueue(mutation(ids: &ids, lamport: 2))

        let pending = try await outbox.pending(limit: 10)
        #expect(pending.map(\.lamport) == [1, 2, 3])
        #expect(try await outbox.pendingCount() == 3)
    }

    @Test("Acknowledged mutations are removed")
    func acknowledge() async throws {
        var ids = DeterministicIDs(seed: 41)
        let outbox = try PersistenceContainer(inMemory: true).mutationOutbox()
        let first = mutation(ids: &ids, lamport: 1)
        let second = mutation(ids: &ids, lamport: 2)
        try await outbox.enqueue(first)
        try await outbox.enqueue(second)

        try await outbox.acknowledge([first.id])
        let pending = try await outbox.pending(limit: 10)
        #expect(pending.map(\.id) == [second.id])
    }

    @Test("Upserting a trip through the repository enqueues a mutation in the same store")
    func repositoryWriteEnqueuesMutation() async throws {
        var ids = DeterministicIDs(seed: 42)
        let container = try PersistenceContainer(inMemory: true)
        let tripRepo = container.tripRepository()
        let outbox = container.mutationOutbox()
        let owner: TravelerID = ids.next()
        let trip = Trip(
            id: ids.next(), name: "Italy",
            dateRange: CalendarDateRange(
                start: CalendarDate(year: 2027, month: 6, day: 10)!,
                end: CalendarDate(year: 2027, month: 6, day: 20)!
            )!,
            homeTimeZoneID: "Europe/Rome", baseCurrency: .eur,
            metadata: RecordMetadata.created(by: owner, at: Date(timeIntervalSince1970: 1_800_000_000))
        )

        #expect(try await outbox.pendingCount() == 0)
        try await tripRepo.upsert(trip)

        let pending = try await outbox.pending(limit: 10)
        #expect(pending.count == 1)
        #expect(pending.first?.entityKind == .trip)
        #expect(pending.first?.entityID == trip.id.uuidString)
    }
}
