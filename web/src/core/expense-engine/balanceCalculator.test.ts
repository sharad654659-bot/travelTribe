import { describe, expect, it } from 'vitest'
import { USD, EUR } from '../foundation/currency'
import { compareTTID } from '../foundation/ttid'
import { SplitMix64 } from '../test-support/splitMix64'
import { alice, bob, carol, dave, day, eur, equalExpense, expense, members, meta, usd } from '../test-support/expenseFixtures'
import { splitShares } from './splitCalculator'
import { calculateBalances, isSettled } from './balanceCalculator'
import type { NetBalance } from './balanceCalculator'
import type { Settlement } from '../domain/expense'
import type { TravelerID } from '../domain/identifiers'
import { deterministicId } from '../test-support/deterministicIds'

function balance(balances: readonly NetBalance[], who: TravelerID, code: typeof USD): bigint | undefined {
  return balances.find((b) => compareTTID(b.traveler, who) === 0)?.byCurrency.get(code)?.minorUnits
}

describe('BalanceCalculator', () => {
  it('sums net balances to zero per currency, for random expense sets', () => {
    const rng = new SplitMix64(0xba1a11cen)

    for (let i = 0; i < 1000; i++) {
      const count = Number(rng.next() % 8n) + 1
      const expenses = Array.from({ length: count }, () => {
        const amount = usd((rng.next() % 200_000n) + 1n)
        const payer = members[Number(rng.next() % 4n)]
        const participants = members.filter(() => rng.next() % 2n === 0n)
        const people = participants.length === 0 ? [members[0]] : participants
        return equalExpense(amount, payer, people)
      })

      const balances = calculateBalances(expenses, [], members)
      const net = balances.reduce((acc, b) => acc + (b.byCurrency.get(USD)?.minorUnits ?? 0n), 0n)
      expect(net).toBe(0n)
    }
  })

  it('produces equal and opposite balances for a simple two-person expense', () => {
    // Alice pays $100 for herself and Bob -> Bob owes Alice $50.
    const exp = equalExpense(usd(10_000n), alice, [alice, bob])
    const balances = calculateBalances([exp], [], [alice, bob])
    expect(balance(balances, alice, USD)).toBe(5000n)
    expect(balance(balances, bob, USD)).toBe(-5000n)
  })

  it('moves the debtor and creditor toward zero on settlement', () => {
    const exp = equalExpense(usd(10_000n), alice, [alice, bob])
    const settlement: Settlement = {
      id: deterministicId(900n),
      tripID: exp.tripID,
      from: bob,
      to: alice,
      amount: usd(5000n),
      settledOn: day(),
      method: { kind: 'cash' },
      note: '',
      metadata: meta(),
    }
    const balances = calculateBalances([exp], [settlement], [alice, bob])
    expect(balances.every(isSettled)).toBe(true)
  })

  it('ignores a deleted expense', () => {
    const live = equalExpense(usd(10_000n), alice, [alice, bob])
    const method = { kind: 'equal' as const, participants: [alice, bob] }
    const shares = splitShares(usd(99_900n), method)
    const deleted = expense({ amount: usd(99_900n), paidBy: bob, method, shares, deleted: true })

    const balances = calculateBalances([live, deleted], [], [alice, bob])
    expect(balance(balances, bob, USD)).toBe(-5000n)
  })

  it('keeps balances separate per currency', () => {
    const usdExpense = equalExpense(usd(10_000n), alice, [alice, bob])
    const eurExpense = equalExpense(eur(6000n), bob, [alice, bob])

    const balances = calculateBalances([usdExpense, eurExpense], [], [alice, bob])
    // Alice: +$50 (paid, split) and -€30 (owes Bob half of his €60).
    expect(balance(balances, alice, USD)).toBe(5000n)
    expect(balance(balances, alice, EUR)).toBe(-3000n)
    expect(balance(balances, bob, USD)).toBe(-5000n)
    expect(balance(balances, bob, EUR)).toBe(3000n)
  })

  it('shows an uninvolved member as settled', () => {
    const exp = equalExpense(usd(10_000n), alice, [alice, bob])
    const balances = calculateBalances([exp], [], members)
    expect(isSettled(balances.find((b) => compareTTID(b.traveler, carol) === 0)!)).toBe(true)
    expect(isSettled(balances.find((b) => compareTTID(b.traveler, dave) === 0)!)).toBe(true)
  })
})
