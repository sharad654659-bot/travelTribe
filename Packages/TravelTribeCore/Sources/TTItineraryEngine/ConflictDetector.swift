import Foundation
import TTDomain

/// A pair of itinerary items whose times overlap.
public struct ScheduleConflict: Sendable, Equatable {
    public let first: ItineraryItemID
    public let second: ItineraryItemID

    public init(first: ItineraryItemID, second: ItineraryItemID) {
        self.first = first
        self.second = second
    }
}

/// Finds double-booked time in an itinerary.
public enum ConflictDetector {

    /// All overlapping pairs.
    ///
    /// Multi-day items (a hotel stay) are excluded, because a stay legitimately overlaps
    /// everything scheduled during it and reporting all of those would bury the real
    /// clashes — two activities booked for the same afternoon.
    ///
    /// Uses a sweep line: sort by start, then only compare an item against those that
    /// began before it ended. That keeps the common case near linear instead of checking
    /// every pair.
    public static func conflicts(in items: [ItineraryItem]) -> [ScheduleConflict] {
        let candidates = items
            .filter { !$0.metadata.isDeleted && !$0.kind.spansMultipleDays }
            .sorted { $0.startsAt < $1.startsAt }

        var conflicts: [ScheduleConflict] = []
        var active: [ItineraryItem] = []

        for item in candidates {
            // Drop everything that has already finished by the time this one starts.
            active.removeAll { $0.effectiveEnd <= item.startsAt }
            for other in active where other.overlaps(item) {
                // Order the pair by id so the same conflict is reported identically
                // regardless of input order.
                let pair = other.id < item.id
                    ? ScheduleConflict(first: other.id, second: item.id)
                    : ScheduleConflict(first: item.id, second: other.id)
                conflicts.append(pair)
            }
            active.append(item)
        }
        return conflicts
    }

    public static func hasConflicts(in items: [ItineraryItem]) -> Bool {
        !conflicts(in: items).isEmpty
    }
}
