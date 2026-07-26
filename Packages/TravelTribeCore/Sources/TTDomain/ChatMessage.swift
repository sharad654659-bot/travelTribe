import Foundation
import TTFoundation

/// A message in a trip's group chat.
///
/// Text-only for now; the product vision's photos/voice/polls are future kinds that slot
/// in beside `body` without changing the record's shape. Messages are append-only and
/// ordered by `(sentAt, id)`, so a sync merge never loses or reorders someone's words.
public struct ChatMessage: SyncableRecord {
    public let id: ChatMessageID
    public let tripID: TripID
    public let authorID: TravelerID
    public var body: String
    public var sentAt: Date
    public var metadata: RecordMetadata

    public init(
        id: ChatMessageID,
        tripID: TripID,
        authorID: TravelerID,
        body: String,
        sentAt: Date,
        metadata: RecordMetadata
    ) {
        self.id = id
        self.tripID = tripID
        self.authorID = authorID
        self.body = body
        self.sentAt = sentAt
        self.metadata = metadata
    }

    public static func merge(_ lhs: ChatMessage, _ rhs: ChatMessage) -> ChatMessage {
        // A message body is never edited in milestone 1, so last-writer-wins on the clock
        // is safe; it also lets a delete (tombstone) win.
        mergeLastWriterWins(lhs, rhs)
    }
}
