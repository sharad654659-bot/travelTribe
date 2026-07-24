import Foundation

/// A 128-bit, time-ordered, client-generated identifier (UUID version 7), tagged with a
/// phantom type so identifiers for different entities cannot be confused.
///
/// Two properties matter here:
///
/// 1. **Client-generated.** A trip is planned on a plane and in hotels with no signal.
///    Waiting for a server to assign an ID is exactly what local-first forbids, and
///    random UUIDs generated on three phones must never collide.
/// 2. **Time-ordered.** The timestamp occupies the high bits, so sorting by ID sorts by
///    creation time for free, and rows written to SQLite land next to each other instead
///    of scattering across the B-tree.
///
/// The `Tag` parameter is never stored. It exists so `TTID<TripTag>` and `TTID<ExpenseTag>`
/// are different types: passing an expense ID to `trip(id:)` becomes a compile error
/// rather than a lookup that returns `nil` at runtime.
public struct TTID<Tag: Sendable>: Hashable, Sendable, Comparable, CustomStringConvertible {
    public let high: UInt64
    public let low: UInt64

    public init(high: UInt64, low: UInt64) {
        self.high = high
        self.low = low
    }

    /// Milliseconds since the Unix epoch, read back out of the high 48 bits.
    public var timestampMilliseconds: UInt64 { high >> 16 }

    /// The UUID version nibble. 7 for identifiers this type generated.
    public var version: UInt8 { UInt8((high >> 12) & 0xF) }

    /// Sorts by the full 128-bit value, which puts the timestamp first.
    public static func < (lhs: TTID<Tag>, rhs: TTID<Tag>) -> Bool {
        lhs.high == rhs.high ? lhs.low < rhs.low : lhs.high < rhs.high
    }
}

// MARK: - Generation

extension TTID {
    /// Builds a UUIDv7 from an explicit timestamp and random source.
    ///
    /// Both inputs are injected rather than read from the environment, so tests can
    /// produce byte-identical identifiers instead of asserting on values that change
    /// every run.
    ///
    /// Layout: 48 bits timestamp | 4 bits version | 12 bits random | 2 bits variant |
    /// 62 bits random.
    public static func generate(
        millisecondsSinceEpoch: UInt64,
        using generator: inout some RandomNumberGenerator
    ) -> TTID<Tag> {
        let timestamp = millisecondsSinceEpoch & 0xFFFF_FFFF_FFFF
        let randomA = generator.next() & 0x0FFF
        let high = (timestamp << 16) | (UInt64(0x7) << 12) | randomA

        let randomB = generator.next() & 0x3FFF_FFFF_FFFF_FFFF
        let low = (UInt64(0b10) << 62) | randomB

        return TTID(high: high, low: low)
    }

    public static func generate(
        at instant: Date,
        using generator: inout some RandomNumberGenerator
    ) -> TTID<Tag> {
        let milliseconds = UInt64(max(0, (instant.timeIntervalSince1970 * 1_000).rounded()))
        return generate(millisecondsSinceEpoch: milliseconds, using: &generator)
    }

    /// Generates using the system clock and system randomness.
    public static func generate() -> TTID<Tag> {
        var generator = SystemRandomNumberGenerator()
        return generate(at: Date(), using: &generator)
    }
}

// MARK: - Text

extension TTID {
    /// Canonical 8-4-4-4-12 lowercase hex form.
    public var uuidString: String {
        let group1 = String(format: "%08x", UInt32(truncatingIfNeeded: high >> 32))
        let group2 = String(format: "%04x", UInt16(truncatingIfNeeded: high >> 16))
        let group3 = String(format: "%04x", UInt16(truncatingIfNeeded: high))
        let group4 = String(format: "%04x", UInt16(truncatingIfNeeded: low >> 48))
        let group5 = String(format: "%012llx", low & 0xFFFF_FFFF_FFFF)
        return "\(group1)-\(group2)-\(group3)-\(group4)-\(group5)"
    }

    public var description: String { uuidString }

    public init?(uuidString: String) {
        let hex = uuidString.replacingOccurrences(of: "-", with: "")
        guard hex.count == 32 else { return nil }
        let midpoint = hex.index(hex.startIndex, offsetBy: 16)
        guard let high = UInt64(hex[..<midpoint], radix: 16),
              let low = UInt64(hex[midpoint...], radix: 16)
        else { return nil }
        self.init(high: high, low: low)
    }
}

// MARK: - Codable

extension TTID: Codable {
    /// Encoded as the canonical UUID string rather than two integers, so stored data and
    /// any future API payload stay readable and interoperable.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let value = TTID<Tag>(uuidString: text) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "'\(text)' is not a well-formed UUID"
            )
        }
        self = value
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(uuidString)
    }
}
