import TTFoundation

// Phantom tags. Each gives `TTID` a distinct type, so an expense identifier cannot be
// passed where a trip identifier is expected — a mistake that with a bare `UUID`
// compiles cleanly and simply returns `nil` at runtime.

public enum TripTag: Sendable {}
public enum TravelerTag: Sendable {}
public enum MembershipTag: Sendable {}
public enum ItineraryItemTag: Sendable {}
public enum SuggestionTag: Sendable {}
public enum VoteTag: Sendable {}
public enum CommentTag: Sendable {}
public enum ExpenseTag: Sendable {}
public enum SettlementTag: Sendable {}
public enum ChatMessageTag: Sendable {}
public enum MediaTag: Sendable {}
public enum MutationTag: Sendable {}

public typealias TripID = TTID<TripTag>
public typealias TravelerID = TTID<TravelerTag>
public typealias MembershipID = TTID<MembershipTag>
public typealias ItineraryItemID = TTID<ItineraryItemTag>
public typealias SuggestionID = TTID<SuggestionTag>
public typealias VoteID = TTID<VoteTag>
public typealias CommentID = TTID<CommentTag>
public typealias ExpenseID = TTID<ExpenseTag>
public typealias SettlementID = TTID<SettlementTag>
public typealias ChatMessageID = TTID<ChatMessageTag>
public typealias MediaID = TTID<MediaTag>
public typealias MutationID = TTID<MutationTag>

/// A handle to a photo, receipt scan, or avatar.
///
/// Deliberately opaque: the domain never holds `UIImage` or raw `Data`. Keeping pixels
/// out of the entities is what lets these types stay `Sendable` value types, keeps
/// records small enough to sync cheaply, and makes swapping local files for a CDN a
/// change in one layer.
public struct MediaRef: Hashable, Sendable, Codable {
    public let id: MediaID
    /// Populated once the asset has been uploaded; `nil` while it exists only on device.
    public let remoteURL: String?
    public let contentType: String

    public init(id: MediaID, remoteURL: String? = nil, contentType: String) {
        self.id = id
        self.remoteURL = remoteURL
        self.contentType = contentType
    }
}

/// A point on the map, stored as plain coordinates.
///
/// Not an `MKMapItem`: MapKit types are neither `Sendable` nor `Codable`, and pulling
/// MapKit into the domain would make the whole core untestable without an iOS SDK.
public struct PlaceRef: Hashable, Sendable, Codable {
    public let name: String
    public let latitude: Double
    public let longitude: Double
    public let address: String?
    /// Provider identifier (Apple or Google), kept for deep links and refreshes.
    public let externalID: String?

    public init(
        name: String,
        latitude: Double,
        longitude: Double,
        address: String? = nil,
        externalID: String? = nil
    ) {
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.address = address
        self.externalID = externalID
    }
}

/// An ISO 3166-1 alpha-2 country code.
///
/// The code is stored rather than a flag emoji, because the glyph is derived
/// presentation: storing "🇮🇹" loses the ability to sort, localise a country name, or
/// look up a dialling code or currency.
public struct CountryCode: RawRepresentable, Hashable, Sendable, Codable,
                           Comparable, CustomStringConvertible {
    public let rawValue: String

    public init?(rawValue: String) {
        let normalized = rawValue.uppercased()
        guard normalized.count == 2,
              normalized.unicodeScalars.allSatisfy({ (65...90).contains($0.value) })
        else { return nil }
        self.rawValue = normalized
    }

    /// Regional-indicator pair, e.g. "IT" → 🇮🇹.
    public var flagEmoji: String {
        String(String.UnicodeScalarView(
            rawValue.unicodeScalars.compactMap { Unicode.Scalar($0.value + 127_397) }
        ))
    }

    public var description: String { rawValue }

    public static func < (lhs: CountryCode, rhs: CountryCode) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
