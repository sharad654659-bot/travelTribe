import { useState } from 'react'
import { decimalString } from '../../core/foundation/money'
import { compareTTID, ttidToString } from '../../core/foundation/ttid'
import { expenseCategoryEmoji } from '../../core/domain/expense'
import { calendarDateToString } from '../../core/foundation/calendarDate'
import { useExpenseListModel } from '../../viewmodels/useExpenseListModel'
import type { ExpenseDraft } from '../../viewmodels/expenseDraft'
import { EmptyState } from '../../design-system/EmptyState'
import { useTripShell } from '../shell/TripShellContext'
import { PageHeader } from '../shell/PageHeader'
import { AddExpenseForm } from './AddExpenseForm'
import styles from './ExpensesPage.module.css'

export function ExpensesPage() {
  const { tripID, trip, tribe } = useTripShell()
  const members = tribe.members ?? []
  const memberIDs = members.map((m) => m.id)
  const { rows, balances, settlementPlan, addExpense } = useExpenseListModel(tripID, memberIDs, tribe.permissionContext)
  const [showAdd, setShowAdd] = useState(false)

  function nameFor(id: typeof memberIDs[number]): string {
    const member = members.find((m) => compareTTID(m.id, id) === 0)
    return member === undefined ? 'Traveller' : member.isCurrentUser ? 'You' : member.name
  }

  async function handleSubmit(draft: ExpenseDraft, now: Date): Promise<boolean> {
    const ok = await addExpense(draft, now)
    if (ok) setShowAdd(false)
    return ok
  }

  return (
    <div>
      <PageHeader
        title="Expenses"
        action={
          <button type="button" className={styles.addButton} onClick={() => setShowAdd(true)} aria-label="Add expense">
            +
          </button>
        }
      />

      {balances.length > 0 && (
        <div className={styles.section}>
          <div className={styles.sectionTitle}>Balances</div>
          <div className={styles.balanceCard}>
            {balances.map((b) => (
              <div key={ttidToString(b.traveler)} className={styles.balanceRow}>
                <span className={styles.rowTitle}>{nameFor(b.traveler)}</span>
                {b.amounts.map((amount) => (
                  <span
                    key={amount.currency.code}
                    className={amount.minorUnits >= 0n ? styles.amountPositive : styles.amountNegative}
                  >
                    {amount.minorUnits >= 0n ? '+' : ''}{decimalString(amount)} {amount.currency.code}
                  </span>
                ))}
              </div>
            ))}
          </div>
        </div>
      )}

      <div className={styles.section}>
        <div className={styles.sectionTitle}>Suggested settle up</div>
        <div className={styles.card}>
          {settlementPlan.length === 0 ? (
            <div className={styles.settleRow}>✅ Everyone's settled up</div>
          ) : (
            settlementPlan.map((t, i) => (
              <div key={i} className={styles.settleRow}>
                <span>{nameFor(t.from)}</span>
                <span>→</span>
                <span>{nameFor(t.to)}</span>
                <span style={{ marginLeft: 'auto', fontWeight: 700 }}>{decimalString(t.amount)} {t.amount.currency.code}</span>
              </div>
            ))
          )}
        </div>
      </div>

      <div className={styles.section}>
        <div className={styles.sectionTitle}>Expenses</div>
        {rows.length === 0 ? (
          <EmptyState emoji="💳" title="No expenses yet" message="Tap + to log the first cost for this trip." />
        ) : (
          <div className={styles.card}>
            {rows.map((row) => (
              <div key={ttidToString(row.id)} className={styles.row}>
                <span className={styles.emoji}>{expenseCategoryEmoji(row.category)}</span>
                <div style={{ flex: 1 }}>
                  <div className={styles.rowTitle}>{row.title}</div>
                  <div className={styles.rowMeta}>
                    Paid by {nameFor(row.paidBy)} · {calendarDateToString(row.day)}
                  </div>
                </div>
                <span>{decimalString(row.amount)} {row.amount.currency.code}</span>
              </div>
            ))}
          </div>
        )}
      </div>

      {showAdd && (
        <AddExpenseForm
          tripID={tripID}
          tripCurrency={trip.baseCurrency}
          members={members}
          onSubmit={handleSubmit}
          onCancel={() => setShowAdd(false)}
        />
      )}
    </div>
  )
}
