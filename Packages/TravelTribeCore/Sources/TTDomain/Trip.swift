import Foundation
import TTFoundation

/// A place the trip visits.
public struct Destination: Hashable, Sendable, Codable, Identifiable {
    public let id: UUID
    public var name: String
    public var countryCode: CountryCode?
    public var place: PlaceRef?
    public var arrival: CalendarDate?
    public var departure: CalendarDate?

    public init(
        id: UUID = UUID(),
        name: String,
        countryCode: CountryCode? = nil,
        place: PlaceRef? = nil,
        arrival: CalendarDate? = nil,
        departure: CalendarDate? = nil
    ) {
        self.id = id
        self.name = name
        self.countryCode = countryCode
        self.place = place
        self.arrival = arrival
        self.departure = departure
    }
}

/// A shared trip. The root object everything else hangs from.
public struct Trip: SyncableRecord {
    public let id: TripID
    public var name: String
    public var coverImage: MediaRef?
    /// Trip-local days, deliberately not `Date`. See `CalendarDate`.
    public var dateRange: CalendarDateRange
    /// IANA identifier, e.g. "Europe/Rome". The trip's own zone, independent of whatever
    /// zone each traveller's phone happens to be in.
    public var homeTimeZoneID: String
    public var destinations: [Destination]
    /// The single currency every balance is ultimately expressed in.
    ///
    /// There must be exactly one. "Do I owe €40 or $43?" answered differently on two
    /// screens destroys trust faster than almost any other bug.
    public var baseCurrency: Currency
    public var budget: Money?
    public var summary: String
    public var isArchived: Bool
    public var isFavorite: Bool
    /// A WhatsApp group invite link (`https://chat.whatsapp.com/…`), if the group keeps its
    /// main chat there. WhatsApp exposes no API to embed or mirror a group, so the app can
    /// only deep-link out to it; this stores that link. Optional and Codable, so existing
    /// stored trips decode with `nil`.
    public var groupChatLink: String?
    public var metadata: RecordMetadata

    public init(
        id: TripID,
        name: String,
        coverImage: MediaRef? = nil,
        dateRange: CalendarDateRange,
        homeTimeZoneID: String,
        destinations: [Destination] = [],
        baseCurrency: Currency,
        budget: Money? = nil,
        summary: String = "",
        isArchived: Bool = false,
        isFavorite: Bool = false,
        groupChatLink: String? = nil,
        metadata: RecordMetadata
    ) {
        self.id = id
        self.name = name
        self.coverImage = coverImage
        self.dateRange = dateRange
        self.homeTimeZoneID = homeTimeZoneID
        self.destinations = destinations
        self.baseCurrency = baseCurrency
        self.budget = budget
        self.summary = summary
        self.isArchived = isArchived
        self.isFavorite = isFavorite
        self.groupChatLink = groupChatLink
        self.metadata = metadata
    }

    public static func merge(_ lhs: Trip, _ rhs: Trip) -> Trip {
        mergeLastWriterWins(lhs, rhs)
    }
}

extension Trip {
    public var dayCount: Int { dateRange.dayCount }

    /// Whole days until departure, relative to the trip's own zone rather than the
    /// viewer's — so two travellers in different countries see the same countdown.
    public func daysUntilDeparture(now: Date) -> Int? {
        guard let today = CalendarDate(instant: now, timeZoneIdentifier: homeTimeZoneID) else {
            return nil
        }
        return today.days(until: dateRange.start)
    }

    public func isUnderway(now: Date) -> Bool {
        guard let today = CalendarDate(instant: now, timeZoneIdentifier: homeTimeZoneID) else {
            return false
        }
        return dateRange.contains(today)
    }
}

// MARK: - Roles

/// Ordered by privilege, lowest first, so `>=` expresses "at least this powerful".
public enum TripRole: String, Sendable, Codable, CaseIterable, Comparable {
    case guest
    case traveler
    case organizer
    case owner

    private var rank: Int {
        switch self {
        case .guest: 0
        case .traveler: 1
        case .organizer: 2
        case .owner: 3
        }
    }

    public static func < (lhs: TripRole, rhs: TripRole) -> Bool {
        lhs.rank < rhs.rank
    }
}

/// A playful role label shown next to a traveller's avatar.
public enum TravelRoleLabel: Hashable, Sendable, Codable {
    case chiefNavigator
    case budgetBoss
    case memoryMaker
    case foodHunter
    case coffeeAddict
    case shoppingExpert
    case partyStarter
    case roadTripCaptain
    case custom(String)

    public var emoji: String {
        switch self {
        case .chiefNavigator: "🧭"
        case .budgetBoss: "💰"
        case .memoryMaker: "📷"
        case .foodHunter: "🍕"
        case .coffeeAddict: "☕"
        case .shoppingExpert: "🛍️"
        case .partyStarter: "🎉"
        case .roadTripCaptain: "🚗"
        case .custom: "⭐"
        }
    }

    public var title: String {
        switch self {
        case .chiefNavigator: "Chief Navigator"
        case .budgetBoss: "Budget Boss"
        case .memoryMaker: "Memory Maker"
        case .foodHunter: "Food Hunter"
        case .coffeeAddict: "Coffee Addict"
        case .shoppingExpert: "Shopping Expert"
        case .partyStarter: "Party Starter"
        case .roadTripCaptain: "Road Trip Captain"
        case .custom(let value): value
        }
    }

    public static let presets: [TravelRoleLabel] = [
        .chiefNavigator, .budgetBoss, .memoryMaker, .foodHunter,
        .coffeeAddict, .shoppingExpert, .partyStarter, .roadTripCaptain,
    ]
}

/// How a traveller presents themselves *on one particular trip*.
///
/// Per-trip rather than per-account: the spec calls for a different avatar per trip, and
/// the same person can reasonably be "Budget Boss" on the family holiday and "Party
/// Starter" on the stag weekend.
public struct TripProfile: Hashable, Sendable, Codable {
    public var nickname: String?
    public var avatar: MediaRef?
    public var favoriteEmoji: String?
    public var countryFlag: CountryCode?
    public var travelRole: TravelRoleLabel?
    /// The member's phone number in international form (e.g. "+39 06 1234 5678"). Used to
    /// start a 1:1 WhatsApp/message chat with them. Optional and Codable, so existing
    /// stored memberships decode with `nil`.
    public var phoneNumber: String?

    public init(
        nickname: String? = nil,
        avatar: MediaRef? = nil,
        favoriteEmoji: String? = nil,
        countryFlag: CountryCode? = nil,
        travelRole: TravelRoleLabel? = nil,
        phoneNumber: String? = nil
    ) {
        self.nickname = nickname
        self.avatar = avatar
        self.favoriteEmoji = favoriteEmoji
        self.countryFlag = countryFlag
        self.travelRole = travelRole
        self.phoneNumber = phoneNumber
    }
}

/// Links a traveller to a trip, carrying their role and per-trip persona.
public struct Membership: SyncableRecord {
    public let id: MembershipID
    public let tripID: TripID
    public let travelerID: TravelerID
    public var role: TripRole
    public var profile: TripProfile
    public var joinedAt: Date
    public var metadata: RecordMetadata

    public init(
        id: MembershipID,
        tripID: TripID,
        travelerID: TravelerID,
        role: TripRole,
        profile: TripProfile = TripProfile(),
        joinedAt: Date,
        metadata: RecordMetadata
    ) {
        self.id = id
        self.tripID = tripID
        self.travelerID = travelerID
        self.role = role
        self.profile = profile
        self.joinedAt = joinedAt
        self.metadata = metadata
    }

    public static func merge(_ lhs: Membership, _ rhs: Membership) -> Membership {
        // Callers must re-assert the "trip always has an owner" invariant after merging
        // a set of memberships; it cannot be enforced by looking at one record alone.
        mergeLastWriterWins(lhs, rhs)
    }
}

/// A person, independent of any trip.
public struct Traveler: SyncableRecord {
    public let id: TravelerID
    public var displayName: String
    public var email: String?
    public var avatar: MediaRef?
    public var homeCountry: CountryCode?
    public var preferredCurrency: Currency?
    public var preferredLanguage: String?
    public var metadata: RecordMetadata

    public init(
        id: TravelerID,
        displayName: String,
        email: String? = nil,
        avatar: MediaRef? = nil,
        homeCountry: CountryCode? = nil,
        preferredCurrency: Currency? = nil,
        preferredLanguage: String? = nil,
        metadata: RecordMetadata
    ) {
        self.id = id
        self.displayName = displayName
        self.email = email
        self.avatar = avatar
        self.homeCountry = homeCountry
        self.preferredCurrency = preferredCurrency
        self.preferredLanguage = preferredLanguage
        self.metadata = metadata
    }

    public static func merge(_ lhs: Traveler, _ rhs: Traveler) -> Traveler {
        mergeLastWriterWins(lhs, rhs)
    }
}
