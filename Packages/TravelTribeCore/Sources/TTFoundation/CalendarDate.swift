import Foundation

/// A calendar day — year, month, day — with no time and no time zone.
///
/// This exists because the most common bug in travel apps is an item landing on the
/// wrong day. If "Day 3 of the trip" is modelled as a `Date`, then flying Los Angeles →
/// Sydney shifts the device's time zone and the hotel checkout silently jumps to a
/// different day; a user whose phone is on UTC sees "today" flip at 5pm local.
///
/// Trip-local days are therefore a distinct type that no time zone can move.
/// `ItineraryItem` keeps *both*: a `CalendarDate` for which day it belongs to, and an
/// absolute `Date` plus its own zone for ordering and display.
public struct CalendarDate: Hashable, Sendable, Codable, Comparable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    /// Fails for dates that do not exist, including 30 February and 29 February in a
    /// common year.
    public init?(year: Int, month: Int, day: Int) {
        guard (1...12).contains(month) else { return nil }
        guard (1...Self.daysInMonth(year: year, month: month)).contains(day) else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    public var description: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func < (lhs: CalendarDate, rhs: CalendarDate) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

// MARK: - Calendar arithmetic

extension CalendarDate {
    public static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    public static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: 31
        case 4, 6, 9, 11: 30
        case 2: isLeapYear(year) ? 29 : 28
        default: 0
        }
    }

    /// Days since 1970-01-01, using Howard Hinnant's `days_from_civil`.
    ///
    /// Pure integer arithmetic with no `Calendar` involved, so it is fast, allocation
    /// free, and — most importantly — cannot vary with the user's locale or calendar
    /// preference the way `Calendar.current` silently does.
    public var daysSinceEpoch: Int {
        var y = year
        y -= month <= 2 ? 1 : 0
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    /// Inverse of `daysSinceEpoch` (Hinnant's `civil_from_days`).
    public init(daysSinceEpoch: Int) {
        let z = daysSinceEpoch + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra =
            (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let y = yearOfEra + era * 400
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let monthPrime = (5 * dayOfYear + 2) / 153
        let d = dayOfYear - (153 * monthPrime + 2) / 5 + 1
        let m = monthPrime + (monthPrime < 10 ? 3 : -9)

        self.year = y + (m <= 2 ? 1 : 0)
        self.month = m
        self.day = d
    }

    public func adding(days: Int) -> CalendarDate {
        CalendarDate(daysSinceEpoch: daysSinceEpoch + days)
    }

    /// Number of days from `self` to `other`; negative if `other` is earlier.
    public func days(until other: CalendarDate) -> Int {
        other.daysSinceEpoch - daysSinceEpoch
    }
}

// MARK: - Bridging to instants

extension CalendarDate {
    /// The calendar day an instant falls on, *in a specified zone*.
    ///
    /// The zone is required, never defaulted to `TimeZone.current`. Which day a moment
    /// belongs to is meaningless without saying "where", and defaulting to the device's
    /// zone is precisely how items jump days mid-trip.
    public init?(instant: Date, timeZoneIdentifier: String) {
        guard let zone = TimeZone(identifier: timeZoneIdentifier) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: instant)
        guard let year = parts.year, let month = parts.month, let day = parts.day else {
            return nil
        }
        self.init(year: year, month: month, day: day)
    }

    /// Midnight at the start of this day in the given zone.
    public func startOfDay(timeZoneIdentifier: String) -> Date? {
        guard let zone = TimeZone(identifier: timeZoneIdentifier) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        return calendar.date(from: parts)
    }
}

/// An inclusive range of calendar days — the shape a trip's start and end dates take.
public struct CalendarDateRange: Hashable, Sendable, Codable {
    public let start: CalendarDate
    public let end: CalendarDate

    /// Fails if `end` precedes `start`, so an inverted trip cannot be constructed.
    public init?(start: CalendarDate, end: CalendarDate) {
        guard start <= end else { return nil }
        self.start = start
        self.end = end
    }

    /// Inclusive, so a trip starting and ending the same day lasts one day, not zero.
    public var dayCount: Int { start.days(until: end) + 1 }

    public func contains(_ date: CalendarDate) -> Bool {
        date >= start && date <= end
    }

    public var days: [CalendarDate] {
        (0..<dayCount).map { start.adding(days: $0) }
    }
}
