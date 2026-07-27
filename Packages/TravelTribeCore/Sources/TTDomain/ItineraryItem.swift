import Foundation
import TTFoundation

public struct FlightDetails: Hashable, Sendable, Codable {
    public var airline: String
    public var flightNumber: String
    public var departureAirport: String
    public var arrivalAirport: String
    public var confirmationCode: String?
    public var seat: String?

    public init(
        airline: String,
        flightNumber: String,
        departureAirport: String,
        arrivalAirport: String,
        confirmationCode: String? = nil,
        seat: String? = nil
    ) {
        self.airline = airline
        self.flightNumber = flightNumber
        self.departureAirport = departureAirport
        self.arrivalAirport = arrivalAirport
        self.confirmationCode = confirmationCode
        self.seat = seat
    }
}

public struct LodgingDetails: Hashable, Sendable, Codable {
    public var propertyName: String
    public var confirmationCode: String?
    public var roomType: String?
    public var checkInTime: String?
    public var checkOutTime: String?

    public init(
        propertyName: String,
        confirmationCode: String? = nil,
        roomType: String? = nil,
        checkInTime: String? = nil,
        checkOutTime: String? = nil
    ) {
        self.propertyName = propertyName
        self.confirmationCode = confirmationCode
        self.roomType = roomType
        self.checkInTime = checkInTime
        self.checkOutTime = checkOutTime
    }
}

public struct TransportDetails: Hashable, Sendable, Codable {
    public var operatorName: String
    public var reference: String?
    public var origin: String?
    public var destination: String?

    public init(
        operatorName: String,
        reference: String? = nil,
        origin: String? = nil,
        destination: String? = nil
    ) {
        self.operatorName = operatorName
        self.reference = reference
        self.origin = origin
        self.destination = destination
    }
}

/// What kind of thing an itinerary entry is.
///
/// Free time is a real case, not the absence of one: a group needs to be able to block
/// out an unplanned afternoon so nobody schedules over it.
public enum ItineraryKind: Hashable, Sendable, Codable {
    case flight(FlightDetails)
    case lodging(LodgingDetails)
    case carRental(TransportDetails)
    case cruise(TransportDetails)
    case train(TransportDetails)
    case activity
    case restaurant
    case shopping
    case attraction
    case freeTime

    public var emoji: String {
        switch self {
        case .flight: "✈️"
        case .lodging: "🏨"
        case .carRental: "🚗"
        case .cruise: "🛳️"
        case .train: "🚆"
        case .activity: "🎯"
        case .restaurant: "🍽️"
        case .shopping: "🛍️"
        case .attraction: "🗺️"
        case .freeTime: "🌤️"
        }
    }

    public var label: String {
        switch self {
        case .flight: "Flight"
        case .lodging: "Stay"
        case .carRental: "Car rental"
        case .cruise: "Cruise"
        case .train: "Train"
        case .activity: "Activity"
        case .restaurant: "Restaurant"
        case .shopping: "Shopping"
        case .attraction: "Attraction"
        case .freeTime: "Free time"
        }
    }

    /// Overnight stays legitimately span days and must not be reported as clashing with
    /// everything scheduled during them.
    public var spansMultipleDays: Bool {
        if case .lodging = self { return true }
        return false
    }
}

/// One entry on the shared itinerary.
public struct ItineraryItem: SyncableRecord {
    public let id: ItineraryItemID
    public let tripID: TripID
    public var kind: ItineraryKind
    public var title: String

    /// The absolute instant, for ordering and for "what's next".
    public var startsAt: Date
    public var endsAt: Date?

    /// The item's *own* zone — a flight lands in a different one from where it took off,
    /// and a Rome dinner is at 8pm Rome time regardless of where the viewer is standing.
    public var timeZoneID: String

    /// Which trip day this belongs to. Stored, not derived, so it cannot drift when a
    /// traveller's phone changes zone mid-trip.
    public var day: CalendarDate

    public var place: PlaceRef?
    public var cost: Money?
    public var notes: String

    /// The tribe members taking part in this item (e.g. who's on the Colosseum tour).
    /// Empty means "the whole tribe / unspecified". Optional-by-default via the initializer
    /// and Codable, so existing stored items decode with no participants.
    public var participants: [TravelerID]

    /// Fractional index for drag-and-drop. Moving one item rewrites only that item.
    public var orderKey: LexoRank

    /// Set when this item was promoted from a group suggestion, so the UI can credit
    /// whoever proposed it.
    public var originSuggestionID: SuggestionID?

    public var metadata: RecordMetadata

    public init(
        id: ItineraryItemID,
        tripID: TripID,
        kind: ItineraryKind,
        title: String,
        startsAt: Date,
        endsAt: Date? = nil,
        timeZoneID: String,
        day: CalendarDate,
        place: PlaceRef? = nil,
        cost: Money? = nil,
        notes: String = "",
        participants: [TravelerID] = [],
        orderKey: LexoRank,
        originSuggestionID: SuggestionID? = nil,
        metadata: RecordMetadata
    ) {
        self.id = id
        self.tripID = tripID
        self.kind = kind
        self.title = title
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.timeZoneID = timeZoneID
        self.day = day
        self.place = place
        self.cost = cost
        self.notes = notes
        self.participants = participants
        self.orderKey = orderKey
        self.originSuggestionID = originSuggestionID
        self.metadata = metadata
    }

    private enum CodingKeys: String, CodingKey {
        case id, tripID, kind, title, startsAt, endsAt, timeZoneID, day
        case place, cost, notes, participants, orderKey, originSuggestionID, metadata
    }

    /// Custom decoder so items stored before `participants` existed still load — the field
    /// simply defaults to empty. Encoding stays synthesized.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(ItineraryItemID.self, forKey: .id)
        tripID = try c.decode(TripID.self, forKey: .tripID)
        kind = try c.decode(ItineraryKind.self, forKey: .kind)
        title = try c.decode(String.self, forKey: .title)
        startsAt = try c.decode(Date.self, forKey: .startsAt)
        endsAt = try c.decodeIfPresent(Date.self, forKey: .endsAt)
        timeZoneID = try c.decode(String.self, forKey: .timeZoneID)
        day = try c.decode(CalendarDate.self, forKey: .day)
        place = try c.decodeIfPresent(PlaceRef.self, forKey: .place)
        cost = try c.decodeIfPresent(Money.self, forKey: .cost)
        notes = try c.decode(String.self, forKey: .notes)
        participants = try c.decodeIfPresent([TravelerID].self, forKey: .participants) ?? []
        orderKey = try c.decode(LexoRank.self, forKey: .orderKey)
        originSuggestionID = try c.decodeIfPresent(SuggestionID.self, forKey: .originSuggestionID)
        metadata = try c.decode(RecordMetadata.self, forKey: .metadata)
    }

    public static func merge(_ lhs: ItineraryItem, _ rhs: ItineraryItem) -> ItineraryItem {
        mergeLastWriterWins(lhs, rhs)
    }
}

extension ItineraryItem {
    /// Treats a missing end as a zero-length instant.
    public var effectiveEnd: Date { endsAt ?? startsAt }

    public var duration: TimeInterval { effectiveEnd.timeIntervalSince(startsAt) }

    /// Whether two entries occupy overlapping time.
    ///
    /// Touching endpoints do not overlap: a 10:00–11:00 museum visit followed by an
    /// 11:00 lunch is a schedule, not a conflict.
    public func overlaps(_ other: ItineraryItem) -> Bool {
        startsAt < other.effectiveEnd && other.startsAt < effectiveEnd
    }
}
