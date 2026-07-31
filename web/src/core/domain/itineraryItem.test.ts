import { describe, expect, it } from 'vitest'
import { spansMultipleDays } from './itineraryItem'

describe('ItineraryKind', () => {
  it('flags overnight lodging as spanning multiple days', () => {
    expect(spansMultipleDays({ kind: 'lodging', details: { propertyName: 'Hotel' } })).toBe(true)
    expect(spansMultipleDays({ kind: 'restaurant' })).toBe(false)
  })
})
