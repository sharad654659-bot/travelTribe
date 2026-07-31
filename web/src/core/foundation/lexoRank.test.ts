import { describe, expect, it } from 'vitest'
import {
  compareLexoRank,
  initialRanks,
  lexoRank,
  lexoRankBetween,
  needsRebalancing,
} from './lexoRank'

describe('LexoRank', () => {
  it('produces strictly increasing initial ranks', () => {
    for (const count of [1, 2, 3, 5, 20, 61, 100]) {
      const ranks = initialRanks(count)
      expect(ranks.length).toBe(count)
      for (let i = 0; i < ranks.length - 1; i++) {
        expect(compareLexoRank(ranks[i], ranks[i + 1])).toBeLessThan(0)
      }
    }
  })

  it('generates a rank strictly between two others', () => {
    const ranks = initialRanks(2)
    const middle = lexoRankBetween(ranks[0], ranks[1])
    expect(compareLexoRank(ranks[0], middle)).toBeLessThan(0)
    expect(compareLexoRank(middle, ranks[1])).toBeLessThan(0)
  })

  it('never breaks ordering under repeated insertion into the same gap', () => {
    const ranks = initialRanks(2)
    let lower = ranks[0]
    const upper = ranks[1]
    for (let i = 0; i < 200; i++) {
      const middle = lexoRankBetween(lower, upper)
      expect(compareLexoRank(lower, middle)).toBeLessThan(0)
      expect(compareLexoRank(middle, upper)).toBeLessThan(0)
      lower = middle
    }
  })

  it('flags itself for rebalancing rather than growing forever', () => {
    const ranks = initialRanks(2)
    let lower = ranks[0]
    const upper = ranks[1]
    let flagged = false
    for (let i = 0; i < 200; i++) {
      lower = lexoRankBetween(lower, upper)
      if (needsRebalancing(lower)) {
        flagged = true
        break
      }
    }
    expect(flagged).toBe(true)
  })

  it('always has room to insert before the first item', () => {
    let first = initialRanks(1)[0]
    for (let i = 0; i < 100; i++) {
      const earlier = lexoRankBetween(undefined, first)
      expect(compareLexoRank(earlier, first)).toBeLessThan(0)
      first = earlier
    }
  })

  it('always has room to insert after the last item', () => {
    let last = initialRanks(1)[0]
    for (let i = 0; i < 100; i++) {
      const later = lexoRankBetween(last, undefined)
      expect(compareLexoRank(last, later)).toBeLessThan(0)
      last = later
    }
  })

  it('never generates a rank ending in the lowest digit', () => {
    const ranks = initialRanks(10)
    for (let index = 0; index < 9; index++) {
      ranks.push(lexoRankBetween(ranks[index], ranks[index + 1]))
    }
    ranks.push(lexoRankBetween(undefined, ranks[0]))
    ranks.push(lexoRankBetween(ranks[9], undefined))

    for (const rank of ranks) {
      expect(rank.at(-1)).not.toBe('0')
    }
  })

  it('yields a valid rank when unbounded on both sides', () => {
    const rank = lexoRankBetween(undefined, undefined)
    expect(rank.length).toBeGreaterThan(0)
    expect(lexoRank(rank)).toBeDefined()
  })

  it('degrades safely instead of hanging on reversed bounds', () => {
    const ranks = initialRanks(2)
    // Deliberately inverted — must terminate and stay above the lower bound.
    const result = lexoRankBetween(ranks[1], ranks[0])
    expect(compareLexoRank(ranks[1], result)).toBeLessThan(0)
  })

  it('rejects ranks with characters outside the alphabet', () => {
    expect(lexoRank('abc!')).toBeUndefined()
    expect(lexoRank('')).toBeUndefined()
    expect(lexoRank('aZ9')).toBeDefined()
  })
})
