import { describe, expect, it } from 'vitest'
import { compareLexoRank, lexoRank, lexoRankBetween, needsRebalancing as rankNeedsRebalancing, initialRanks as rawInitialRanks } from '../foundation/lexoRank'
import { ttidKey } from '../foundation/ttid'
import { day, date, initialRanks, item } from '../test-support/itineraryFixtures'
import { sortItineraryItems } from './itineraryOrganizer'
import { needsRebalancing, rebalance, reorderOrderKey } from './reorderPlanner'
import type { ItineraryItem } from '../domain/itineraryItem'

function makeItems(count: number): ItineraryItem[] {
  const ranks = initialRanks(count)
  return Array.from({ length: count }, (_, index) =>
    item({ title: `Item ${index}`, day: day(10), start: date('2027-06-10T09:00:00Z'), order: ranks[index] })
  )
}

describe('ReorderPlanner', () => {
  it('yields a key strictly between two items when dropping between them', () => {
    const list = makeItems(3)
    const ordered = sortItineraryItems(list)
    // Move something to index 1 (between item 0 and item 1).
    const key = reorderOrderKey(1, [ordered[0], ordered[2]])
    expect(compareLexoRank(ordered[0].orderKey, key)).toBeLessThan(0)
    expect(compareLexoRank(key, ordered[2].orderKey)).toBeLessThan(0)
  })

  it('produces keys before the first and after the last when dropping at the ends', () => {
    const ordered = sortItineraryItems(makeItems(3))
    const firstKey = reorderOrderKey(0, ordered)
    const lastKey = reorderOrderKey(ordered.length, ordered)
    expect(compareLexoRank(firstKey, ordered[0].orderKey)).toBeLessThan(0)
    expect(compareLexoRank(ordered[ordered.length - 1].orderKey, lastKey)).toBeLessThan(0)
  })

  it('eventually trips the rebalance flag under repeated insertion into one gap', () => {
    let lower = rawInitialRanks(2)[0]
    const upper = rawInitialRanks(2)[1]
    let tripped = false
    for (let i = 0; i < 400; i++) {
      lower = lexoRankBetween(lower, upper)
      if (rankNeedsRebalancing(lower)) {
        tripped = true
        break
      }
    }
    expect(tripped).toBe(true)
  })

  it('preserves visible order and clears long keys when rebalancing', () => {
    const longKeys = [
      lexoRank('A000000000000000000000000000000001')!,
      lexoRank('A000000000000000000000000000000002')!,
      lexoRank('A000000000000000000000000000000003')!,
    ]
    const list = Array.from({ length: 3 }, (_, index) =>
      item({ title: `Item ${index}`, day: day(10), start: date('2027-06-10T09:00:00Z'), order: longKeys[index] })
    )
    expect(needsRebalancing(list)).toBe(true)

    const fresh = rebalance(list)
    const rebalanced = list.map((it) => ({ ...it, orderKey: fresh.get(ttidKey(it.id))!.key }))

    const before = sortItineraryItems(list).map((i) => ttidKey(i.id))
    const after = sortItineraryItems(rebalanced).map((i) => ttidKey(i.id))
    expect(before).toEqual(after)
    expect(needsRebalancing(rebalanced)).toBe(false)
  })
})
