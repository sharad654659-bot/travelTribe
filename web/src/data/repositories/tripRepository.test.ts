import { describe, expect, it } from 'vitest'
import { calendarDate, calendarDateRange } from '../../core/foundation/calendarDate'
import { Currencies } from '../../core/foundation/currency'
import { deterministicId } from '../../core/test-support/deterministicIds'
import { createdMetadata } from '../../core/domain/recordMetadata'
import type { Trip } from '../../core/domain/trip'
import type { TravelerID, TripID } from '../../core/domain/identifiers'
import { freshTestDb } from '../testSupport'
import { TripRepository } from './tripRepository'

const author = deterministicId<'Traveler'>(1n) as TravelerID
const now = new Date('2027-06-01T12:00:00Z')

function sampleTrip(overrides: Partial<Trip> = {}): Trip {
  return {
    id: deterministicId<'Trip'>(1n) as TripID,
    name: 'Italy Adventure',
    dateRange: calendarDateRange(calendarDate(2027, 6, 10)!, calendarDate(2027, 6, 20)!)!,
    homeTimeZoneID: 'Europe/Rome',
    destinations: [],
    baseCurrency: Currencies.eur,
    summary: '',
    isArchived: false,
    isFavorite: false,
    metadata: createdMetadata(author, now),
    ...overrides,
  }
}

describe('TripRepository', () => {
  it('round-trips a trip through storage intact', async () => {
    const repo = new TripRepository(freshTestDb())
    const trip = sampleTrip()
    await repo.upsert(trip)

    const fetched = await repo.trip(trip.id)
    expect(fetched).toEqual(trip)
  })

  it('excludes archived trips unless explicitly requested', async () => {
    const repo = new TripRepository(freshTestDb())
    await repo.upsert(sampleTrip())
    await repo.upsert(sampleTrip({ id: deterministicId<'Trip'>(2n) as TripID, name: 'Old trip', isArchived: true }))

    const active = await repo.trips()
    expect(active.map((t) => t.name)).toEqual(['Italy Adventure'])

    const all = await repo.trips({ includeArchived: true })
    expect(all.length).toBe(2)
  })

  it('does not let a stale upsert clobber a newer record', async () => {
    const repo = new TripRepository(freshTestDb())
    const fresh = sampleTrip({ name: 'Fresh', metadata: { ...createdMetadata(author, now), lamport: 5n } })
    await repo.upsert(fresh)

    const stale = sampleTrip({ name: 'Stale', metadata: { ...createdMetadata(author, now), lamport: 3n } })
    await repo.upsert(stale)

    const fetched = await repo.trip(fresh.id)
    expect(fetched?.name).toBe('Fresh')
  })

  it('soft-deletes rather than removing the row', async () => {
    const repo = new TripRepository(freshTestDb())
    const trip = sampleTrip()
    await repo.upsert(trip)
    await repo.softDelete(trip.id, author, now)

    // Soft-deleted trips are excluded from trips() but the record itself still exists.
    expect((await repo.trips()).length).toBe(0)
    expect((await repo.trip(trip.id))?.metadata.deletedAt).toBeDefined()
  })
})
