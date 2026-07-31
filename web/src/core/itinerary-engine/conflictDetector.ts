import { compareTTID } from '../foundation/ttid'
import { effectiveEnd, itemsOverlap, spansMultipleDays, type ItineraryItem } from '../domain/itineraryItem'
import type { ItineraryItemID } from '../domain/identifiers'

/** A pair of itinerary items whose times overlap. */
export interface ScheduleConflict {
  readonly first: ItineraryItemID
  readonly second: ItineraryItemID
}

/**
 * All overlapping pairs. Multi-day items (a hotel stay) are excluded, since a stay
 * legitimately overlaps everything scheduled during it — including those would bury the
 * real clashes.
 *
 * Uses a sweep line: sort by start, only compare an item against those that began before
 * it ended. Keeps the common case near-linear instead of checking every pair.
 */
export function findConflicts(items: readonly ItineraryItem[]): ScheduleConflict[] {
  const candidates = items
    .filter((i) => i.metadata.deletedAt === undefined && !spansMultipleDays(i.kind))
    .slice()
    .sort((a, b) => a.startsAt.getTime() - b.startsAt.getTime())

  const conflicts: ScheduleConflict[] = []
  let active: ItineraryItem[] = []

  for (const item of candidates) {
    // Drop everything that has already finished by the time this one starts.
    active = active.filter((a) => effectiveEnd(a).getTime() > item.startsAt.getTime())
    for (const other of active) {
      if (!itemsOverlap(other, item)) continue
      // Order the pair by id so the same conflict is reported identically regardless of
      // input order.
      const otherFirst = compareTTID(other.id, item.id) < 0
      conflicts.push(
        otherFirst ? { first: other.id, second: item.id } : { first: item.id, second: other.id }
      )
    }
    active.push(item)
  }
  return conflicts
}

export function hasConflicts(items: readonly ItineraryItem[]): boolean {
  return findConflicts(items).length > 0
}
