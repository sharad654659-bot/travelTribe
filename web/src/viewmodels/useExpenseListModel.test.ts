import { renderHook, waitFor } from '@testing-library/react'
import { afterEach, describe, expect, it } from 'vitest'
import { calendarDate } from '../core/foundation/calendarDate'
import { Currencies } from '../core/foundation/currency'
import { createdMetadata } from '../core/domain/recordMetadata'
import { deterministicId } from '../core/test-support/deterministicIds'
import type { TravelerID, TripID } from '../core/domain/identifiers'
import type { PermissionContext } from '../core/permissions/permissions'
import { db } from '../data/db'
import { expenseRepository, useExpenseListModel } from './useExpenseListModel'

const trip = deterministicId<'Trip'>(1n) as TripID
const alice = deterministicId<'Traveler'>(1n) as TravelerID
const bob = deterministicId<'Traveler'>(2n) as TravelerID
const now = new Date('2027-06-01T12:00:00Z')

function ownerContext(travelerId: TravelerID): PermissionContext {
  return {
    membership: {
      id: deterministicId(1n),
      tripID: trip,
      travelerID: travelerId,
      role: 'owner',
      profile: {},
      joinedAt: now,
      metadata: createdMetadata(travelerId, now),
    },
    tripIsArchived: false,
  }
}

afterEach(async () => {
  await Promise.all(db().tables.map((t) => t.clear()))
})

describe('useExpenseListModel', () => {
  it('derives balances and a settlement plan from the live ledger', async () => {
    const { result } = renderHook(() => useExpenseListModel(trip, [alice, bob], ownerContext(alice)))

    const added = await result.current.addExpense(
      {
        id: deterministicId(1n),
        tripID: trip,
        title: 'Dinner',
        originalAmount: { minorUnits: 10_000n, currency: Currencies.eur },
        paidBy: alice,
        method: { kind: 'equal', participants: [alice, bob] },
        incurredOn: calendarDate(2027, 6, 10)!,
        category: 'meals',
        notes: '',
        tripCurrency: Currencies.eur,
        author: alice,
        remainderSeed: 0n,
      },
      now
    )
    expect(added).toBe(true)

    await waitFor(() => expect(result.current.rows.length).toBe(1))
    await waitFor(() => expect(result.current.balances.length).toBe(2))

    const aliceBalance = result.current.balances.find((b) => b.traveler.low === alice.low)
    const bobBalance = result.current.balances.find((b) => b.traveler.low === bob.low)
    expect(aliceBalance?.amounts[0]?.minorUnits).toBe(5000n)
    expect(bobBalance?.amounts[0]?.minorUnits).toBe(-5000n)

    expect(result.current.settlementPlan.length).toBe(1)
    expect(result.current.settlementPlan[0].amount.minorUnits).toBe(5000n)
  })
})

void expenseRepository
