import Foundation

/// Supplies the current instant.
///
/// Named `TTClock` rather than `Clock` to avoid colliding with the standard library's
/// protocol of that name, which models elapsed time rather than wall-clock date.
///
/// Time is injected everywhere below the view layer. Reading `Date()` directly inside
/// domain logic makes tests depend on when they run — "countdown to departure" and
/// "is this expense settled" become untestable, and start failing at midnight or in a
/// different time zone on CI.
public protocol TTClock: Sendable {
    var now: Date { get }
}

public struct SystemClock: TTClock {
    public init() {}
    public var now: Date { Date() }
}

/// A clock frozen at a chosen instant, for tests and previews.
public struct FixedClock: TTClock {
    public let now: Date

    public init(now: Date) {
        self.now = now
    }

    /// Convenience for readable fixtures: `FixedClock(iso: "2027-06-14T09:30:00Z")`.
    public init?(iso8601: String) {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        guard let parsed = formatter.date(from: iso8601) else { return nil }
        self.now = parsed
    }
}
