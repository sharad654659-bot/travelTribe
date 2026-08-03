import { describe, expect, it } from 'vitest'
import { calendarDate, calendarDateRange } from '../foundation/calendarDate'
import { Currencies } from '../foundation/currency'
import { deterministicId } from '../test-support/deterministicIds'
import { countryFlagEmoji, countryCode } from './identifiers'
import { createdMetadata } from './recordMetadata'
import {
  compareTripRole,
  daysUntilDeparture,
  isUnderway,
  type Trip,
  type TripRole,
} from './trip'
import type { TravelerID, TripID } from './identifiers'

const alice = deterministicId<'Traveler'>(1n) as TravelerID
const tripId = deterministicId<'Trip'>(10_099n) as TripID

function sampleTrip(): Trip {
  return {
    id: tripId,
    name: 'Rome',
    dateRange: calendarDateRange(calendarDate(2027, 6, 10)!, calendarDate(2027, 6, 20)!)!,
    homeTimeZoneID: 'Europe/Rome',
    destinations: [],
    baseCurrency: Currencies.eur,
    summary: '',
    isArchived: false,
    isFavorite: false,
    metadata: createdMetadata(alice, new Date('2027-06-01T12:00:00Z')),
  }
}

describe('Country codes', () => {
  it('derive their flag from the stored code', () => {
    const italy = countryCode('it')!
    expect(italy).toBe('IT')
    expect(countryFlagEmoji(italy)).toBe('🇮🇹')

    const japan = countryCode('JP')!
    expect(countryFlagEmoji(japan)).toBe('🇯🇵')
  })
})

describe('TripRole ordering', () => {
  it('orders by privilege', () => {
    expect(compareTripRole('guest', 'traveler')).toBeLessThan(0)
    expect(compareTripRole('traveler', 'organizer')).toBeLessThan(0)
    expect(compareTripRole('organizer', 'owner')).toBeLessThan(0)

    const roles: TripRole[] = ['owner', 'guest', 'organizer', 'traveler']
    expect([...roles].sort(compareTripRole)).toEqual(['guest', 'traveler', 'organizer', 'owner'])
  })
})

describe('Trip — countdown and status', () => {
  it("computes the countdown in the trip's own time zone", () => {
    const trip = sampleTrip()
    // Trip starts 2027-06-10 (Europe/Rome). From 2027-06-01 that is 9 days out.
    const now = new Date('2027-06-01T12:00:00Z')
    expect(daysUntilDeparture(trip, now)).toBe(9)
  })

  it('knows when it is underway', () => {
    const trip = sampleTrip()
    expect(isUnderway(trip, new Date('2027-06-01T12:00:00Z'))).toBe(false)
    expect(isUnderway(trip, new Date('2027-06-15T12:00:00Z'))).toBe(true)
    expect(isUnderway(trip, new Date('2027-07-01T12:00:00Z'))).toBe(false)
  })
})
