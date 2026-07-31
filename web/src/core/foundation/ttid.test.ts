import { describe, expect, it } from 'vitest'
import { SplitMix64 } from '../test-support/splitMix64'
import type { RandomSource } from './ttid'
import {
  compareTTID,
  generateTTID,
  ttidFromString,
  ttidTimestampMilliseconds,
  ttidToString,
  ttidVersion,
} from './ttid'

/** Draws each call's randomness from a fresh SplitMix64 tick, mirroring the Swift suite's
 * `RandomNumberGenerator.next()` being called once per random field. */
class SplitMix64RandomSource implements RandomSource {
  private readonly rng: SplitMix64
  constructor(rng: SplitMix64) {
    this.rng = rng
  }
  nextBits(bits: number): bigint {
    const mask = (1n << BigInt(bits)) - 1n
    return this.rng.next() & mask
  }
}

type TestTag = 'Test'

describe('TTID', () => {
  it('carries version 7 and the correct variant', () => {
    const random = new SplitMix64RandomSource(new SplitMix64(42n))
    const id = generateTTID<TestTag>(1_700_000_000_000n, random)

    expect(ttidVersion(id)).toBe(7)
    expect(id.low >> 62n).toBe(0b10n)
    expect(ttidTimestampMilliseconds(id)).toBe(1_700_000_000_000n)
  })

  it('sorts by creation time', () => {
    const random = new SplitMix64RandomSource(new SplitMix64(1n))
    const earlier = generateTTID<TestTag>(1000n, random)
    const later = generateTTID<TestTag>(2000n, random)

    expect(compareTTID(earlier, later)).toBeLessThan(0)
    expect(compareTTID(later, earlier)).toBeGreaterThan(0)
  })

  it('produces distinct identifiers from the same millisecond', () => {
    const random = new SplitMix64RandomSource(new SplitMix64(7n))
    const seen = new Set<string>()
    for (let i = 0; i < 5000; i++) {
      const id = generateTTID<TestTag>(1_700_000_000_000n, random)
      seen.add(ttidToString(id))
    }
    expect(seen.size).toBe(5000)
  })

  it('round-trips through its string form', () => {
    const random = new SplitMix64RandomSource(new SplitMix64(3n))
    const id = generateTTID<TestTag>(1_700_000_000_000n, random)
    const str = ttidToString(id)

    expect(str.length).toBe(36)
    expect(str.split('-').length - 1).toBe(4)

    const parsed = ttidFromString<TestTag>(str)!
    expect(parsed).toEqual(id)
  })

  it('rejects malformed identifier strings', () => {
    expect(ttidFromString('not-a-uuid')).toBeUndefined()
    expect(ttidFromString('')).toBeUndefined()
    expect(ttidFromString('z'.repeat(32))).toBeUndefined()
  })

  it('produces well-formed identifiers from the system clock', () => {
    const id = generateTTID<TestTag>(BigInt(Date.now()), { nextBits: (bits) => (1n << BigInt(bits)) - 1n })
    expect(ttidVersion(id)).toBe(7)
    expect(ttidTimestampMilliseconds(id)).toBeGreaterThan(1_600_000_000_000n)
  })
})
