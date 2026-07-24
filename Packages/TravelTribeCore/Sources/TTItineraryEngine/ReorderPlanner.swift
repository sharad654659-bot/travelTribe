import TTDomain
import TTFoundation

/// Computes the new order key when an item is dragged to a new position.
public enum ReorderPlanner {

    /// The order key an item should take when dropped at `targetIndex` within `ordered`.
    ///
    /// `ordered` is the current on-screen list *excluding the item being moved*. Only the
    /// moved item's key changes — every other row is untouched — which is what lets two
    /// people drag different items at the same time and have both moves survive the merge.
    ///
    /// - Parameter targetIndex: 0 puts the item first; `ordered.count` puts it last.
    public static func orderKey(
        droppingAt targetIndex: Int,
        within ordered: [ItineraryItem]
    ) -> LexoRank {
        let clamped = max(0, min(targetIndex, ordered.count))
        let lower = clamped > 0 ? ordered[clamped - 1].orderKey : nil
        let upper = clamped < ordered.count ? ordered[clamped].orderKey : nil
        return LexoRank.between(lower, upper)
    }

    /// Whether the list's keys have degraded enough (from repeated insertions into the
    /// same gap) to warrant a rebalance.
    public static func needsRebalancing(_ items: [ItineraryItem]) -> Bool {
        items.contains { $0.orderKey.needsRebalancing }
    }

    /// Fresh, evenly-spaced keys for an ordering whose keys have grown too long.
    ///
    /// Returns id→new-key so the caller can update each item and persist the change. The
    /// visible order is preserved; only the underlying keys are refreshed.
    public static func rebalance(_ items: [ItineraryItem]) -> [ItineraryItemID: LexoRank] {
        let ordered = ItineraryOrganizer.sorted(items)
        let fresh = LexoRank.rebalanced(count: ordered.count)
        var result: [ItineraryItemID: LexoRank] = [:]
        for (item, key) in zip(ordered, fresh) {
            result[item.id] = key
        }
        return result
    }
}
