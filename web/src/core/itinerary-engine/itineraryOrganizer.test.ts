import { describe, expect, it } from 'vitest'
import { calendarDateRange } from '../foundation/calendarDate'
import { compareCalendarDate } from '../foundation/calendarDate'
import { day, date, initialRanks, item, range } from '../test-support/itineraryFixtures'
import { groupByDay, itemsOutsideRange, sortItineraryItems } from './itineraryOrganizer'

describe('Itinerary grouping', () => {
  it('includes every day in range, even empty ones', () => {
    const ranks = initialRanks(2)
    const items = [
      item({ title: 'Colosseum', day: day(10), start: date('2027-06-10T09:00:00Z'), order: ranks[0] }),
      item({ title: 'Vatican', day: day(12), start: date('2027-06-12T09:00:00Z'), order: ranks[1] }),
    ]
    const days = groupByDay(items, range)
    expect(days.length).toBe(5) // 10..14 inclusive
    expect(days[0].items.length).toBe(1)
    expect(days[1].items.length).toBe(0) // day 11
    expect(days[2].items.length).toBe(1)
  })

  it("files items by their stored day, immune to the viewer's time zone", () => {
    // The item is stored as belonging to 2027-06-13 with a start instant that, in some
    // other zone, lands on the 12th. Bucketing must honour the stored day.
    const rank = initialRanks(1)[0]
    const sydneyItem = item({
      title: 'Sydney Opera House',
      day: day(13),
      start: date('2027-06-12T20:00:00Z'), // 2027-06-13 06:00 in Sydney
      tz: 'Australia/Sydney',
      order: rank,
    })
    const narrowRange = calendarDateRange(day(12), day(13))!
    const days = groupByDay([sydneyItem], narrowRange)

    expect(days.find((d) => compareCalendarDate(d.day, day(12)) === 0)?.items.length).toBe(0)
    expect(days.find((d) => compareCalendarDate(d.day, day(13)) === 0)?.items.length).toBe(1)
  })

  it('omits deleted items', () => {
    const ranks = initialRanks(2)
    const items = [
      item({ title: 'Live', day: day(10), start: date('2027-06-10T09:00:00Z'), order: ranks[0] }),
      item({ title: 'Gone', day: day(10), start: date('2027-06-10T10:00:00Z'), order: ranks[1], deleted: true }),
    ]
    const days = groupByDay(items, range)
    expect(days[0].items.map((i) => i.title)).toEqual(['Live'])
  })

  it('surfaces misfiled items outside the range rather than hiding them', () => {
    const rank = initialRanks(1)[0]
    const stray = item({ title: 'Wrong month', day: day(28), start: date('2027-06-28T09:00:00Z'), order: rank })
    expect(itemsOutsideRange([stray], range).length).toBe(1)
  })

  it('orders by the drag key, then time, then id', () => {
    const ranks = initialRanks(3)
    // Deliberately out of chronological order to prove orderKey wins.
    const a = item({ title: 'A', day: day(10), start: date('2027-06-10T15:00:00Z'), order: ranks[0] })
    const b = item({ title: 'B', day: day(10), start: date('2027-06-10T09:00:00Z'), order: ranks[1] })
    const c = item({ title: 'C', day: day(10), start: date('2027-06-10T12:00:00Z'), order: ranks[2] })

    const sorted = sortItineraryItems([c, a, b])
    expect(sorted.map((i) => i.title)).toEqual(['A', 'B', 'C'])
  })
})
