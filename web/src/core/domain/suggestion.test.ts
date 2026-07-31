import { describe, expect, it } from 'vitest'
import { deterministicId } from '../test-support/deterministicIds'
import { createdMetadata } from './recordMetadata'
import { voteIdentityKey, type Vote } from './suggestion'
import type { SuggestionID, TravelerID } from './identifiers'

const alice = deterministicId<'Traveler'>(1n) as TravelerID
const bob = deterministicId<'Traveler'>(2n) as TravelerID
const suggestion = deterministicId<'Suggestion'>(500n) as SuggestionID
const now = new Date('2027-06-01T12:00:00Z')

describe('Vote identity', () => {
  it('is one per person per suggestion, regardless of the vote value', () => {
    const up: Vote = {
      id: deterministicId(1n),
      suggestionID: suggestion,
      travelerID: alice,
      value: 'up',
      metadata: createdMetadata(alice, now),
    }
    const changed: Vote = {
      id: deterministicId(2n),
      suggestionID: suggestion,
      travelerID: alice,
      value: 'down',
      metadata: { ...createdMetadata(alice, now), lamport: 2n },
    }
    const other: Vote = {
      id: deterministicId(3n),
      suggestionID: suggestion,
      travelerID: bob,
      value: 'up',
      metadata: createdMetadata(bob, now),
    }

    expect(voteIdentityKey(up)).toBe(voteIdentityKey(changed))
    expect(voteIdentityKey(up)).not.toBe(voteIdentityKey(other))
  })
})
