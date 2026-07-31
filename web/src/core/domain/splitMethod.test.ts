import { describe, expect, it } from 'vitest'
import { compareTTID } from '../foundation/ttid'
import { deterministicId } from '../test-support/deterministicIds'
import { splitMethodParticipants } from './splitMethod'
import type { TravelerID } from './identifiers'

const alice = deterministicId<'Traveler'>(1n) as TravelerID
const bob = deterministicId<'Traveler'>(2n) as TravelerID
const carol = deterministicId<'Traveler'>(3n) as TravelerID

describe('splitMethodParticipants', () => {
  it('exposes participants in canonical order, de-duplicated', () => {
    const method = { kind: 'equal' as const, participants: [carol, alice, bob, alice] }
    const expected = [alice, bob, carol].sort(compareTTID)
    expect(splitMethodParticipants(method)).toEqual(expected)
  })
})
