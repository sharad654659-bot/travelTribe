import { useLiveQuery } from 'dexie-react-hooks'
import { useMemo } from 'react'
import { compareTTID, generateTTIDNow } from '../core/foundation/ttid'
import { createdMetadata } from '../core/domain/recordMetadata'
import type { Membership, TripRole } from '../core/domain/trip'
import type { MembershipID, TravelerID, TripID } from '../core/domain/identifiers'
import { capabilitiesFor, hasCapability, type PermissionContext } from '../core/permissions/permissions'
import type { Capability } from '../core/permissions/capability'
import { validateRemoval } from '../core/permissions/membershipInvariants'
import { MembershipRepository } from '../data/repositories/membershipRepository'
import { useCurrentTravelerID } from './currentTravelerContext'

export interface TribeMember {
  id: TravelerID
  membershipID: MembershipID
  name: string
  emoji: string
  role: TripRole
  phoneNumber?: string
  isCurrentUser: boolean
}

export function tribeMemberInitials(member: TribeMember): string {
  return member.name.slice(0, 2).toUpperCase()
}

export function tribeMemberWhatsAppURL(member: TribeMember): string | undefined {
  if (member.phoneNumber === undefined) return undefined
  const digits = member.phoneNumber.replace(/\D/g, '')
  return digits.length > 0 ? `https://wa.me/${digits}` : undefined
}

const DEFAULT_ROLE_EMOJI: Record<TripRole, string> = {
  owner: '🧭', organizer: '🗺️', traveler: '🎒', guest: '👋',
}

const membershipRepository = new MembershipRepository()

/** Drives the tribe/members screen for one trip. */
export function useTribeModel(tripID: TripID) {
  const currentUserID = useCurrentTravelerID()
  const memberships = useLiveQuery(() => membershipRepository.members(tripID), [tripID])

  const members: TribeMember[] | undefined = useMemo(() => {
    if (memberships === undefined) return undefined
    return memberships.map((m) => ({
      id: m.travelerID,
      membershipID: m.id,
      name: m.profile.nickname ?? 'Traveller',
      emoji: m.profile.favoriteEmoji ?? '🙂',
      role: m.role,
      phoneNumber: m.profile.phoneNumber,
      isCurrentUser: compareTTID(m.travelerID, currentUserID) === 0,
    }))
  }, [memberships, currentUserID])

  const currentMembership = memberships?.find((m) => compareTTID(m.travelerID, currentUserID) === 0)
  // Defaults to owner if no membership record exists yet — the same single-local-user
  // assumption the native app makes in the absence of accounts/sync.
  const currentUserRole: TripRole = currentMembership?.role ?? 'owner'

  // A stable fallback membership id, so the synthetic context below doesn't mint a new
  // identity (and defeat memoization downstream) on every render.
  const fallbackMembershipID = useMemo(() => generateTTIDNow<'Membership'>(), [])

  // A permission-evaluator context for the current user, ready to pass to `evaluate`/
  // `requirePermission` — built from the real membership when one exists, or a
  // synthetic owner one (matching `currentUserRole`'s own default) otherwise, so every
  // page can use permissions from the moment the trip is created, before any Membership
  // row for "you" has actually been written.
  const permissionContext: PermissionContext = useMemo(
    () => ({
      membership: currentMembership ?? {
        id: fallbackMembershipID,
        tripID,
        travelerID: currentUserID,
        role: currentUserRole,
        profile: {},
        joinedAt: new Date(),
        metadata: createdMetadata(currentUserID, new Date()),
      },
      tripIsArchived: false,
    }),
    [currentMembership, fallbackMembershipID, tripID, currentUserID, currentUserRole]
  )

  function currentUserHas(capability: Capability): boolean {
    return hasCapability(capability, currentUserRole)
  }

  function canRemove(member: TribeMember): boolean {
    if (memberships === undefined) return false
    return validateRemoval(memberships, member.id) === undefined
  }

  async function addMember(name: string, role: TripRole, phoneNumber?: string): Promise<void> {
    const trimmed = name.trim()
    if (trimmed.length === 0) return
    const travelerID = generateTTIDNow<'Traveler'>()
    const membership: Membership = {
      id: generateTTIDNow<'Membership'>(),
      tripID,
      travelerID,
      role,
      profile: { nickname: trimmed, favoriteEmoji: DEFAULT_ROLE_EMOJI[role], phoneNumber },
      joinedAt: new Date(),
      metadata: createdMetadata(currentUserID, new Date()),
    }
    await membershipRepository.upsert(membership)
  }

  async function removeMember(member: TribeMember): Promise<{ removed: boolean; reason?: string }> {
    if (memberships === undefined) return { removed: false, reason: 'Not loaded yet.' }
    const error = validateRemoval(memberships, member.id)
    if (error !== undefined) {
      return {
        removed: false,
        reason: error.kind === 'wouldOrphanTrip'
          ? "This trip needs at least one owner — promote someone else first."
          : 'Could not remove that member.',
      }
    }
    await membershipRepository.softDelete(member.membershipID, currentUserID, new Date())
    return { removed: true }
  }

  return { members, currentUserRole, currentUserHas, canRemove, addMember, removeMember, permissionContext }
}

export { membershipRepository, capabilitiesFor }
