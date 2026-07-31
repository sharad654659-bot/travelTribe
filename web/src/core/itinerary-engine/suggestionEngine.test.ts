import { describe, expect, it } from 'vitest'
import { initialRanks } from '../foundation/lexoRank'
import { compareTTID } from '../foundation/ttid'
import { author, date, day, itemID, trip } from '../test-support/itineraryFixtures'
import { deterministicId } from '../test-support/deterministicIds'
import { createdMetadata } from '../domain/recordMetadata'
import type { Suggestion, SuggestionStatus, Vote, VoteValue } from '../domain/suggestion'
import type { SuggestionID, TravelerID } from '../domain/identifiers'
import { promote, PromotionError, ranked, tally } from './suggestionEngine'

function suggestion(options: { id?: SuggestionID; status?: SuggestionStatus } = {}): Suggestion {
  return {
    id: options.id ?? (deterministicId(700n) as SuggestionID),
    tripID: trip,
    authorID: author,
    kind: 'restaurant',
    title: 'Trattoria',
    details: '',
    photos: [],
    estimatedDuration: 5400, // 90 minutes
    proposedDay: day(11),
    status: options.status ?? { kind: 'open' },
    metadata: createdMetadata(author, date('2027-06-01T00:00:00Z')),
  }
}

function voter(seed: bigint): TravelerID {
  return deterministicId<'Traveler'>(seed) as TravelerID
}

function vote(suggestionId: SuggestionID, travelerId: TravelerID, value: VoteValue, lamport = 1n): Vote {
  const base = createdMetadata(travelerId, date('2027-06-01T00:00:00Z'))
  return {
    id: deterministicId(travelerId.low + lamport),
    suggestionID: suggestionId,
    travelerID: travelerId,
    value,
    metadata: { ...base, lamport },
  }
}

describe('SuggestionEngine.tally', () => {
  it('tallies votes by value', () => {
    const s = suggestion()
    const votes = [
      vote(s.id, voter(1n), 'up'), vote(s.id, voter(2n), 'up'),
      vote(s.id, voter(3n), 'down'), vote(s.id, voter(4n), 'neutral'),
    ]
    const t = tally(s.id, votes)
    expect(t.upvotes).toBe(2)
    expect(t.downvotes).toBe(1)
    expect(t.abstentions).toBe(1)
    expect(t.upvotes - t.downvotes).toBe(1) // score
  })

  it('counts a voter who changed their mind once, at their latest opinion', () => {
    const s = suggestion()
    const alice = voter(1n)
    // Alice voted up, then changed to down (higher lamport).
    const votes = [vote(s.id, alice, 'up', 1n), vote(s.id, alice, 'down', 2n)]
    const t = tally(s.id, votes)
    expect(t.upvotes).toBe(0)
    expect(t.downvotes).toBe(1)
  })
})

describe('SuggestionEngine.ranked', () => {
  it('orders by score then id', () => {
    const popular = suggestion({ id: deterministicId(10n) as SuggestionID })
    const unpopular = suggestion({ id: deterministicId(20n) as SuggestionID })
    const votes = [
      vote(popular.id, voter(1n), 'up'), vote(popular.id, voter(2n), 'up'),
      vote(unpopular.id, voter(1n), 'down'),
    ]
    const result = ranked([unpopular, popular], votes)
    expect(compareTTID(result[0].suggestion.id, popular.id)).toBe(0)
  })
})

describe('SuggestionEngine.promote', () => {
  it('produces a linked itinerary item when accepted', () => {
    const s = suggestion()
    const newItemID = itemID()
    const { item, updatedSuggestion } = promote(
      s, { kind: 'restaurant' }, day(11), date('2027-06-11T19:00:00Z'), 'Europe/Rome',
      initialRanks(1)[0], newItemID, author, date('2027-06-05T00:00:00Z')
    )

    expect(item.title).toBe('Trattoria')
    expect(compareTTID(item.originSuggestionID!, s.id)).toBe(0)
    // Duration carried across: 90 minutes after the start.
    expect(item.endsAt).toEqual(date('2027-06-11T20:30:00Z'))
    expect(updatedSuggestion.status).toEqual({ kind: 'accepted', itemID: newItemID })
    expect(updatedSuggestion.status.kind === 'accepted' || updatedSuggestion.status.kind === 'rejected').toBe(true)
  })

  it('cannot promote an already-decided suggestion', () => {
    const decided = suggestion({ status: { kind: 'rejected' } })
    expect(() =>
      promote(
        decided, { kind: 'restaurant' }, day(11), date('2027-06-11T19:00:00Z'), 'Europe/Rome',
        initialRanks(1)[0], itemID(), author, date('2027-06-05T00:00:00Z')
      )
    ).toThrowError(expect.objectContaining({ kind: 'alreadyDecided' } satisfies Partial<PromotionError>))
  })
})
