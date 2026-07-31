import { compareTTID } from '../foundation/ttid'
import { roleAtLeast, type Membership, type TripRole } from '../domain/trip'
import type { TravelerID } from '../domain/identifiers'

export class MembershipError extends Error {
  readonly kind: 'wouldOrphanTrip' | 'targetNotFound'
  constructor(kind: 'wouldOrphanTrip' | 'targetNotFound') {
    super(`Membership error: ${kind}`)
    this.name = 'MembershipError'
    this.kind = kind
  }
}

export function ownerCount(memberships: readonly Membership[]): number {
  return memberships.filter((m) => m.role === 'owner' && m.metadata.deletedAt === undefined).length
}

/**
 * Rules about the SET of memberships that no single record can enforce on its own. A
 * trip must always have at least one owner — after any local change (and, later, after
 * merging memberships edited on two devices), this invariant has to be re-checked
 * across the whole roster, because "am I demoting the last owner?" is unanswerable from
 * one record in isolation.
 */

/** Validates changing one member's role against the current roster. Returns undefined
 * on success, or the reason it's disallowed. */
export function validateRoleChange(
  memberships: readonly Membership[],
  target: TravelerID,
  newRole: TripRole
): MembershipError | undefined {
  const current = memberships.find((m) => compareTTID(m.travelerID, target) === 0)
  if (current === undefined) return new MembershipError('targetNotFound')
  // Demoting an owner is only safe while another owner remains.
  if (current.role === 'owner' && !roleAtLeast(newRole, 'owner') && ownerCount(memberships) <= 1) {
    return new MembershipError('wouldOrphanTrip')
  }
  return undefined
}

/** Validates removing a member. Returns undefined on success, or the reason it's disallowed. */
export function validateRemoval(
  memberships: readonly Membership[],
  target: TravelerID
): MembershipError | undefined {
  const current = memberships.find((m) => compareTTID(m.travelerID, target) === 0)
  if (current === undefined) return new MembershipError('targetNotFound')
  if (current.role === 'owner' && ownerCount(memberships) <= 1) {
    return new MembershipError('wouldOrphanTrip')
  }
  return undefined
}
