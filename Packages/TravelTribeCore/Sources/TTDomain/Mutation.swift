import Foundation
import TTFoundation

/// Which entity kind a mutation touches. A closed enum so the sync engine, when it
/// exists, has an exhaustive list to dispatch on.
public enum EntityKind: String, Sendable, Codable, CaseIterable {
    case trip, membership, traveler, itineraryItem, suggestion, vote, comment, expense, settlement, chatMessage
}

/// A record that a local write happened, captured so it can later be pushed to a server.
///
/// The whole point of writing this in milestone 1 — when nothing drains the queue — is
/// that retrofitting an outbox *after* shipping means rewriting every write path, and any
/// data written before the retrofit can never be synced. Capturing mutations from day one
/// is cheap; recovering un-captured history later is impossible.
public struct Mutation: Sendable, Codable, Identifiable, Hashable {
    public let id: MutationID
    public let entityKind: EntityKind
    /// The affected record's identifier as a string, so one type covers every entity.
    public let entityID: String
    public let operation: Operation
    /// The full post-image of the record, encoded. Lets the queue be replayed without
    /// re-reading the store.
    public let payload: Data
    public let lamport: UInt64
    public let createdAt: Date
    /// The trip this record is scoped to, as a uuid string — needed to push to the
    /// right row in a trip-scoped Supabase table. `nil` for `trip` and `traveler`
    /// mutations (neither table has a `trip_id` column). Captured explicitly at enqueue
    /// time rather than re-derived from `payload`, because `Vote` and `Comment` don't
    /// carry a `tripID` field on the domain struct itself — it's resolved via their
    /// parent suggestion by the repository, which is the only place that resolution has
    /// already happened.
    public let tripID: String?
    /// The author's id, as a uuid string — mirrors `RecordMetadata.lastModifiedBy`.
    /// Needed as its own wire column (Supabase's guarded-upsert trigger tie-breaks on
    /// it), captured directly rather than re-parsed out of `payload` at push time.
    public let lastModifiedBy: String
    /// Mirrors `RecordMetadata.deletedAt` — a wire column of its own for the same reason
    /// as `lastModifiedBy`.
    public let deletedAt: Date?
    /// Denormalized columns a specific table's schema needs beyond the common shape
    /// (e.g. `traveler_id` on `memberships`, `suggestion_id` on `votes`/`comments`) —
    /// empty for every entity kind that doesn't need one.
    public let extraColumns: [String: String]

    public enum Operation: String, Sendable, Codable {
        case upsert
        case delete
    }

    public init(
        id: MutationID,
        entityKind: EntityKind,
        entityID: String,
        operation: Operation,
        payload: Data,
        lamport: UInt64,
        createdAt: Date,
        tripID: String? = nil,
        lastModifiedBy: String,
        deletedAt: Date? = nil,
        extraColumns: [String: String] = [:]
    ) {
        self.id = id
        self.entityKind = entityKind
        self.entityID = entityID
        self.operation = operation
        self.payload = payload
        self.lamport = lamport
        self.createdAt = createdAt
        self.tripID = tripID
        self.lastModifiedBy = lastModifiedBy
        self.deletedAt = deletedAt
        self.extraColumns = extraColumns
    }
}
