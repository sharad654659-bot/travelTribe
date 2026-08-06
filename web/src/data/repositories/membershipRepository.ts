import { markDeleted } from '../../core/domain/recordMetadata'
import type { Membership } from '../../core/domain/trip'
import type { MembershipID, TravelerID, TripID } from '../../core/domain/identifiers'
import { ttidToString } from '../../core/foundation/ttid'
import { enqueueMutation } from '../sync/enqueueMutation'
import { db, type TravelTribeDB } from '../db'
import { fromStoredMembership, toStoredMembership } from '../mapping'

export class MembershipRepository {
  private readonly database: TravelTribeDB
  constructor(database: TravelTribeDB = db()) {
    this.database = database
  }

  async members(tripId: TripID): Promise<Membership[]> {
    const rows = await this.database.memberships.where('tripID').equals(ttidToString(tripId)).toArray()
    return rows.map(fromStoredMembership).filter((m) => m.metadata.deletedAt === undefined)
  }

  async membership(tripId: TripID, travelerId: TravelerID): Promise<Membership | undefined> {
    const members = await this.members(tripId)
    return members.find((m) => ttidToString(m.travelerID) === ttidToString(travelerId))
  }

  async upsert(membership: Membership): Promise<void> {
    const key = ttidToString(membership.id)
    const existing = await this.database.memberships.get(key)
    if (existing !== undefined && existing.metadata.lamport > membership.metadata.lamport) return
    await this.database.memberships.put(toStoredMembership(membership))
    await enqueueMutation(this.database, membership, 'membership', key, {
      tripID: ttidToString(membership.tripID),
      extraColumns: { traveler_id: ttidToString(membership.travelerID) },
    })
  }

  async softDelete(membershipId: MembershipID, author: TravelerID, instant: Date): Promise<void> {
    const key = ttidToString(membershipId)
    const row = await this.database.memberships.get(key)
    if (row === undefined) return
    const membership = fromStoredMembership(row)
    const deleted = { ...membership, metadata: markDeleted(membership.metadata, author, instant) }
    await this.database.memberships.put(toStoredMembership(deleted))
    await enqueueMutation(this.database, deleted, 'membership', key, {
      tripID: ttidToString(deleted.tripID),
      extraColumns: { traveler_id: ttidToString(deleted.travelerID) },
    })
  }
}
