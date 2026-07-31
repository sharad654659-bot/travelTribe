import { calendarDate } from '../foundation/calendarDate'
import { Currencies } from '../foundation/currency'
import { money, type Money } from '../foundation/money'
import { deterministicId } from './deterministicIds'
import { createdMetadata, type RecordMetadata } from '../domain/recordMetadata'
import { splitShares } from '../expense-engine/splitCalculator'
import type { Expense, ExpenseCategory } from '../domain/expense'
import type { SplitMethod, SplitShare } from '../domain/splitMethod'
import type { ExpenseID, TravelerID, TripID } from '../domain/identifiers'

const clock = new Date('2027-06-01T12:00:00Z')

// A stable roster. Deliberately generated so their ids do NOT sort in name order, which
// is what makes "sorted by id" behaviour observable in tests — mirrors the Swift fixture.
export const alice = deterministicId<'Traveler'>(101n) as TravelerID
export const bob = deterministicId<'Traveler'>(202n) as TravelerID
export const carol = deterministicId<'Traveler'>(303n) as TravelerID
export const dave = deterministicId<'Traveler'>(404n) as TravelerID
export const members: TravelerID[] = [alice, bob, carol, dave]

const tripId = deterministicId<'Trip'>(7n) as TripID

export function day() {
  return calendarDate(2027, 6, 10)!
}

export function meta(lamport = 1n, deleted = false): RecordMetadata {
  const base = createdMetadata(alice, clock)
  return { ...base, lamport, deletedAt: deleted ? clock : undefined }
}

let expenseSeedCounter = 0n

export function expense(options: {
  title?: string
  amount: Money
  paidBy: TravelerID
  method: SplitMethod
  shares: SplitShare[]
  category?: ExpenseCategory
  deleted?: boolean
}): Expense {
  expenseSeedCounter += 1n
  return {
    id: deterministicId<'Expense'>(1000n + expenseSeedCounter) as ExpenseID,
    tripID: tripId,
    title: options.title ?? 'Expense',
    originalAmount: options.amount,
    paidBy: options.paidBy,
    method: options.method,
    shares: options.shares,
    incurredOn: day(),
    category: options.category ?? 'other',
    receipts: [],
    notes: '',
    metadata: meta(1n, options.deleted ?? false),
  }
}

/** Builds an expense with an equal split already computed and stored — the common case. */
export function equalExpense(
  amount: Money,
  paidBy: TravelerID,
  participants: TravelerID[],
  category: ExpenseCategory = 'other',
  title = 'Expense'
): Expense {
  const method: SplitMethod = { kind: 'equal', participants }
  const shares = splitShares(amount, method)
  return expense({ title, amount, paidBy, method, shares, category })
}

export function usd(minor: bigint): Money {
  return money(minor, Currencies.usd)
}
export function eur(minor: bigint): Money {
  return money(minor, Currencies.eur)
}
export function jpy(minor: bigint): Money {
  return money(minor, Currencies.jpy)
}
