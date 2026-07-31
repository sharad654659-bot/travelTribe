import { type Currency } from './currency'
import type { Money } from './money'
import { money } from './money'

export class AllocationError extends Error {
  readonly kind: 'emptyWeights' | 'negativeWeight' | 'zeroTotalWeight'
  readonly index?: number

  constructor(kind: 'emptyWeights' | 'negativeWeight' | 'zeroTotalWeight', index?: number) {
    super(`Allocation error: ${kind}`)
    this.name = 'AllocationError'
    this.kind = kind
    this.index = index
  }
}

/** Decides who receives the leftover minor units when a total does not divide evenly. */
export type RemainderPolicy =
  | { kind: 'canonicalOrder' }
  | { kind: 'stableRoundRobin'; seed: bigint }

export const canonicalOrder: RemainderPolicy = { kind: 'canonicalOrder' }
export function stableRoundRobin(seed: bigint): RemainderPolicy {
  return { kind: 'stableRoundRobin', seed }
}

/**
 * The one place in the entire codebase where rounding is decided. Every split method
 * reduces to `allocate`, so there is exactly one rounding rule to reason about.
 *
 * Divides `total` in proportion to `weights`, exactly:
 * - `result.length === weights.length`
 * - `sum(result) === total`, exactly, with no residue
 * - the same inputs always produce the same output, in any process
 *
 * Implements the Largest Remainder Method (Hamilton apportionment): give everyone their
 * floor share, then hand the leftover units to whoever was rounded down hardest.
 *
 * IMPORTANT: `weights` must be built from participants in a canonical order — sorted by
 * ID — never from `Map`/object iteration. If unordered iteration reaches this function,
 * two clients computing the same $10.00 ÷ 3 split put the extra cent on different people.
 */
export function allocate(
  total: bigint,
  weights: readonly bigint[],
  policy: RemainderPolicy = canonicalOrder
): bigint[] {
  if (weights.length === 0) throw new AllocationError('emptyWeights')

  let totalWeight = 0n
  weights.forEach((w, index) => {
    if (w < 0n) throw new AllocationError('negativeWeight', index)
    totalWeight += w
  })
  if (totalWeight <= 0n) throw new AllocationError('zeroTotalWeight')

  // Work on the magnitude and re-apply the sign at the end, so a refund of -$10 splits as
  // the exact mirror of a charge of +$10.
  const isNegative = total < 0n
  const magnitude = total < 0n ? -total : total

  const baseShares: bigint[] = new Array(weights.length).fill(0n)
  const remainders: bigint[] = new Array(weights.length).fill(0n)
  let distributedTotal = 0n

  for (let index = 0; index < weights.length; index++) {
    const weight = weights[index]
    if (weight <= 0n) continue
    const product = magnitude * weight
    const share = product / totalWeight
    const remainder = product % totalWeight
    baseShares[index] = share
    remainders[index] = remainder
    distributedTotal += share
  }

  // Provably in 0..<(number of non-zero weights).
  const leftover = magnitude - distributedTotal

  if (leftover > 0n) {
    const recipients = leftoverRecipients(remainders, weights, Number(leftover), policy)
    for (const index of recipients) {
      baseShares[index] += 1n
    }
  }

  return baseShares.map((share) => (isNegative ? -share : share))
}

/**
 * Picks which indices receive one extra minor unit. Zero-weight participants are
 * excluded outright: someone excluded from an expense must never be charged a stray cent.
 */
function leftoverRecipients(
  remainders: readonly bigint[],
  weights: readonly bigint[],
  count: number,
  policy: RemainderPolicy
): number[] {
  const participantCount = weights.length

  const tieBreak: (i: number) => number =
    policy.kind === 'canonicalOrder'
      ? (i) => i
      : (() => {
          const offset = Number(policy.seed % BigInt(participantCount))
          return (i) => (((i - offset) % participantCount) + participantCount) % participantCount
        })()

  const candidates: number[] = []
  weights.forEach((w, i) => {
    if (w > 0n) candidates.push(i)
  })

  candidates.sort((lhs, rhs) => {
    if (remainders[lhs] !== remainders[rhs]) {
      return remainders[lhs] > remainders[rhs] ? -1 : 1
    }
    return tieBreak(lhs) - tieBreak(rhs)
  })

  return candidates.slice(0, count)
}

/** Convenience for the common case of dividing a `Money` amount by weights. */
export function allocateMoney(
  amount: Money,
  weights: readonly bigint[],
  policy: RemainderPolicy = canonicalOrder
): Money[] {
  const shares = allocate(amount.minorUnits, weights, policy)
  return shares.map((s) => money(s, amount.currency))
}

export function allocateCurrency(
  totalMinorUnits: bigint,
  currency: Currency,
  weights: readonly bigint[],
  policy: RemainderPolicy = canonicalOrder
): Money[] {
  return allocateMoney(money(totalMinorUnits, currency), weights, policy)
}
