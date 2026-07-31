import { describe, expect, it } from 'vitest'
import { calendarDate } from '../../core/foundation/calendarDate'
import { Currencies } from '../../core/foundation/currency'
import { initialRanks } from '../../core/foundation/lexoRank'
import { deterministicId } from '../../core/test-support/deterministicIds'
import { createdMetadata } from '../../core/domain/recordMetadata'
import type { ItineraryItem } from '../../core/domain/itineraryItem'
import type { ItineraryItemID, TravelerID, TripID } from '../../core/domain/identifiers'
import { freshTestDb } from '../testSupport'
import { ItineraryRepository } from './itineraryRepository'

const trip = deterministicId<'Trip'>(1n) as TripID
const author = deterministicId<'Traveler'>(1n) as TravelerID
const now = new Date('2027-06-01T12:00:00Z')

function makeItem(id: bigint, title: string): ItineraryItem {
  return {
    id: deterministicId<'ItineraryItem'>(id) as ItineraryItemID,
    tripID: trip,
    kind: { kind: 'activity' },
    title,
    startsAt: new Date('2027-06-10T09:00:00Z'),
    timeZoneID: 'Europe/Rome',
    day: calendarDate(2027, 6, 10)!,
    notes: '',
    participants: [],
    orderKey: initialRanks(1)[0],
    metadata: createdMetadata(author, now),
  }
}

describe('ItineraryRepository', () => {
  it('round-trips an item, including its LexoRank order key and cost', async () => {
    const repo = new ItineraryRepository(freshTestDb())
    const item: ItineraryItem = { ...makeItem(1n, 'Colosseum'), cost: { minorUnits: 2500n, currency: Currencies.eur } }
    await repo.upsert(item)

    const [fetched] = await repo.items(trip)
    expect(fetched).toEqual(item)
  })

  it('accepts a batch upsert', async () => {
    const repo = new ItineraryRepository(freshTestDb())
    await repo.upsert([makeItem(1n, 'A'), makeItem(2n, 'B')])
    expect((await repo.items(trip)).length).toBe(2)
  })

  it('soft-deletes an item', async () => {
    const repo = new ItineraryRepository(freshTestDb())
    const item = makeItem(1n, 'Gone')
    await repo.upsert(item)
    await repo.softDelete(item.id, author, now)

    const [fetched] = await repo.items(trip)
    expect(fetched.metadata.deletedAt).toBeDefined()
  })
})
