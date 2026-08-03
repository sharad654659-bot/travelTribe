import { describe, expect, it } from 'vitest'
import { calendarDateRange, calendarDate } from '../foundation/calendarDate'
import { Currencies } from '../foundation/currency'
import { FixedClock } from '../foundation/clock'
import { compareTTID } from '../foundation/ttid'
import { deterministicId } from '../test-support/deterministicIds'
import {
  createdMetadata,
  isDeleted,
  markDeleted,
  mergeLastWriterWins,
  observeRemoteLamport,
  touch,
  type RecordMetadata,
} from './recordMetadata'
import { mergeTrip, type Trip } from './trip'
import type { TravelerID, TripID } from './identifiers'

const clock = new FixedClock(new Date('2027-06-01T12:00:00Z'))
const alice = deterministicId<'Traveler'>(1n) as TravelerID
const bob = deterministicId<'Traveler'>(2n) as TravelerID
const tripId = deterministicId<'Trip'>(10_099n) as TripID

function metadata(author: TravelerID, lamport: bigint, deleted = false): RecordMetadata {
  const base = createdMetadata(author, clock.now())
  return { ...base, lamport, deletedAt: deleted ? clock.now() : undefined }
}

function sampleTrip(name: string, lamport: bigint, author: TravelerID = alice): Trip {
  return {
    id: tripId,
    name,
    dateRange: calendarDateRange(calendarDate(2027, 6, 10)!, calendarDate(2027, 6, 20)!)!,
    homeTimeZoneID: 'Europe/Rome',
    destinations: [],
    baseCurrency: Currencies.eur,
    summary: '',
    isArchived: false,
    isFavorite: false,
    metadata: metadata(author, lamport),
  }
}

describe('RecordMetadata', () => {
  it('advances the logical clock on a local edit', () => {
    const created = createdMetadata(alice, clock.now())
    expect(created.lamport).toBe(1n)

    const touched = touch(created, bob, clock.now())
    expect(touched.lamport).toBe(2n)
    expect(compareTTID(touched.lastModifiedBy, bob)).toBe(0)
  })

  it('treats deletion as a tombstone, not destruction', () => {
    const created = createdMetadata(alice, clock.now())
    expect(isDeleted(created)).toBe(false)

    const deleted = markDeleted(created, alice, clock.now())
    expect(isDeleted(deleted)).toBe(true)
    expect(deleted.lamport).toBe(2n)
  })

  it('keeps the local clock ahead after observing a remote one', () => {
    const created = createdMetadata(alice, clock.now())
    const observed = observeRemoteLamport(created, 50n)
    const touched = touch(observed, alice, clock.now())
    expect(touched.lamport).toBe(51n)
  })
})

describe('mergeLastWriterWins', () => {
  it('lets the higher logical clock win, regardless of wall-clock time', () => {
    // The stale edit deliberately carries a LATER wall-clock timestamp, as it would from
    // a phone whose clock is set wrong — lamport ordering must ignore that.
    const stale = sampleTrip('Stale name', 3n)
    stale.metadata.lastModifiedAt = new Date('2099-01-01T00:00:00Z')
    const fresh = sampleTrip('Fresh name', 5n)

    expect(mergeTrip(stale, fresh).name).toBe('Fresh name')
    expect(mergeTrip(fresh, stale).name).toBe('Fresh name')
  })

  it('is commutative', () => {
    const a = sampleTrip('A', 4n)
    const b = sampleTrip('B', 7n)
    expect(mergeTrip(a, b)).toEqual(mergeTrip(b, a))
  })

  it('is idempotent', () => {
    const a = sampleTrip('A', 4n)
    expect(mergeTrip(a, a)).toEqual(a)
  })

  it('breaks a clock tie deterministically on the editor id', () => {
    const byAlice = sampleTrip('Alice', 5n, alice)
    const byBob = sampleTrip('Bob', 5n, bob)

    const winner = compareTTID(alice, bob) > 0 ? 'Alice' : 'Bob'
    expect(mergeTrip(byAlice, byBob).name).toBe(winner)
    expect(mergeTrip(byBob, byAlice).name).toBe(winner)
  })

  it('does not lose a delete to a concurrent edit at the same clock', () => {
    const deleted = sampleTrip('Gone', 5n)
    deleted.metadata.deletedAt = clock.now()
    const edited = sampleTrip('Edited', 5n)
    edited.metadata.lastModifiedBy = deleted.metadata.lastModifiedBy // force a full tie

    expect(isDeleted(mergeTrip(deleted, edited).metadata)).toBe(true)
    expect(isDeleted(mergeTrip(edited, deleted).metadata)).toBe(true)
  })
})

void mergeLastWriterWins
