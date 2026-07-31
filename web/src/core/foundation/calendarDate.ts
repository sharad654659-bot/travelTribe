import { toZonedTime, fromZonedTime } from 'date-fns-tz'

/**
 * A calendar day — year, month, day — with no time and no time zone.
 *
 * This exists because the most common bug in travel apps is an item landing on the wrong
 * day. If "Day 3 of the trip" is a `Date`, flying LA → Sydney shifts the device's zone and
 * the hotel checkout silently jumps to a different day. Trip-local days are therefore a
 * distinct type that no time zone can move.
 */
export interface CalendarDate {
  readonly year: number
  readonly month: number
  readonly day: number
}

export function isLeapYear(year: number): boolean {
  return (year % 4 === 0 && year % 100 !== 0) || year % 400 === 0
}

export function daysInMonth(year: number, month: number): number {
  switch (month) {
    case 1: case 3: case 5: case 7: case 8: case 10: case 12:
      return 31
    case 4: case 6: case 9: case 11:
      return 30
    case 2:
      return isLeapYear(year) ? 29 : 28
    default:
      return 0
  }
}

/** Fails (returns undefined) for dates that do not exist, e.g. 30 February. */
export function calendarDate(year: number, month: number, day: number): CalendarDate | undefined {
  if (month < 1 || month > 12) return undefined
  const maxDay = daysInMonth(year, month)
  if (day < 1 || day > maxDay) return undefined
  return { year, month, day }
}

export function calendarDateToString(d: CalendarDate): string {
  const y = String(d.year).padStart(4, '0')
  const m = String(d.month).padStart(2, '0')
  const day = String(d.day).padStart(2, '0')
  return `${y}-${m}-${day}`
}

export function compareCalendarDate(a: CalendarDate, b: CalendarDate): number {
  if (a.year !== b.year) return a.year - b.year
  if (a.month !== b.month) return a.month - b.month
  return a.day - b.day
}

/** Days since 1970-01-01, using Howard Hinnant's `days_from_civil`. Pure integer math. */
export function daysSinceEpoch(d: CalendarDate): number {
  let y = d.year
  y -= d.month <= 2 ? 1 : 0
  const era = Math.trunc((y >= 0 ? y : y - 399) / 400)
  const yearOfEra = y - era * 400
  const dayOfYear = Math.trunc((153 * (d.month + (d.month > 2 ? -3 : 9)) + 2) / 5) + d.day - 1
  const dayOfEra =
    yearOfEra * 365 + Math.trunc(yearOfEra / 4) - Math.trunc(yearOfEra / 100) + dayOfYear
  return era * 146_097 + dayOfEra - 719_468
}

/** Inverse of `daysSinceEpoch` (Hinnant's `civil_from_days`). */
export function calendarDateFromDaysSinceEpoch(days: number): CalendarDate {
  const z = days + 719_468
  const era = Math.trunc((z >= 0 ? z : z - 146_096) / 146_097)
  const dayOfEra = z - era * 146_097
  const yearOfEra = Math.trunc(
    (dayOfEra - Math.trunc(dayOfEra / 1_460) + Math.trunc(dayOfEra / 36_524) - Math.trunc(dayOfEra / 146_096)) / 365
  )
  const y = yearOfEra + era * 400
  const dayOfYear = dayOfEra - (365 * yearOfEra + Math.trunc(yearOfEra / 4) - Math.trunc(yearOfEra / 100))
  const monthPrime = Math.trunc((5 * dayOfYear + 2) / 153)
  const day = dayOfYear - Math.trunc((153 * monthPrime + 2) / 5) + 1
  const month = monthPrime + (monthPrime < 10 ? 3 : -9)
  const year = y + (month <= 2 ? 1 : 0)
  return { year, month, day }
}

export function addDays(d: CalendarDate, days: number): CalendarDate {
  return calendarDateFromDaysSinceEpoch(daysSinceEpoch(d) + days)
}

/** Number of days from `a` to `b`; negative if `b` is earlier. */
export function daysUntil(a: CalendarDate, b: CalendarDate): number {
  return daysSinceEpoch(b) - daysSinceEpoch(a)
}

// --- Bridging to instants (the only two functions that touch real IANA tz conversion) ---

/**
 * `toZonedTime`/`fromZonedTime` don't themselves validate the zone identifier — an
 * unknown zone silently produces an Invalid Date rather than throwing. `Intl.DateTimeFormat`
 * throws a `RangeError` for a genuinely unknown IANA identifier, so it's used as the
 * explicit validation gate here (never defaulting to the viewer's own zone on failure).
 */
function isValidTimeZone(timeZoneId: string): boolean {
  try {
    new Intl.DateTimeFormat(undefined, { timeZone: timeZoneId })
    return true
  } catch {
    return false
  }
}

/** The calendar day an instant falls on, in a specified zone. Never defaults to the
 * viewer's own zone — which day a moment belongs to is meaningless without saying "where". */
export function calendarDateFromInstant(instant: Date, timeZoneId: string): CalendarDate | undefined {
  if (!isValidTimeZone(timeZoneId)) return undefined
  const zoned = toZonedTime(instant, timeZoneId)
  return calendarDate(zoned.getFullYear(), zoned.getMonth() + 1, zoned.getDate())
}

/** Midnight at the start of this day in the given zone. */
export function startOfDay(d: CalendarDate, timeZoneId: string): Date | undefined {
  if (!isValidTimeZone(timeZoneId)) return undefined
  const naive = new Date(d.year, d.month - 1, d.day, 0, 0, 0, 0)
  return fromZonedTime(naive, timeZoneId)
}

/** An inclusive range of calendar days — the shape a trip's start and end dates take. */
export interface CalendarDateRange {
  readonly start: CalendarDate
  readonly end: CalendarDate
}

/** Fails (returns undefined) if `end` precedes `start`. */
export function calendarDateRange(
  start: CalendarDate,
  end: CalendarDate
): CalendarDateRange | undefined {
  if (compareCalendarDate(start, end) > 0) return undefined
  return { start, end }
}

/** Inclusive, so a trip starting and ending the same day lasts one day, not zero. */
export function dayCount(range: CalendarDateRange): number {
  return daysUntil(range.start, range.end) + 1
}

export function rangeContains(range: CalendarDateRange, date: CalendarDate): boolean {
  return compareCalendarDate(date, range.start) >= 0 && compareCalendarDate(date, range.end) <= 0
}

export function rangeDays(range: CalendarDateRange): CalendarDate[] {
  const count = dayCount(range)
  return Array.from({ length: count }, (_, i) => addDays(range.start, i))
}
