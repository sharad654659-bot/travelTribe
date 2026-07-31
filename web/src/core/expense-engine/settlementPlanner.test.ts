import { describe, expect, it } from 'vitest'
import { USD, EUR, type CurrencyCode } from '../foundation/currency'
import { compareTTID } from '../foundation/ttid'
import { SplitMix64 } from '../test-support/splitMix64'
import { alice, bob, carol, day, eur, equalExpense, members, meta, usd } from '../test-support/expenseFixtures'
import { deterministicId } from '../test-support/deterministicIds'
import { calculateBalances, type NetBalance } from './balanceCalculator'
import { minimizingPlan, pairwisePlan, type Transfer } from './settlementPlanner'
import type { Settlement } from '../domain/expense'
import type { TravelerID } from '../domain/identifiers'

/** Applies a transfer plan to balances and reports whether everyone ends at zero. */
function applying(plan: readonly Transfer[], balances: readonly NetBalance[]): boolean {
  const net = new Map<string, Map<CurrencyCode, bigint>>()
  const key = (id: TravelerID) => `${id.high}:${id.low}`

  for (const balance of balances) {
    const byCurrency = net.get(key(balance.traveler)) ?? new Map<CurrencyCode, bigint>()
    for (const [code, m] of balance.byCurrency) {
      byCurrency.set(code, (byCurrency.get(code) ?? 0n) + m.minorUnits)
    }
    net.set(key(balance.traveler), byCurrency)
  }
  for (const transfer of plan) {
    const code = transfer.amount.currency.code
    const fromMap = net.get(key(transfer.from)) ?? new Map<CurrencyCode, bigint>()
    fromMap.set(code, (fromMap.get(code) ?? 0n) + transfer.amount.minorUnits)
    net.set(key(transfer.from), fromMap)

    const toMap = net.get(key(transfer.to)) ?? new Map<CurrencyCode, bigint>()
    toMap.set(code, (toMap.get(code) ?? 0n) - transfer.amount.minorUnits)
    net.set(key(transfer.to), toMap)
  }
  return [...net.values()].every((byCurrency) => [...byCurrency.values()].every((v) => v === 0n))
}

describe('SettlementPlanner.minimizingPlan', () => {
  it('zeroes every balance when the plan is applied', () => {
    const rng = new SplitMix64(0x5e771en)

    for (let i = 0; i < 1000; i++) {
      const count = Number(rng.next() % 10n) + 1
      const expenses = Array.from({ length: count }, () => {
        const amount = usd((rng.next() % 500_000n) + 1n)
        const payer = members[Number(rng.next() % 4n)]
        const people = members.filter(() => rng.next() % 2n === 0n)
        return equalExpense(amount, payer, people.length === 0 ? [members[0]] : people)
      })
      const balances = calculateBalances(expenses, [], members)
      const plan = minimizingPlan(balances)

      expect(applying(plan, balances)).toBe(true)
      // At most n-1 transfers per currency (single currency here).
      expect(plan.length).toBeLessThanOrEqual(members.length - 1)
    }
  })

  it('is identical no matter the order balances arrive in', () => {
    const rng = new SplitMix64(0xd37n)
    const expenses = Array.from({ length: 6 }, () => {
      const amount = usd((rng.next() % 100_000n) + 1n)
      const payer = members[Number(rng.next() % 4n)]
      return equalExpense(amount, payer, members)
    })
    const balances = calculateBalances(expenses, [], members)

    const reference = minimizingPlan(balances)
    for (let i = 0; i < 20; i++) {
      const shuffled = shuffle(balances, rng)
      expect(minimizingPlan(shuffled)).toEqual(reference)
    }
  })

  it('yields a single transfer in the right direction for a simple debt', () => {
    const exp = equalExpense(usd(10_000n), alice, [alice, bob])
    const balances = calculateBalances([exp], [], [alice, bob])
    const plan = minimizingPlan(balances)
    expect(plan.length).toBe(1)
    expect(compareTTID(plan[0].from, bob)).toBe(0)
    expect(compareTTID(plan[0].to, alice)).toBe(0)
    expect(plan[0].amount).toEqual(usd(5000n))
  })

  it('needs no transfers for an already-settled group', () => {
    const exp = equalExpense(usd(10_000n), alice, [alice, bob])
    const settlement: Settlement = {
      id: deterministicId(901n),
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
    expect(minimizingPlan(balances)).toEqual([])
  })

  it('settles multi-currency balances independently per currency', () => {
    const usdExp = equalExpense(usd(10_000n), alice, [alice, bob])
    const eurExp = equalExpense(eur(6000n), bob, [alice, bob])
    const balances = calculateBalances([usdExp, eurExp], [], [alice, bob])
    const plan = minimizingPlan(balances)

    expect(plan.some((t) => t.amount.currency.code === USD)).toBe(true)
    expect(plan.some((t) => t.amount.currency.code === EUR)).toBe(true)
    expect(applying(plan, balances)).toBe(true)
  })
})

describe('SettlementPlanner.pairwisePlan', () => {
  it('directs each debt to the person actually owed', () => {
    // Alice pays for A+B; Bob pays for B+C. Pairwise keeps "Bob owes Alice" and "Carol
    // owes Bob" as separate, recognisable transfers.
    const e1 = equalExpense(usd(10_000n), alice, [alice, bob])
    const e2 = equalExpense(usd(6000n), bob, [bob, carol])

    const plan = pairwisePlan([e1, e2], [])
    expect(
      plan.some(
        (t) => compareTTID(t.from, bob) === 0 && compareTTID(t.to, alice) === 0 && t.amount.minorUnits === 5000n
      )
    ).toBe(true)
    expect(
      plan.some(
        (t) => compareTTID(t.from, carol) === 0 && compareTTID(t.to, bob) === 0 && t.amount.minorUnits === 3000n
      )
    ).toBe(true)
  })
})

function shuffle<T>(items: readonly T[], rng: SplitMix64): T[] {
  const arr = [...items]
  for (let i = arr.length - 1; i > 0; i--) {
    const j = Number(rng.next() % BigInt(i + 1))
    ;[arr[i], arr[j]] = [arr[j], arr[i]]
  }
  return arr
}
