import { describe, expect, it } from 'vitest'
import { markDeleted } from '../domain/recordMetadata'
import { me, membership, other } from '../test-support/permissionFixtures'
import { ownerCount, validateRemoval, validateRoleChange } from './membershipInvariants'

describe('MembershipInvariants', () => {
  it('rejects demoting the last owner', () => {
    const roster = [membership(me, 'owner'), membership(other, 'traveler')]
    const result = validateRoleChange(roster, me, 'traveler')
    expect(result?.kind).toBe('wouldOrphanTrip')
  })

  it('allows demoting an owner when another remains', () => {
    const roster = [membership(me, 'owner'), membership(other, 'owner')]
    const result = validateRoleChange(roster, me, 'traveler')
    expect(result).toBeUndefined()
  })

  it('rejects removing the last owner', () => {
    const roster = [membership(me, 'owner'), membership(other, 'organizer')]
    const result = validateRemoval(roster, me)
    expect(result?.kind).toBe('wouldOrphanTrip')
  })

  it('ignores tombstoned memberships when counting owners', () => {
    const deletedOwner = membership(other, 'owner')
    deletedOwner.metadata = markDeleted(deletedOwner.metadata, other, new Date(1_800_000_100 * 1000))
    const roster = [membership(me, 'owner'), deletedOwner]
    expect(ownerCount(roster)).toBe(1)
  })
})
