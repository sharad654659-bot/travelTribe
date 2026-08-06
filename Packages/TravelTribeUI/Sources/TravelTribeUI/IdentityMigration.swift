import Foundation
import TTDomain
import TTFoundation
import TTRepositoryInterfaces

/// One-time-per-device pass, run right after a real sign-in: rewrites any local
/// membership still attributed to the fixed shared identity every install of this app
/// used before real accounts existed, to the newly signed-in account — so a user's
/// pre-existing local trips become theirs and sync up, instead of being silently
/// orphaned under an identity nobody can ever sign in as (and that Supabase's Row Level
/// Security would reject a push under, since it isn't a real `auth.users` id).
enum IdentityMigration {
    /// `SampleData.traveler(9_001, name: "You").id` — computed once and hardcoded here
    /// rather than importing `TTTestSupport` (a test-only module) into production code.
    static let legacySeedTravelerID = TravelerID(uuidString: "01a3185c-5000-7a09-b819-2537f0dceed7")!

    static func run(
        newTravelerID: TravelerID,
        tripRepository: any TripRepository,
        membershipRepository: any MembershipRepository,
        clock: any TTClock
    ) async {
        guard newTravelerID != legacySeedTravelerID else { return }
        do {
            let trips = try await tripRepository.trips(matching: TripQuery(includeArchived: true))
            for trip in trips {
                let members = try await membershipRepository.members(tripID: trip.id)
                for member in members where member.travelerID == legacySeedTravelerID {
                    var metadata = member.metadata
                    metadata.touch(by: newTravelerID, at: clock.now)
                    let claimed = Membership(
                        id: member.id,
                        tripID: member.tripID,
                        travelerID: newTravelerID,
                        role: member.role,
                        profile: member.profile,
                        joinedAt: member.joinedAt,
                        metadata: metadata
                    )
                    // The repository's own upsert already enqueues an outbox mutation for
                    // this write (see SwiftDataRepositories.swift), so the claimed
                    // membership pushes to Supabase on the next drain with no extra step.
                    try await membershipRepository.upsert(claimed)
                }
            }
        } catch {
            // Best-effort: a failure here just means these local trips aren't claimed by
            // the new account yet — harmless, and safe to retry on the next launch.
        }
    }
}
