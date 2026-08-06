import Foundation
import TTDomain
import TTFoundation
import TTRepositoryInterfaces

/// A broadcast hub for `AsyncStream` observers.
///
/// Extracted so every fake repository shares one correct implementation of "remember each
/// continuation, replay the latest value to new subscribers, and fan out on change".
final class StreamHub<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuations: [UUID: AsyncStream<Value>.Continuation] = [:]
    private var latest: Value?

    func stream(initial: Value) -> AsyncStream<Value> {
        AsyncStream { continuation in
            let id = UUID()
            lock.withLock {
                continuations[id] = continuation
                continuation.yield(latest ?? initial)
            }
            continuation.onTermination = { [weak self] _ in
                self?.lock.withLock { _ = self?.continuations.removeValue(forKey: id) }
            }
        }
    }

    func broadcast(_ value: Value) {
        lock.withLock {
            latest = value
            for continuation in continuations.values { continuation.yield(value) }
        }
    }
}

/// In-memory `TripRepository`, backed by an actor for data-race safety.
///
/// This is not just a test double — it is the reference implementation the generic
/// `RepositoryContractTests` runs against, so the SwiftData version can be validated
/// against identical expectations. Merge-on-upsert mirrors what a real synced store must
/// do when the same record arrives twice.
public actor InMemoryTripRepository: TripRepository {
    private var storage: [TripID: Trip] = [:]
    private let hub = StreamHub<[Trip]>()

    public init(_ seed: [Trip] = []) {
        for trip in seed { storage[trip.id] = trip }
    }

    public func trip(id: TripID) throws(RepositoryError) -> Trip? {
        guard let trip = storage[id], !trip.metadata.isDeleted else { return nil }
        return trip
    }

    public func trips(matching query: TripQuery) throws(RepositoryError) -> [Trip] {
        applyQuery(query)
    }

    public func upsert(_ trip: Trip) throws(RepositoryError) {
        // Merge rather than overwrite, so a late-arriving stale copy cannot clobber a
        // newer one — the same rule a real sync backend must follow.
        if let existing = storage[trip.id] {
            storage[trip.id] = Trip.merge(existing, trip)
        } else {
            storage[trip.id] = trip
        }
        broadcast()
    }

    public func softDelete(id: TripID, by author: TravelerID, at instant: Date) throws(RepositoryError) {
        guard var trip = storage[id] else { throw .notFound }
        trip.metadata.markDeleted(by: author, at: instant)
        storage[id] = trip
        broadcast()
    }

    public nonisolated func observeTrips(matching query: TripQuery) -> AsyncStream<[Trip]> {
        hub.stream(initial: [])
    }

    private func applyQuery(_ query: TripQuery) -> [Trip] {
        var result = storage.values.filter { !$0.metadata.isDeleted }
        if !query.includeArchived {
            result = result.filter { !$0.isArchived }
        }
        switch query.sort {
        case .startDateAscending:
            result.sort { $0.dateRange.start < $1.dateRange.start }
        case .startDateDescending:
            result.sort { $0.dateRange.start > $1.dateRange.start }
        case .nameAscending:
            result.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        return result
    }

    private func broadcast() {
        hub.broadcast(applyQuery(TripQuery(includeArchived: true)))
    }
}

/// In-memory `ExpenseRepository`.
public actor InMemoryExpenseRepository: ExpenseRepository {
    private var expensesByTrip: [TripID: [ExpenseID: Expense]] = [:]
    private var settlementsByTrip: [TripID: [SettlementID: Settlement]] = [:]
    private let hub = StreamHub<TripLedger>()
    private let observedTrip: TripID?

    /// - Parameter observing: the trip whose ledger stream this instance broadcasts. A
    ///   ledger stream is inherently per-trip, so the observed trip is fixed at creation.
    public init(observing: TripID? = nil) {
        observedTrip = observing
    }

    public func expenses(tripID: TripID) throws(RepositoryError) -> [Expense] {
        (expensesByTrip[tripID]?.values ?? [:].values)
            .filter { !$0.metadata.isDeleted }
            .sorted { $0.id < $1.id }
    }

    public func settlements(tripID: TripID) throws(RepositoryError) -> [Settlement] {
        (settlementsByTrip[tripID]?.values ?? [:].values)
            .filter { !$0.metadata.isDeleted }
            .sorted { $0.id < $1.id }
    }

    public func upsert(_ expense: Expense) throws(RepositoryError) {
        if let existing = expensesByTrip[expense.tripID]?[expense.id] {
            expensesByTrip[expense.tripID]?[expense.id] = Expense.merge(existing, expense)
        } else {
            expensesByTrip[expense.tripID, default: [:]][expense.id] = expense
        }
        broadcast(expense.tripID)
    }

    public func upsert(_ settlement: Settlement) throws(RepositoryError) {
        if let existing = settlementsByTrip[settlement.tripID]?[settlement.id] {
            settlementsByTrip[settlement.tripID]?[settlement.id] = Settlement.merge(existing, settlement)
        } else {
            settlementsByTrip[settlement.tripID, default: [:]][settlement.id] = settlement
        }
        broadcast(settlement.tripID)
    }

    public func softDeleteExpense(
        id: ExpenseID, by author: TravelerID, at instant: Date
    ) throws(RepositoryError) {
        for tripID in expensesByTrip.keys {
            if var expense = expensesByTrip[tripID]?[id] {
                expense.metadata.markDeleted(by: author, at: instant)
                expensesByTrip[tripID]?[id] = expense
                broadcast(tripID)
                return
            }
        }
        throw .notFound
    }

    public nonisolated func observeLedger(tripID: TripID) -> AsyncStream<TripLedger> {
        hub.stream(initial: TripLedger(tripID: tripID, expenses: [], settlements: []))
    }

    private func broadcast(_ tripID: TripID) {
        guard observedTrip == nil || observedTrip == tripID else { return }
        let ledger = TripLedger(
            tripID: tripID,
            expenses: (expensesByTrip[tripID]?.values ?? [:].values)
                .filter { !$0.metadata.isDeleted }.sorted { $0.id < $1.id },
            settlements: (settlementsByTrip[tripID]?.values ?? [:].values)
                .filter { !$0.metadata.isDeleted }.sorted { $0.id < $1.id }
        )
        hub.broadcast(ledger)
    }
}

/// In-memory `TravelerRepository`, for tests and previews.
public actor InMemoryTravelerRepository: TravelerRepository {
    private var storage: [TravelerID: Traveler] = [:]
    private let hub = StreamHub<[TravelerID: Traveler]>()

    public init(_ seed: [Traveler] = []) {
        for traveler in seed { storage[traveler.id] = traveler }
    }

    public func traveler(id: TravelerID) throws(RepositoryError) -> Traveler? {
        guard let traveler = storage[id], !traveler.metadata.isDeleted else { return nil }
        return traveler
    }

    public func upsert(_ traveler: Traveler) throws(RepositoryError) {
        if let existing = storage[traveler.id] {
            storage[traveler.id] = Traveler.merge(existing, traveler)
        } else {
            storage[traveler.id] = traveler
        }
        hub.broadcast(storage)
    }

    public nonisolated func observeTraveler(id: TravelerID) -> AsyncStream<Traveler?> {
        let upstream = hub.stream(initial: [:])
        return AsyncStream { continuation in
            let task = Task {
                for await snapshot in upstream {
                    continuation.yield(snapshot[id])
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// In-memory `MutationOutbox`.
public actor InMemoryMutationOutbox: MutationOutbox {
    private var queue: [Mutation] = []

    public init() {}

    public func enqueue(_ mutation: Mutation) throws(RepositoryError) {
        queue.append(mutation)
    }

    public func pending(limit: Int) throws(RepositoryError) -> [Mutation] {
        Array(queue.sorted { $0.lamport < $1.lamport }.prefix(limit))
    }

    public func acknowledge(_ ids: [MutationID]) throws(RepositoryError) {
        let toRemove = Set(ids)
        queue.removeAll { toRemove.contains($0.id) }
    }

    public func pendingCount() throws(RepositoryError) -> Int { queue.count }
}

/// In-memory `ItineraryRepository`, for tests and previews.
public actor InMemoryItineraryRepository: ItineraryRepository {
    private var storage: [ItineraryItemID: ItineraryItem] = [:]
    private let hub = StreamHub<[ItineraryItem]>()
    private let observedTrip: TripID?

    public init(observing: TripID? = nil) {
        observedTrip = observing
    }

    public func items(tripID: TripID) throws(RepositoryError) -> [ItineraryItem] {
        storage.values
            .filter { $0.tripID == tripID && !$0.metadata.isDeleted }
            .sorted { $0.orderKey < $1.orderKey }
    }

    public func upsert(_ item: ItineraryItem) throws(RepositoryError) {
        if let existing = storage[item.id] {
            storage[item.id] = ItineraryItem.merge(existing, item)
        } else {
            storage[item.id] = item
        }
        broadcast(item.tripID)
    }

    public func upsert(_ items: [ItineraryItem]) throws(RepositoryError) {
        for item in items {
            if let existing = storage[item.id] {
                storage[item.id] = ItineraryItem.merge(existing, item)
            } else {
                storage[item.id] = item
            }
        }
        if let tripID = items.first?.tripID { broadcast(tripID) }
    }

    public func softDelete(id: ItineraryItemID, by author: TravelerID, at instant: Date) throws(RepositoryError) {
        guard var item = storage[id] else { throw .notFound }
        item.metadata.markDeleted(by: author, at: instant)
        storage[id] = item
        broadcast(item.tripID)
    }

    public nonisolated func observeItems(tripID: TripID) -> AsyncStream<[ItineraryItem]> {
        hub.stream(initial: [])
    }

    private func broadcast(_ tripID: TripID) {
        guard observedTrip == nil || observedTrip == tripID else { return }
        let live = storage.values
            .filter { $0.tripID == tripID && !$0.metadata.isDeleted }
            .sorted { $0.orderKey < $1.orderKey }
        hub.broadcast(live)
    }
}

/// In-memory `MembershipRepository`, for tests and previews.
public actor InMemoryMembershipRepository: MembershipRepository {
    private var storage: [MembershipID: Membership] = [:]
    private let hub = StreamHub<[Membership]>()
    private let observedTrip: TripID?

    public init(observing: TripID? = nil) {
        observedTrip = observing
    }

    public func members(tripID: TripID) throws(RepositoryError) -> [Membership] {
        storage.values
            .filter { $0.tripID == tripID && !$0.metadata.isDeleted }
            .sorted { $0.joinedAt < $1.joinedAt }
    }

    public func membership(tripID: TripID, travelerID: TravelerID) throws(RepositoryError) -> Membership? {
        storage.values.first { $0.tripID == tripID && $0.travelerID == travelerID && !$0.metadata.isDeleted }
    }

    public func upsert(_ membership: Membership) throws(RepositoryError) {
        if let existing = storage[membership.id] {
            storage[membership.id] = Membership.merge(existing, membership)
        } else {
            storage[membership.id] = membership
        }
        broadcast(membership.tripID)
    }

    public func softDelete(id: MembershipID, by author: TravelerID, at instant: Date) throws(RepositoryError) {
        guard var membership = storage[id] else { throw .notFound }
        membership.metadata.markDeleted(by: author, at: instant)
        storage[id] = membership
        broadcast(membership.tripID)
    }

    public nonisolated func observeMembers(tripID: TripID) -> AsyncStream<[Membership]> {
        hub.stream(initial: [])
    }

    private func broadcast(_ tripID: TripID) {
        guard observedTrip == nil || observedTrip == tripID else { return }
        let live = storage.values
            .filter { $0.tripID == tripID && !$0.metadata.isDeleted }
            .sorted { $0.joinedAt < $1.joinedAt }
        hub.broadcast(live)
    }
}

/// In-memory `ChatRepository`, for tests and previews.
public actor InMemoryChatRepository: ChatRepository {
    private var storage: [ChatMessageID: ChatMessage] = [:]
    private let hub = StreamHub<[ChatMessage]>()
    private let observedTrip: TripID?

    public init(observing: TripID? = nil) {
        observedTrip = observing
    }

    public func messages(tripID: TripID) throws(RepositoryError) -> [ChatMessage] {
        ordered(tripID: tripID)
    }

    public func send(_ message: ChatMessage) throws(RepositoryError) {
        if let existing = storage[message.id] {
            storage[message.id] = ChatMessage.merge(existing, message)
        } else {
            storage[message.id] = message
        }
        broadcast(message.tripID)
    }

    public nonisolated func observeMessages(tripID: TripID) -> AsyncStream<[ChatMessage]> {
        hub.stream(initial: [])
    }

    private func ordered(tripID: TripID) -> [ChatMessage] {
        storage.values
            .filter { $0.tripID == tripID && !$0.metadata.isDeleted }
            .sorted { ($0.sentAt, $0.id) < ($1.sentAt, $1.id) }
    }

    private func broadcast(_ tripID: TripID) {
        guard observedTrip == nil || observedTrip == tripID else { return }
        hub.broadcast(ordered(tripID: tripID))
    }
}

/// In-memory `SuggestionRepository`, for tests and previews.
///
/// Votes and comments carry only a `suggestionID`, not a `tripID` (they are inherently
/// subordinate to a suggestion), so trip-scoped reads first resolve which suggestions
/// belong to the trip, then filter votes/comments against that set — the same derivation
/// the SwiftData implementation has to do via a suggestion lookup.
public actor InMemorySuggestionRepository: SuggestionRepository {
    private var suggestions: [SuggestionID: Suggestion] = [:]
    private var votes: [VoteID: Vote] = [:]
    private var comments: [CommentID: Comment] = [:]

    private let suggestionsHub = StreamHub<[Suggestion]>()
    private let votesHub = StreamHub<[Vote]>()
    private let commentsHub = StreamHub<[Comment]>()
    private let observedTrip: TripID?

    public init(observing: TripID? = nil) {
        observedTrip = observing
    }

    public func suggestions(tripID: TripID) throws(RepositoryError) -> [Suggestion] {
        liveSuggestions(tripID: tripID)
    }

    public func votes(tripID: TripID) throws(RepositoryError) -> [Vote] {
        let ids = suggestionIDs(forTrip: tripID)
        return votes.values
            .filter { ids.contains($0.suggestionID) && !$0.metadata.isDeleted }
            .sorted { $0.id < $1.id }
    }

    public func comments(tripID: TripID) throws(RepositoryError) -> [Comment] {
        let ids = suggestionIDs(forTrip: tripID)
        return comments.values
            .filter { ids.contains($0.suggestionID) && !$0.metadata.isDeleted }
            .sorted { ($0.metadata.lamport, $0.id) < ($1.metadata.lamport, $1.id) }
    }

    public func upsert(_ suggestion: Suggestion) throws(RepositoryError) {
        if let existing = suggestions[suggestion.id] {
            suggestions[suggestion.id] = Suggestion.merge(existing, suggestion)
        } else {
            suggestions[suggestion.id] = suggestion
        }
        broadcastSuggestions(suggestion.tripID)
    }

    public func upsert(_ vote: Vote) throws(RepositoryError) {
        if let existing = votes[vote.id] {
            votes[vote.id] = Vote.merge(existing, vote)
        } else {
            votes[vote.id] = vote
        }
        if let tripID = suggestions[vote.suggestionID]?.tripID {
            broadcastVotes(tripID)
        }
    }

    public func upsert(_ comment: Comment) throws(RepositoryError) {
        if let existing = comments[comment.id] {
            comments[comment.id] = Comment.merge(existing, comment)
        } else {
            comments[comment.id] = comment
        }
        if let tripID = suggestions[comment.suggestionID]?.tripID {
            broadcastComments(tripID)
        }
    }

    public nonisolated func observeSuggestions(tripID: TripID) -> AsyncStream<[Suggestion]> {
        suggestionsHub.stream(initial: [])
    }

    public nonisolated func observeVotes(tripID: TripID) -> AsyncStream<[Vote]> {
        votesHub.stream(initial: [])
    }

    public nonisolated func observeComments(tripID: TripID) -> AsyncStream<[Comment]> {
        commentsHub.stream(initial: [])
    }

    private func suggestionIDs(forTrip tripID: TripID) -> Set<SuggestionID> {
        Set(suggestions.values.filter { $0.tripID == tripID }.map(\.id))
    }

    private func liveSuggestions(tripID: TripID) -> [Suggestion] {
        suggestions.values
            .filter { $0.tripID == tripID && !$0.metadata.isDeleted }
            .sorted { $0.id < $1.id }
    }

    private func broadcastSuggestions(_ tripID: TripID) {
        guard observedTrip == nil || observedTrip == tripID else { return }
        suggestionsHub.broadcast(liveSuggestions(tripID: tripID))
    }

    private func broadcastVotes(_ tripID: TripID) {
        guard observedTrip == nil || observedTrip == tripID else { return }
        votesHub.broadcast((try? votes(tripID: tripID)) ?? [])
    }

    private func broadcastComments(_ tripID: TripID) {
        guard observedTrip == nil || observedTrip == tripID else { return }
        commentsHub.broadcast((try? comments(tripID: tripID)) ?? [])
    }
}
