import Foundation
import TTDomain

/// A concrete thing someone is trying to do, carrying the context needed to judge it.
///
/// Each case bundles its *subject* — the author of the thing being edited, whether an
/// expense is already settled, how many owners remain. That is deliberate: it means the
/// "can I edit my own vs anyone's" decision is made once, inside the pure evaluator,
/// rather than being re-derived at every call site where it inevitably drifts.
public enum TripAction: Sendable, Hashable {
    case editTrip
    case archiveTrip
    case deleteTrip
    case transferOwnership
    case inviteMember
    case removeMember(target: TravelerID)
    case changeRole(target: TravelerID, to: TripRole, currentOwnerCount: Int)
    case editOwnProfile
    case createItineraryItem
    case reorderItinerary
    case editItineraryItem(authorID: TravelerID)
    case deleteItineraryItem(authorID: TravelerID)
    case createSuggestion
    case voteOnSuggestion
    case commentOnSuggestion
    case decideSuggestion
    case viewExpenses
    case createExpense
    case editExpense(authorID: TravelerID, isSettled: Bool)
    case deleteExpense(authorID: TravelerID, isSettled: Bool)
    case recordSettlement(from: TravelerID, to: TravelerID)
    case exportReport
    case postChat
    case uploadPhoto
}

/// Why an action was refused, so the UI can explain rather than show a dead control.
public enum DenialReason: Sendable, Equatable {
    case insufficientRole(needs: Capability)
    case notAuthor
    case tripArchived
    case expenseAlreadySettled
    case lastOwner
    case notAParty
}

public enum PermissionDecision: Sendable, Equatable {
    case allowed
    case denied(DenialReason)

    public var isAllowed: Bool { self == .allowed }
}

/// Everything the evaluator needs beyond the action itself.
public struct PermissionContext: Sendable {
    public let membership: Membership
    public let tripIsArchived: Bool

    public init(membership: Membership, tripIsArchived: Bool) {
        self.membership = membership
        self.tripIsArchived = tripIsArchived
    }

    public var role: TripRole { membership.role }
    public var travelerID: TravelerID { membership.travelerID }
}

public struct PermissionError: Error, Sendable, Equatable {
    public let action: String
    public let reason: DenialReason
}

extension Permissions {

    /// The single decision point. Pure, total, and closed over a finite action enum, so
    /// the whole policy is one exhaustively-testable table — and both enforcement and the
    /// enabling/disabling of UI controls call *this same function*, so they cannot drift
    /// apart.
    ///
    /// Note: in a local-first app these checks are advisory — a modified client can write
    /// what it likes to its own store. They are correct intent-capture and correct UX;
    /// authoritative enforcement must be server-side once sync exists. Keeping this a pure
    /// function of `(role, action)` means the identical file can run on that server later.
    public static func evaluate(
        _ action: TripAction, in context: PermissionContext
    ) -> PermissionDecision {
        let role = context.role
        let me = context.travelerID

        // Writes to an archived trip are refused wholesale — but read-only and personal
        // actions still work, so a finished trip can be browsed and left.
        if context.tripIsArchived, action.isMutating, !action.isAllowedWhenArchived {
            return .denied(.tripArchived)
        }

        func require(_ capability: Capability) -> PermissionDecision {
            has(capability, role: role) ? .allowed : .denied(.insufficientRole(needs: capability))
        }

        /// Grants when the actor holds the "any" power, or holds the "own" power and is
        /// in fact the author.
        func requireOwnOrAny(
            author: TravelerID, own: Capability, any: Capability
        ) -> PermissionDecision {
            if has(any, role: role) { return .allowed }
            if has(own, role: role) {
                return author == me ? .allowed : .denied(.notAuthor)
            }
            return .denied(.insufficientRole(needs: own))
        }

        switch action {
        case .editTrip:
            return require(.tripEdit)
        case .archiveTrip:
            return require(.tripArchive)
        case .deleteTrip:
            return require(.tripDelete)
        case .transferOwnership:
            return require(.tripTransferOwnership)

        case .inviteMember:
            return require(.memberInvite)

        case .removeMember(let target):
            let base = require(.memberRemove)
            guard base.isAllowed else { return base }
            // Removing the sole owner would orphan the trip.
            return target == me && role == .owner ? .denied(.lastOwner) : .allowed

        case .changeRole(let target, let newRole, let currentOwnerCount):
            let base = require(.memberChangeRole)
            guard base.isAllowed else { return base }
            // Demoting the last owner leaves the trip ownerless.
            if target == me, role == .owner, newRole < .owner, currentOwnerCount <= 1 {
                return .denied(.lastOwner)
            }
            return .allowed

        case .editOwnProfile:
            return require(.memberEditOwnProfile)

        case .createItineraryItem:
            return require(.itineraryCreate)
        case .reorderItinerary:
            return require(.itineraryReorder)
        case .editItineraryItem(let author):
            return requireOwnOrAny(author: author, own: .itineraryEditOwn, any: .itineraryEditAny)
        case .deleteItineraryItem(let author):
            return requireOwnOrAny(author: author, own: .itineraryDeleteOwn, any: .itineraryDeleteAny)

        case .createSuggestion:
            return require(.suggestionCreate)
        case .voteOnSuggestion:
            return require(.suggestionVote)
        case .commentOnSuggestion:
            return require(.suggestionComment)
        case .decideSuggestion:
            return require(.suggestionDecide)

        case .viewExpenses:
            return require(.expenseView)
        case .createExpense:
            return require(.expenseCreate)
        case .editExpense(let author, let isSettled):
            if isSettled { return .denied(.expenseAlreadySettled) }
            return requireOwnOrAny(author: author, own: .expenseEditOwn, any: .expenseEditAny)
        case .deleteExpense(let author, let isSettled):
            if isSettled { return .denied(.expenseAlreadySettled) }
            return requireOwnOrAny(author: author, own: .expenseDeleteOwn, any: .expenseDeleteAny)

        case .recordSettlement(let from, let to):
            let base = require(.settlementRecord)
            guard base.isAllowed else { return base }
            // A traveler may only record settlements they are actually part of; an
            // organiser or owner may record anyone's.
            if role >= .organizer { return .allowed }
            return (from == me || to == me) ? .allowed : .denied(.notAParty)

        case .exportReport:
            return require(.expenseReportExport)

        case .postChat:
            return require(.chatPost)
        case .uploadPhoto:
            return require(.photoUpload)
        }
    }

    /// Throwing form for use at the top of a mutating use case.
    public static func require(
        _ action: TripAction, in context: PermissionContext
    ) throws(PermissionError) {
        if case .denied(let reason) = evaluate(action, in: context) {
            throw PermissionError(action: String(describing: action), reason: reason)
        }
    }
}

extension TripAction {
    /// Whether the action changes state (as opposed to reading or voting/commenting).
    var isMutating: Bool {
        switch self {
        case .viewExpenses:
            return false
        default:
            return true
        }
    }

    /// The handful of actions still permitted on an archived (read-only) trip: personal
    /// profile tweaks and social interaction on the record of a finished journey.
    var isAllowedWhenArchived: Bool {
        switch self {
        case .editOwnProfile, .postChat, .uploadPhoto,
             .voteOnSuggestion, .commentOnSuggestion, .exportReport:
            return true
        default:
            return false
        }
    }
}
