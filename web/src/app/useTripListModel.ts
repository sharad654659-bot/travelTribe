import { useLiveQuery } from 'dexie-react-hooks'
import { useMemo } from 'react'
import { daysUntilDeparture, isUnderway, type Trip } from '../core/domain/trip'
import type { CalendarDateRange } from '../core/foundation/calendarDate'
import type { Currency } from '../core/foundation/currency'
import type { MediaRef } from '../core/domain/identifiers'
import { touch } from '../core/domain/recordMetadata'
import { TripRepository, type TripQuery } from '../data/repositories/tripRepository'
import type { TravelerID, TripID } from '../core/domain/identifiers'
import { useCurrentTravelerID } from './currentTravelerContext'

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
  coverImage?: MediaRef
  isFavorite: boolean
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
    coverImage: trip.coverImage,
    isFavorite: trip.isFavorite,
  }
}

const tripRepository = new TripRepository()

/** Flips a trip's favourite flag and persists it. Standalone (not tied to the list hook)
 * so both the trip-grid star and the trip dashboard's hero star can call the same logic
 * without either needing the full trip list loaded. */
export async function toggleTripFavorite(tripID: TripID, currentUserID: TravelerID): Promise<void> {
  const trip = await tripRepository.trip(tripID)
  if (trip === undefined) return
  await tripRepository.upsert({
    ...trip,
    isFavorite: !trip.isFavorite,
    metadata: touch(trip.metadata, currentUserID, new Date()),
  })
}

/** Drives the home screen list of trips. `useLiveQuery` re-runs `trips()` whenever the
 * `trips` table changes — the direct browser analogue of the Swift model's
 * `repo.observeTrips(...)` subscription loop. */
export function useTripListModel(query: TripQuery = {}) {
  const currentUserID = useCurrentTravelerID()
  const trips = useLiveQuery(() => tripRepository.trips(query), [query.includeArchived, query.sort])

  const summaries = useMemo(() => {
    if (trips === undefined) return undefined
    const now = new Date()
    return trips.map((t) => toSummary(t, now))
  }, [trips])

  async function createTrip(trip: Trip): Promise<void> {
    await tripRepository.upsert(trip)
  }

  async function toggleFavorite(tripID: TripID): Promise<void> {
    await toggleTripFavorite(tripID, currentUserID)
  }

  return { trips: summaries, createTrip, toggleFavorite }
}

export { tripRepository }
