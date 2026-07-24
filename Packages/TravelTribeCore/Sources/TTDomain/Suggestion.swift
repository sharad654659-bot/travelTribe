import Foundation
import TTFoundation

public enum SuggestionKind: String, Sendable, Codable, CaseIterable {
    case destination, restaurant, attraction, shopping, scenicRoute, coffeeStop, hiddenGem

    public var emoji: String {
        switch self {
        case .destination: "📍"
        case .restaurant: "🍽️"
        case .attraction: "🎡"
        case .shopping: "🛍️"
        case .scenicRoute: "🛤️"
        case .coffeeStop: "☕"
        case .hiddenGem: "💎"
        }
    }

    public var label: String {
        switch self {
        case .destination: "Destination"
        case .restaurant: "Restaurant"
        case .attraction: "Attraction"
        case .shopping: "Shopping"
        case .scenicRoute: "Scenic route"
        case .coffeeStop: "Coffee stop"
        case .hiddenGem: "Hidden gem"
        }
    }
}

public enum SuggestionStatus: Hashable, Sendable, Codable {
    case open
    /// Carries the itinerary item it became, so the UI can jump straight to it.
    case accepted(ItineraryItemID)
    case rejected
    case savedForLater
}

/// Something a traveller proposes to the group.
public struct Suggestion: SyncableRecord {
    public let id: SuggestionID
    public let tripID: TripID
    public let authorID: TravelerID
    public var kind: SuggestionKind
    public var title: String
    public var details: String
    public var photos: [MediaRef]
    public var estimatedCost: Money?
    public var estimatedDuration: TimeInterval?
    public var place: PlaceRef?
    public var proposedDay: CalendarDate?
    public var status: SuggestionStatus
    public var metadata: RecordMetadata

    public init(
        id: SuggestionID,
        tripID: TripID,
        authorID: TravelerID,
        kind: SuggestionKind,
        title: String,
        details: String = "",
        photos: [MediaRef] = [],
        estimatedCost: Money? = nil,
        estimatedDuration: TimeInterval? = nil,
        place: PlaceRef? = nil,
        proposedDay: CalendarDate? = nil,
        status: SuggestionStatus = .open,
        metadata: RecordMetadata
    ) {
        self.id = id
        self.tripID = tripID
        self.authorID = authorID
        self.kind = kind
        self.title = title
        self.details = details
        self.photos = photos
        self.estimatedCost = estimatedCost
        self.estimatedDuration = estimatedDuration
        self.place = place
        self.proposedDay = proposedDay
        self.status = status
        self.metadata = metadata
    }

    public var isDecided: Bool {
        switch status {
        case .open, .savedForLater: false
        case .accepted, .rejected: true
        }
    }

    public static func merge(_ lhs: Suggestion, _ rhs: Suggestion) -> Suggestion {
        mergeLastWriterWins(lhs, rhs)
    }
}

public enum VoteValue: String, Sendable, Codable, CaseIterable {
    case up, down, neutral
}

/// One person's vote on one suggestion.
///
/// Modelled as its own record keyed by `(suggestion, traveller)` rather than as a counter
/// on the suggestion. Two people voting offline on the same suggestion then both increment
/// a shared counter and one increment is lost; as separate records keyed by voter, both
/// survive the merge with no coordination. Changing your mind updates your own record.
public struct Vote: SyncableRecord {
    public let id: VoteID
    public let suggestionID: SuggestionID
    public let travelerID: TravelerID
    public var value: VoteValue
    public var metadata: RecordMetadata

    public init(
        id: VoteID,
        suggestionID: SuggestionID,
        travelerID: TravelerID,
        value: VoteValue,
        metadata: RecordMetadata
    ) {
        self.id = id
        self.suggestionID = suggestionID
        self.travelerID = travelerID
        self.value = value
        self.metadata = metadata
    }

    /// De-duplication key: one vote per person per suggestion, whichever device it was
    /// cast on.
    public var identityKey: String { "\(suggestionID.uuidString)|\(travelerID.uuidString)" }

    public static func merge(_ lhs: Vote, _ rhs: Vote) -> Vote {
        mergeLastWriterWins(lhs, rhs)
    }
}

/// A comment on a suggestion.
///
/// Comments are append-only and ordered by `(lamport, author)`. Nothing about a comment
/// is ever overwritten by a merge — losing someone's words to a sync conflict is far
/// worse than showing two comments in a slightly surprising order.
public struct Comment: SyncableRecord {
    public let id: CommentID
    public let suggestionID: SuggestionID
    public let authorID: TravelerID
    public var body: String
    public var metadata: RecordMetadata

    public init(
        id: CommentID,
        suggestionID: SuggestionID,
        authorID: TravelerID,
        body: String,
        metadata: RecordMetadata
    ) {
        self.id = id
        self.suggestionID = suggestionID
        self.authorID = authorID
        self.body = body
        self.metadata = metadata
    }

    public static func merge(_ lhs: Comment, _ rhs: Comment) -> Comment {
        mergeLastWriterWins(lhs, rhs)
    }
}

/// The outcome of counting votes on a suggestion.
public struct VoteTally: Hashable, Sendable {
    public let suggestionID: SuggestionID
    public let upvotes: Int
    public let downvotes: Int
    public let abstentions: Int

    public init(suggestionID: SuggestionID, upvotes: Int, downvotes: Int, abstentions: Int) {
        self.suggestionID = suggestionID
        self.upvotes = upvotes
        self.downvotes = downvotes
        self.abstentions = abstentions
    }

    public var score: Int { upvotes - downvotes }
    public var totalCast: Int { upvotes + downvotes + abstentions }
}
