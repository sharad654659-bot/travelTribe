import { describe, expect, it } from 'vitest'
import {
  addDays,
  calendarDate,
  calendarDateFromDaysSinceEpoch,
  calendarDateFromInstant,
  calendarDateRange,
  calendarDateToString,
  daysInMonth,
  daysSinceEpoch,
  daysUntil,
  dayCount,
  isLeapYear,
  rangeContains,
  rangeDays,
} from './calendarDate'

describe('CalendarDate — construction', () => {
  it('rejects invalid dates', () => {
    expect(calendarDate(2027, 2, 30)).toBeUndefined()
    expect(calendarDate(2027, 13, 1)).toBeUndefined()
    expect(calendarDate(2027, 0, 1)).toBeUndefined()
    expect(calendarDate(2027, 4, 31)).toBeUndefined()
    expect(calendarDate(2027, 1, 0)).toBeUndefined()
  })

  it('follows the full Gregorian leap-year rule, including century cases', () => {
    expect(isLeapYear(2024)).toBe(true)
    expect(isLeapYear(2000)).toBe(true)
    expect(isLeapYear(2023)).toBe(false)
    expect(isLeapYear(1900)).toBe(false)

    expect(calendarDate(2024, 2, 29)).toBeDefined()
    expect(calendarDate(2000, 2, 29)).toBeDefined()
    expect(calendarDate(1900, 2, 29)).toBeUndefined()
    expect(calendarDate(2023, 2, 29)).toBeUndefined()
  })

  it('daysInMonth matches the standard table', () => {
    expect(daysInMonth(2027, 1)).toBe(31)
    expect(daysInMonth(2027, 4)).toBe(30)
    expect(daysInMonth(2024, 2)).toBe(29)
    expect(daysInMonth(2023, 2)).toBe(28)
  })
})

describe('CalendarDate — epoch arithmetic', () => {
  it('round-trips across two centuries', () => {
    for (let offset = -40_000; offset <= 40_000; offset += 7) {
      const date = calendarDateFromDaysSinceEpoch(offset)
      expect(daysSinceEpoch(date)).toBe(offset)
      expect(calendarDate(date.year, date.month, date.day)).toBeDefined()
    }
  })

  it('treats the Unix epoch as day zero', () => {
    const epoch = calendarDate(1970, 1, 1)!
    expect(daysSinceEpoch(epoch)).toBe(0)
  })

  it('crosses month and year boundaries', () => {
    const newYearEve = calendarDate(2027, 12, 31)!
    expect(calendarDateToString(addDays(newYearEve, 1))).toBe('2028-01-01')

    const leapDayEve = calendarDate(2024, 2, 28)!
    expect(calendarDateToString(addDays(leapDayEve, 1))).toBe('2024-02-29')

    const commonYearFeb = calendarDate(2023, 2, 28)!
    expect(calendarDateToString(addDays(commonYearFeb, 1))).toBe('2023-03-01')
  })

  it('computes signed distance between dates', () => {
    const start = calendarDate(2027, 6, 1)!
    const end = calendarDate(2027, 6, 15)!
    expect(daysUntil(start, end)).toBe(14)
    expect(daysUntil(end, start)).toBe(-14)
  })
})

describe('CalendarDate — instant bridging', () => {
  it('places one instant on different days either side of the date line', () => {
    // The bug this type exists to prevent: an item filed under the wrong day because the
    // device's time zone changed mid-trip.
    const instant = new Date(1_812_938_400 * 1000) // 2027-06-14T02:00:00Z

    const sydney = calendarDateFromInstant(instant, 'Australia/Sydney')!
    const losAngeles = calendarDateFromInstant(instant, 'America/Los_Angeles')!

    expect(calendarDateToString(sydney)).toBe('2027-06-14')
    expect(calendarDateToString(losAngeles)).toBe('2027-06-13')
    expect(sydney).not.toEqual(losAngeles)
  })

  it('fails rather than defaulting for an unknown time zone identifier', () => {
    expect(calendarDateFromInstant(new Date(), 'Mars/Olympus')).toBeUndefined()
  })
})

describe('CalendarDateRange', () => {
  it('is inclusive of both endpoints', () => {
    const start = calendarDate(2027, 6, 1)!
    const end = calendarDate(2027, 6, 10)!
    const range = calendarDateRange(start, end)!

    expect(dayCount(range)).toBe(10)
    expect(rangeDays(range).length).toBe(10)
    expect(rangeContains(range, start)).toBe(true)
    expect(rangeContains(range, end)).toBe(true)
    expect(rangeContains(range, addDays(end, 1))).toBe(false)

    const sameDay = calendarDateRange(start, start)!
    expect(dayCount(sameDay)).toBe(1)
  })

  it('rejects an inverted range', () => {
    const start = calendarDate(2027, 6, 10)!
    const end = calendarDate(2027, 6, 1)!
    expect(calendarDateRange(start, end)).toBeUndefined()
  })
})
