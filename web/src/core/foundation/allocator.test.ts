import { describe, expect, it } from 'vitest'
import { allocate, allocateMoney, AllocationError, canonicalOrder, stableRoundRobin } from './allocator'
import { Currencies, USD } from './currency'
import { money } from './money'
import { SplitMix64 } from '../test-support/splitMix64'

describe('allocate — the central invariant', () => {
  it('shares always sum to exactly the total', () => {
    const rng = new SplitMix64(0x5eed1234abcd0001n)
    for (let i = 0; i < 2000; i++) {
      const participantCount = Number(rng.next() % 8n) + 1
      const total = (rng.next() % 10_000_000n) - 5_000_000n
      const weights = Array.from({ length: participantCount }, () => rng.next() % 100n)
      if (!weights.some((w) => w > 0n)) continue

      const shares = allocate(total, weights)

      expect(shares.length).toBe(weights.length)
      expect(shares.reduce((a, b) => a + b, 0n)).toBe(total)
    }
  })

  it('zero-weight participants receive nothing, even as rounding leftovers', () => {
    const rng = new SplitMix64(99n)
    for (let i = 0; i < 500; i++) {
      const total = rng.next() % 100_000n
      const weights = [0n, (rng.next() % 50n) + 1n, 0n, (rng.next() % 50n) + 1n, 0n]

      const shares = allocate(total, weights)

      expect(shares[0]).toBe(0n)
      expect(shares[2]).toBe(0n)
      expect(shares[4]).toBe(0n)
      expect(shares.reduce((a, b) => a + b, 0n)).toBe(total)
    }
  })
})

describe('allocate — determinism', () => {
  it('identical inputs produce identical output, every time', () => {
    const weights = [1n, 1n, 1n, 1n, 1n, 1n, 1n]
    const first = allocate(1000n, weights)
    for (let i = 0; i < 200; i++) {
      expect(allocate(1000n, weights)).toEqual(first)
    }
  })

  it('permuting participants permutes the shares correspondingly', () => {
    const weights = [5n, 3n, 2n]
    const forward = allocate(1000n, weights)
    const reversed = allocate(1000n, [...weights].reverse())

    expect(forward).toEqual([...reversed].reverse())
    expect(forward.reduce((a, b) => a + b, 0n)).toBe(1000n)
  })
})

describe('allocate — known values', () => {
  it('$10.00 split three ways gives one person the extra cent', () => {
    expect(allocate(1000n, [1n, 1n, 1n])).toEqual([334n, 333n, 333n])
  })

  it('negative totals mirror positive totals exactly', () => {
    const positive = allocate(1000n, [1n, 1n, 1n])
    const negative = allocate(-1000n, [1n, 1n, 1n])
    expect(negative).toEqual(positive.map((s) => -s))
    expect(negative.reduce((a, b) => a + b, 0n)).toBe(-1000n)
  })

  it('weighted split honours proportions', () => {
    expect(allocate(10_000n, [50n, 30n, 20n])).toEqual([5000n, 3000n, 2000n])
  })
})

describe('allocate — remainder policy', () => {
  it('round-robin rotates who receives the leftover unit', () => {
    const weights = [1n, 1n, 1n]
    const atZero = allocate(1000n, weights, stableRoundRobin(0n))
    const atOne = allocate(1000n, weights, stableRoundRobin(1n))

    expect(atZero).not.toEqual(atOne)
    expect(atZero.reduce((a, b) => a + b, 0n)).toBe(1000n)
    expect(atOne.reduce((a, b) => a + b, 0n)).toBe(1000n)
  })

  it('round-robin is still fully reproducible for a given seed', () => {
    const weights = [1n, 1n, 1n, 1n]
    const first = allocate(1002n, weights, stableRoundRobin(7n))
    for (let i = 0; i < 100; i++) {
      expect(allocate(1002n, weights, stableRoundRobin(7n))).toEqual(first)
    }
  })
})

describe('allocate — edge cases', () => {
  it('very large totals do not overflow (bigint has no such limit)', () => {
    const veryLarge = 2n ** 100n
    const shares = allocate(veryLarge, [1_000_000n, 1_000_000n])
    expect(shares.reduce((a, b) => a + b, 0n)).toBe(veryLarge)
  })

  it('single participant receives the whole total', () => {
    expect(allocate(777n, [3n])).toEqual([777n])
  })

  it('zero total allocates zero to everyone', () => {
    expect(allocate(0n, [1n, 2n, 3n])).toEqual([0n, 0n, 0n])
  })

  it('empty weights are rejected', () => {
    expect(() => allocate(100n, [])).toThrowError(
      expect.objectContaining({ kind: 'emptyWeights' } satisfies Partial<AllocationError>)
    )
  })

  it('all-zero weights are rejected rather than silently dropping the money', () => {
    expect(() => allocate(100n, [0n, 0n])).toThrowError(
      expect.objectContaining({ kind: 'zeroTotalWeight' } satisfies Partial<AllocationError>)
    )
  })

  it('negative weights are rejected and name the offending index', () => {
    expect(() => allocate(100n, [1n, -1n, 1n])).toThrowError(
      expect.objectContaining({ kind: 'negativeWeight', index: 1 } satisfies Partial<AllocationError>)
    )
  })
})

describe('allocateMoney', () => {
  it('preserves currency on every share', () => {
    const total = money(1000n, Currencies.usd)
    const shares = allocateMoney(total, [1n, 1n, 1n])

    expect(shares.map((s) => s.minorUnits)).toEqual([334n, 333n, 333n])
    expect(shares.every((s) => s.currency.code === USD)).toBe(true)
  })
})

describe('canonicalOrder policy (sanity)', () => {
  it('is the default and gives the earliest participant the leftover unit', () => {
    expect(allocate(1000n, [1n, 1n, 1n], canonicalOrder)).toEqual([334n, 333n, 333n])
  })
})
