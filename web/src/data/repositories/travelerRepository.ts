import type { Traveler } from '../../core/domain/trip'
import type { TravelerID } from '../../core/domain/identifiers'
import { ttidToString } from '../../core/foundation/ttid'
import { enqueueMutation } from '../sync/enqueueMutation'
import { db, type TravelTribeDB } from '../db'
import { fromStoredTraveler, toStoredTraveler } from '../mapping'

/** A traveler's own synced profile — display name, avatar, and preferences. Distinct
 * from `Membership`, which is the trip-scoped role a traveler holds within one trip; a
 * `Traveler` record is global and shared across every trip they're part of. */
export class TravelerRepository {
  private readonly database: TravelTribeDB
  constructor(database: TravelTribeDB = db()) {
    this.database = database
  }

  async traveler(travelerId: TravelerID): Promise<Traveler | undefined> {
    const row = await this.database.travelers.get(ttidToString(travelerId))
    if (row === undefined) return undefined
    const traveler = fromStoredTraveler(row)
    return traveler.metadata.deletedAt === undefined ? traveler : undefined
  }

  /** Last-writer-wins on upsert: a write carrying a lower-or-equal lamport than the
   * stored row is a stale/duplicate delivery and must not clobber a newer local edit. */
  async upsert(traveler: Traveler): Promise<void> {
    const key = ttidToString(traveler.id)
    const existing = await this.database.travelers.get(key)
    if (existing !== undefined && existing.metadata.lamport > traveler.metadata.lamport) return
    await this.database.travelers.put(toStoredTraveler(traveler))
    await enqueueMutation(this.database, traveler, 'traveler', key)
  }
}
