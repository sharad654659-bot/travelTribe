import TTDomain

public enum MembershipError: Error, Sendable, Equatable {
    /// The change would leave the trip with no owner.
    case wouldOrphanTrip
    case targetNotFound
}

/// Rules about the *set* of memberships that no single record can enforce on its own.
///
/// A trip must always have at least one owner. After any local change — and, later, after
/// merging memberships edited on two devices — this invariant has to be re-checked across
/// the whole roster, because "am I demoting the last owner?" is unanswerable from one
/// record in isolation.
public enum MembershipInvariants {

    public static func ownerCount(_ memberships: [Membership]) -> Int {
        memberships.filter { $0.role == .owner && !$0.metadata.isDeleted }.count
    }

    /// Validates changing one member's role against the current roster.
    public static func validateRoleChange(
        memberships: [Membership],
        target: TravelerID,
        to newRole: TripRole
    ) -> Result<Void, MembershipError> {
        guard let current = memberships.first(where: { $0.travelerID == target }) else {
            return .failure(.targetNotFound)
        }
        // Demoting an owner is only safe while another owner remains.
        if current.role == .owner, newRole < .owner, ownerCount(memberships) <= 1 {
            return .failure(.wouldOrphanTrip)
        }
        return .success(())
    }

    /// Validates removing a member.
    public static func validateRemoval(
        memberships: [Membership],
        target: TravelerID
    ) -> Result<Void, MembershipError> {
        guard let current = memberships.first(where: { $0.travelerID == target }) else {
            return .failure(.targetNotFound)
        }
        if current.role == .owner, ownerCount(memberships) <= 1 {
            return .failure(.wouldOrphanTrip)
        }
        return .success(())
    }
}
