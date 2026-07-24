import Foundation
import TTDomain
import TTFoundation

/// Counts votes and promotes accepted suggestions into itinerary items.
public enum SuggestionEngine {

    /// Tallies a set of votes for one suggestion.
    ///
    /// Votes are de-duplicated to one-per-person first, keeping only each voter's latest
    /// (highest logical clock) opinion. Without that, a voter who changed their mind
    /// offline would be counted twice after the two records merge.
    public static func tally(
        suggestionID: SuggestionID,
        votes: [Vote]
    ) -> VoteTally {
        let relevant = votes.filter { $0.suggestionID == suggestionID && !$0.metadata.isDeleted }

        var latestByVoter: [TravelerID: Vote] = [:]
        for vote in relevant {
            if let existing = latestByVoter[vote.travelerID],
               existing.metadata.lamport >= vote.metadata.lamport {
                continue
            }
            latestByVoter[vote.travelerID] = vote
        }

        var up = 0, down = 0, abstain = 0
        for vote in latestByVoter.values {
            switch vote.value {
            case .up: up += 1
            case .down: down += 1
            case .neutral: abstain += 1
            }
        }
        return VoteTally(suggestionID: suggestionID, upvotes: up, downvotes: down, abstentions: abstain)
    }

    /// Ranks open suggestions by score, so the group sees the most-wanted first.
    ///
    /// Ties break on suggestion id — again for cross-device reproducibility, so everyone
    /// sees the same order.
    public static func ranked(
        suggestions: [Suggestion],
        votes: [Vote]
    ) -> [(suggestion: Suggestion, tally: VoteTally)] {
        suggestions
            .filter { !$0.metadata.isDeleted }
            .map { ($0, tally(suggestionID: $0.id, votes: votes)) }
            .sorted { lhs, rhs in
                if lhs.1.score != rhs.1.score { return lhs.1.score > rhs.1.score }
                return lhs.0.id < rhs.0.id
            }
    }

    public enum PromotionError: Error, Sendable, Equatable {
        case alreadyDecided
    }

    /// Turns an accepted suggestion into an itinerary item.
    ///
    /// Carries across everything the suggestion already knew (title, place, cost,
    /// estimated duration) and stamps the new item with `originSuggestionID`, so the UI
    /// can credit whoever proposed it. The item's start defaults to the suggestion's
    /// proposed day or the trip start; the caller may refine the time afterwards.
    public static func promote(
        _ suggestion: Suggestion,
        toKind kind: ItineraryKind,
        on day: CalendarDate,
        startingAt start: Date,
        timeZoneID: String,
        orderKey: LexoRank,
        itemID: ItineraryItemID,
        author: TravelerID,
        now: Date
    ) throws(PromotionError) -> (item: ItineraryItem, updatedSuggestion: Suggestion) {
        guard !suggestion.isDecided else { throw .alreadyDecided }

        let end = suggestion.estimatedDuration.map { start.addingTimeInterval($0) }

        let item = ItineraryItem(
            id: itemID,
            tripID: suggestion.tripID,
            kind: kind,
            title: suggestion.title,
            startsAt: start,
            endsAt: end,
            timeZoneID: timeZoneID,
            day: day,
            place: suggestion.place,
            cost: suggestion.estimatedCost,
            notes: suggestion.details,
            orderKey: orderKey,
            originSuggestionID: suggestion.id,
            metadata: RecordMetadata.created(by: author, at: now)
        )

        var updated = suggestion
        updated.status = .accepted(itemID)
        updated.metadata.touch(by: author, at: now)

        return (item, updated)
    }
}
