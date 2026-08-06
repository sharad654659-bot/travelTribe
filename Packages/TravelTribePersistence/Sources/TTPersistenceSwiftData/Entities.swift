import Foundation
import SwiftData

// SwiftData `@Model` classes. These are the ONLY reference types in the whole system, and
// they never leave this package: a `PersistentModel` is non-Sendable and bound to its
// `ModelContext`, so returning one across the repository boundary would be a data race and
// a Swift 6 compile error. Everything here is a thin store representation that maps to and
// from the pure domain value types — no behaviour, no rules, just persistence.
//
// Domain identifiers and rich value types are stored as their Codable-encoded form (via
// the `Data` columns below) rather than exploded into columns, which keeps this layer
// mechanical and keeps the schema stable as value types gain fields.

/// Stored trip. The `payload` holds the full Codable `Trip`; the loose columns exist only
/// so the store can filter and sort without decoding every row.
@Model
final class TripEntity {
    #Index<TripEntity>([\.tripID])
    @Attribute(.unique) var tripID: String
    var name: String
    var startDay: Int          // CalendarDate.daysSinceEpoch, for range queries
    var isArchived: Bool
    var isDeleted: Bool
    var lamport: Int
    var payload: Data

    init(tripID: String, name: String, startDay: Int, isArchived: Bool,
         isDeleted: Bool, lamport: Int, payload: Data) {
        self.tripID = tripID
        self.name = name
        self.startDay = startDay
        self.isArchived = isArchived
        self.isDeleted = isDeleted
        self.lamport = lamport
        self.payload = payload
    }
}

@Model
final class ExpenseEntity {
    #Index<ExpenseEntity>([\.tripID])
    @Attribute(.unique) var expenseID: String
    var tripID: String
    var isDeleted: Bool
    var lamport: Int
    var payload: Data

    init(expenseID: String, tripID: String, isDeleted: Bool, lamport: Int, payload: Data) {
        self.expenseID = expenseID
        self.tripID = tripID
        self.isDeleted = isDeleted
        self.lamport = lamport
        self.payload = payload
    }
}

@Model
final class SettlementEntity {
    #Index<SettlementEntity>([\.tripID])
    @Attribute(.unique) var settlementID: String
    var tripID: String
    var isDeleted: Bool
    var lamport: Int
    var payload: Data

    init(settlementID: String, tripID: String, isDeleted: Bool, lamport: Int, payload: Data) {
        self.settlementID = settlementID
        self.tripID = tripID
        self.isDeleted = isDeleted
        self.lamport = lamport
        self.payload = payload
    }
}

@Model
final class MembershipEntity {
    #Index<MembershipEntity>([\.tripID])
    @Attribute(.unique) var membershipID: String
    var tripID: String
    var isDeleted: Bool
    var lamport: Int
    var payload: Data

    init(membershipID: String, tripID: String, isDeleted: Bool, lamport: Int, payload: Data) {
        self.membershipID = membershipID
        self.tripID = tripID
        self.isDeleted = isDeleted
        self.lamport = lamport
        self.payload = payload
    }
}

@Model
final class ItineraryItemEntity {
    #Index<ItineraryItemEntity>([\.tripID])
    @Attribute(.unique) var itemID: String
    var tripID: String
    var isDeleted: Bool
    var lamport: Int
    var payload: Data

    init(itemID: String, tripID: String, isDeleted: Bool, lamport: Int, payload: Data) {
        self.itemID = itemID
        self.tripID = tripID
        self.isDeleted = isDeleted
        self.lamport = lamport
        self.payload = payload
    }
}

@Model
final class SuggestionEntity {
    #Index<SuggestionEntity>([\.tripID])
    @Attribute(.unique) var suggestionID: String
    var tripID: String
    var isDeleted: Bool
    var lamport: Int
    var payload: Data

    init(suggestionID: String, tripID: String, isDeleted: Bool, lamport: Int, payload: Data) {
        self.suggestionID = suggestionID
        self.tripID = tripID
        self.isDeleted = isDeleted
        self.lamport = lamport
        self.payload = payload
    }
}

@Model
final class VoteEntity {
    #Index<VoteEntity>([\.tripID])
    @Attribute(.unique) var voteID: String
    var tripID: String
    var suggestionID: String
    var isDeleted: Bool
    var lamport: Int
    var payload: Data

    init(voteID: String, tripID: String, suggestionID: String, isDeleted: Bool, lamport: Int, payload: Data) {
        self.voteID = voteID
        self.tripID = tripID
        self.suggestionID = suggestionID
        self.isDeleted = isDeleted
        self.lamport = lamport
        self.payload = payload
    }
}

@Model
final class ChatMessageEntity {
    #Index<ChatMessageEntity>([\.tripID])
    @Attribute(.unique) var messageID: String
    var tripID: String
    var sentAt: Date
    var isDeleted: Bool
    var lamport: Int
    var payload: Data

    init(messageID: String, tripID: String, sentAt: Date, isDeleted: Bool, lamport: Int, payload: Data) {
        self.messageID = messageID
        self.tripID = tripID
        self.sentAt = sentAt
        self.isDeleted = isDeleted
        self.lamport = lamport
        self.payload = payload
    }
}

@Model
final class CommentEntity {
    #Index<CommentEntity>([\.tripID])
    @Attribute(.unique) var commentID: String
    var tripID: String
    var suggestionID: String
    var isDeleted: Bool
    var lamport: Int
    var payload: Data

    init(commentID: String, tripID: String, suggestionID: String, isDeleted: Bool, lamport: Int, payload: Data) {
        self.commentID = commentID
        self.tripID = tripID
        self.suggestionID = suggestionID
        self.isDeleted = isDeleted
        self.lamport = lamport
        self.payload = payload
    }
}

@Model
final class TravelerEntity {
    @Attribute(.unique) var travelerID: String
    var isDeleted: Bool
    var lamport: Int
    var payload: Data

    init(travelerID: String, isDeleted: Bool, lamport: Int, payload: Data) {
        self.travelerID = travelerID
        self.isDeleted = isDeleted
        self.lamport = lamport
        self.payload = payload
    }
}

@Model
final class MutationEntity {
    @Attribute(.unique) var mutationID: String
    var lamport: Int
    var payload: Data

    init(mutationID: String, lamport: Int, payload: Data) {
        self.mutationID = mutationID
        self.lamport = lamport
        self.payload = payload
    }
}

/// The full schema, in one place, so the container and any future migration plan have a
/// single source of truth.
enum TravelTribeSchema {
    static let models: [any PersistentModel.Type] = [
        TripEntity.self,
        ExpenseEntity.self,
        SettlementEntity.self,
        MembershipEntity.self,
        ItineraryItemEntity.self,
        SuggestionEntity.self,
        VoteEntity.self,
        CommentEntity.self,
        ChatMessageEntity.self,
        TravelerEntity.self,
        MutationEntity.self,
    ]
}
