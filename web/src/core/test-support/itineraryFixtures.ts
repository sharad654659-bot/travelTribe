import { calendarDate, calendarDateRange } from '../foundation/calendarDate'
import { initialRanks, type LexoRank } from '../foundation/lexoRank'
import { CryptoRandomSource, generateTTID } from '../foundation/ttid'
import { createdMetadata } from '../domain/recordMetadata'
import type { ItineraryItem, ItineraryKind } from '../domain/itineraryItem'
import { deterministicId } from './deterministicIds'
import type { ItineraryItemID, TravelerID, TripID } from '../domain/identifiers'

export const trip = deterministicId<'Trip'>(1n) as TripID
export const author = deterministicId<'Traveler'>(2n) as TravelerID

export function itemID(): ItineraryItemID {
  return generateTTID<'ItineraryItem'>(1_800_000_000_000n, new CryptoRandomSource())
}

export function day(d: number) {
  return calendarDate(2027, 6, d)!
}

export function date(iso: string): Date {
  return new Date(iso)
}

export const range = calendarDateRange(day(10), day(14))!

export function item(options: {
  title: string
  kind?: ItineraryKind
  day: ReturnType<typeof day>
  start: Date
  end?: Date
  tz?: string
  order: LexoRank
  id?: ItineraryItemID
  deleted?: boolean
}): ItineraryItem {
  const base = createdMetadata(author, date('2027-06-01T00:00:00Z'))
  const metadata = options.deleted
    ? { ...base, lamport: base.lamport + 1n, deletedAt: date('2027-06-02T00:00:00Z') }
    : base
  return {
    id: options.id ?? itemID(),
    tripID: trip,
    kind: options.kind ?? { kind: 'activity' },
    title: options.title,
    startsAt: options.start,
    endsAt: options.end,
    timeZoneID: options.tz ?? 'Europe/Rome',
    day: options.day,
    notes: '',
    participants: [],
    orderKey: options.order,
    metadata,
  }
}

export { initialRanks }
