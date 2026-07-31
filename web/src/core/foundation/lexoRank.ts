/**
 * A fractional index: an ordering key that always has room for a new item between any
 * two existing ones. Drag-and-drop itinerary reordering needs to move one item without
 * renumbering the rest — with fractional indices only the moved item changes, so
 * concurrent drags on different items merge cleanly with no coordination.
 *
 * Ranks are base-62 strings over `0-9A-Za-z`, an alphabet whose ASCII order matches its
 * digit order — so plain string comparison *is* rank comparison.
 */
export type LexoRank = string & { readonly __brand: 'LexoRank' }

const ALPHABET = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz'
const BASE = 62
/** Beyond this length, repeated insertions between the same two neighbours have eaten
 * too much precision and the list should be rebalanced. */
export const REBALANCE_THRESHOLD = 32
/** Guards against a pathological input pair sending `between` into an endless descent. */
const MAXIMUM_DEPTH = 64

const DIGIT_INDEX = new Map<string, number>(Array.from(ALPHABET).map((c, i) => [c, i]))

/** Fails (returns undefined) for any string containing a character outside the alphabet. */
export function lexoRank(value: string): LexoRank | undefined {
  if (value.length === 0) return undefined
  for (const c of value) if (!DIGIT_INDEX.has(c)) return undefined
  return value as LexoRank
}

function fromDigits(digits: readonly number[]): LexoRank {
  return digits.map((d) => ALPHABET[d]).join('') as LexoRank
}

function toDigits(rank: LexoRank): number[] {
  return Array.from(rank).map((c) => DIGIT_INDEX.get(c)!)
}

export function compareLexoRank(a: LexoRank, b: LexoRank): number {
  return a < b ? -1 : a > b ? 1 : 0
}

/** True once this key has grown long enough to warrant rebalancing the list. */
export function needsRebalancing(rank: LexoRank): boolean {
  return rank.length > REBALANCE_THRESHOLD
}

/**
 * Produces a rank strictly between `lower` and `upper`. Pass `undefined` for either bound
 * to mean "no bound" — `between(undefined, first)` sorts before everything.
 *
 * Every generated rank ends in a non-zero digit, guaranteeing there is always space below
 * any existing rank.
 */
export function lexoRankBetween(lower: LexoRank | undefined, upper: LexoRank | undefined): LexoRank {
  // Defensive: nonsensical bounds degrade to unbounded-above rather than hanging.
  let effectiveUpper = upper
  if (lower !== undefined && upper !== undefined && lower >= upper) {
    effectiveUpper = undefined
  }

  const lowerDigits = lower !== undefined ? toDigits(lower) : []
  const upperDigits = effectiveUpper !== undefined ? toDigits(effectiveUpper) : []
  const isUnbounded = effectiveUpper === undefined

  const result: number[] = []
  let index = 0
  let divergedFromUpper = isUnbounded

  while (index < MAXIMUM_DEPTH) {
    const low = index < lowerDigits.length ? lowerDigits[index] : 0
    let high: number
    if (divergedFromUpper) {
      high = BASE
    } else if (index < upperDigits.length) {
      high = upperDigits[index]
    } else {
      // Ran past the upper bound while still matching it exactly — malformed input only.
      break
    }

    if (low + 1 < high) {
      result.push(Math.floor((low + high) / 2))
      return fromDigits(result)
    }

    result.push(low)
    if (!divergedFromUpper && low < high) {
      divergedFromUpper = true
    }
    index += 1
  }

  // Fallback: append a mid digit. Still ordered correctly relative to `lower`.
  result.push(Math.floor(BASE / 2))
  return fromDigits(result)
}

/**
 * Evenly spaced ranks for a freshly created list. Spreading them across the space up
 * front leaves maximum room for later insertions anywhere.
 */
export function initialRanks(count: number): LexoRank[] {
  if (count <= 0) return []

  // Two digits give 3,844 slots — far more than any itinerary needs.
  const slots = BASE * BASE
  return Array.from({ length: count }, (_, position) => {
    const point = Math.floor((slots * (position + 1)) / (count + 1))
    let high = Math.floor(point / BASE)
    let lowDigit = point % BASE
    // Preserve the never-ends-in-zero invariant.
    if (lowDigit === 0) lowDigit = 1
    if (high >= BASE) high = BASE - 1
    return fromDigits([high, lowDigit])
  })
}

/** Fresh, evenly spaced ranks for an existing ordering whose keys have grown too long. */
export function rebalancedRanks(count: number): LexoRank[] {
  return initialRanks(count)
}
