import { deterministicId } from './deterministicIds'
import { createdMetadata } from '../domain/recordMetadata'
import type { Membership, TripRole } from '../domain/trip'
import type { PermissionContext } from '../permissions/permissions'
import type { TravelerID, TripID } from '../domain/identifiers'

export function traveler(seed: bigint): TravelerID {
  return deterministicId<'Traveler'>(seed)
}

export const me = traveler(1n)
export const other = traveler(2n)
const tripId = deterministicId<'Trip'>(9n) as TripID
const joinedAt = new Date(1_800_000_000 * 1000)

export function membership(travelerId: TravelerID, role: TripRole): Membership {
  return {
    id: deterministicId(travelerId.low),
    tripID: tripId,
    travelerID: travelerId,
    role,
    profile: {},
    joinedAt,
    metadata: createdMetadata(travelerId, joinedAt),
  }
}

export function context(role: TripRole, archived = false): PermissionContext {
  return { membership: membership(me, role), tripIsArchived: archived }
}
