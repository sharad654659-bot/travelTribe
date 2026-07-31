import { describe, expect, it } from 'vitest'
import { calendarDate } from '../../core/foundation/calendarDate'
import { Currencies } from '../../core/foundation/currency'
import { deterministicId } from '../../core/test-support/deterministicIds'
import { createdMetadata } from '../../core/domain/recordMetadata'
import type { Expense, Settlement } from '../../core/domain/expense'
import type { ExpenseID, SettlementID, TravelerID, TripID } from '../../core/domain/identifiers'
import { freshTestDb } from '../testSupport'
import { ExpenseRepository } from './expenseRepository'

const trip = deterministicId<'Trip'>(1n) as TripID
const alice = deterministicId<'Traveler'>(1n) as TravelerID
const bob = deterministicId<'Traveler'>(2n) as TravelerID
const now = new Date('2027-06-01T12:00:00Z')
const day = calendarDate(2027, 6, 10)!

function makeExpense(id: bigint): Expense {
  return {
    id: deterministicId<'Expense'>(id) as ExpenseID,
    tripID: trip,
    title: 'Hotel',
    originalAmount: { minorUnits: 10_000n, currency: Currencies.eur },
    paidBy: alice,
    method: { kind: 'equal', participants: [alice, bob] },
    shares: [
      { traveler: alice, amount: { minorUnits: 5000n, currency: Currencies.eur }, basis: { kind: 'equal', weight: 1n } },
      { traveler: bob, amount: { minorUnits: 5000n, currency: Currencies.eur }, basis: { kind: 'equal', weight: 1n } },
    ],
    incurredOn: day,
    category: 'lodging',
    receipts: [],
    notes: '',
    metadata: createdMetadata(alice, now),
  }
}

describe('ExpenseRepository', () => {
  it('round-trips an expense intact, including its stored shares', async () => {
    const repo = new ExpenseRepository(freshTestDb())
    const expense = makeExpense(1n)
    await repo.upsert(expense)

    const [fetched] = await repo.expenses(trip)
    expect(fetched).toEqual(expense)
  })

  it('delivers expenses and settlements together as one ledger', async () => {
    const repo = new ExpenseRepository(freshTestDb())
    await repo.upsert(makeExpense(1n))
    const settlement: Settlement = {
      id: deterministicId<'Settlement'>(1n) as SettlementID,
      tripID: trip,
      from: bob,
      to: alice,
      amount: { minorUnits: 5000n, currency: Currencies.eur },
      settledOn: day,
      method: { kind: 'cash' },
      note: '',
      metadata: createdMetadata(bob, now),
    }
    await repo.upsertSettlement(settlement)

    const ledger = await repo.ledger(trip)
    expect(ledger.expenses.length).toBe(1)
    expect(ledger.settlements.length).toBe(1)
  })

  it('soft-deletes an expense', async () => {
    const repo = new ExpenseRepository(freshTestDb())
    const expense = makeExpense(1n)
    await repo.upsert(expense)
    await repo.softDeleteExpense(expense.id, alice, now)

    const [fetched] = await repo.expenses(trip)
    expect(fetched.metadata.deletedAt).toBeDefined()
  })
})
