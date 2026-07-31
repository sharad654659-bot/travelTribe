import type { Currency, CurrencyCode } from '../foundation/currency'
import { money, type Money } from '../foundation/money'
import { compareTTID, ttidKey } from '../foundation/ttid'
import { ledgerAmount, settlementLedgerAmount, type Expense, type Settlement } from '../domain/expense'
import type { TravelerID } from '../domain/identifiers'
import { activeCurrencies, balanceAmount, type NetBalance } from './balanceCalculator'

/** A proposed payment to move the group toward settled. */
export interface Transfer {
  readonly from: TravelerID
  readonly to: TravelerID
  readonly amount: Money
}

/**
 * Greedy largest-debtor / largest-creditor matching. This does NOT find the provably
 * minimum number of transfers — that's NP-hard (multi-way number partitioning). Greedy
 * is the honest engineering choice: at most n-1 transfers, always settles exactly.
 */
function minimizeTransfers(positions: readonly { traveler: TravelerID; amount: Money }[]): Transfer[] {
  const currency = positions[0]?.amount.currency
  if (currency === undefined) return []

  const debtors = positions
    .filter((p) => p.amount.minorUnits < 0n)
    .map((p) => ({ traveler: p.traveler, magnitude: -p.amount.minorUnits }))
  const creditors = positions
    .filter((p) => p.amount.minorUnits > 0n)
    .map((p) => ({ traveler: p.traveler, magnitude: p.amount.minorUnits }))

  // Largest first, ties broken on id — the source of cross-device reproducibility.
  debtors.sort((a, b) => (a.magnitude !== b.magnitude ? (a.magnitude > b.magnitude ? -1 : 1) : compareTTID(a.traveler, b.traveler)))
  creditors.sort((a, b) => (a.magnitude !== b.magnitude ? (a.magnitude > b.magnitude ? -1 : 1) : compareTTID(a.traveler, b.traveler)))

  const transfers: Transfer[] = []
  let d = 0
  let c = 0
  while (d < debtors.length && c < creditors.length) {
    const owe = debtors[d].magnitude
    const owed = creditors[c].magnitude
    const pay = owe < owed ? owe : owed

    if (pay > 0n) {
      transfers.push({ from: debtors[d].traveler, to: creditors[c].traveler, amount: money(pay, currency) })
    }

    debtors[d].magnitude -= pay
    creditors[c].magnitude -= pay
    if (debtors[d].magnitude === 0n) d += 1
    if (creditors[c].magnitude === 0n) c += 1
  }
  return transfers
}

/**
 * The fewest-transfers plan, computed per currency from net balances. Determinism
 * matters as much as correctness: if two people open the settle-up screen and see
 * different plans, both start paying and the trip ends up double-settled. Every
 * ordering breaks ties on traveller id so the plan is identical on every device.
 */
export function minimizingPlan(balances: readonly NetBalance[]): Transfer[] {
  const currencies = new Set<CurrencyCode>()
  for (const balance of balances) {
    for (const code of activeCurrencies(balance)) currencies.add(code)
  }

  const transfers: Transfer[] = []
  for (const code of [...currencies].sort()) {
    const perCurrency = balances
      .map((balance) => {
        const amount = balanceAmount(balance, code)
        if (amount === undefined || amount.minorUnits === 0n) return undefined
        return { traveler: balance.traveler, amount }
      })
      .filter((x): x is { traveler: TravelerID; amount: Money } => x !== undefined)
    transfers.push(...minimizeTransfers(perCurrency))
  }
  return transfers
}

/** An unordered pair of travellers plus a currency, used to net pairwise debts. */
interface PairKey {
  a: TravelerID
  b: TravelerID
  currency: CurrencyCode
}

function pairKeyString(key: PairKey): string {
  return `${ttidKey(key.a)}|${ttidKey(key.b)}|${key.currency}`
}

function isCanonicalPair(key: PairKey): boolean {
  return compareTTID(key.a, key.b) < 0
}

function canonicalPairOrder(key: PairKey): PairKey {
  return isCanonicalPair(key) ? key : { a: key.b, b: key.a, currency: key.currency }
}

function comparePairKey(lhs: PairKey, rhs: PairKey): number {
  const aCmp = compareTTID(lhs.a, rhs.a)
  if (aCmp !== 0) return aCmp
  const bCmp = compareTTID(lhs.b, rhs.b)
  if (bCmp !== 0) return bCmp
  return lhs.currency < rhs.currency ? -1 : lhs.currency > rhs.currency ? 1 : 0
}

/**
 * A plan that nets each PAIR of people directly, from the underlying expenses. Produces
 * more transfers than `minimizingPlan`, but every transfer is one the payer recognises —
 * "you pay Bob" because you and Bob actually transacted, never someone you never dealt
 * with. Offered alongside the minimal plan, not instead of it.
 */
export function pairwisePlan(expenses: readonly Expense[], settlements: readonly Settlement[]): Transfer[] {
  const pairDebt = new Map<string, { key: PairKey; amount: bigint }>()
  const scales = new Map<CurrencyCode, number>()

  function addDebt(ower: TravelerID, payer: TravelerID, amount: Money): void {
    if (compareTTID(ower, payer) === 0) return
    const code = amount.currency.code
    scales.set(code, amount.currency.minorUnitScale)
    const key: PairKey = { a: ower, b: payer, currency: code }
    const keyStr = pairKeyString(key)
    const existing = pairDebt.get(keyStr)
    pairDebt.set(keyStr, { key, amount: (existing?.amount ?? 0n) + amount.minorUnits })
  }

  for (const expense of expenses) {
    if (expense.metadata.deletedAt !== undefined) continue
    for (const share of expense.shares) {
      if (compareTTID(share.traveler, expense.paidBy) === 0) continue
      const owed = money(share.amount.minorUnits, ledgerAmount(expense).currency)
      addDebt(share.traveler, expense.paidBy, owed)
    }
  }
  for (const settlement of settlements) {
    if (settlement.metadata.deletedAt !== undefined) continue
    // A payment from X to Y reduces what X owes Y.
    addDebt(settlement.to, settlement.from, settlementLedgerAmount(settlement))
  }

  // Net each unordered pair: combine "A owes B" with "B owes A".
  const netted = new Map<string, { key: PairKey; amount: bigint }>()
  for (const { key, amount } of pairDebt.values()) {
    const canonicalKey = canonicalPairOrder(key)
    const signed = isCanonicalPair(key) ? amount : -amount
    const keyStr = pairKeyString(canonicalKey)
    const existing = netted.get(keyStr)
    netted.set(keyStr, { key: canonicalKey, amount: (existing?.amount ?? 0n) + signed })
  }

  // Emit deterministically: sort by the pair, then direct the transfer by sign.
  const entries = [...netted.values()].sort((x, y) => comparePairKey(x.key, y.key))
  const transfers: Transfer[] = []
  for (const { key, amount: net } of entries) {
    if (net === 0n) continue
    const currency: Currency = { code: key.currency, minorUnitScale: scales.get(key.currency) ?? 2 }
    const amount = money(net < 0n ? -net : net, currency)
    // Positive net means `a` owes `b`.
    transfers.push(net > 0n ? { from: key.a, to: key.b, amount } : { from: key.b, to: key.a, amount })
  }
  return transfers
}
