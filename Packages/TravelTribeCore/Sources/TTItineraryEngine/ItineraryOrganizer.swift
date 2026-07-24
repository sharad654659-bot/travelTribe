import Foundation
import TTDomain
import TTFoundation

/// One day's worth of itinerary, ready to render as a daily agenda.
public struct ItineraryDay: Sendable, Equatable {
    public let day: CalendarDate
    public let items: [ItineraryItem]

    public init(day: CalendarDate, items: [ItineraryItem]) {
        self.day = day
        self.items = items
    }
}

/// Groups, orders, and conflict-checks itinerary items. Pure functions over value types.
public enum ItineraryOrganizer {

    /// Buckets items into the trip's days and orders each day.
    ///
    /// Bucketing keys on each item's stored `day` (a `CalendarDate`), never on its
    /// absolute `startsAt` reinterpreted in the viewer's zone — otherwise a Rome dinner
    /// would slide onto the wrong day for a traveller whose phone is still on New York
    /// time. Empty days are included so the agenda shows "nothing planned" rather than
    /// skipping the day.
    public static func groupByDay(
        _ items: [ItineraryItem],
        across range: CalendarDateRange
    ) -> [ItineraryDay] {
        let live = items.filter { !$0.metadata.isDeleted }
        var buckets: [CalendarDate: [ItineraryItem]] = [:]
        for item in live {
            buckets[item.day, default: []].append(item)
        }
        return range.days.map { day in
            ItineraryDay(day: day, items: sorted(buckets[day] ?? []))
        }
    }

    /// Items that fall outside the trip's date range — surfaced rather than hidden, so a
    /// misfiled flight is visible instead of silently missing.
    public static func itemsOutsideRange(
        _ items: [ItineraryItem],
        range: CalendarDateRange
    ) -> [ItineraryItem] {
        sorted(items.filter { !$0.metadata.isDeleted && !range.contains($0.day) })
    }

    /// Canonical ordering: by the drag-and-drop key first, then start time, then id.
    ///
    /// `orderKey` leads so an explicit manual reordering wins over chronological order;
    /// the `startsAt` and `id` tiebreaks keep the result stable and identical on every
    /// device even when two items share an order key after a merge.
    public static func sorted(_ items: [ItineraryItem]) -> [ItineraryItem] {
        items.sorted { lhs, rhs in
            if lhs.orderKey != rhs.orderKey { return lhs.orderKey < rhs.orderKey }
            if lhs.startsAt != rhs.startsAt { return lhs.startsAt < rhs.startsAt }
            return lhs.id < rhs.id
        }
    }

    /// The whole timeline in order, across all days.
    public static func timeline(_ items: [ItineraryItem]) -> [ItineraryItem] {
        sorted(items.filter { !$0.metadata.isDeleted })
    }
}
