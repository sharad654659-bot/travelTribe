import { useState } from 'react'
import { calendarDate, calendarDateRange, type CalendarDate } from '../../core/foundation/calendarDate'
import { CurrencyRegistry, currencyCode } from '../../core/foundation/currency'
import { createdMetadata } from '../../core/domain/recordMetadata'
import type { Trip } from '../../core/domain/trip'
import { generateTTIDNow, ttidToString } from '../../core/foundation/ttid'
import { PrimaryButton } from '../../design-system/PrimaryButton'
import { useCurrentTravelerID } from '../../viewmodels/currentTravelerContext'
import { fetchDestinationImage } from '../../viewmodels/destinationImage'
import styles from './TripListPage.module.css'

const CURRENCY_OPTIONS = ['EUR', 'USD', 'GBP', 'JPY', 'INR', 'AUD', 'CAD', 'CHF']

function toDateInputValue(day: CalendarDate): string {
  return `${String(day.year).padStart(4, '0')}-${String(day.month).padStart(2, '0')}-${String(day.day).padStart(2, '0')}`
}

function fromDateInputValue(value: string): CalendarDate | undefined {
  const [y, m, d] = value.split('-').map(Number)
  if (Number.isNaN(y) || Number.isNaN(m) || Number.isNaN(d)) return undefined
  return calendarDate(y, m, d)
}

export function CreateTripForm({ onCreate, onCancel }: { onCreate: (trip: Trip) => void; onCancel: () => void }) {
  const author = useCurrentTravelerID()
  const today = new Date()
  const defaultStart = calendarDate(today.getFullYear(), today.getMonth() + 1, today.getDate())!

  const [name, setName] = useState('')
  const [destination, setDestination] = useState('')
  const [summary, setSummary] = useState('')
  const [startValue, setStartValue] = useState(toDateInputValue(defaultStart))
  const [endValue, setEndValue] = useState(toDateInputValue(defaultStart))
  const [currency, setCurrency] = useState('EUR')
  const [creating, setCreating] = useState(false)

  const canCreate = name.trim().length > 0 && !creating

  async function handleCreate() {
    const start = fromDateInputValue(startValue)
    const end = fromDateInputValue(endValue)
    if (start === undefined || end === undefined) return
    const range = calendarDateRange(start, end) ?? calendarDateRange(start, start)!
    const code = currencyCode(currency) ?? currencyCode('EUR')!
    const destinationName = destination.trim()

    setCreating(true)
    const coverImage =
      destinationName.length > 0 ? await fetchDestinationImage(destinationName) : undefined
    setCreating(false)

    const trip: Trip = {
      id: generateTTIDNow<'Trip'>(),
      name: name.trim(),
      coverImage,
      dateRange: range,
      homeTimeZoneID: Intl.DateTimeFormat().resolvedOptions().timeZone,
      destinations: destinationName.length > 0 ? [{ id: ttidToString(generateTTIDNow<'Destination'>()), name: destinationName }] : [],
      baseCurrency: CurrencyRegistry.currency(code),
      summary: summary.trim(),
      isArchived: false,
      isFavorite: false,
      metadata: createdMetadata(author, new Date()),
    }
    onCreate(trip)
  }

  return (
    <div className={styles.modalOverlay} onClick={onCancel}>
      <div className={styles.modal} onClick={(e) => e.stopPropagation()}>
        <h2>New Trip</h2>

        <div className={styles.field}>
          <label htmlFor="trip-name">Trip name</label>
          <input id="trip-name" value={name} onChange={(e) => setName(e.target.value)} placeholder="Italy Adventure" />
        </div>

        <div className={styles.field}>
          <label htmlFor="trip-destination">Destination</label>
          <input
            id="trip-destination"
            value={destination}
            onChange={(e) => setDestination(e.target.value)}
            placeholder="Rome"
          />
        </div>

        <div className={styles.field}>
          <label htmlFor="trip-summary">Description</label>
          <textarea
            id="trip-summary"
            value={summary}
            onChange={(e) => setSummary(e.target.value)}
            rows={2}
            placeholder="Rome, Florence, Venice"
          />
        </div>

        <div className={styles.row}>
          <div className={styles.field}>
            <label htmlFor="trip-start">Start</label>
            <input id="trip-start" type="date" value={startValue} onChange={(e) => setStartValue(e.target.value)} />
          </div>
          <div className={styles.field}>
            <label htmlFor="trip-end">End</label>
            <input id="trip-end" type="date" value={endValue} min={startValue} onChange={(e) => setEndValue(e.target.value)} />
          </div>
        </div>

        <div className={styles.field}>
          <label htmlFor="trip-currency">Base currency</label>
          <select id="trip-currency" value={currency} onChange={(e) => setCurrency(e.target.value)}>
            {CURRENCY_OPTIONS.map((code) => (
              <option key={code} value={code}>{code}</option>
            ))}
          </select>
        </div>

        <div className={styles.modalActions}>
          <button type="button" className={styles.cancelButton} onClick={onCancel}>
            Cancel
          </button>
          <PrimaryButton disabled={!canCreate} onClick={() => void handleCreate()}>
            {creating ? 'Creating…' : 'Create'}
          </PrimaryButton>
        </div>
      </div>
    </div>
  )
}
