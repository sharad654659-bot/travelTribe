import { describe, expect, it } from 'vitest'
import { deterministicId } from '../../core/test-support/deterministicIds'
import { toWireValue } from './wirePayload'
import { ttidToString } from '../../core/foundation/ttid'
import type { TravelerID } from '../../core/domain/identifiers'

describe('toWireValue', () => {
  it('converts a TTID to its uuid string', () => {
    const id = deterministicId<'Traveler'>(1n) as TravelerID
    expect(toWireValue(id)).toBe(ttidToString(id))
  })

  it('converts a top-level bigint to a plain number', () => {
    expect(toWireValue(42n)).toBe(42)
  })

  it('leaves a Date untouched', () => {
    const date = new Date('2027-06-12T09:30:00.500Z')
    expect(toWireValue(date)).toBe(date)
  })

  it('recurses through nested objects, converting TTIDs and bigints at any depth', () => {
    const id = deterministicId<'Traveler'>(2n) as TravelerID
    const result = toWireValue({
      title: 'Dinner',
      paidBy: id,
      metadata: { lamport: 5n, lastModifiedBy: id },
    }) as Record<string, unknown>

    expect(result.title).toBe('Dinner')
    expect(result.paidBy).toBe(ttidToString(id))
    const metadata = result.metadata as Record<string, unknown>
    expect(metadata.lamport).toBe(5)
    expect(metadata.lastModifiedBy).toBe(ttidToString(id))
  })

  it('recurses through arrays', () => {
    const a = deterministicId<'Traveler'>(3n) as TravelerID
    const b = deterministicId<'Traveler'>(4n) as TravelerID
    expect(toWireValue([a, b])).toEqual([ttidToString(a), ttidToString(b)])
  })

  it('drops the TTID phantom __tag key when recursing through a plain object', () => {
    const result = toWireValue({ __tag: undefined, high: 1n, low: 2n })
    // The whole object IS a TTID shape, so it should be converted directly, not recursed into.
    expect(typeof result).toBe('string')
  })
})
