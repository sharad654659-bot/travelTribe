import Foundation
import TTDomain
import TTFoundation

/// Deterministic id generation for tests and previews.
///
/// A struct with an explicit seed rather than a shared counter, so it never becomes the
/// nonisolated mutable global that Swift 6 strict concurrency forbids — and so every run
/// produces identical ids.
public struct DeterministicIDs {
    private var rng: SplitMix64

    public init(seed: UInt64) {
        rng = SplitMix64(seed: seed)
    }

    public mutating func next<Tag>() -> TTID<Tag> {
        TTID<Tag>.generate(millisecondsSinceEpoch: 1_800_000_000_000, using: &rng)
    }
}

/// Seedable PRNG, re-exported for test targets that need reproducible randomness.
public struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Ready-made domain objects for tests, previews, and the SwiftUI sample data.
public enum SampleData {
    public static let clock = FixedClock(iso8601: "2027-06-01T12:00:00Z")!

    public static func traveler(_ seed: UInt64, name: String) -> Traveler {
        var ids = DeterministicIDs(seed: seed)
        return Traveler(
            id: ids.next(),
            displayName: name,
            preferredCurrency: .eur,
            metadata: RecordMetadata.created(by: ids.next(), at: clock.now)
        )
    }

    /// A complete sample trip with members, itinerary, suggestions, and expenses.
    public static func italyTrip() -> Trip {
        var ids = DeterministicIDs(seed: 1)
        let owner: TravelerID = ids.next()
        let tripID: TripID = ids.next()
        let coverImageID: MediaID = ids.next()
        return Trip(
            id: tripID,
            name: "Italy Adventure 2027",
            coverImage: MediaRef(
                id: coverImageID,
                remoteURL: "https://images.unsplash.com/photo-1552832230-c0197dd311b5?auto=format&fit=crop&w=1200&q=80",
                contentType: "image/jpeg"
            ),
            dateRange: CalendarDateRange(
                start: CalendarDate(year: 2027, month: 6, day: 10)!,
                end: CalendarDate(year: 2027, month: 6, day: 20)!
            )!,
            homeTimeZoneID: "Europe/Rome",
            destinations: [
                Destination(name: "Rome", countryCode: CountryCode(rawValue: "IT")),
                Destination(name: "Florence", countryCode: CountryCode(rawValue: "IT")),
                Destination(name: "Venice", countryCode: CountryCode(rawValue: "IT")),
            ],
            baseCurrency: .eur,
            budget: Money(minorUnits: 500_000, currency: .eur),
            summary: "Ten days across Rome, Florence, and Venice.",
            metadata: RecordMetadata.created(by: owner, at: clock.now)
        )
    }
}
