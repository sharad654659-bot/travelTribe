import Foundation
import TTDomain

/// A failure from a repository, stated in domain terms.
///
/// Deliberately leaks nothing about the backing store — no `NSError`, no SwiftData type.
/// A `PersistentModel` is non-`Sendable` and bound to its context; letting one escape
/// would be a data race and, under Swift 6, a compile error. Keeping errors domain-shaped
/// is part of what makes SwiftData swappable for a synced backend later.
public enum RepositoryError: Error, Sendable, Equatable {
    case notFound
    /// A concurrent edit lost the race; carries both logical clocks for diagnostics.
    case conflict(localLamport: UInt64, remoteLamport: UInt64)
    case storageFailure(description: String)
}

/// Everything needed to load a trip's collaborative expense state as one consistent unit.
///
/// Expenses and settlements travel together on purpose: delivered as two independent
/// streams, the UI could momentarily show a balance computed from new expenses against
/// stale settlements — a visibly wrong number that flickers on screen.
public struct TripLedger: Sendable, Equatable {
    public let tripID: TripID
    public let expenses: [Expense]
    public let settlements: [Settlement]

    public init(tripID: TripID, expenses: [Expense], settlements: [Settlement]) {
        self.tripID = tripID
        self.expenses = expenses
        self.settlements = settlements
    }
}

/// A value-type query, not a predicate closure, so it is expressible against SwiftData,
/// SQLite, and a future REST/GraphQL backend alike.
public struct TripQuery: Sendable, Equatable {
    public enum Sort: Sendable, Equatable {
        case startDateAscending
        case startDateDescending
        case nameAscending
    }

    public var includeArchived: Bool
    public var sort: Sort

    public init(includeArchived: Bool = false, sort: Sort = .startDateDescending) {
        self.includeArchived = includeArchived
        self.sort = sort
    }
}

// MARK: - Repository protocols
//
// Every method takes and returns domain VALUE types only. Change notification is an
// `AsyncStream`, never SwiftData's `@Query` — `@Query` would wire SwiftData into every
// view and make "swap the backend" a full-app rewrite. All repositories are `Sendable`
// and expected to be implemented as actors.

public protocol TripRepository: Sendable {
    func trip(id: TripID) async throws(RepositoryError) -> Trip?
    func trips(matching query: TripQuery) async throws(RepositoryError) -> [Trip]
    func upsert(_ trip: Trip) async throws(RepositoryError)
    func softDelete(id: TripID, by author: TravelerID, at instant: Date) async throws(RepositoryError)
    func observeTrips(matching query: TripQuery) -> AsyncStream<[Trip]>
}

public protocol MembershipRepository: Sendable {
    func members(tripID: TripID) async throws(RepositoryError) -> [Membership]
    func membership(tripID: TripID, travelerID: TravelerID) async throws(RepositoryError) -> Membership?
    func upsert(_ membership: Membership) async throws(RepositoryError)
    func softDelete(id: MembershipID, by author: TravelerID, at instant: Date) async throws(RepositoryError)
    func observeMembers(tripID: TripID) -> AsyncStream<[Membership]>
}

public protocol ItineraryRepository: Sendable {
    func items(tripID: TripID) async throws(RepositoryError) -> [ItineraryItem]
    func upsert(_ item: ItineraryItem) async throws(RepositoryError)
    func upsert(_ items: [ItineraryItem]) async throws(RepositoryError)
    func softDelete(id: ItineraryItemID, by author: TravelerID, at instant: Date) async throws(RepositoryError)
    func observeItems(tripID: TripID) -> AsyncStream<[ItineraryItem]>
}

public protocol SuggestionRepository: Sendable {
    func suggestions(tripID: TripID) async throws(RepositoryError) -> [Suggestion]
    func votes(tripID: TripID) async throws(RepositoryError) -> [Vote]
    /// All comments across every suggestion in the trip. Trip-scoped like `votes`, so one
    /// live subscription covers the whole suggestion board rather than one stream per
    /// suggestion; the model groups them by `suggestionID` client-side.
    func comments(tripID: TripID) async throws(RepositoryError) -> [Comment]
    func upsert(_ suggestion: Suggestion) async throws(RepositoryError)
    func upsert(_ vote: Vote) async throws(RepositoryError)
    func upsert(_ comment: Comment) async throws(RepositoryError)
    func observeSuggestions(tripID: TripID) -> AsyncStream<[Suggestion]>
    func observeVotes(tripID: TripID) -> AsyncStream<[Vote]>
    func observeComments(tripID: TripID) -> AsyncStream<[Comment]>
}

public protocol ChatRepository: Sendable {
    func messages(tripID: TripID) async throws(RepositoryError) -> [ChatMessage]
    func send(_ message: ChatMessage) async throws(RepositoryError)
    func observeMessages(tripID: TripID) -> AsyncStream<[ChatMessage]>
}

/// A traveler's own synced profile — display name, avatar, and preferences. Distinct from
/// `Membership`, which is the trip-scoped role a traveler holds within one trip; a
/// `Traveler` record is global and shared across every trip they're part of.
public protocol TravelerRepository: Sendable {
    func traveler(id: TravelerID) async throws(RepositoryError) -> Traveler?
    func upsert(_ traveler: Traveler) async throws(RepositoryError)
    func observeTraveler(id: TravelerID) -> AsyncStream<Traveler?>
}

public protocol ExpenseRepository: Sendable {
    func expenses(tripID: TripID) async throws(RepositoryError) -> [Expense]
    func settlements(tripID: TripID) async throws(RepositoryError) -> [Settlement]
    func upsert(_ expense: Expense) async throws(RepositoryError)
    func upsert(_ settlement: Settlement) async throws(RepositoryError)
    func softDeleteExpense(id: ExpenseID, by author: TravelerID, at instant: Date) async throws(RepositoryError)
    /// Expenses and settlements delivered together, as one consistent snapshot.
    func observeLedger(tripID: TripID) -> AsyncStream<TripLedger>
}
