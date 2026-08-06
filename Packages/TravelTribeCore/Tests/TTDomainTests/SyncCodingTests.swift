import Foundation
import Testing

@testable import TTDomain
@testable import TTFoundation

/// `SyncCoding` is what every payload crossing the wire to Supabase goes through — a
/// round-trip failure here would silently corrupt synced data (most likely dates, since
/// that's the exact bug this coder exists to avoid: Swift's default `Date` strategy is a
/// raw double, not readable JSON, and won't decode what the web platform's
/// `Date.toISOString()` produces).
@Suite("Sync wire-format coding")
struct SyncCodingTests {

    @Test("A Date round-trips through the sync coder with sub-second precision intact")
    func dateRoundTrip() throws {
        let original = Date(timeIntervalSince1970: 1_800_000_123.456)
        let data = try SyncCoding.encoder.encode(["at": original])
        let decoded = try SyncCoding.decoder.decode([String: Date].self, from: data)
        // ISO-8601 with fractional seconds is millisecond precision, not full double precision.
        #expect(abs(decoded["at"]!.timeIntervalSince1970 - original.timeIntervalSince1970) < 0.001)
    }

    @Test("The encoded date is a human-readable ISO-8601 string, not a raw number")
    func dateEncodesAsISO8601String() throws {
        let data = try SyncCoding.encoder.encode(["at": Fixture.date("2027-06-12T09:30:00Z")])
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains("2027-06-12T09:30:00"))
    }

    @Test("A Trip round-trips through the sync coder")
    func tripRoundTrip() throws {
        let trip = Fixture.sampleTrip(name: "Italy Adventure", lamport: 3)
        let data = try SyncCoding.encoder.encode(trip)
        let decoded = try SyncCoding.decoder.decode(Trip.self, from: data)
        #expect(decoded.id == trip.id)
        #expect(decoded.name == trip.name)
        #expect(decoded.metadata.lamport == trip.metadata.lamport)
        #expect(decoded.metadata.createdAt == trip.metadata.createdAt)
    }

    @Test("A ChatMessage round-trips through the sync coder")
    func chatMessageRoundTrip() throws {
        let message = ChatMessage(
            id: Fixture.trip(1).reinterpretedAsChatMessageID(),
            tripID: Fixture.trip(1),
            authorID: Fixture.alice,
            body: "So excited for Rome!",
            sentAt: Date(timeIntervalSince1970: 1_812_100_200.500),
            metadata: Fixture.metadata(by: Fixture.alice, lamport: 1)
        )
        let data = try SyncCoding.encoder.encode(message)
        let decoded = try SyncCoding.decoder.decode(ChatMessage.self, from: data)
        #expect(decoded.id == message.id)
        #expect(decoded.body == message.body)
        #expect(abs(decoded.sentAt.timeIntervalSince1970 - message.sentAt.timeIntervalSince1970) < 0.001)
    }

    @Test("A Traveler round-trips through the sync coder")
    func travelerRoundTrip() throws {
        let traveler = Traveler(
            id: Fixture.alice,
            displayName: "Alex",
            metadata: Fixture.metadata(by: Fixture.alice, lamport: 1)
        )
        let data = try SyncCoding.encoder.encode(traveler)
        let decoded = try SyncCoding.decoder.decode(Traveler.self, from: data)
        #expect(decoded.id == traveler.id)
        #expect(decoded.displayName == traveler.displayName)
    }
}

extension TripID {
    /// Test-only convenience: any TTID's raw bits are valid for any tag, so this just
    /// gives `chatMessageRoundTrip` a distinct, deterministic id without needing a
    /// dedicated `Fixture.chatMessage(_:)` generator for one test.
    fileprivate func reinterpretedAsChatMessageID() -> ChatMessageID {
        ChatMessageID(high: high, low: low)
    }
}
