import type { CalendarDate } from '../foundation/calendarDate'
import type { LexoRank } from '../foundation/lexoRank'
import { ttidKey } from '../foundation/ttid'
import type { ItineraryKind, ItineraryItem } from '../domain/itineraryItem'
import { createdMetadata, touch } from '../domain/recordMetadata'
import { isDecided, type Suggestion, type Vote, type VoteTally } from '../domain/suggestion'
import type { ItineraryItemID, SuggestionID, TravelerID } from '../domain/identifiers'

/**
 * Tallies a set of votes for one suggestion. Votes are de-duplicated to one-per-person
 * first, keeping only each voter's latest (highest logical clock) opinion — without
 * that, a voter who changed their mind offline would be counted twice after merge.
 */
export function tally(suggestionID: SuggestionID, votes: readonly Vote[]): VoteTally {
  const relevant = votes.filter(
    (v) => ttidKey(v.suggestionID) === ttidKey(suggestionID) && v.metadata.deletedAt === undefined
  )

  const latestByVoter = new Map<string, Vote>()
  for (const vote of relevant) {
    const key = ttidKey(vote.travelerID)
    const existing = latestByVoter.get(key)
    if (existing !== undefined && existing.metadata.lamport >= vote.metadata.lamport) continue
    latestByVoter.set(key, vote)
  }

  let up = 0
  let down = 0
  let abstain = 0
  for (const vote of latestByVoter.values()) {
    if (vote.value === 'up') up += 1
    else if (vote.value === 'down') down += 1
    else abstain += 1
  }
  return { suggestionID, upvotes: up, downvotes: down, abstentions: abstain }
}

/**
 * Ranks open suggestions by score, so the group sees the most-wanted first. Ties break
 * on suggestion id for cross-device reproducibility.
 */
export function ranked(
  suggestions: readonly Suggestion[],
  votes: readonly Vote[]
): { suggestion: Suggestion; tally: VoteTally }[] {
  return suggestions
    .filter((s) => s.metadata.deletedAt === undefined)
    .map((s) => ({ suggestion: s, tally: tally(s.id, votes) }))
    .sort((lhs, rhs) => {
      const scoreDiff = (rhs.tally.upvotes - rhs.tally.downvotes) - (lhs.tally.upvotes - lhs.tally.downvotes)
      if (scoreDiff !== 0) return scoreDiff
      return ttidKey(lhs.suggestion.id) < ttidKey(rhs.suggestion.id) ? -1 : 1
    })
}

export class PromotionError extends Error {
  readonly kind: 'alreadyDecided'
  constructor() {
    super('Promotion error: alreadyDecided')
    this.name = 'PromotionError'
    this.kind = 'alreadyDecided'
  }
}

/**
 * Turns an accepted suggestion into an itinerary item. Carries across everything the
 * suggestion already knew (title, place, cost, estimated duration) and stamps the new
 * item with `originSuggestionID`. The item's start is whatever the caller (accepting
 * user) has chosen; this function just builds the item and marks the suggestion decided.
 */
export function promote(
  suggestion: Suggestion,
  kind: ItineraryKind,
  day: CalendarDate,
  start: Date,
  timeZoneID: string,
  orderKey: LexoRank,
  itemID: ItineraryItemID,
  author: TravelerID,
  now: Date
): { item: ItineraryItem; updatedSuggestion: Suggestion } {
  if (isDecided(suggestion)) throw new PromotionError()

  const end = suggestion.estimatedDuration !== undefined
    ? new Date(start.getTime() + suggestion.estimatedDuration * 1000)
    : undefined

  const item: ItineraryItem = {
    id: itemID,
    tripID: suggestion.tripID,
    kind,
    title: suggestion.title,
    startsAt: start,
    endsAt: end,
    timeZoneID,
    day,
    place: suggestion.place,
    cost: suggestion.estimatedCost,
    notes: suggestion.details,
    participants: [],
    orderKey,
    originSuggestionID: suggestion.id,
    metadata: createdMetadata(author, now),
  }

  const updated: Suggestion = {
    ...suggestion,
    status: { kind: 'accepted', itemID },
    metadata: touch(suggestion.metadata, author, now),
  }

  return { item, updatedSuggestion: updated }
}
