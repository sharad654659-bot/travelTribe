import { compareCalendarDate, rangeDays, type CalendarDate, type CalendarDateRange } from '../foundation/calendarDate'
import { compareLexoRank } from '../foundation/lexoRank'
import { compareTTID } from '../foundation/ttid'
import type { ItineraryItem } from '../domain/itineraryItem'

/** One day's worth of itinerary, ready to render as a daily agenda. */
export interface ItineraryDay {
  readonly day: CalendarDate
  readonly items: ItineraryItem[]
}

/**
 * Canonical ordering: by the drag-and-drop key first, then start time, then id.
 * `orderKey` leads so an explicit manual reordering wins over chronological order; the
 * `startsAt`/`id` tiebreaks keep the result stable even when two items share an order
 * key after a merge.
 */
export function sortItineraryItems(items: readonly ItineraryItem[]): ItineraryItem[] {
  return [...items].sort((lhs, rhs) => {
    const rankCmp = compareLexoRank(lhs.orderKey, rhs.orderKey)
    if (rankCmp !== 0) return rankCmp
    const timeCmp = lhs.startsAt.getTime() - rhs.startsAt.getTime()
    if (timeCmp !== 0) return timeCmp
    return compareTTID(lhs.id, rhs.id)
  })
}

/**
 * Buckets items into the trip's days and orders each day. Keys on each item's STORED
 * `day`, never on `startsAt` reinterpreted in the viewer's zone — otherwise a Rome
 * dinner would slide onto the wrong day for a traveller whose phone is still on New York
 * time. Empty days are included so the agenda shows "nothing planned" rather than
 * skipping the day.
 */
export function groupByDay(items: readonly ItineraryItem[], range: CalendarDateRange): ItineraryDay[] {
  const live = items.filter((i) => i.metadata.deletedAt === undefined)
  const buckets = new Map<string, ItineraryItem[]>()
  for (const item of live) {
    const key = `${item.day.year}-${item.day.month}-${item.day.day}`
    const bucket = buckets.get(key) ?? []
    bucket.push(item)
    buckets.set(key, bucket)
  }
  return rangeDays(range).map((day) => {
    const key = `${day.year}-${day.month}-${day.day}`
    return { day, items: sortItineraryItems(buckets.get(key) ?? []) }
  })
}

/** Items that fall outside the trip's date range — surfaced rather than hidden, so a
 * misfiled flight is visible instead of silently missing. */
export function itemsOutsideRange(items: readonly ItineraryItem[], range: CalendarDateRange): ItineraryItem[] {
  const outside = items.filter(
    (i) => i.metadata.deletedAt === undefined && !rangeContainsDay(range, i.day)
  )
  return sortItineraryItems(outside)
}

function rangeContainsDay(range: CalendarDateRange, day: CalendarDate): boolean {
  return compareCalendarDate(day, range.start) >= 0 && compareCalendarDate(day, range.end) <= 0
}

/** The whole timeline in order, across all days. */
export function timeline(items: readonly ItineraryItem[]): ItineraryItem[] {
  return sortItineraryItems(items.filter((i) => i.metadata.deletedAt === undefined))
}
