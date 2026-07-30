import TTDomain

/// A discrete thing a member might be allowed to do.
///
/// Capabilities are deliberately fine-grained and split "own" from "any" (e.g.
/// `expenseEditOwn` vs `expenseEditAny`), because "can edit their own expense" and "can
/// edit anyone's expense" are genuinely different powers and collapsing them is how a
/// traveller ends up able to rewrite the organiser's numbers.
public enum Capability: String, Sendable, Codable, CaseIterable {
    // Trip
    case tripEdit, tripArchive, tripDelete, tripTransferOwnership
    // Membership
    case memberInvite, memberRemove, memberChangeRole, memberEditOwnProfile
    // Itinerary
    case itineraryCreate, itineraryReorder
    case itineraryEditOwn, itineraryEditAny, itineraryDeleteOwn, itineraryDeleteAny
    // Suggestions
    case suggestionCreate, suggestionVote, suggestionComment, suggestionDecide
    // Expenses
    case expenseView, expenseCreate
    case expenseEditOwn, expenseEditAny, expenseDeleteOwn, expenseDeleteAny
    case settlementRecord, expenseReportExport
    // Social
    case chatPost, photoUpload
}

/// The static grant table: which capabilities each role holds.
public enum Permissions {

    /// Every capability a role is granted.
    ///
    /// Two opinionated calls, both easier to loosen later than to tighten:
    /// - **Guest sees no money.** A guest is often a two-day plus-one; exposing the
    ///   group's full ledger to them is a privacy leak.
    /// - **Traveler may record settlements they are party to**, so "I paid Bob back" does
    ///   not require chasing down an organiser — but may not edit others' expenses.
    public static func capabilities(for role: TripRole) -> Set<Capability> {
        switch role {
        case .owner:
            return Set(Capability.allCases)

        case .organizer:
            var caps = Set(Capability.allCases)
            // An organizer may delete the trip (they run it day-to-day), but only the
            // owner may hand ownership to someone else.
            caps.remove(.tripTransferOwnership)
            return caps

        case .traveler:
            return [
                .memberEditOwnProfile,
                .itineraryCreate, .itineraryReorder, .itineraryEditOwn, .itineraryDeleteOwn,
                .suggestionCreate, .suggestionVote, .suggestionComment,
                .expenseView, .expenseCreate, .expenseEditOwn, .expenseDeleteOwn,
                .settlementRecord, .expenseReportExport,
                .chatPost, .photoUpload,
            ]

        case .guest:
            return [
                .memberEditOwnProfile,
                .suggestionCreate, .suggestionVote, .suggestionComment,
                .chatPost, .photoUpload,
            ]
        }
    }

    public static func has(_ capability: Capability, role: TripRole) -> Bool {
        capabilities(for: role).contains(capability)
    }
}
