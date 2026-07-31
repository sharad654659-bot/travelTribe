import type { CalendarDate } from '../foundation/calendarDate'
import type { ExchangeRate } from '../foundation/exchangeRate'
import { subtractMoney, zeroMoney, type Money } from '../foundation/money'
import { compareTTID } from '../foundation/ttid'
import { mergeLastWriterWins, type RecordMetadata, type SyncableRecord } from './recordMetadata'
import type { SplitMethod, SplitShare } from './splitMethod'
import type { ExpenseID, MediaRef, SettlementID, TravelerID, TripID } from './identifiers'

export type ExpenseCategory =
  | 'lodging' | 'flights' | 'groundTransport' | 'fuel' | 'tolls' | 'meals' | 'groceries'
  | 'activities' | 'shopping' | 'entertainment' | 'fees' | 'other'

export function expenseCategoryEmoji(category: ExpenseCategory): string {
  switch (category) {
    case 'lodging': return '🏨'
    case 'flights': return '✈️'
    case 'groundTransport': return '🚕'
    case 'fuel': return '⛽'
    case 'tolls': return '🛣️'
    case 'meals': return '🍽️'
    case 'groceries': return '🛒'
    case 'activities': return '🎟️'
    case 'shopping': return '🛍️'
    case 'entertainment': return '🎭'
    case 'fees': return '🧾'
    case 'other': return '💳'
  }
}

export const EXPENSE_CATEGORIES: ExpenseCategory[] = [
  'lodging', 'flights', 'groundTransport', 'fuel', 'tolls', 'meals', 'groceries',
  'activities', 'shopping', 'entertainment', 'fees', 'other',
]

/** A shared cost. */
export interface Expense extends SyncableRecord {
  readonly id: ExpenseID
  readonly tripID: TripID
  title: string
  /** Exactly what the payer paid, in the currency they paid it in. Never overwritten. */
  originalAmount: Money
  /** The rate captured at the moment the expense was entered — snapshotted rather than
   * applied live, so a debt settled today doesn't quietly reappear tomorrow. */
  rateToTripCurrency?: ExchangeRate
  /** `originalAmount` converted once, at entry time, then left alone. */
  tripCurrencyAmount?: Money
  paidBy: TravelerID
  method: SplitMethod
  /**
   * The computed per-person amounts, STORED rather than recalculated on read.
   * Recomputing on every read would mean a future allocator/currency-table change
   * silently rewrites financial history, and two app versions would disagree about who
   * owes what.
   */
  shares: SplitShare[]
  incurredOn: CalendarDate
  category: ExpenseCategory
  receipts: MediaRef[]
  notes: string
  metadata: RecordMetadata
}

export function mergeExpense(lhs: Expense, rhs: Expense): Expense {
  return mergeLastWriterWins(lhs, rhs)
}

/** The amount used for balance arithmetic: the converted figure when one exists,
 * otherwise the original. */
export function ledgerAmount(expense: Expense): Money {
  return expense.tripCurrencyAmount ?? expense.originalAmount
}

export function shareFor(expense: Expense, traveler: TravelerID): Money | undefined {
  return expense.shares.find((s) => compareTTID(s.traveler, traveler) === 0)?.amount
}

/**
 * Net effect of this expense on one person: what they paid, minus what they owe. The
 * payer need not be a participant — someone can pick up a bill for a meal they didn't
 * eat — so these two terms are genuinely independent.
 */
export function netEffect(expense: Expense, traveler: TravelerID): Money {
  const currency = expense.originalAmount.currency
  const paid = compareTTID(expense.paidBy, traveler) === 0 ? expense.originalAmount : zeroMoney(currency)
  const owed = shareFor(expense, traveler) ?? zeroMoney(currency)
  return subtractMoney(paid, owed)
}

export type SettlementMethod =
  | { kind: 'cash' } | { kind: 'bankTransfer' } | { kind: 'app'; name: string } | { kind: 'other' }

/**
 * A payment from one traveller to another, recorded to cancel out a debt. A first-class
 * record rather than a mutation of the expenses it settles — the ledger stays
 * append-only, so a settlement can be undone without reverse-engineering which expenses
 * it touched.
 */
export interface Settlement extends SyncableRecord {
  readonly id: SettlementID
  readonly tripID: TripID
  readonly from: TravelerID
  readonly to: TravelerID
  amount: Money
  rateToTripCurrency?: ExchangeRate
  tripCurrencyAmount?: Money
  settledOn: CalendarDate
  method: SettlementMethod
  note: string
  metadata: RecordMetadata
}

export function settlementLedgerAmount(settlement: Settlement): Money {
  return settlement.tripCurrencyAmount ?? settlement.amount
}

export function mergeSettlement(lhs: Settlement, rhs: Settlement): Settlement {
  return mergeLastWriterWins(lhs, rhs)
}
