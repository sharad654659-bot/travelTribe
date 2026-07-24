import Foundation
import Testing
import TTDomain
import TTFoundation

@testable import TTPermissions

struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

enum P {
    static func traveler(_ seed: UInt64) -> TravelerID {
        var rng = SplitMix64(seed: seed)
        return TravelerID.generate(millisecondsSinceEpoch: 1_800_000_000_000, using: &rng)
    }
    static let me = traveler(1)
    static let other = traveler(2)

    static func context(role: TripRole, archived: Bool = false) -> PermissionContext {
        var rng = SplitMix64(seed: 500)
        let membership = Membership(
            id: MembershipID.generate(millisecondsSinceEpoch: 1, using: &rng),
            tripID: { var r = SplitMix64(seed: 9); return TripID.generate(millisecondsSinceEpoch: 1, using: &r) }(),
            travelerID: me,
            role: role,
            joinedAt: Date(timeIntervalSince1970: 1_800_000_000),
            metadata: RecordMetadata.created(by: me, at: Date(timeIntervalSince1970: 1_800_000_000))
        )
        return PermissionContext(membership: membership, tripIsArchived: archived)
    }
}

@Suite("Capability grants")
struct CapabilityGrantTests {

    @Test("Owner holds every capability")
    func ownerHasEverything() {
        #expect(Permissions.capabilities(for: .owner) == Set(Capability.allCases))
    }

    @Test("Organizer has everything except deleting or transferring the trip")
    func organizerGrants() {
        let caps = Permissions.capabilities(for: .organizer)
        #expect(!caps.contains(.tripDelete))
        #expect(!caps.contains(.tripTransferOwnership))
        #expect(caps.contains(.tripEdit))
        #expect(caps.contains(.expenseEditAny))
        #expect(caps.contains(.memberInvite))
    }

    @Test("Traveler can manage their own things but not others'")
    func travelerGrants() {
        let caps = Permissions.capabilities(for: .traveler)
        #expect(caps.contains(.expenseEditOwn))
        #expect(!caps.contains(.expenseEditAny))
        #expect(caps.contains(.itineraryEditOwn))
        #expect(!caps.contains(.itineraryEditAny))
        #expect(caps.contains(.expenseView))
        #expect(!caps.contains(.suggestionDecide))
    }

    @Test("Guest has no financial visibility at all")
    func guestSeesNoMoney() {
        let caps = Permissions.capabilities(for: .guest)
        #expect(!caps.contains(.expenseView))
        #expect(!caps.contains(.expenseCreate))
        #expect(!caps.contains(.settlementRecord))
        #expect(!caps.contains(.expenseReportExport))
        // But can still take part socially.
        #expect(caps.contains(.suggestionVote))
        #expect(caps.contains(.chatPost))
    }

    @Test("Privilege is monotonic: a more senior role never has fewer capabilities")
    func privilegeIsMonotonic() {
        // A senior role should hold every capability a junior one does, so promotion
        // never silently strips a power.
        let ordered: [TripRole] = [.guest, .traveler, .organizer, .owner]
        for (junior, senior) in zip(ordered, ordered.dropFirst()) {
            let juniorCaps = Permissions.capabilities(for: junior)
            let seniorCaps = Permissions.capabilities(for: senior)
            #expect(juniorCaps.isSubset(of: seniorCaps), "\(junior) not subset of \(senior)")
        }
    }
}

@Suite("Permission evaluation")
struct PermissionEvaluationTests {

    /// The whole policy as one exhaustive table: every role against a representative
    /// action of each capability. Documents the intended matrix and fails loudly if any
    /// grant changes unexpectedly.
    @Test("Role × action matrix matches the capability grants", arguments: TripRole.allCases)
    func matrixMatchesGrants(role: TripRole) {
        let ctx = P.context(role: role)
        let caps = Permissions.capabilities(for: role)

        // (action, capability it should mirror for a non-author scenario)
        let checks: [(TripAction, Capability)] = [
            (.editTrip, .tripEdit),
            (.archiveTrip, .tripArchive),
            (.deleteTrip, .tripDelete),
            (.transferOwnership, .tripTransferOwnership),
            (.inviteMember, .memberInvite),
            (.createItineraryItem, .itineraryCreate),
            (.reorderItinerary, .itineraryReorder),
            (.createSuggestion, .suggestionCreate),
            (.voteOnSuggestion, .suggestionVote),
            (.decideSuggestion, .suggestionDecide),
            (.viewExpenses, .expenseView),
            (.createExpense, .expenseCreate),
            (.exportReport, .expenseReportExport),
            (.postChat, .chatPost),
            (.uploadPhoto, .photoUpload),
        ]

        for (action, capability) in checks {
            let decision = Permissions.evaluate(action, in: ctx)
            #expect(decision.isAllowed == caps.contains(capability),
                    "\(role) / \(action) expected \(caps.contains(capability))")
        }
    }

    @Test("Editing your own vs someone else's expense follows own/any grants")
    func ownVersusAnyExpense() {
        // Traveler: own yes, other's no.
        let traveler = P.context(role: .traveler)
        #expect(Permissions.evaluate(.editExpense(authorID: P.me, isSettled: false), in: traveler).isAllowed)
        #expect(Permissions.evaluate(.editExpense(authorID: P.other, isSettled: false), in: traveler)
            == .denied(.notAuthor))

        // Organizer: both yes.
        let organizer = P.context(role: .organizer)
        #expect(Permissions.evaluate(.editExpense(authorID: P.other, isSettled: false), in: organizer).isAllowed)
    }

    @Test("A settled expense cannot be edited or deleted, even by an owner")
    func settledExpenseLocked() {
        let owner = P.context(role: .owner)
        #expect(Permissions.evaluate(.editExpense(authorID: P.me, isSettled: true), in: owner)
            == .denied(.expenseAlreadySettled))
        #expect(Permissions.evaluate(.deleteExpense(authorID: P.other, isSettled: true), in: owner)
            == .denied(.expenseAlreadySettled))
    }

    @Test("A traveler may only record settlements they are party to")
    func travelerSettlementScope() {
        let traveler = P.context(role: .traveler)
        #expect(Permissions.evaluate(.recordSettlement(from: P.me, to: P.other), in: traveler).isAllowed)
        #expect(Permissions.evaluate(.recordSettlement(from: P.other, to: P.traveler(3)), in: traveler)
            == .denied(.notAParty))

        // An organiser may record anyone's.
        let organizer = P.context(role: .organizer)
        #expect(Permissions.evaluate(.recordSettlement(from: P.other, to: P.traveler(3)), in: organizer).isAllowed)
    }

    @Test("The last owner cannot demote themselves")
    func lastOwnerCannotSelfDemote() {
        let owner = P.context(role: .owner)
        #expect(Permissions.evaluate(
            .changeRole(target: P.me, to: .organizer, currentOwnerCount: 1), in: owner
        ) == .denied(.lastOwner))
        // Fine when another owner remains.
        #expect(Permissions.evaluate(
            .changeRole(target: P.me, to: .organizer, currentOwnerCount: 2), in: owner
        ).isAllowed)
    }

    @Test("Archiving a trip blocks writes but not reads or personal actions")
    func archivedTripIsReadOnly() {
        let owner = P.context(role: .owner, archived: true)
        #expect(Permissions.evaluate(.createExpense, in: owner) == .denied(.tripArchived))
        #expect(Permissions.evaluate(.editTrip, in: owner) == .denied(.tripArchived))
        // Still allowed on a finished trip:
        #expect(Permissions.evaluate(.editOwnProfile, in: owner).isAllowed)
        #expect(Permissions.evaluate(.exportReport, in: owner).isAllowed)
        #expect(Permissions.evaluate(.postChat, in: owner).isAllowed)
    }

    @Test("The throwing form surfaces the denial reason")
    func throwingForm() {
        let guest = P.context(role: .guest)
        #expect(throws: PermissionError(action: "createExpense", reason: .insufficientRole(needs: .expenseCreate))) {
            try Permissions.require(.createExpense, in: guest)
        }
        #expect(throws: Never.self) {
            try Permissions.require(.voteOnSuggestion, in: guest)
        }
    }
}

@Suite("Membership invariants")
struct MembershipInvariantTests {

    private func membership(_ traveler: TravelerID, _ role: TripRole) -> Membership {
        var rng = SplitMix64(seed: traveler.low)
        return Membership(
            id: MembershipID.generate(millisecondsSinceEpoch: 1, using: &rng),
            tripID: { var r = SplitMix64(seed: 9); return TripID.generate(millisecondsSinceEpoch: 1, using: &r) }(),
            travelerID: traveler,
            role: role,
            joinedAt: Date(timeIntervalSince1970: 1_800_000_000),
            metadata: RecordMetadata.created(by: traveler, at: Date(timeIntervalSince1970: 1_800_000_000))
        )
    }

    /// Extracts the error from a `Result<Void, _>`, since `Void` blocks `Equatable`.
    private func failure<E>(_ result: Result<Void, E>) -> E? {
        if case .failure(let error) = result { return error }
        return nil
    }

    @Test("Demoting the last owner is rejected")
    func cannotDemoteLastOwner() {
        let roster = [membership(P.me, .owner), membership(P.other, .traveler)]
        let result = MembershipInvariants.validateRoleChange(memberships: roster, target: P.me, to: .traveler)
        #expect(failure(result) == .wouldOrphanTrip)
    }

    @Test("Demoting an owner is fine when another remains")
    func canDemoteWithSpareOwner() {
        let roster = [membership(P.me, .owner), membership(P.other, .owner)]
        let result = MembershipInvariants.validateRoleChange(memberships: roster, target: P.me, to: .traveler)
        #expect(failure(result) == nil)
    }

    @Test("Removing the last owner is rejected")
    func cannotRemoveLastOwner() {
        let roster = [membership(P.me, .owner), membership(P.other, .organizer)]
        let result = MembershipInvariants.validateRemoval(memberships: roster, target: P.me)
        #expect(failure(result) == .wouldOrphanTrip)
    }

    @Test("Owner count ignores tombstoned memberships")
    func ownerCountIgnoresDeleted() {
        var deletedOwner = membership(P.other, .owner)
        deletedOwner.metadata.markDeleted(by: P.other, at: Date(timeIntervalSince1970: 1_800_000_100))
        let roster = [membership(P.me, .owner), deletedOwner]
        #expect(MembershipInvariants.ownerCount(roster) == 1)
    }
}
