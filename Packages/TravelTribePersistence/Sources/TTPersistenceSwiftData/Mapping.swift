import Foundation
import TTDomain
import TTFoundation

/// Translates between domain value types and their stored `@Model` form.
///
/// Each entity stores the whole domain object as Codable-encoded `Data`, so mapping is a
/// symmetric encode/decode plus copying out the few columns the store filters on. Keeping
/// it this mechanical is deliberate: this layer cannot be unit-tested without the SDK, so
/// the less logic it contains, the less can be wrong in the untestable place.
enum Mapping {
    private static let encoder = JSONEncoder()
    private static let decoder = JSONDecoder()

    enum MappingError: Error, Sendable {
        case encodingFailed
        case decodingFailed
    }

    // MARK: Trip

    static func entity(from trip: Trip) throws -> TripEntity {
        TripEntity(
            tripID: trip.id.uuidString,
            name: trip.name,
            startDay: trip.dateRange.start.daysSinceEpoch,
            isArchived: trip.isArchived,
            isDeleted: trip.metadata.isDeleted,
            lamport: Int(trip.metadata.lamport),
            payload: try encoder.encode(trip)
        )
    }

    static func trip(from entity: TripEntity) throws -> Trip {
        try decoder.decode(Trip.self, from: entity.payload)
    }

    static func apply(_ trip: Trip, to entity: TripEntity) throws {
        entity.name = trip.name
        entity.startDay = trip.dateRange.start.daysSinceEpoch
        entity.isArchived = trip.isArchived
        entity.isDeleted = trip.metadata.isDeleted
        entity.lamport = Int(trip.metadata.lamport)
        entity.payload = try encoder.encode(trip)
    }

    // MARK: Expense

    static func entity(from expense: Expense) throws -> ExpenseEntity {
        ExpenseEntity(
            expenseID: expense.id.uuidString,
            tripID: expense.tripID.uuidString,
            isDeleted: expense.metadata.isDeleted,
            lamport: Int(expense.metadata.lamport),
            payload: try encoder.encode(expense)
        )
    }

    static func expense(from entity: ExpenseEntity) throws -> Expense {
        try decoder.decode(Expense.self, from: entity.payload)
    }

    static func apply(_ expense: Expense, to entity: ExpenseEntity) throws {
        entity.isDeleted = expense.metadata.isDeleted
        entity.lamport = Int(expense.metadata.lamport)
        entity.payload = try encoder.encode(expense)
    }

    // MARK: Settlement

    static func entity(from settlement: Settlement) throws -> SettlementEntity {
        SettlementEntity(
            settlementID: settlement.id.uuidString,
            tripID: settlement.tripID.uuidString,
            isDeleted: settlement.metadata.isDeleted,
            lamport: Int(settlement.metadata.lamport),
            payload: try encoder.encode(settlement)
        )
    }

    static func settlement(from entity: SettlementEntity) throws -> Settlement {
        try decoder.decode(Settlement.self, from: entity.payload)
    }

    static func apply(_ settlement: Settlement, to entity: SettlementEntity) throws {
        entity.isDeleted = settlement.metadata.isDeleted
        entity.lamport = Int(settlement.metadata.lamport)
        entity.payload = try encoder.encode(settlement)
    }

    // MARK: Membership

    static func entity(from membership: Membership) throws -> MembershipEntity {
        MembershipEntity(
            membershipID: membership.id.uuidString,
            tripID: membership.tripID.uuidString,
            isDeleted: membership.metadata.isDeleted,
            lamport: Int(membership.metadata.lamport),
            payload: try encoder.encode(membership)
        )
    }

    static func membership(from entity: MembershipEntity) throws -> Membership {
        try decoder.decode(Membership.self, from: entity.payload)
    }

    static func apply(_ membership: Membership, to entity: MembershipEntity) throws {
        entity.isDeleted = membership.metadata.isDeleted
        entity.lamport = Int(membership.metadata.lamport)
        entity.payload = try encoder.encode(membership)
    }

    // MARK: Itinerary item

    static func entity(from item: ItineraryItem) throws -> ItineraryItemEntity {
        ItineraryItemEntity(
            itemID: item.id.uuidString,
            tripID: item.tripID.uuidString,
            isDeleted: item.metadata.isDeleted,
            lamport: Int(item.metadata.lamport),
            payload: try encoder.encode(item)
        )
    }

    static func item(from entity: ItineraryItemEntity) throws -> ItineraryItem {
        try decoder.decode(ItineraryItem.self, from: entity.payload)
    }

    static func apply(_ item: ItineraryItem, to entity: ItineraryItemEntity) throws {
        entity.isDeleted = item.metadata.isDeleted
        entity.lamport = Int(item.metadata.lamport)
        entity.payload = try encoder.encode(item)
    }

    // MARK: Suggestion & Vote

    static func entity(from suggestion: Suggestion) throws -> SuggestionEntity {
        SuggestionEntity(
            suggestionID: suggestion.id.uuidString,
            tripID: suggestion.tripID.uuidString,
            isDeleted: suggestion.metadata.isDeleted,
            lamport: Int(suggestion.metadata.lamport),
            payload: try encoder.encode(suggestion)
        )
    }

    static func suggestion(from entity: SuggestionEntity) throws -> Suggestion {
        try decoder.decode(Suggestion.self, from: entity.payload)
    }

    static func apply(_ suggestion: Suggestion, to entity: SuggestionEntity) throws {
        entity.isDeleted = suggestion.metadata.isDeleted
        entity.lamport = Int(suggestion.metadata.lamport)
        entity.payload = try encoder.encode(suggestion)
    }

    /// `tripID` is not carried by `Vote` itself (a vote is inherently subordinate to its
    /// suggestion) — the repo resolves it by looking up the suggestion before calling this.
    static func entity(from vote: Vote, tripID: String) throws -> VoteEntity {
        VoteEntity(
            voteID: vote.id.uuidString,
            tripID: tripID,
            suggestionID: vote.suggestionID.uuidString,
            isDeleted: vote.metadata.isDeleted,
            lamport: Int(vote.metadata.lamport),
            payload: try encoder.encode(vote)
        )
    }

    static func vote(from entity: VoteEntity) throws -> Vote {
        try decoder.decode(Vote.self, from: entity.payload)
    }

    static func apply(_ vote: Vote, to entity: VoteEntity) throws {
        entity.isDeleted = vote.metadata.isDeleted
        entity.lamport = Int(vote.metadata.lamport)
        entity.payload = try encoder.encode(vote)
    }

    // MARK: Comment

    static func entity(from comment: Comment, tripID: String) throws -> CommentEntity {
        CommentEntity(
            commentID: comment.id.uuidString,
            tripID: tripID,
            suggestionID: comment.suggestionID.uuidString,
            isDeleted: comment.metadata.isDeleted,
            lamport: Int(comment.metadata.lamport),
            payload: try encoder.encode(comment)
        )
    }

    static func comment(from entity: CommentEntity) throws -> Comment {
        try decoder.decode(Comment.self, from: entity.payload)
    }

    static func apply(_ comment: Comment, to entity: CommentEntity) throws {
        entity.isDeleted = comment.metadata.isDeleted
        entity.lamport = Int(comment.metadata.lamport)
        entity.payload = try encoder.encode(comment)
    }

    // MARK: Chat message

    static func entity(from message: ChatMessage) throws -> ChatMessageEntity {
        ChatMessageEntity(
            messageID: message.id.uuidString,
            tripID: message.tripID.uuidString,
            sentAt: message.sentAt,
            isDeleted: message.metadata.isDeleted,
            lamport: Int(message.metadata.lamport),
            payload: try encoder.encode(message)
        )
    }

    static func message(from entity: ChatMessageEntity) throws -> ChatMessage {
        try decoder.decode(ChatMessage.self, from: entity.payload)
    }

    static func apply(_ message: ChatMessage, to entity: ChatMessageEntity) throws {
        entity.sentAt = message.sentAt
        entity.isDeleted = message.metadata.isDeleted
        entity.lamport = Int(message.metadata.lamport)
        entity.payload = try encoder.encode(message)
    }

    // MARK: Traveler

    static func entity(from traveler: Traveler) throws -> TravelerEntity {
        TravelerEntity(
            travelerID: traveler.id.uuidString,
            isDeleted: traveler.metadata.isDeleted,
            lamport: Int(traveler.metadata.lamport),
            payload: try encoder.encode(traveler)
        )
    }

    static func traveler(from entity: TravelerEntity) throws -> Traveler {
        try decoder.decode(Traveler.self, from: entity.payload)
    }

    static func apply(_ traveler: Traveler, to entity: TravelerEntity) throws {
        entity.isDeleted = traveler.metadata.isDeleted
        entity.lamport = Int(traveler.metadata.lamport)
        entity.payload = try encoder.encode(traveler)
    }

    // MARK: Mutation (outbox)
    //
    // Unlike every other entity above, a `Mutation`'s own `payload` field must already be
    // encoded via `SyncCoding` (ISO-8601 dates) by the caller, since that inner blob is
    // exactly what gets pushed to Supabase unchanged. The OUTER `MutationEntity.payload`
    // below — wrapping the whole `Mutation` struct for local on-disk storage — uses this
    // file's own local encoder like everything else, since it never leaves the device as-is;
    // the drainer reads it back, decodes it, and pushes the inner payload separately.

    static func entity(from mutation: Mutation) throws -> MutationEntity {
        MutationEntity(
            mutationID: mutation.id.uuidString,
            lamport: Int(mutation.lamport),
            payload: try encoder.encode(mutation)
        )
    }

    static func mutation(from entity: MutationEntity) throws -> Mutation {
        try decoder.decode(Mutation.self, from: entity.payload)
    }
}
