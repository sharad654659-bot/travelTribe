import { useLiveQuery } from 'dexie-react-hooks'
import { useMemo } from 'react'
import { daysUntilDeparture, isUnderway, type Trip } from '../core/domain/trip'
import type { CalendarDateRange } from '../core/foundation/calendarDate'
import type { Currency } from '../core/foundation/currency'
import { TripRepository, type TripQuery } from '../data/repositories/tripRepository'
import type { TripID } from '../core/domain/identifiers'

/** A trip summarised for the home list. */
export interface TripSummary {
  id: TripID
  name: string
  dateRange: CalendarDateRange
  homeTimeZoneID: string
  destinationSummary: string
  daysUntilDeparture?: number
  isUnderway: boolean
  baseCurrency: Currency
}

function destinationSummary(trip: Trip): string {
  const names = trip.destinations.map((d) => d.name)
  if (names.length === 0) return 'No destinations yet'
  if (names.length <= 3) return names.join(' · ')
  return names.slice(0, 2).join(' · ') + ` +${names.length - 2} more`
}

function toSummary(trip: Trip, now: Date): TripSummary {
  return {
    id: trip.id,
    name: trip.name,
    dateRange: trip.dateRange,
    homeTimeZoneID: trip.homeTimeZoneID,
    destinationSummary: destinationSummary(trip),
    daysUntilDeparture: daysUntilDeparture(trip, now),
    isUnderway: isUnderway(trip, now),
    baseCurrency: trip.baseCurrency,
  }
}

const tripRepository = new TripRepository()

/** Drives the home screen list of trips. `useLiveQuery` re-runs `trips()` whenever the
 * `trips` table changes — the direct browser analogue of the Swift model's
 * `repo.observeTrips(...)` subscription loop. */
export function useTripListModel(query: TripQuery = {}) {
  const trips = useLiveQuery(() => tripRepository.trips(query), [query.includeArchived, query.sort])

  const summaries = useMemo(() => {
    if (trips === undefined) return undefined
    const now = new Date()
    return trips.map((t) => toSummary(t, now))
  }, [trips])

  async function createTrip(trip: Trip): Promise<void> {
    await tripRepository.upsert(trip)
  }

  return { trips: summaries, createTrip }
}

export { tripRepository }
