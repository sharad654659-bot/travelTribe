import Foundation
import Testing

@testable import TTDomain
@testable import TTFoundation

/// Shared fixtures for the domain tests.
enum Fixture {
    static let clock = FixedClock(iso8601: "2027-06-01T12:00:00Z")!

    static func traveler(_ seed: UInt64) -> TravelerID {
        var rng = SplitMix64(seed: seed)
        return TravelerID.generate(millisecondsSinceEpoch: 1_800_000_000_000, using: &rng)
    }

    static func trip(_ seed: UInt64) -> TripID {
        var rng = SplitMix64(seed: seed &+ 10_000)
        return TripID.generate(millisecondsSinceEpoch: 1_800_000_000_000, using: &rng)
    }

    static func date(_ iso: String) -> Date {
        FixedClock(iso8601: iso)!.now
    }

    static func day(_ year: Int, _ month: Int, _ day: Int) -> CalendarDate {
        CalendarDate(year: year, month: month, day: day)!
    }

    static let alice = traveler(1)
    static let bob = traveler(2)
    static let carol = traveler(3)

    static func metadata(by author: TravelerID, lamport: UInt64, deleted: Bool = false)
        -> RecordMetadata {
        var meta = RecordMetadata.created(by: author, at: clock.now)
        meta.lamport = lamport
        if deleted { meta.deletedAt = clock.now }
        return meta
    }

    static func sampleTrip(name: String, lamport: UInt64, by author: TravelerID = alice) -> Trip {
        Trip(
            id: trip(99),
            name: name,
            dateRange: CalendarDateRange(start: day(2027, 6, 10), end: day(2027, 6, 20))!,
            homeTimeZoneID: "Europe/Rome",
            baseCurrency: .eur,
            metadata: metadata(by: author, lamport: lamport)
        )
    }
}

// SplitMix64 lives in the TTFoundation test target; redeclare a copy here since test
// targets do not share code.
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

@Suite("Record metadata")
struct RecordMetadataTests {

    @Test("A local edit advances the logical clock")
    func touchAdvancesLamport() {
        var meta = RecordMetadata.created(by: Fixture.alice, at: Fixture.clock.now)
        #expect(meta.lamport == 1)

        meta.touch(by: Fixture.bob, at: Fixture.clock.now)
        #expect(meta.lamport == 2)
        #expect(meta.lastModifiedBy == Fixture.bob)
    }

    @Test("Deletion is a tombstone, not destruction")
    func deletionIsSoft() {
        var meta = RecordMetadata.created(by: Fixture.alice, at: Fixture.clock.now)
        #expect(!meta.isDeleted)

        meta.markDeleted(by: Fixture.alice, at: Fixture.clock.now)
        #expect(meta.isDeleted)
        #expect(meta.lamport == 2)
    }

    @Test("Observing a remote clock keeps the local one ahead of it")
    func observeRemoteClock() {
        var meta = RecordMetadata.created(by: Fixture.alice, at: Fixture.clock.now)
        meta.observe(remoteLamport: 50)
        meta.touch(by: Fixture.alice, at: Fixture.clock.now)
        #expect(meta.lamport == 51)
    }
}

@Suite("Last-writer-wins merge")
struct MergeTests {

    @Test("The higher logical clock wins, regardless of wall-clock time")
    func higherLamportWins() {
        // The stale edit deliberately carries a *later* wall-clock timestamp, as it would
        // from a phone whose clock is set wrong. Lamport ordering must ignore that.
        var stale = Fixture.sampleTrip(name: "Stale name", lamport: 3)
        stale.metadata.lastModifiedAt = Fixture.date("2099-01-01T00:00:00Z")
        let fresh = Fixture.sampleTrip(name: "Fresh name", lamport: 5)

        #expect(Trip.merge(stale, fresh).name == "Fresh name")
        #expect(Trip.merge(fresh, stale).name == "Fresh name")
    }

    @Test("Merge is commutative")
    func mergeIsCommutative() {
        let a = Fixture.sampleTrip(name: "A", lamport: 4)
        let b = Fixture.sampleTrip(name: "B", lamport: 7)
        #expect(Trip.merge(a, b) == Trip.merge(b, a))
    }

    @Test("Merge is idempotent")
    func mergeIsIdempotent() {
        let a = Fixture.sampleTrip(name: "A", lamport: 4)
        #expect(Trip.merge(a, a) == a)
    }

    @Test("Equal clocks break the tie deterministically on the editor's id")
    func equalLamportTieBreak() {
        // Same lamport, different authors: both devices must pick the *same* winner, or
        // they never converge. The rule is a fixed total order on the author id.
        let byAlice = Fixture.sampleTrip(name: "Alice", lamport: 5, by: Fixture.alice)
        let byBob = Fixture.sampleTrip(name: "Bob", lamport: 5, by: Fixture.bob)

        let winner = Fixture.alice > Fixture.bob ? "Alice" : "Bob"
        #expect(Trip.merge(byAlice, byBob).name == winner)
        #expect(Trip.merge(byBob, byAlice).name == winner)
    }

    @Test("A delete is not lost to a concurrent edit at the same clock")
    func deletePreferredAtEqualClock() {
        var deleted = Fixture.sampleTrip(name: "Gone", lamport: 5)
        deleted.metadata.deletedAt = Fixture.clock.now
        var edited = Fixture.sampleTrip(name: "Edited", lamport: 5)
        edited.metadata.lastModifiedBy = deleted.metadata.lastModifiedBy  // force full tie

        #expect(Trip.merge(deleted, edited).metadata.isDeleted)
        #expect(Trip.merge(edited, deleted).metadata.isDeleted)
    }
}

@Suite("Domain value semantics")
struct DomainValueTests {

    @Test("Country codes derive their flag from the stored code")
    func countryFlag() throws {
        let italy = try #require(CountryCode(rawValue: "it"))
        #expect(italy.rawValue == "IT")
        #expect(italy.flagEmoji == "🇮🇹")

        let japan = try #require(CountryCode(rawValue: "JP"))
        #expect(japan.flagEmoji == "🇯🇵")
    }

    @Test("Roles order by privilege")
    func roleOrdering() {
        #expect(TripRole.guest < TripRole.traveler)
        #expect(TripRole.traveler < TripRole.organizer)
        #expect(TripRole.organizer < TripRole.owner)
        #expect(TripRole.allCases.sorted() == [.guest, .traveler, .organizer, .owner])
    }

    @Test("Countdown is computed in the trip's own time zone")
    func departureCountdown() {
        let trip = Fixture.sampleTrip(name: "Rome", lamport: 1)
        // Trip starts 2027-06-10 (Europe/Rome). From 2027-06-01 that is 9 days out.
        let now = Fixture.date("2027-06-01T12:00:00Z")
        #expect(trip.daysUntilDeparture(now: now) == 9)
    }

    @Test("A trip knows when it is underway")
    func tripUnderway() {
        let trip = Fixture.sampleTrip(name: "Rome", lamport: 1)
        #expect(!trip.isUnderway(now: Fixture.date("2027-06-01T12:00:00Z")))
        #expect(trip.isUnderway(now: Fixture.date("2027-06-15T12:00:00Z")))
        #expect(!trip.isUnderway(now: Fixture.date("2027-07-01T12:00:00Z")))
    }

    @Test("Split methods expose participants in canonical order without duplicates")
    func splitParticipantsCanonical() {
        let method = SplitMethod.equal(participants: [
            Fixture.carol, Fixture.alice, Fixture.bob, Fixture.alice,
        ])
        let expected = [Fixture.alice, Fixture.bob, Fixture.carol].sorted()
        #expect(method.participants == expected)
    }

    @Test("Vote identity is one per person per suggestion")
    func voteIdentity() {
        var rng = SplitMix64(seed: 500)
        let suggestion = SuggestionID.generate(millisecondsSinceEpoch: 1, using: &rng)

        let up = Vote(id: .generate(), suggestionID: suggestion, travelerID: Fixture.alice,
                      value: .up, metadata: Fixture.metadata(by: Fixture.alice, lamport: 1))
        let changed = Vote(id: .generate(), suggestionID: suggestion, travelerID: Fixture.alice,
                           value: .down, metadata: Fixture.metadata(by: Fixture.alice, lamport: 2))
        let other = Vote(id: .generate(), suggestionID: suggestion, travelerID: Fixture.bob,
                         value: .up, metadata: Fixture.metadata(by: Fixture.bob, lamport: 1))

        #expect(up.identityKey == changed.identityKey)
        #expect(up.identityKey != other.identityKey)
    }

    @Test("Overnight lodging is flagged as spanning days")
    func lodgingSpansDays() {
        let lodging = ItineraryKind.lodging(LodgingDetails(propertyName: "Hotel"))
        #expect(lodging.spansMultipleDays)
        #expect(!ItineraryKind.restaurant.spansMultipleDays)
    }

    @Test("Records survive a Codable round-trip")
    func codableRoundTrip() throws {
        let trip = Fixture.sampleTrip(name: "Round trip", lamport: 3)
        let encoded = try JSONEncoder().encode(trip)
        let decoded = try JSONDecoder().decode(Trip.self, from: encoded)
        #expect(decoded == trip)
    }
}
