import type { CalendarDate } from '../core/foundation/calendarDate'
import type { Currency } from '../core/foundation/currency'
import type { ExchangeRate } from '../core/foundation/exchangeRate'
import { convertMoney } from '../core/foundation/exchangeRate'
import type { Money } from '../core/foundation/money'
import { createdMetadata } from '../core/domain/recordMetadata'
import { splitShares } from '../core/expense-engine/splitCalculator'
import type { Expense, ExpenseCategory } from '../core/domain/expense'
import type { SplitMethod } from '../core/domain/splitMethod'
import type { ExpenseID, TravelerID, TripID } from '../core/domain/identifiers'

export class ExpenseDraftError extends Error {
  readonly kind: 'missingExchangeRate'
  constructor() {
    super('Expense draft error: missingExchangeRate')
    this.name = 'ExpenseDraftError'
    this.kind = 'missingExchangeRate'
  }
}

/**
 * The unsaved form of an expense, as the user is entering it. Building an `Expense` from
 * a draft is where the split is computed/materialised and the exchange-rate snapshot is
 * taken — keeping that in one place means every code path that creates an expense
 * snapshots the rate and stores shares the same way.
 */
export interface ExpenseDraft {
  id: ExpenseID
  tripID: TripID
  title: string
  originalAmount: Money
  paidBy: TravelerID
  method: SplitMethod
  incurredOn: CalendarDate
  category: ExpenseCategory
  notes: string
  /** The trip's base currency, used to decide whether a conversion is needed. */
  tripCurrency: Currency
  /** A snapshotted rate from the expense currency to the trip currency. Required only
   * when the expense is in a different currency. */
  rateToTripCurrency?: ExchangeRate
  author: TravelerID
  /** Seeding the remainder policy from the expense id spreads the leftover minor unit
   * fairly across many expenses while staying reproducible. Defaults to `id.low`. */
  remainderSeed: bigint
}

export function makeExpenseDraft(
  base: Omit<ExpenseDraft, 'category' | 'notes' | 'remainderSeed'> &
    Partial<Pick<ExpenseDraft, 'category' | 'notes' | 'remainderSeed'>>
): ExpenseDraft {
  return {
    category: 'other',
    notes: '',
    remainderSeed: base.id.low,
    ...base,
  }
}

/** Materialises the expense: computes and stores the split, and snapshots the
 * converted trip-currency amount. THE critical invariant: convert first, then split
 * the LEDGER (converted) amount — never the original — or a $90-to-€81 conversion
 * would split $90 while balances run on €81, and the €9 gap never reconciles. */
export function buildExpense(draft: ExpenseDraft, now: Date): Expense {
  let rate: ExchangeRate | undefined
  let tripAmount: Money | undefined

  if (draft.originalAmount.currency.code === draft.tripCurrency.code) {
    rate = undefined
    tripAmount = draft.originalAmount
  } else {
    if (draft.rateToTripCurrency === undefined) throw new ExpenseDraftError()
    rate = draft.rateToTripCurrency
    tripAmount = convertMoney(rate, draft.originalAmount, draft.tripCurrency)
  }

  const ledgerAmount = tripAmount ?? draft.originalAmount
  const shares = splitShares(ledgerAmount, draft.method, draft.remainderSeed)

  return {
    id: draft.id,
    tripID: draft.tripID,
    title: draft.title,
    originalAmount: draft.originalAmount,
    rateToTripCurrency: rate,
    tripCurrencyAmount: tripAmount,
    paidBy: draft.paidBy,
    method: draft.method,
    shares,
    incurredOn: draft.incurredOn,
    category: draft.category,
    receipts: [],
    notes: draft.notes,
    metadata: createdMetadata(draft.author, now),
  }
}
