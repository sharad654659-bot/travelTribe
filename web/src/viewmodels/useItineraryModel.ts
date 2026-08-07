import { useLiveQuery } from 'dexie-react-hooks'
import { useMemo, useState } from 'react'
import { calendarDateRange, compareCalendarDate } from '../core/foundation/calendarDate'
import { ttidKey } from '../core/foundation/ttid'
import { findConflicts } from '../core/itinerary-engine/conflictDetector'
import { groupByDay, type ItineraryDay } from '../core/itinerary-engine/itineraryOrganizer'
import type { ItineraryItemID, TravelerID, TripID } from '../core/domain/identifiers'
import { ItineraryRepository } from '../data/repositories/itineraryRepository'
import { orderKeyForTime, type ItineraryDraft } from './itineraryDraft'
import { makeItineraryItem } from './itineraryDraft'
import { useCurrentTravelerID } from './currentTravelerContext'

const itineraryRepository = new ItineraryRepository()

/** Drives the itinerary tab: the grouped agenda, conflict flags, and mutations. */
export function useItineraryModel(tripID: TripID) {
  const author = useCurrentTravelerID()
  const items = useLiveQuery(() => itineraryRepository.items(tripID), [tripID])
  const [errorMessage, setErrorMessage] = useState<string | undefined>(undefined)

  const loaded = items !== undefined

  const days: ItineraryDay[] = useMemo(() => {
    if (items === undefined) return []
    const live = items.filter((i) => i.metadata.deletedAt === undefined)
    if (live.length === 0) return []
    const dayValues = live.map((i) => i.day)
    const earliest = dayValues.reduce((a, b) => (compareCalendarDate(a, b) <= 0 ? a : b))
    const latest = dayValues.reduce((a, b) => (compareCalendarDate(a, b) >= 0 ? a : b))
    const range = calendarDateRange(earliest, latest)
    if (range === undefined) return []
    return groupByDay(items, range)
  }, [items])

  const conflictIDs: Set<string> = useMemo(() => {
    if (items === undefined) return new Set()
    const conflicts = findConflicts(items)
    const ids = new Set<string>()
    for (const c of conflicts) {
      ids.add(ttidKey(c.first))
      ids.add(ttidKey(c.second))
    }
    return ids
  }, [items])

  function hasConflict(id: ItineraryItemID): boolean {
    return conflictIDs.has(ttidKey(id))
  }

  const isEmpty = days.every((d) => d.items.length === 0)

  /** Creates or updates an item, placing it at the correct position in time. */
  async function save(draft: ItineraryDraft): Promise<boolean> {
    if (draft.title.trim().length === 0) {
      setErrorMessage('Give this plan a title.')
      return false
    }
    // Place against the repository's authoritative list, not the `items` live-query
    // snapshot: that snapshot lags a step during a rapid burst of saves (React state
    // doesn't update between two save() calls in the same tick), and placing against a
    // stale list drops a neighbour and appends the new item at the end instead of
    // slotting it in by time. Mirrors the native ItineraryModel fix.
    const existing = await itineraryRepository.items(tripID)
    const orderKey = orderKeyForTime(draft.startsAt, existing, draft.id)
    const item = makeItineraryItem(draft, orderKey, author, new Date())
    try {
      await itineraryRepository.upsert(item)
      setErrorMessage(undefined)
      return true
    } catch {
      setErrorMessage("Couldn't save this plan.")
      return false
    }
  }

  async function remove(id: ItineraryItemID): Promise<void> {
    try {
      await itineraryRepository.softDelete(id, author, new Date())
      setErrorMessage(undefined)
    } catch {
      setErrorMessage("Couldn't remove this plan.")
    }
  }

  return { days, conflictIDs, hasConflict, loaded, isEmpty, errorMessage, save, delete: remove, items: items ?? [] }
}

export { itineraryRepository }
export type { TravelerID }
