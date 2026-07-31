import { describe, expect, it } from 'vitest'
import { deterministicId } from '../../core/test-support/deterministicIds'
import { createdMetadata } from '../../core/domain/recordMetadata'
import type { Membership } from '../../core/domain/trip'
import type { MembershipID, TravelerID, TripID } from '../../core/domain/identifiers'
import { freshTestDb } from '../testSupport'
import { MembershipRepository } from './membershipRepository'

const tripA = deterministicId<'Trip'>(1n) as TripID
const tripB = deterministicId<'Trip'>(2n) as TripID
const alice = deterministicId<'Traveler'>(10n) as TravelerID
const bob = deterministicId<'Traveler'>(20n) as TravelerID
const now = new Date('2027-06-01T12:00:00Z')

function member(id: bigint, tripID: TripID, travelerID: TravelerID, role: Membership['role'] = 'traveler'): Membership {
  return {
    id: deterministicId<'Membership'>(id) as MembershipID,
    tripID,
    travelerID,
    role,
    profile: {},
    joinedAt: now,
    metadata: createdMetadata(travelerID, now),
  }
}

describe('MembershipRepository', () => {
  it('scopes members to their trip', async () => {
    const repo = new MembershipRepository(freshTestDb())
    await repo.upsert(member(1n, tripA, alice))
    await repo.upsert(member(2n, tripB, bob))

    const membersOfA = await repo.members(tripA)
    expect(membersOfA.length).toBe(1)
    expect(membersOfA[0].travelerID).toEqual(alice)
  })

  it('finds a single membership by trip and traveler', async () => {
    const repo = new MembershipRepository(freshTestDb())
    await repo.upsert(member(1n, tripA, alice, 'owner'))
    const found = await repo.membership(tripA, alice)
    expect(found?.role).toBe('owner')
  })

  it('soft-deletes a membership', async () => {
    const repo = new MembershipRepository(freshTestDb())
    const m = member(1n, tripA, alice)
    await repo.upsert(m)
    await repo.softDelete(m.id, alice, now)

    expect(await repo.members(tripA)).toEqual([])
  })
})
