import { describe, expect, it } from 'vitest'
import { sumMoney, type Money } from '../foundation/money'
import { Currencies } from '../foundation/currency'
import { compareTTID } from '../foundation/ttid'
import { SplitMix64 } from '../test-support/splitMix64'
import { alice, bob, carol, members, usd } from '../test-support/expenseFixtures'
import { SplitError, splitShares } from './splitCalculator'
import type { SplitMethod } from '../domain/splitMethod'
import type { TravelerID } from '../domain/identifiers'

function randomMethod(total: Money, people: TravelerID[], rng: SplitMix64): SplitMethod | undefined {
  switch (rng.next() % 3n) {
    case 0n:
      return { kind: 'equal', participants: people }
    case 1n: {
      if (people.length === 0) return undefined
      const raw = people.map(() => (rng.next() % 100n) + 1n)
      const sum = raw.reduce((a, b) => a + b, 0n)
      const scaled = raw.map((r) => (r * 10_000n) / sum)
      const total10k = scaled.reduce((a, b) => a + b, 0n)
      scaled[0] += 10_000n - total10k // absorb rounding into the first
      if (scaled.some((s) => s < 0n)) return undefined
      return {
        kind: 'percentage',
        shares: people.map((traveler, i) => ({ traveler, basisPoints: Number(scaled[i]) })),
      }
    }
    default: {
      if (people.length === 0) return undefined
      let remaining = total.minorUnits
      const amounts: bigint[] = []
      people.forEach((_, index) => {
        if (index === people.length - 1) {
          amounts.push(remaining)
        } else {
          const take = remaining <= 0n ? 0n : rng.next() % (remaining + 1n)
          amounts.push(take)
          remaining -= take
        }
      })
      return {
        kind: 'custom',
        shares: people.map((traveler, i) => ({ traveler, minorUnits: amounts[i] })),
      }
    }
  }
}

describe('splitShares — the sum-to-total invariant', () => {
  it('shares always sum to the total, for every method', () => {
    const rng = new SplitMix64(0xabcd1234n)
    const currencies = [Currencies.usd, Currencies.jpy, Currencies.kwd]

    for (let i = 0; i < 3000; i++) {
      const currency = currencies[Number(rng.next() % 3n)]
      const total = { minorUnits: rng.next() % 5_000_000n, currency }
      const people = members.slice(0, Number(rng.next() % 4n) + 1)

      const method = randomMethod(total, people, rng)
      if (method === undefined) continue

      const shares = splitShares(total, method)
      const summed = sumMoney(shares.map((s) => s.amount), currency)
      expect(summed).toEqual(total)
    }
  })

  it('is invariant under participant ordering', () => {
    const rng = new SplitMix64(0x5150n)
    const total = usd(1000n)

    const canonical = splitShares(total, { kind: 'equal', participants: members })

    for (let i = 0; i < 50; i++) {
      const shuffled = shuffle(members, rng)
      const result = splitShares(total, { kind: 'equal', participants: shuffled })
      expect(result).toEqual(canonical)
    }
  })
})

function shuffle<T>(items: readonly T[], rng: SplitMix64): T[] {
  const arr = [...items]
  for (let i = arr.length - 1; i > 0; i--) {
    const j = Number(rng.next() % BigInt(i + 1))
    ;[arr[i], arr[j]] = [arr[j], arr[i]]
  }
  return arr
}

describe('splitShares — equal', () => {
  it('gives one person the extra cent, deterministically, in a three-way $10 split', () => {
    const shares = splitShares(usd(1000n), { kind: 'equal', participants: [alice, bob, carol] })
    expect(shares.reduce((acc, s) => acc + s.amount.minorUnits, 0n)).toBe(1000n)
    expect(new Set(shares.map((s) => s.amount.minorUnits))).toEqual(new Set([333n, 334n]))
    expect(shares.map((s) => s.traveler)).toEqual([alice, bob, carol].sort(compareTTID))
  })

  it('collapses duplicate participants', () => {
    const shares = splitShares(usd(900n), { kind: 'equal', participants: [alice, alice, bob, carol] })
    expect(shares.length).toBe(3)
    expect(shares.map((s) => s.amount.minorUnits)).toEqual([300n, 300n, 300n])
  })

  it('rejects no participants', () => {
    expect(() => splitShares(usd(100n), { kind: 'equal', participants: [] })).toThrowError(
      expect.objectContaining({ kind: 'noParticipants' } satisfies Partial<SplitError>)
    )
  })
})

describe('splitShares — percentage', () => {
  it('splits proportionally when percentages sum to 100%', () => {
    const shares = splitShares(usd(10_000n), {
      kind: 'percentage',
      shares: [
        { traveler: alice, basisPoints: 5000 },
        { traveler: bob, basisPoints: 3000 },
        { traveler: carol, basisPoints: 2000 },
      ],
    })
    const byTraveler = new Map(shares.map((s) => [s.traveler, s.amount.minorUnits]))
    expect(byTraveler.get(alice)).toBe(5000n)
    expect(byTraveler.get(bob)).toBe(3000n)
    expect(byTraveler.get(carol)).toBe(2000n)
  })

  it('rejects three-way 33.33% each rather than silently absorbing the gap', () => {
    expect(() =>
      splitShares(usd(10_000n), {
        kind: 'percentage',
        shares: [
          { traveler: alice, basisPoints: 3333 },
          { traveler: bob, basisPoints: 3333 },
          { traveler: carol, basisPoints: 3333 },
        ],
      })
    ).toThrowError(
      expect.objectContaining({
        kind: 'percentagesDoNotSumTo100',
        offByBasisPoints: -1,
      } satisfies Partial<SplitError>)
    )
  })

  it('sums exactly even for odd totals under a valid percentage split', () => {
    const shares = splitShares(usd(10_001n), {
      kind: 'percentage',
      shares: [
        { traveler: alice, basisPoints: 3333 },
        { traveler: bob, basisPoints: 3333 },
        { traveler: carol, basisPoints: 3334 },
      ],
    })
    expect(shares.reduce((acc, s) => acc + s.amount.minorUnits, 0n)).toBe(10_001n)
  })
})

describe('splitShares — custom', () => {
  it('uses custom amounts verbatim when they sum to the total', () => {
    const shares = splitShares(usd(1000n), {
      kind: 'custom',
      shares: [
        { traveler: alice, minorUnits: 600n },
        { traveler: bob, minorUnits: 400n },
      ],
    })
    const byTraveler = new Map(shares.map((s) => [s.traveler, s.amount.minorUnits]))
    expect(byTraveler.get(alice)).toBe(600n)
    expect(byTraveler.get(bob)).toBe(400n)
  })

  it('reports a shortfall with the exact amount still to assign', () => {
    expect(() =>
      splitShares(usd(1000n), {
        kind: 'custom',
        shares: [
          { traveler: alice, minorUnits: 400n },
          { traveler: bob, minorUnits: 250n },
        ],
      })
    ).toThrowError(
      expect.objectContaining({
        kind: 'doesNotSumToTotal',
        remaining: usd(350n),
      } satisfies Partial<SplitError>)
    )
  })

  it('reports an overage as a negative remaining amount', () => {
    expect(() =>
      splitShares(usd(1000n), {
        kind: 'custom',
        shares: [
          { traveler: alice, minorUnits: 700n },
          { traveler: bob, minorUnits: 500n },
        ],
      })
    ).toThrowError(
      expect.objectContaining({
        kind: 'doesNotSumToTotal',
        remaining: usd(-200n),
      } satisfies Partial<SplitError>)
    )
  })
})

describe('splitShares — itemized', () => {
  it('makes tax and tip fall more heavily on whoever ordered more', () => {
    // Alice's steak is $80, Bob's salad $20. Tax $10, tip $10 — split proportionally,
    // Alice should carry roughly 80% of both, not half.
    const total = usd(12_000n) // 8000 + 2000 + 1000 tax + 1000 tip
    const shares = splitShares(total, {
      kind: 'itemized',
      lines: [
        { id: '1', label: 'Steak', minorUnits: 8000n, participants: [alice] },
        { id: '2', label: 'Salad', minorUnits: 2000n, participants: [bob] },
      ],
      taxMinorUnits: 1000n,
      tipMinorUnits: 1000n,
    })
    expect(shares.reduce((acc, s) => acc + s.amount.minorUnits, 0n)).toBe(12_000n)

    const byTraveler = new Map(shares.map((s) => [s.traveler, s.amount.minorUnits]))
    // Alice: 8000 + 80% of 2000 = 9600; Bob: 2000 + 20% of 2000 = 2400.
    expect(byTraveler.get(alice)).toBe(9600n)
    expect(byTraveler.get(bob)).toBe(2400n)
  })

  it('splits a shared line among its own participants', () => {
    const total = usd(3000n) // one shared $30 bottle, no tax/tip
    const shares = splitShares(total, {
      kind: 'itemized',
      lines: [{ id: '1', label: 'Wine', minorUnits: 3000n, participants: [alice, bob, carol] }],
      taxMinorUnits: 0n,
      tipMinorUnits: 0n,
    })
    expect(shares.reduce((acc, s) => acc + s.amount.minorUnits, 0n)).toBe(3000n)
    expect(new Set(shares.map((s) => s.amount.minorUnits))).toEqual(new Set([1000n]))
  })

  it('rejects a mis-entered total that does not match the lines', () => {
    expect(() =>
      splitShares(usd(9999n), {
        kind: 'itemized',
        lines: [{ id: '1', label: 'X', minorUnits: 5000n, participants: [alice] }],
        taxMinorUnits: 0n,
        tipMinorUnits: 0n,
      })
    ).toThrow()
  })

  it('rejects a line with no participants', () => {
    expect(() =>
      splitShares(usd(1000n), {
        kind: 'itemized',
        lines: [{ id: '1', label: 'X', minorUnits: 1000n, participants: [] }],
        taxMinorUnits: 0n,
        tipMinorUnits: 0n,
      })
    ).toThrowError(expect.objectContaining({ kind: 'emptyLineItem' } satisfies Partial<SplitError>))
  })
})
