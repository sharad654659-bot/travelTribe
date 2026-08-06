import { describe, expect, it } from 'vitest'
import { deterministicId } from '../../core/test-support/deterministicIds'
import { createdMetadata } from '../../core/domain/recordMetadata'
import type { Traveler } from '../../core/domain/trip'
import type { TravelerID } from '../../core/domain/identifiers'
import { freshTestDb } from '../testSupport'
import { TravelerRepository } from './travelerRepository'

const alex = deterministicId<'Traveler'>(1n) as TravelerID
const now = new Date('2027-06-01T12:00:00Z')

function traveler(displayName = 'Alex'): Traveler {
  return {
    id: alex,
    displayName,
    metadata: createdMetadata(alex, now),
  }
}

describe('TravelerRepository', () => {
  it('reads back an upserted traveler', async () => {
    const repo = new TravelerRepository(freshTestDb())
    await repo.upsert(traveler())

    const loaded = await repo.traveler(alex)
    expect(loaded?.id).toEqual(alex)
    expect(loaded?.displayName).toBe('Alex')
  })

  it('does not clobber a newer record with a stale upsert', async () => {
    const repo = new TravelerRepository(freshTestDb())
    const newer = traveler('Newer')
    newer.metadata.lamport = 5n
    await repo.upsert(newer)

    const stale = traveler('Older')
    stale.metadata.lamport = 2n
    await repo.upsert(stale)

    expect((await repo.traveler(alex))?.displayName).toBe('Newer')
  })

  it('hides a soft-deleted traveler', async () => {
    const repo = new TravelerRepository(freshTestDb())
    const t = traveler()
    await repo.upsert(t)
    await repo.upsert({ ...t, metadata: { ...t.metadata, lamport: t.metadata.lamport + 1n, deletedAt: now } })

    expect(await repo.traveler(alex)).toBeUndefined()
  })
})
