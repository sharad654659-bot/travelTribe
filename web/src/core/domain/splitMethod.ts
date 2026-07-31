import { compareTTID, ttidKey } from '../foundation/ttid'
import type { Money } from '../foundation/money'
import type { TravelerID } from './identifiers'

/**
 * One person's stake in a percentage split, in basis points — never a float percentage.
 * Three people entering "33.33%" each must be rejected as not summing to 100%, not
 * quietly absorbed; a swallowed 0.01% makes the split stop reconciling with the receipt.
 */
export interface PercentageShare {
  readonly traveler: TravelerID
  /** 0...10000, where 10000 is 100%. */
  readonly basisPoints: number
}

/** One person's exact assigned amount in a custom split. */
export interface CustomShare {
  readonly traveler: TravelerID
  readonly minorUnits: bigint
}

/** A single line on an itemised bill, with its own set of people. */
export interface LineItem {
  readonly id: string
  label: string
  minorUnits: bigint
  /** Who actually consumed this line — not everyone on the bill ordered the lobster. */
  participants: TravelerID[]
}

/**
 * How an expense is divided. Every case carries an ARRAY, never a Map — Map/object
 * iteration order isn't a portable ordering guarantee to lean on for money math, and if
 * unordered iteration reaches the allocator, two clients hand the leftover cent to
 * different people and their balances disagree by a cent forever.
 */
export type SplitMethod =
  | { kind: 'equal'; participants: TravelerID[] }
  | { kind: 'percentage'; shares: PercentageShare[] }
  | { kind: 'custom'; shares: CustomShare[] }
  | { kind: 'itemized'; lines: LineItem[]; taxMinorUnits: bigint; tipMinorUnits: bigint }

/** Everyone involved, de-duplicated and in canonical (sorted-by-id-string) order. */
export function splitMethodParticipants(method: SplitMethod): TravelerID[] {
  let ids: TravelerID[]
  switch (method.kind) {
    case 'equal':
      ids = method.participants
      break
    case 'percentage':
      ids = method.shares.map((s) => s.traveler)
      break
    case 'custom':
      ids = method.shares.map((s) => s.traveler)
      break
    case 'itemized':
      ids = method.lines.flatMap((l) => l.participants)
      break
  }
  const seen = new Map<string, TravelerID>()
  for (const id of ids) seen.set(ttidKey(id), id)
  // Sort by the TTID's actual (high, low) numeric order, not its string key — a string
  // key like "12:3" vs "5:10" would sort lexicographically wrong ("1" < "5").
  return [...seen.values()].sort(compareTTID)
}

export function splitMethodKindLabel(method: SplitMethod): string {
  switch (method.kind) {
    case 'equal': return 'Equal'
    case 'percentage': return 'Percentage'
    case 'custom': return 'Custom'
    case 'itemized': return 'Itemized'
  }
}

/** Why a person's share is the amount it is — kept for the audit trail. */
export type ShareBasis =
  | { kind: 'equal'; weight: bigint }
  | { kind: 'percentage'; basisPoints: number }
  | { kind: 'exact' }
  | { kind: 'itemized'; subtotalMinorUnits: bigint; taxMinorUnits: bigint; tipMinorUnits: bigint }

/** One person's computed portion of an expense. */
export interface SplitShare {
  readonly traveler: TravelerID
  readonly amount: Money
  readonly basis: ShareBasis
}
