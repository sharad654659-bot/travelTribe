import { allocate, stableRoundRobin } from '../foundation/allocator'
import type { CurrencyCode } from '../foundation/currency'
import { money, type Money } from '../foundation/money'
import { compareTTID, ttidKey } from '../foundation/ttid'
import type {
  CustomShare, LineItem, PercentageShare, SplitMethod, SplitShare,
} from '../domain/splitMethod'
import type { TravelerID } from '../domain/identifiers'

export class SplitError extends Error {
  readonly kind:
    | 'noParticipants' | 'percentagesDoNotSumTo100' | 'doesNotSumToTotal'
    | 'negativeShare' | 'emptyLineItem' | 'currencyMismatch' | 'arithmeticOverflow'
  /** Set for `percentagesDoNotSumTo100`: the shortfall/excess in basis points, so the UI
   * can say "you have allocated 99.99%". */
  readonly offByBasisPoints?: number
  /** Set for `doesNotSumToTotal`: the remaining amount, so the UI can say "$3.50 left to
   * assign" rather than silently rounding it onto someone. */
  readonly remaining?: Money
  readonly currencyA?: CurrencyCode
  readonly currencyB?: CurrencyCode

  constructor(
    kind:
      | 'noParticipants' | 'percentagesDoNotSumTo100' | 'doesNotSumToTotal'
      | 'negativeShare' | 'emptyLineItem' | 'currencyMismatch' | 'arithmeticOverflow',
    detail?: { offByBasisPoints?: number; remaining?: Money; currencyA?: CurrencyCode; currencyB?: CurrencyCode }
  ) {
    super(`Split error: ${kind}`)
    this.name = 'SplitError'
    this.kind = kind
    this.offByBasisPoints = detail?.offByBasisPoints
    this.remaining = detail?.remaining
    this.currencyA = detail?.currencyA
    this.currencyB = detail?.currencyB
  }
}

function canonical(travelers: readonly TravelerID[]): TravelerID[] {
  const seen = new Map<string, TravelerID>()
  for (const t of travelers) seen.set(ttidKey(t), t)
  return [...seen.values()].sort(compareTTID)
}

function allocateMoneyOrThrow(total: Money, weights: readonly bigint[], seed: bigint): Money[] {
  try {
    const shares = allocate(total.minorUnits, weights, stableRoundRobin(seed))
    return shares.map((s) => money(s, total.currency))
  } catch {
    throw new SplitError('arithmeticOverflow')
  }
}

/** Allocates a possibly-zero amount (tax or tip) across weights, returning all zeros
 * when there is nothing to distribute or nothing to distribute it over. */
function allocateOrZero(
  amount: bigint,
  weights: readonly bigint[],
  seed: bigint
): bigint[] {
  if (amount === 0n) return weights.map(() => 0n)
  // If every subtotal is zero (e.g. a bill of pure tip), fall back to an equal spread so
  // the money still lands somewhere deterministic.
  const effectiveWeights = weights.every((w) => w === 0n) ? weights.map(() => 1n) : weights
  try {
    return allocate(amount, effectiveWeights, stableRoundRobin(seed))
  } catch {
    throw new SplitError('arithmeticOverflow')
  }
}

function equalShares(total: Money, participants: readonly TravelerID[], seed: bigint): SplitShare[] {
  const ordered = canonical(participants)
  if (ordered.length === 0) throw new SplitError('noParticipants')

  const weights = ordered.map(() => 1n)
  const amounts = allocateMoneyOrThrow(total, weights, seed)

  return ordered.map((traveler, i) => ({
    traveler,
    amount: amounts[i],
    basis: { kind: 'equal' as const, weight: 1n },
  }))
}

function percentageShares(total: Money, shares: readonly PercentageShare[], seed: bigint): SplitShare[] {
  if (shares.length === 0) throw new SplitError('noParticipants')
  for (const share of shares) if (share.basisPoints < 0) throw new SplitError('negativeShare')

  // Merge duplicate travellers, then sort — so the weight vector is canonical and the
  // same on every device.
  const byTraveler = new Map<string, { traveler: TravelerID; basisPoints: number }>()
  for (const share of shares) {
    const key = ttidKey(share.traveler)
    const existing = byTraveler.get(key)
    byTraveler.set(key, {
      traveler: share.traveler,
      basisPoints: (existing?.basisPoints ?? 0) + share.basisPoints,
    })
  }
  const ordered = [...byTraveler.values()].sort((a, b) => compareTTID(a.traveler, b.traveler))

  const sum = ordered.reduce((acc, s) => acc + s.basisPoints, 0)
  if (sum !== 10_000) {
    throw new SplitError('percentagesDoNotSumTo100', { offByBasisPoints: sum - 10_000 })
  }

  const weights = ordered.map((s) => BigInt(s.basisPoints))
  const amounts = allocateMoneyOrThrow(total, weights, seed)

  return ordered.map((s, i) => ({
    traveler: s.traveler,
    amount: amounts[i],
    basis: { kind: 'percentage' as const, basisPoints: s.basisPoints },
  }))
}

function customShares(total: Money, shares: readonly CustomShare[]): SplitShare[] {
  if (shares.length === 0) throw new SplitError('noParticipants')
  for (const share of shares) if (share.minorUnits < 0n) throw new SplitError('negativeShare')

  const byTraveler = new Map<string, { traveler: TravelerID; minorUnits: bigint }>()
  for (const share of shares) {
    const key = ttidKey(share.traveler)
    const existing = byTraveler.get(key)
    byTraveler.set(key, {
      traveler: share.traveler,
      minorUnits: (existing?.minorUnits ?? 0n) + share.minorUnits,
    })
  }
  const ordered = [...byTraveler.values()].sort((a, b) => compareTTID(a.traveler, b.traveler))

  const assigned = ordered.reduce((acc, s) => acc + s.minorUnits, 0n)
  if (assigned !== total.minorUnits) {
    throw new SplitError('doesNotSumToTotal', {
      remaining: money(total.minorUnits - assigned, total.currency),
    })
  }

  // Custom amounts are exact by definition — the allocator is not involved, because the
  // user has already decided every cent.
  return ordered.map((s) => ({
    traveler: s.traveler,
    amount: money(s.minorUnits, total.currency),
    basis: { kind: 'exact' as const },
  }))
}

function itemizedShares(
  total: Money,
  lines: readonly LineItem[],
  taxMinor: bigint,
  tipMinor: bigint,
  seed: bigint
): SplitShare[] {
  if (lines.length === 0) throw new SplitError('noParticipants')
  if (taxMinor < 0n || tipMinor < 0n) throw new SplitError('negativeShare')

  const currency = total.currency

  // Cross-check: the caller's declared total must equal the sum of the lines plus tax
  // and tip. A mismatch means the bill was mis-entered.
  let lineSum = 0n
  for (const line of lines) {
    if (line.participants.length === 0) throw new SplitError('emptyLineItem')
    if (line.minorUnits < 0n) throw new SplitError('negativeShare')
    lineSum += line.minorUnits
  }
  const expectedTotal = lineSum + taxMinor + tipMinor
  if (expectedTotal !== total.minorUnits) {
    throw new SplitError('doesNotSumToTotal', {
      remaining: money(total.minorUnits - expectedTotal, currency),
    })
  }

  // Step 1: each line is split equally among its own participants.
  const subtotals = new Map<string, { traveler: TravelerID; minorUnits: bigint }>()
  for (const line of lines) {
    const people = canonical(line.participants)
    const weights = people.map(() => 1n)
    const portions = allocateMoneyOrThrow(money(line.minorUnits, currency), weights, seed)
    people.forEach((person, i) => {
      const key = ttidKey(person)
      const existing = subtotals.get(key)
      subtotals.set(key, {
        traveler: person,
        minorUnits: (existing?.minorUnits ?? 0n) + portions[i].minorUnits,
      })
    })
  }

  const ordered = [...subtotals.values()].sort((a, b) => compareTTID(a.traveler, b.traveler))
  const subtotalWeights = ordered.map((s) => s.minorUnits)

  // Step 2: tax and tip are allocated in proportion to each person's pre-tax subtotal —
  // so the person who ordered the $80 steak carries more tax than the $6-salad person.
  // Splitting them equally would be quietly unfair.
  const taxPortions = allocateOrZero(taxMinor, subtotalWeights, seed)
  const tipPortions = allocateOrZero(tipMinor, subtotalWeights, seed)

  return ordered.map((s, i) => {
    const tax = taxPortions[i]
    const tip = tipPortions[i]
    const combined = s.minorUnits + tax + tip
    return {
      traveler: s.traveler,
      amount: money(combined, currency),
      basis: { kind: 'itemized' as const, subtotalMinorUnits: s.minorUnits, taxMinorUnits: tax, tipMinorUnits: tip },
    }
  })
}

/**
 * Turns a `SplitMethod` into the exact per-person amounts. Every method routes through
 * `Allocator`, so there is exactly one place a fraction of a minor unit is ever rounded.
 * The output always sums to `total` exactly, sorted by traveller id.
 */
export function splitShares(total: Money, method: SplitMethod, remainderSeed: bigint = 0n): SplitShare[] {
  switch (method.kind) {
    case 'equal':
      return equalShares(total, method.participants, remainderSeed)
    case 'percentage':
      return percentageShares(total, method.shares, remainderSeed)
    case 'custom':
      return customShares(total, method.shares)
    case 'itemized':
      return itemizedShares(total, method.lines, method.taxMinorUnits, method.tipMinorUnits, remainderSeed)
  }
}
