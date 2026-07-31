import type { CurrencyCode } from '../foundation/currency'
import { isZero, money, negated, type Money } from '../foundation/money'
import { compareTTID, ttidKey } from '../foundation/ttid'
import { ledgerAmount, settlementLedgerAmount, type Expense, type Settlement } from '../domain/expense'
import type { SplitShare } from '../domain/splitMethod'
import type { TravelerID } from '../domain/identifiers'

/**
 * One traveller's net position, held per currency. Positive means the group owes them;
 * negative means they owe the group. Balances are kept per currency and never blended —
 * "you are +€40 and -$50" is truthful; blending it into one invented number is not.
 */
export interface NetBalance {
  readonly traveler: TravelerID
  /** Currency code -> net amount. Only non-empty currencies appear. */
  readonly byCurrency: Map<CurrencyCode, Money>
}

export function balanceAmount(balance: NetBalance, code: CurrencyCode): Money | undefined {
  return balance.byCurrency.get(code)
}

/** Currencies this person has a non-zero position in, sorted. */
export function activeCurrencies(balance: NetBalance): CurrencyCode[] {
  return [...balance.byCurrency.entries()]
    .filter(([, amount]) => !isZero(amount))
    .map(([code]) => code)
    .sort()
}

export function isSettled(balance: NetBalance): boolean {
  return [...balance.byCurrency.values()].every(isZero)
}

/**
 * A share expressed in the same currency the expense posts to the ledger in. Shares are
 * computed and stored in the expense's original currency; when a converted trip-currency
 * amount exists, the ledger runs in that currency, so the share must move with it.
 * Re-slicing under a different rate is out of scope for milestone 1 — this re-tags the
 * currency to preserve the zero-sum invariant without re-converting.
 */
function shareInLedgerCurrency(share: SplitShare, expense: Expense): Money {
  const ledgerCurrency = ledgerAmount(expense).currency
  if (share.amount.currency.code === ledgerCurrency.code) return share.amount
  return money(share.amount.minorUnits, ledgerCurrency)
}

/**
 * Reduces a set of expenses and settlements to each person's net position. Works in the
 * currency each expense was ENTERED in (its ledger amount), so a single expense never
 * spreads rounding error across currencies.
 *
 * Returns one `NetBalance` per member, sorted by traveller id.
 */
export function calculateBalances(
  expenses: readonly Expense[],
  settlements: readonly Settlement[],
  members: readonly TravelerID[]
): NetBalance[] {
  // traveller key -> currency -> running minor units
  const ledger = new Map<string, Map<CurrencyCode, bigint>>()
  const travelerById = new Map<string, TravelerID>()
  const scales = new Map<CurrencyCode, number>()

  function credit(traveler: TravelerID, amount: Money): void {
    const key = ttidKey(traveler)
    travelerById.set(key, traveler)
    scales.set(amount.currency.code, amount.currency.minorUnitScale)
    const byCurrency = ledger.get(key) ?? new Map<CurrencyCode, bigint>()
    byCurrency.set(amount.currency.code, (byCurrency.get(amount.currency.code) ?? 0n) + amount.minorUnits)
    ledger.set(key, byCurrency)
  }

  // Make sure everyone appears, even with a zero balance.
  for (const member of members) {
    const key = ttidKey(member)
    travelerById.set(key, member)
    if (!ledger.has(key)) ledger.set(key, new Map())
  }

  for (const expense of expenses) {
    if (expense.metadata.deletedAt !== undefined) continue
    const amount = ledgerAmount(expense)
    // The payer fronted the whole amount -> they are owed it.
    credit(expense.paidBy, amount)
    // Each participant owes their share -> debit them.
    for (const share of expense.shares) {
      const ledgerShare = shareInLedgerCurrency(share, expense)
      credit(share.traveler, negated(ledgerShare))
    }
  }

  for (const settlement of settlements) {
    if (settlement.metadata.deletedAt !== undefined) continue
    const amount = settlementLedgerAmount(settlement)
    // Payer reduces what they owe (moves them upward)...
    credit(settlement.from, amount)
    // ...and the recipient's positive balance shrinks by the same amount.
    credit(settlement.to, negated(amount))
  }

  const orderedKeys = [...travelerById.keys()].sort((a, b) =>
    compareTTID(travelerById.get(a)!, travelerById.get(b)!)
  )

  return orderedKeys.map((key) => {
    const traveler = travelerById.get(key)!
    const raw = ledger.get(key) ?? new Map<CurrencyCode, bigint>()
    const byCurrency = new Map<CurrencyCode, Money>()
    for (const [code, minor] of raw) {
      const scale = scales.get(code) ?? 2
      byCurrency.set(code, money(minor, { code, minorUnitScale: scale }))
    }
    return { traveler, byCurrency }
  })
}
