import type { CalendarDate } from '../foundation/calendarDate'
import type { Money } from '../foundation/money'
import { ttidToString } from '../foundation/ttid'
import { mergeLastWriterWins, type RecordMetadata, type SyncableRecord } from './recordMetadata'
import type {
  CommentID, ItineraryItemID, MediaRef, PlaceRef, SuggestionID, TravelerID, TripID, VoteID,
} from './identifiers'

export type SuggestionKind =
  | 'destination' | 'restaurant' | 'attraction' | 'shopping' | 'scenicRoute' | 'coffeeStop' | 'hiddenGem'

export function suggestionKindEmoji(kind: SuggestionKind): string {
  switch (kind) {
    case 'destination': return '📍'
    case 'restaurant': return '🍽️'
    case 'attraction': return '🎡'
    case 'shopping': return '🛍️'
    case 'scenicRoute': return '🛤️'
    case 'coffeeStop': return '☕'
    case 'hiddenGem': return '💎'
  }
}

export function suggestionKindLabel(kind: SuggestionKind): string {
  switch (kind) {
    case 'destination': return 'Destination'
    case 'restaurant': return 'Restaurant'
    case 'attraction': return 'Attraction'
    case 'shopping': return 'Shopping'
    case 'scenicRoute': return 'Scenic route'
    case 'coffeeStop': return 'Coffee stop'
    case 'hiddenGem': return 'Hidden gem'
  }
}

export const SUGGESTION_KINDS: SuggestionKind[] = [
  'destination', 'restaurant', 'attraction', 'shopping', 'scenicRoute', 'coffeeStop', 'hiddenGem',
]

export type SuggestionStatus =
  | { kind: 'open' }
  /** Carries the itinerary item it became, so the UI can jump straight to it. */
  | { kind: 'accepted'; itemID: ItineraryItemID }
  | { kind: 'rejected' }
  | { kind: 'savedForLater' }

/** Something a traveller proposes to the group. */
export interface Suggestion extends SyncableRecord {
  readonly id: SuggestionID
  readonly tripID: TripID
  readonly authorID: TravelerID
  kind: SuggestionKind
  title: string
  details: string
  photos: MediaRef[]
  estimatedCost?: Money
  /** Seconds. */
  estimatedDuration?: number
  place?: PlaceRef
  proposedDay?: CalendarDate
  status: SuggestionStatus
  metadata: RecordMetadata
}

export function isDecided(suggestion: Suggestion): boolean {
  return suggestion.status.kind === 'accepted' || suggestion.status.kind === 'rejected'
}

export function mergeSuggestion(lhs: Suggestion, rhs: Suggestion): Suggestion {
  return mergeLastWriterWins(lhs, rhs)
}

export type VoteValue = 'up' | 'down' | 'neutral'

/**
 * One person's vote on one suggestion. Modelled as its own record keyed by
 * (suggestion, traveller) rather than a counter on the suggestion — two people voting
 * offline both increment a shared counter and one increment is lost; as separate records
 * keyed by voter, both survive the merge with no coordination.
 */
export interface Vote extends SyncableRecord {
  readonly id: VoteID
  readonly suggestionID: SuggestionID
  readonly travelerID: TravelerID
  value: VoteValue
  metadata: RecordMetadata
}

/** De-duplication key: one vote per person per suggestion, whichever device it was cast on. */
export function voteIdentityKey(vote: Vote): string {
  return `${ttidToString(vote.suggestionID)}|${ttidToString(vote.travelerID)}`
}

export function mergeVote(lhs: Vote, rhs: Vote): Vote {
  return mergeLastWriterWins(lhs, rhs)
}

/**
 * A comment on a suggestion. Append-only — nothing about a comment is ever overwritten
 * by a merge, since losing someone's words to a sync conflict is worse than showing two
 * comments in a slightly surprising order.
 */
export interface Comment extends SyncableRecord {
  readonly id: CommentID
  readonly suggestionID: SuggestionID
  readonly authorID: TravelerID
  body: string
  metadata: RecordMetadata
}

export function mergeComment(lhs: Comment, rhs: Comment): Comment {
  return mergeLastWriterWins(lhs, rhs)
}

/** The outcome of counting votes on a suggestion. */
export interface VoteTally {
  readonly suggestionID: SuggestionID
  readonly upvotes: number
  readonly downvotes: number
  readonly abstentions: number
}

export function voteTallyScore(tally: VoteTally): number {
  return tally.upvotes - tally.downvotes
}

export function voteTallyTotalCast(tally: VoteTally): number {
  return tally.upvotes + tally.downvotes + tally.abstentions
}
