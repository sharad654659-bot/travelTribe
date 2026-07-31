import { initialRanks, lexoRankBetween, needsRebalancing as rankNeedsRebalancing, type LexoRank } from '../foundation/lexoRank'
import { ttidKey } from '../foundation/ttid'
import type { ItineraryItem } from '../domain/itineraryItem'
import type { ItineraryItemID } from '../domain/identifiers'
import { sortItineraryItems } from './itineraryOrganizer'

/**
 * The order key an item should take when dropped at `targetIndex` within `ordered`.
 * `ordered` is the current on-screen list EXCLUDING the item being moved. Only the moved
 * item's key changes — every other row is untouched — which is what lets two people drag
 * different items at once and have both moves survive the merge.
 *
 * `targetIndex`: 0 puts the item first; `ordered.length` puts it last.
 */
export function reorderOrderKey(targetIndex: number, ordered: readonly ItineraryItem[]): LexoRank {
  const clamped = Math.max(0, Math.min(targetIndex, ordered.length))
  const lower = clamped > 0 ? ordered[clamped - 1].orderKey : undefined
  const upper = clamped < ordered.length ? ordered[clamped].orderKey : undefined
  return lexoRankBetween(lower, upper)
}

/** Whether the list's keys have degraded enough (from repeated insertions into the same
 * gap) to warrant a rebalance. */
export function needsRebalancing(items: readonly ItineraryItem[]): boolean {
  return items.some((i) => rankNeedsRebalancing(i.orderKey))
}

/**
 * Fresh, evenly-spaced keys for an ordering whose keys have grown too long. Returns
 * id -> new-key so the caller can update each item and persist the change. The visible
 * order is preserved; only the underlying keys are refreshed.
 */
export function rebalance(items: readonly ItineraryItem[]): Map<string, { id: ItineraryItemID; key: LexoRank }> {
  const ordered = sortItineraryItems(items)
  const fresh = initialRanks(ordered.length)
  const result = new Map<string, { id: ItineraryItemID; key: LexoRank }>()
  ordered.forEach((item, i) => {
    result.set(ttidKey(item.id), { id: item.id, key: fresh[i] })
  })
  return result
}
