import { useMemo, useState } from 'react'
import { calendarDate } from '../../core/foundation/calendarDate'
import { CurrencyRegistry, currencyCode } from '../../core/foundation/currency'
import type { Currency } from '../../core/foundation/currency'
import { decimalString, parseMoney } from '../../core/foundation/money'
import { convertMoney, exchangeRate } from '../../core/foundation/exchangeRate'
import type { ExchangeRate } from '../../core/foundation/exchangeRate'
import { compareTTID, generateTTIDNow } from '../../core/foundation/ttid'
import { EXPENSE_CATEGORIES, expenseCategoryEmoji, type ExpenseCategory } from '../../core/domain/expense'
import { splitShares, SplitError } from '../../core/expense-engine/splitCalculator'
import type { SplitMethod } from '../../core/domain/splitMethod'
import type { TravelerID } from '../../core/domain/identifiers'
import type { TribeMember } from '../../viewmodels/useTribeModel'
import type { ExpenseDraft } from '../../viewmodels/expenseDraft'
import { PrimaryButton } from '../../design-system/PrimaryButton'
import { useCurrentTravelerID } from '../../viewmodels/currentTravelerContext'
import styles from './AddExpenseForm.module.css'

const CURRENCY_OPTIONS = ['EUR', 'USD', 'GBP', 'JPY', 'INR', 'AUD', 'CAD', 'CHF']

type SplitKind = 'equal' | 'percentage' | 'custom' | 'itemized'

interface LineItemDraft {
  id: string
  label: string
  amountText: string
  participants: TravelerID[]
}

function memberKey(id: TravelerID): string {
  return `${id.high}:${id.low}`
}

export function AddExpenseForm({
  tripID,
  tripCurrency,
  members,
  onSubmit,
  onCancel,
}: {
  tripID: ExpenseDraft['tripID']
  tripCurrency: Currency
  members: TribeMember[]
  onSubmit: (draft: ExpenseDraft, now: Date) => Promise<boolean>
  onCancel: () => void
}) {
  const author = useCurrentTravelerID()
  const [title, setTitle] = useState('')
  const [amountText, setAmountText] = useState('')
  const [amountCurrencyCode, setAmountCurrencyCode] = useState<string>(tripCurrency.code)
  const [rateText, setRateText] = useState('1')
  const [category, setCategory] = useState<ExpenseCategory>('other')
  const [paidBy, setPaidBy] = useState<TravelerID>(members[0]?.id ?? author)
  const [splitKind, setSplitKind] = useState<SplitKind>('equal')

  const [equalParticipants, setEqualParticipants] = useState<Set<string>>(
    new Set(members.map((m) => memberKey(m.id)))
  )
  const [percentages, setPercentages] = useState<Map<string, string>>(new Map())
  const [customAmounts, setCustomAmounts] = useState<Map<string, string>>(new Map())
  const [lines, setLines] = useState<LineItemDraft[]>([])
  const [taxText, setTaxText] = useState('0')
  const [tipText, setTipText] = useState('0')

  const [submitError, setSubmitError] = useState<string | undefined>(undefined)

  const needsRate = amountCurrencyCode !== tripCurrency.code
  const enteredCurrency = useMemo(
    () => CurrencyRegistry.currency(currencyCode(amountCurrencyCode) ?? tripCurrency.code),
    [amountCurrencyCode, tripCurrency]
  )

  const originalAmount = useMemo(() => {
    try {
      return parseMoney(amountText || '0', enteredCurrency)
    } catch {
      return undefined
    }
  }, [amountText, enteredCurrency])

  // A manually-entered rate — "1 <entered> = <rateText> <trip currency>" — since there's
  // no live FX API; this mirrors the domain's `RateSource.manualEntry` case exactly.
  const rate: ExchangeRate | undefined = useMemo(() => {
    if (!needsRate) return undefined
    const trimmed = rateText.trim()
    const [intPart, fracPart = ''] = trimmed.split('.')
    if (!/^\d*$/.test(intPart) || !/^\d*$/.test(fracPart) || (intPart + fracPart).length === 0) return undefined
    const numerator = BigInt(intPart + fracPart || '0')
    const denominator = 10n ** BigInt(fracPart.length)
    if (numerator <= 0n) return undefined
    return exchangeRate(enteredCurrency.code, tripCurrency.code, numerator, denominator, new Date(), { kind: 'manualEntry' })
  }, [needsRate, rateText, enteredCurrency, tripCurrency])

  // THE critical invariant under test: the split happens on the LEDGER (converted)
  // amount, never the original — a $90 expense that converts to €81 must split €81, or
  // balances never reconcile. `totalAmount` below is that ledger amount.
  const totalAmount = useMemo(() => {
    if (originalAmount === undefined) return undefined
    if (!needsRate) return originalAmount
    if (rate === undefined) return undefined
    try {
      return convertMoney(rate, originalAmount, tripCurrency)
    } catch {
      return undefined
    }
  }, [originalAmount, needsRate, rate, tripCurrency])

  const method: SplitMethod | undefined = useMemo(() => {
    if (splitKind === 'equal') {
      const participants = members.filter((m) => equalParticipants.has(memberKey(m.id))).map((m) => m.id)
      return { kind: 'equal', participants }
    }
    if (splitKind === 'percentage') {
      const shares = members
        .map((m) => {
          const pct = Number(percentages.get(memberKey(m.id)) ?? '0')
          return { traveler: m.id, basisPoints: Math.round(pct * 100) }
        })
        .filter((s) => s.basisPoints > 0)
      return { kind: 'percentage', shares }
    }
    if (splitKind === 'custom') {
      if (totalAmount === undefined) return undefined
      try {
        const shares = members
          .map((m) => {
            const text = customAmounts.get(memberKey(m.id)) ?? '0'
            return { traveler: m.id, minorUnits: parseMoney(text || '0', tripCurrency).minorUnits }
          })
          .filter((s) => s.minorUnits !== 0n)
        return { kind: 'custom', shares }
      } catch {
        return undefined
      }
    }
    // itemized
    try {
      const lineItems = lines.map((l) => ({
        id: l.id,
        label: l.label,
        minorUnits: parseMoney(l.amountText || '0', tripCurrency).minorUnits,
        participants: l.participants,
      }))
      const tax = parseMoney(taxText || '0', tripCurrency).minorUnits
      const tip = parseMoney(tipText || '0', tripCurrency).minorUnits
      return { kind: 'itemized', lines: lineItems, taxMinorUnits: tax, tipMinorUnits: tip }
    } catch {
      return undefined
    }
  }, [splitKind, members, equalParticipants, percentages, customAmounts, lines, taxText, tipText, totalAmount, tripCurrency])

  const preview = useMemo(() => {
    if (totalAmount === undefined || method === undefined) return undefined
    try {
      return { shares: splitShares(totalAmount, method), error: undefined }
    } catch (error) {
      return { shares: undefined, error: error instanceof SplitError ? error : undefined }
    }
  }, [totalAmount, method])

  const canSubmit = title.trim().length > 0 && originalAmount !== undefined && originalAmount.minorUnits > 0n
    && (!needsRate || rate !== undefined) && totalAmount !== undefined
    && method !== undefined && preview?.shares !== undefined

  function addLine() {
    setLines((prev) => [...prev, { id: crypto.randomUUID(), label: '', amountText: '', participants: members.map((m) => m.id) }])
  }
  function updateLine(id: string, patch: Partial<LineItemDraft>) {
    setLines((prev) => prev.map((l) => (l.id === id ? { ...l, ...patch } : l)))
  }
  function removeLine(id: string) {
    setLines((prev) => prev.filter((l) => l.id !== id))
  }

  async function handleSubmit() {
    if (!canSubmit || originalAmount === undefined || method === undefined) return
    const draft: ExpenseDraft = {
      id: generateTTIDNow<'Expense'>(),
      tripID,
      title: title.trim(),
      originalAmount,
      rateToTripCurrency: rate,
      paidBy,
      method,
      incurredOn: calendarDate(new Date().getFullYear(), new Date().getMonth() + 1, new Date().getDate())!,
      category,
      notes: '',
      tripCurrency,
      author,
      remainderSeed: 0n,
    }
    const ok = await onSubmit(draft, new Date())
    if (!ok) setSubmitError("Couldn't save the expense.")
  }

  return (
    <div className={styles.modalOverlay} onClick={onCancel}>
      <div className={styles.modal} onClick={(e) => e.stopPropagation()}>
        <h2>Add Expense</h2>

        <div className={styles.field}>
          <label htmlFor="expense-title">Title</label>
          <input id="expense-title" value={title} onChange={(e) => setTitle(e.target.value)} placeholder="Group dinner" />
        </div>

        <div className={styles.row2}>
          <div className={styles.field}>
            <label htmlFor="expense-amount">Amount</label>
            <input
              id="expense-amount"
              inputMode="decimal"
              value={amountText}
              onChange={(e) => setAmountText(e.target.value)}
              placeholder="0.00"
            />
          </div>
          <div className={styles.field}>
            <label htmlFor="expense-currency">Currency</label>
            <select id="expense-currency" value={amountCurrencyCode} onChange={(e) => setAmountCurrencyCode(e.target.value)}>
              {CURRENCY_OPTIONS.map((c) => <option key={c} value={c}>{c}</option>)}
            </select>
          </div>
        </div>

        {needsRate && (
          <div className={styles.field}>
            <label htmlFor="expense-rate">
              Exchange rate — 1 {amountCurrencyCode} = ___ {tripCurrency.code}
            </label>
            <input id="expense-rate" inputMode="decimal" value={rateText} onChange={(e) => setRateText(e.target.value)} placeholder="0.90" />
            {totalAmount !== undefined && (
              <span style={{ fontSize: '0.8rem', color: 'var(--tt-text-secondary)' }}>
                = {decimalString(totalAmount)} {tripCurrency.code} (this is what gets split)
              </span>
            )}
          </div>
        )}

        <div className={styles.field}>
          <label htmlFor="expense-category">Category</label>
          <select id="expense-category" value={category} onChange={(e) => setCategory(e.target.value as ExpenseCategory)}>
            {EXPENSE_CATEGORIES.map((c) => (
              <option key={c} value={c}>{expenseCategoryEmoji(c)} {c}</option>
            ))}
          </select>
        </div>

        <div className={styles.field}>
          <label htmlFor="expense-paidby">Paid by</label>
          <select
            id="expense-paidby"
            value={memberKey(paidBy)}
            onChange={(e) => {
              const found = members.find((m) => memberKey(m.id) === e.target.value)
              if (found !== undefined) setPaidBy(found.id)
            }}
          >
            {members.map((m) => (
              <option key={memberKey(m.id)} value={memberKey(m.id)}>{m.isCurrentUser ? 'You' : m.name}</option>
            ))}
          </select>
        </div>

        <div className={styles.field}>
          <label>Split</label>
          <div className={styles.tabs}>
            {(['equal', 'percentage', 'custom', 'itemized'] as SplitKind[]).map((kind) => (
              <button
                key={kind}
                type="button"
                className={splitKind === kind ? `${styles.tab} ${styles.tabActive}` : styles.tab}
                onClick={() => setSplitKind(kind)}
              >
                {kind[0].toUpperCase() + kind.slice(1)}
              </button>
            ))}
          </div>
        </div>

        {splitKind === 'equal' && (
          <div className={styles.field}>
            {members.map((m) => {
              const checked = equalParticipants.has(memberKey(m.id))
              return (
                <label key={memberKey(m.id)} className={styles.participantRow}>
                  <input
                    type="checkbox"
                    checked={checked}
                    onChange={(e) => {
                      setEqualParticipants((prev) => {
                        const next = new Set(prev)
                        if (e.target.checked) next.add(memberKey(m.id))
                        else next.delete(memberKey(m.id))
                        return next
                      })
                    }}
                  />
                  <span className={styles.participantName}>{m.isCurrentUser ? 'You' : m.name}</span>
                </label>
              )
            })}
          </div>
        )}

        {splitKind === 'percentage' && (
          <div className={styles.field}>
            {members.map((m) => (
              <div key={memberKey(m.id)} className={styles.participantRow}>
                <span className={styles.participantName}>{m.isCurrentUser ? 'You' : m.name}</span>
                <input
                  type="number"
                  min={0}
                  max={100}
                  step="0.01"
                  value={percentages.get(memberKey(m.id)) ?? ''}
                  onChange={(e) => setPercentages((prev) => new Map(prev).set(memberKey(m.id), e.target.value))}
                  placeholder="0"
                />
                <span>%</span>
              </div>
            ))}
          </div>
        )}

        {splitKind === 'custom' && (
          <div className={styles.field}>
            {members.map((m) => (
              <div key={memberKey(m.id)} className={styles.participantRow}>
                <span className={styles.participantName}>{m.isCurrentUser ? 'You' : m.name}</span>
                <input
                  inputMode="decimal"
                  value={customAmounts.get(memberKey(m.id)) ?? ''}
                  onChange={(e) => setCustomAmounts((prev) => new Map(prev).set(memberKey(m.id), e.target.value))}
                  placeholder="0.00"
                />
              </div>
            ))}
          </div>
        )}

        {splitKind === 'itemized' && (
          <div className={styles.field}>
            {lines.map((line) => (
              <div key={line.id} className={styles.lineItem}>
                <input
                  placeholder="Item label"
                  value={line.label}
                  onChange={(e) => updateLine(line.id, { label: e.target.value })}
                />
                <input
                  inputMode="decimal"
                  placeholder="Amount"
                  value={line.amountText}
                  onChange={(e) => updateLine(line.id, { amountText: e.target.value })}
                />
                <div className={styles.participantsRow}>
                  {members.map((m) => {
                    const active = line.participants.some((p) => compareTTID(p, m.id) === 0)
                    return (
                      <label key={memberKey(m.id)} style={{ marginRight: 8 }}>
                        <input
                          type="checkbox"
                          checked={active}
                          onChange={(e) => {
                            const nextParticipants = e.target.checked
                              ? [...line.participants, m.id]
                              : line.participants.filter((p) => compareTTID(p, m.id) !== 0)
                            updateLine(line.id, { participants: nextParticipants })
                          }}
                        />
                        {m.isCurrentUser ? 'You' : m.name}
                      </label>
                    )
                  })}
                </div>
                <button type="button" className={styles.smallButton} onClick={() => removeLine(line.id)}>Remove</button>
              </div>
            ))}
            <button type="button" className={styles.smallButton} onClick={addLine}>+ Add line</button>
            <div className={styles.participantRow}>
              <span className={styles.participantName}>Tax</span>
              <input inputMode="decimal" value={taxText} onChange={(e) => setTaxText(e.target.value)} />
            </div>
            <div className={styles.participantRow}>
              <span className={styles.participantName}>Tip</span>
              <input inputMode="decimal" value={tipText} onChange={(e) => setTipText(e.target.value)} />
            </div>
          </div>
        )}

        {preview?.shares !== undefined && (
          <div className={styles.preview}>
            {preview.shares.map((s) => {
              const member = members.find((m) => compareTTID(m.id, s.traveler) === 0)
              return (
                <div key={memberKey(s.traveler)}>
                  {member?.isCurrentUser ? 'You' : member?.name ?? '?'}: {decimalString(s.amount)} {tripCurrency.code}
                </div>
              )
            })}
          </div>
        )}
        {preview?.error !== undefined && <div className={styles.error}>{describeSplitError(preview.error)}</div>}
        {submitError !== undefined && <div className={styles.error}>{submitError}</div>}

        <div className={styles.modalActions}>
          <button type="button" className={styles.cancelButton} onClick={onCancel}>Cancel</button>
          <PrimaryButton disabled={!canSubmit} onClick={handleSubmit}>Add</PrimaryButton>
        </div>
      </div>
    </div>
  )
}

function describeSplitError(error: SplitError): string {
  switch (error.kind) {
    case 'noParticipants': return 'Choose at least one person to split with.'
    case 'percentagesDoNotSumTo100': return `Percentages are off by ${(error.offByBasisPoints ?? 0) / 100}%.`
    case 'doesNotSumToTotal':
      return error.remaining !== undefined
        ? `${decimalString(error.remaining)} ${error.remaining.currency.code} still needs assigning.`
        : 'The split does not add up to the total.'
    case 'negativeShare': return "Shares can't be negative."
    case 'emptyLineItem': return 'Every item needs at least one person.'
    case 'currencyMismatch': return 'All parts of an expense must use the same currency.'
    case 'arithmeticOverflow': return 'That amount is too large.'
  }
}
