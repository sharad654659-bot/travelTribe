import { touch } from '../../core/domain/recordMetadata'
import type { Membership } from '../../core/domain/trip'
import type { TravelerID } from '../../core/domain/identifiers'
import { compareTTID, ttidFromString } from '../../core/foundation/ttid'
import type { MembershipRepository } from '../repositories/membershipRepository'
import type { TripRepository } from '../repositories/tripRepository'

/**
 * One-time-per-device pass, run right after a real sign-in: rewrites any local
 * membership still attributed to the fixed shared identity every install of this app
 * used before real accounts existed, to the newly signed-in account — so a user's
 * pre-existing local trips become theirs and sync up, instead of being silently
 * orphaned under an identity nobody can ever sign in as (and that Supabase's Row Level
 * Security would reject a push under, since it isn't a real `auth.users` id). Mirrors
 * native's `IdentityMigration.swift` exactly, aside from the constant itself — each
 * platform's seeded-id generator produces a different (but equally fixed) uuid.
 */
const legacySeedTravelerID: TravelerID = ttidFromString<'Traveler'>('01a3185c-5000-7f3e-bc6e-f372fe951b53')!

export async function runIdentityMigration(
  newTravelerID: TravelerID,
  tripRepository: TripRepository,
  membershipRepository: MembershipRepository
): Promise<void> {
  if (compareTTID(newTravelerID, legacySeedTravelerID) === 0) return
  try {
    const trips = await tripRepository.trips({ includeArchived: true })
    const now = new Date()
    for (const trip of trips) {
      const members = await membershipRepository.members(trip.id)
      for (const member of members) {
        if (compareTTID(member.travelerID, legacySeedTravelerID) !== 0) continue
        const claimed: Membership = {
          ...member,
          travelerID: newTravelerID,
          metadata: touch(member.metadata, newTravelerID, now),
        }
        // The repository's own upsert already enqueues an outbox mutation for this
        // write, so the claimed membership pushes to Supabase on the next drain with no
        // extra step.
        await membershipRepository.upsert(claimed)
      }
    }
  } catch {
    // Best-effort: a failure here just means these local trips aren't claimed by the
    // new account yet — harmless, and safe to retry on the next launch.
  }
}
