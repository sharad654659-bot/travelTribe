import Foundation

/// The JSON encoder/decoder used for anything that crosses the wire to Supabase — the
/// `Mutation.payload` outbox field, and the `payload` jsonb column pushed to and pulled
/// from Postgres.
///
/// Deliberately separate from the local on-disk encoder (`Mapping.swift` in
/// `TTPersistenceSwiftData`), which uses Swift's default `Date` strategy (a raw
/// seconds-since-2001 double) — fine for a store nothing outside this process reads
/// directly, but useless over the wire. This one always emits and expects ISO-8601 with
/// fractional seconds (`2027-06-12T09:30:00.000Z`), matching what the web platform's own
/// `Date.toISOString()` produces, so a payload encoded on one platform decodes cleanly on
/// the other.
public enum SyncCoding {
    // `ISO8601DateFormatter` isn't `Sendable`, so a fresh instance is built per call rather
    // than cached as shared static state — cheap relative to sync payload volume, and it
    // sidesteps the concurrency-safety question entirely rather than asserting around it.
    private static func makeFormatter() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }

    public static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(makeFormatter().string(from: date))
        }
        return encoder
    }()

    public static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            guard let date = makeFormatter().date(from: string) else {
                throw DecodingError.dataCorruptedError(
                    in: container, debugDescription: "Invalid ISO-8601 date: \(string)"
                )
            }
            return date
        }
        return decoder
    }()

    /// The same ISO-8601-with-fractional-seconds string `encoder` produces for a `Date`
    /// field, exposed directly for callers building a wire payload by hand (e.g. a sync
    /// engine assembling one column at a time) rather than encoding a whole `Codable`
    /// value.
    public static func isoString(from date: Date) -> String {
        makeFormatter().string(from: date)
    }
}
