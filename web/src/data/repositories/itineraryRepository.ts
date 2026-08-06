import { markDeleted } from '../../core/domain/recordMetadata'
import type { ItineraryItem } from '../../core/domain/itineraryItem'
import type { ItineraryItemID, TravelerID, TripID } from '../../core/domain/identifiers'
import { ttidToString } from '../../core/foundation/ttid'
import { enqueueMutation } from '../sync/enqueueMutation'
import { db, type TravelTribeDB } from '../db'
import { fromStoredItineraryItem, toStoredItineraryItem } from '../mapping'

export class ItineraryRepository {
  private readonly database: TravelTribeDB
  constructor(database: TravelTribeDB = db()) {
    this.database = database
  }

  async items(tripId: TripID): Promise<ItineraryItem[]> {
    const rows = await this.database.itineraryItems.where('tripID').equals(ttidToString(tripId)).toArray()
    return rows.map(fromStoredItineraryItem)
  }

  private async upsertOne(item: ItineraryItem): Promise<void> {
    const key = ttidToString(item.id)
    const existing = await this.database.itineraryItems.get(key)
    if (existing !== undefined && existing.metadata.lamport > item.metadata.lamport) return
    await this.database.itineraryItems.put(toStoredItineraryItem(item))
    await enqueueMutation(this.database, item, 'itineraryItem', key, { tripID: ttidToString(item.tripID) })
  }

  async upsert(item: ItineraryItem): Promise<void>
  async upsert(items: ItineraryItem[]): Promise<void>
  async upsert(itemOrItems: ItineraryItem | ItineraryItem[]): Promise<void> {
    const items = Array.isArray(itemOrItems) ? itemOrItems : [itemOrItems]
    for (const item of items) await this.upsertOne(item)
  }

  async softDelete(itemId: ItineraryItemID, author: TravelerID, instant: Date): Promise<void> {
    const key = ttidToString(itemId)
    const row = await this.database.itineraryItems.get(key)
    if (row === undefined) return
    const item = fromStoredItineraryItem(row)
    const deleted = { ...item, metadata: markDeleted(item.metadata, author, instant) }
    await this.database.itineraryItems.put(toStoredItineraryItem(deleted))
    await enqueueMutation(this.database, deleted, 'itineraryItem', key, { tripID: ttidToString(deleted.tripID) })
  }
}
