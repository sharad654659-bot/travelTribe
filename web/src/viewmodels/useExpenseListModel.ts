import { useLiveQuery } from 'dexie-react-hooks'
import { useMemo, useState } from 'react'
import { decimalString, MoneyBag, type Money } from '../core/foundation/money'
import { compareTTID } from '../core/foundation/ttid'
import { calculateBalances } from '../core/expense-engine/balanceCalculator'
import { minimizingPlan, pairwisePlan, type Transfer } from '../core/expense-engine/settlementPlanner'
import { SplitError } from '../core/expense-engine/splitCalculator'
import type { CalendarDate } from '../core/foundation/calendarDate'
import type { ExpenseCategory, Settlement } from '../core/domain/expense'
import type { ExpenseID, TravelerID, TripID } from '../core/domain/identifiers'
import { evaluate, hasCapability, requirePermission, PermissionError, type PermissionContext } from '../core/permissions/permissions'
import { ExpenseRepository } from '../data/repositories/expenseRepository'
import { buildExpense, type ExpenseDraft } from './expenseDraft'

export interface ExpenseRow {
  id: ExpenseID
  title: string
  amount: Money
  paidBy: TravelerID
  category: ExpenseCategory
  day: CalendarDate
  canEdit: boolean
}

export interface BalanceRow {
  traveler: TravelerID
  /** Sorted by currency; positive = owed, negative = owes. */
  amounts: Money[]
}

export type SettlementStrategy = 'minimizeTransfers' | 'pairwiseNet'

function describeSplitError(error: SplitError): string {
  switch (error.kind) {
    case 'noParticipants':
      return 'Choose at least one person to split with.'
    case 'percentagesDoNotSumTo100':
      return `Percentages are off by ${(error.offByBasisPoints ?? 0) / 100}%.`
    case 'doesNotSumToTotal':
      return error.remaining !== undefined
        ? `${decimalString(error.remaining)} ${error.remaining.currency.code} still needs assigning.`
        : 'The split does not add up to the total.'
    case 'negativeShare':
      return "Shares can't be negative."
    case 'emptyLineItem':
      return 'Every item needs at least one person.'
    case 'currencyMismatch':
      return 'All parts of an expense must use the same currency.'
    case 'arithmeticOverflow':
      return 'That amount is too large.'
  }
}

const expenseRepository = new ExpenseRepository()

/** Drives the expense screen: the list, live balances, and the settlement plan. */
export function useExpenseListModel(
  tripID: TripID,
  members: readonly TravelerID[],
  permissionContext: PermissionContext,
  strategy: SettlementStrategy = 'minimizeTransfers'
) {
  const ledger = useLiveQuery(() => expenseRepository.ledger(tripID), [tripID])
  const [errorMessage, setErrorMessage] = useState<string | undefined>(undefined)

  const canEditAny = hasCapability('expenseEditAny', permissionContext.membership.role)
  const me = permissionContext.membership.travelerID

  const rows: ExpenseRow[] = useMemo(() => {
    if (ledger === undefined) return []
    return ledger.expenses.map((expense) => {
      const mine = compareTTID(expense.paidBy, me) === 0
      const canEditThis = evaluate(
        { kind: 'editExpense', authorID: expense.paidBy, isSettled: false },
        permissionContext
      ).allowed
      return {
        id: expense.id,
        title: expense.title,
        amount: expense.originalAmount,
        paidBy: expense.paidBy,
        category: expense.category,
        day: expense.incurredOn,
        canEdit: canEditThis || (mine && canEditAny),
      }
    })
  }, [ledger, me, permissionContext, canEditAny])

  const { balances, settlementPlan, totalsByCurrency } = useMemo(() => {
    if (ledger === undefined) return { balances: [] as BalanceRow[], settlementPlan: [] as Transfer[], totalsByCurrency: [] as Money[] }
    const netBalances = calculateBalances(ledger.expenses, ledger.settlements, members)
    const balanceRows: BalanceRow[] = netBalances.map((b) => ({
      traveler: b.traveler,
      amounts: [...b.byCurrency.values()].filter((m) => m.minorUnits !== 0n),
    }))
    const plan = strategy === 'minimizeTransfers'
      ? minimizingPlan(netBalances)
      : pairwisePlan(ledger.expenses, ledger.settlements)

    const bag = new MoneyBag()
    for (const expense of ledger.expenses) bag.add(expense.tripCurrencyAmount ?? expense.originalAmount)

    return { balances: balanceRows, settlementPlan: plan, totalsByCurrency: bag.amounts }
  }, [ledger, members, strategy])

  /** Adds an expense, computing and storing its split first. Permission is checked here,
   * at the use-case boundary, using the SAME evaluator the UI uses to enable the button —
   * so the two can never disagree. */
  async function addExpense(draft: ExpenseDraft, now: Date): Promise<boolean> {
    try {
      requirePermission({ kind: 'createExpense' }, permissionContext)
      const expense = buildExpense(draft, now)
      await expenseRepository.upsert(expense)
      setErrorMessage(undefined)
      return true
    } catch (error) {
      if (error instanceof PermissionError) {
        setErrorMessage(`You don't have permission to add expenses (${error.reason.kind}).`)
      } else if (error instanceof SplitError) {
        setErrorMessage(describeSplitError(error))
      } else {
        setErrorMessage("Couldn't save the expense.")
      }
      return false
    }
  }

  async function recordSettlement(settlement: Settlement): Promise<boolean> {
    try {
      requirePermission({ kind: 'recordSettlement', from: settlement.from, to: settlement.to }, permissionContext)
      await expenseRepository.upsertSettlement(settlement)
      setErrorMessage(undefined)
      return true
    } catch (error) {
      if (error instanceof PermissionError) {
        setErrorMessage(`You can't record that settlement (${error.reason.kind}).`)
      } else {
        setErrorMessage("Couldn't record the settlement.")
      }
      return false
    }
  }

  return { rows, balances, settlementPlan, totalsByCurrency, errorMessage, addExpense, recordSettlement }
}

export { expenseRepository }
