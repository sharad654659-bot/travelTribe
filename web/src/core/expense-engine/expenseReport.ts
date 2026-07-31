import type { CurrencyCode } from '../foundation/currency'
import { money, MoneyBag, type Money } from '../foundation/money'
import { compareTTID, ttidKey } from '../foundation/ttid'
import { ledgerAmount, type Expense, type ExpenseCategory, type Settlement } from '../domain/expense'
import type { TravelerID } from '../domain/identifiers'
import { calculateBalances, type NetBalance } from './balanceCalculator'
import { minimizingPlan, pairwisePlan, type Transfer } from './settlementPlanner'

/** A plain currency -> amount map of a bag's non-zero totals. */
function bagToMap(bag: MoneyBag): Map<CurrencyCode, Money> {
  const result = new Map<CurrencyCode, Money>()
  for (const amount of bag.amounts) result.set(amount.currency.code, amount)
  return result
}

/** A per-traveller line in the trip expense report. */
export interface ReportLine {
  readonly traveler: TravelerID
  readonly paid: Map<CurrencyCode, Money>
  readonly owed: Map<CurrencyCode, Money>
  readonly net: Map<CurrencyCode, Money>
}

/** A complete expense summary for a trip. */
export interface ExpenseReport {
  readonly totals: Map<CurrencyCode, Money>
  readonly byCategory: Map<ExpenseCategory, Map<CurrencyCode, Money>>
  readonly lines: ReportLine[]
  readonly balances: NetBalance[]
  readonly suggestedTransfers: Transfer[]
  readonly expenseCount: number
}

export type SettlementStrategy = 'minimizeTransfers' | 'pairwiseNet'

/**
 * Builds the trip's expense report. Reads the STORED shares on each expense — never
 * recomputes a split. A report exported today and re-exported in six months must show
 * identical numbers, which only holds if the arithmetic is read back as data.
 */
export function buildExpenseReport(
  expenses: readonly Expense[],
  settlements: readonly Settlement[],
  members: readonly TravelerID[],
  strategy: SettlementStrategy = 'minimizeTransfers'
): ExpenseReport {
  const live = expenses.filter((e) => e.metadata.deletedAt === undefined)

  const totals = new MoneyBag()
  const categoryBags = new Map<ExpenseCategory, MoneyBag>()
  const paidByTraveler = new Map<string, MoneyBag>()
  const owedByTraveler = new Map<string, MoneyBag>()
  const travelerById = new Map<string, TravelerID>()

  for (const expense of live) {
    const amount = ledgerAmount(expense)
    totals.add(amount)

    const categoryBag = categoryBags.get(expense.category) ?? new MoneyBag()
    categoryBag.add(amount)
    categoryBags.set(expense.category, categoryBag)

    const payerKey = ttidKey(expense.paidBy)
    travelerById.set(payerKey, expense.paidBy)
    const paidBag = paidByTraveler.get(payerKey) ?? new MoneyBag()
    paidBag.add(amount)
    paidByTraveler.set(payerKey, paidBag)

    for (const share of expense.shares) {
      const owedAmount = money(share.amount.minorUnits, amount.currency)
      const owerKey = ttidKey(share.traveler)
      travelerById.set(owerKey, share.traveler)
      const owedBag = owedByTraveler.get(owerKey) ?? new MoneyBag()
      owedBag.add(owedAmount)
      owedByTraveler.set(owerKey, owedBag)
    }
  }

  const balances = calculateBalances(live, settlements, members)
  const transfers = strategy === 'minimizeTransfers'
    ? minimizingPlan(balances)
    : pairwisePlan(live, settlements)

  for (const member of members) travelerById.set(ttidKey(member), member)

  const allMemberKeys = [...travelerById.keys()].sort((a, b) =>
    compareTTID(travelerById.get(a)!, travelerById.get(b)!)
  )

  const balanceByKey = new Map(balances.map((b) => [ttidKey(b.traveler), b]))

  const lines: ReportLine[] = allMemberKeys.map((key) => {
    const traveler = travelerById.get(key)!
    const paid = paidByTraveler.has(key) ? bagToMap(paidByTraveler.get(key)!) : new Map()
    const owed = owedByTraveler.has(key) ? bagToMap(owedByTraveler.get(key)!) : new Map()
    const net = balanceByKey.get(key)?.byCurrency ?? new Map()
    return { traveler, paid, owed, net }
  })

  const byCategory = new Map<ExpenseCategory, Map<CurrencyCode, Money>>()
  for (const [category, bag] of categoryBags) byCategory.set(category, bagToMap(bag))

  return {
    totals: bagToMap(totals),
    byCategory,
    lines,
    balances,
    suggestedTransfers: transfers,
    expenseCount: live.length,
  }
}
