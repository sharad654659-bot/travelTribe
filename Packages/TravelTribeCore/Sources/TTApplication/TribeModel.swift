import Foundation
import Observation
import TTDomain
import TTFoundation
import TTPermissions
import TTRepositoryInterfaces

// Pure view model — no SwiftUI. Backs the trip's member ("tribe") management: the roster,
// adding a member, and removing one (with the last-owner guard enforced by the domain).

/// One member of a trip's tribe, shaped for display.
public struct TribeMember: Sendable, Identifiable, Equatable {
    public let id: TravelerID
    public let membershipID: MembershipID
    public let name: String
    public let emoji: String
    public let role: TripRole
    public let phoneNumber: String?
    public let isCurrentUser: Bool

    public init(
        id: TravelerID, membershipID: MembershipID, name: String,
        emoji: String, role: TripRole, phoneNumber: String?, isCurrentUser: Bool
    ) {
        self.id = id
        self.membershipID = membershipID
        self.name = name
        self.emoji = emoji
        self.role = role
        self.phoneNumber = phoneNumber
        self.isCurrentUser = isCurrentUser
    }

    public var initials: String { String(name.prefix(2)).uppercased() }

    public var hasPhone: Bool {
        (phoneNumber?.trimmingCharacters(in: .whitespaces).isEmpty == false)
    }

    /// A `wa.me` link that opens a 1:1 WhatsApp chat with this member. WhatsApp requires
    /// digits only (with country code), so everything else is stripped.
    public var whatsAppURLString: String? {
        guard let phone = phoneNumber else { return nil }
        let digits = phone.filter(\.isNumber)
        guard !digits.isEmpty else { return nil }
        return "https://wa.me/\(digits)"
    }
}

/// Drives the tribe roster for one trip. Shared across the trip's tabs so a member added
/// here immediately appears in expense splits, the dashboard, and everywhere else.
@Observable
@MainActor
public final class TribeModel {
    public private(set) var members: [TribeMember] = []
    public private(set) var errorMessage: String?

    private var raw: [Membership] = []
    private let repo: any MembershipRepository
    private let tripID: TripID
    private let currentUser: TravelerID
    private let clock: any TTClock

    public init(
        repo: any MembershipRepository,
        tripID: TripID,
        currentUser: TravelerID,
        clock: any TTClock
    ) {
        self.repo = repo
        self.tripID = tripID
        self.currentUser = currentUser
        self.clock = clock
    }

    /// Subscribes to the roster and refreshes on every change. Runs until cancelled.
    public func start() async {
        for await memberships in repo.observeMembers(tripID: tripID) {
            present(memberships)
        }
    }

    // MARK: - Reads used by other views

    public var memberIDs: [TravelerID] { members.map(\.id) }

    public func name(for id: TravelerID) -> String {
        members.first { $0.id == id }?.name ?? "Traveller"
    }

    public func emoji(for id: TravelerID) -> String {
        members.first { $0.id == id }?.emoji ?? "🙂"
    }

    public func initials(for id: TravelerID) -> String {
        members.first { $0.id == id }?.initials ?? "?"
    }

    /// The current user's own role on this trip.
    ///
    /// Defaults to `.owner` when there is no membership record for them — the same
    /// assumption the rest of the app makes about the single local user in milestone 1
    /// (there is no accounts/sync backend yet to say otherwise).
    public var currentUserRole: TripRole {
        members.first(where: \.isCurrentUser)?.role ?? .owner
    }

    /// Whether the current user holds `capability` on this trip.
    public func currentUserHas(_ capability: Capability) -> Bool {
        Permissions.has(capability, role: currentUserRole)
    }

    /// Whether a member can be removed without orphaning the trip (removing its last owner).
    public func canRemove(_ member: TribeMember) -> Bool {
        if case .success = MembershipInvariants.validateRemoval(memberships: raw, target: member.id) {
            return true
        }
        return false
    }

    // MARK: - Mutations

    /// Adds a new member with a display name, role, and optional phone number. A fresh
    /// traveller identity is created locally; real invitations arrive with the sync backend.
    public func addMember(name: String, role: TripRole, phoneNumber: String? = nil) async {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            errorMessage = "Give your travel buddy a name."
            return
        }
        let cleanedPhone = phoneNumber?.trimmingCharacters(in: .whitespaces)
        let membership = Membership(
            id: MembershipID.generate(),
            tripID: tripID,
            travelerID: TravelerID.generate(),
            role: role,
            profile: TripProfile(
                nickname: trimmed,
                favoriteEmoji: Self.emoji(for: role),
                phoneNumber: (cleanedPhone?.isEmpty ?? true) ? nil : cleanedPhone
            ),
            joinedAt: clock.now,
            metadata: RecordMetadata.created(by: currentUser, at: clock.now)
        )
        do {
            try await repo.upsert(membership)
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't add \(trimmed)."
        }
    }

    /// Removes a member, unless doing so would leave the trip without an owner.
    public func removeMember(_ member: TribeMember) async {
        switch MembershipInvariants.validateRemoval(memberships: raw, target: member.id) {
        case .failure(.wouldOrphanTrip):
            errorMessage = "A trip needs at least one owner — make someone else an owner first."
            return
        case .failure:
            errorMessage = "Couldn't remove \(member.name)."
            return
        case .success:
            break
        }
        do {
            try await repo.softDelete(id: member.membershipID, by: currentUser, at: clock.now)
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't remove \(member.name)."
        }
    }

    // MARK: - Presentation

    private func present(_ memberships: [Membership]) {
        raw = memberships.filter { !$0.metadata.isDeleted }
        members = raw.map { membership in
            TribeMember(
                id: membership.travelerID,
                membershipID: membership.id,
                name: membership.profile.nickname ?? "Traveller",
                emoji: membership.profile.favoriteEmoji ?? Self.emoji(for: membership.role),
                role: membership.role,
                phoneNumber: membership.profile.phoneNumber,
                isCurrentUser: membership.travelerID == currentUser
            )
        }
    }

    /// A friendly default emoji per role, used when a member has not chosen one.
    private static func emoji(for role: TripRole) -> String {
        switch role {
        case .owner: "🧭"
        case .organizer: "🗺️"
        case .traveler: "🎒"
        case .guest: "👋"
        }
    }
}
