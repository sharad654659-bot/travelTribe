import { describe, expect, it } from 'vitest'
import { date, day, initialRanks, item } from '../test-support/itineraryFixtures'
import { findConflicts, hasConflicts } from './conflictDetector'

describe('Conflict detection', () => {
  it('flags overlapping activities', () => {
    const ranks = initialRanks(2)
    const lunch = item({
      title: 'Lunch', day: day(10), start: date('2027-06-10T12:00:00Z'),
      end: date('2027-06-10T13:30:00Z'), order: ranks[0],
    })
    const tour = item({
      title: 'Tour', day: day(10), start: date('2027-06-10T13:00:00Z'),
      end: date('2027-06-10T15:00:00Z'), order: ranks[1],
    })
    expect(hasConflicts([lunch, tour])).toBe(true)
    expect(findConflicts([lunch, tour]).length).toBe(1)
  })

  it('does not flag back-to-back items that merely touch', () => {
    const ranks = initialRanks(2)
    const first = item({
      title: 'Museum', day: day(10), start: date('2027-06-10T10:00:00Z'),
      end: date('2027-06-10T11:00:00Z'), order: ranks[0],
    })
    const second = item({
      title: 'Lunch', day: day(10), start: date('2027-06-10T11:00:00Z'),
      end: date('2027-06-10T12:00:00Z'), order: ranks[1],
    })
    expect(hasConflicts([first, second])).toBe(false)
  })

  it('does not flag a hotel stay against everything scheduled during it', () => {
    const ranks = initialRanks(2)
    const stay = item({
      title: 'Hotel', kind: { kind: 'lodging', details: { propertyName: 'Grand' } },
      day: day(10), start: date('2027-06-10T14:00:00Z'), end: date('2027-06-13T10:00:00Z'),
      order: ranks[0],
    })
    const dinner = item({
      title: 'Dinner', day: day(10), start: date('2027-06-10T19:00:00Z'),
      end: date('2027-06-10T21:00:00Z'), order: ranks[1],
    })
    expect(hasConflicts([stay, dinner])).toBe(false)
  })

  it('reports conflicts identically regardless of input order', () => {
    const ranks = initialRanks(2)
    const a = item({
      title: 'A', day: day(10), start: date('2027-06-10T12:00:00Z'),
      end: date('2027-06-10T14:00:00Z'), order: ranks[0],
    })
    const b = item({
      title: 'B', day: day(10), start: date('2027-06-10T13:00:00Z'),
      end: date('2027-06-10T15:00:00Z'), order: ranks[1],
    })
    expect(findConflicts([a, b])).toEqual(findConflicts([b, a]))
  })
})
