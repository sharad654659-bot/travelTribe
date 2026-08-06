import { compareCalendarDate } from '../../core/foundation/calendarDate'
import { markDeleted } from '../../core/domain/recordMetadata'
import type { Trip } from '../../core/domain/trip'
import type { TravelerID, TripID } from '../../core/domain/identifiers'
import { ttidToString } from '../../core/foundation/ttid'
import { enqueueMutation } from '../sync/enqueueMutation'
import { db, type TravelTribeDB } from '../db'
import { fromStoredTrip, toStoredTrip } from '../mapping'

export type TripSort = 'startDateAscending' | 'startDateDescending' | 'nameAscending'

export interface TripQuery {
  includeArchived?: boolean
  sort?: TripSort
}

/**
 * Plain-async CRUD over the trips table. There is no bespoke `observeTrips` stream —
 * the React hook layer wraps `trips()`/`trip()` in `dexie-react-hooks`' `useLiveQuery`,
 * which automatically re-runs (and only re-runs) when a table the query actually read
 * from changes. That's the direct browser-native analogue of the Swift repositories'
 * `AsyncStream` methods, without hand-rolling change notification.
 */
export class TripRepository {
  private readonly database: TravelTribeDB
  constructor(database: TravelTribeDB = db()) {
    this.database = database
  }

  async trip(tripId: TripID): Promise<Trip | undefined> {
    const row = await this.database.trips.get(ttidToString(tripId))
    return row !== undefined ? fromStoredTrip(row) : undefined
  }

  async trips(query: TripQuery = {}): Promise<Trip[]> {
    const rows = await this.database.trips.toArray()
    let trips = rows
      .map(fromStoredTrip)
      .filter((t) => t.metadata.deletedAt === undefined)
      .filter((t) => query.includeArchived === true || !t.isArchived)

    const sort = query.sort ?? 'startDateDescending'
    trips = trips.sort((a, b) => {
      switch (sort) {
        case 'startDateAscending':
          return compareCalendarDate(a.dateRange.start, b.dateRange.start)
        case 'startDateDescending':
          return compareCalendarDate(b.dateRange.start, a.dateRange.start)
        case 'nameAscending':
          return a.name < b.name ? -1 : a.name > b.name ? 1 : 0
      }
    })
    return trips
  }

  /** Last-writer-wins on upsert: a write carrying a lower-or-equal lamport than the
   * stored row is a stale/duplicate delivery and must not clobber a newer local edit. */
  async upsert(trip: Trip): Promise<void> {
    const existing = await this.database.trips.get(ttidToString(trip.id))
    if (existing !== undefined && existing.metadata.lamport > trip.metadata.lamport) return
    await this.database.trips.put(toStoredTrip(trip))
    await enqueueMutation(this.database, trip, 'trip', ttidToString(trip.id))
  }

  async softDelete(tripId: TripID, author: TravelerID, instant: Date): Promise<void> {
    const row = await this.database.trips.get(ttidToString(tripId))
    if (row === undefined) return
    const trip = fromStoredTrip(row)
    const deleted = { ...trip, metadata: markDeleted(trip.metadata, author, instant) }
    await this.database.trips.put(toStoredTrip(deleted))
    await enqueueMutation(this.database, deleted, 'trip', ttidToString(tripId))
  }
}
