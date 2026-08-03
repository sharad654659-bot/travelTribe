import { useState } from 'react'
import { calendarDate, type CalendarDate, type CalendarDateRange } from '../../core/foundation/calendarDate'
import { ITINERARY_ITEM_TYPES, itineraryItemTypeEmoji, itineraryItemTypeLabel, type ItineraryItemType } from '../../viewmodels/itineraryDraft'
import { PrimaryButton } from '../../design-system/PrimaryButton'
import styles from './AcceptSuggestionSheet.module.css'

function toDateInputValue(day: CalendarDate): string {
  return `${String(day.year).padStart(4, '0')}-${String(day.month).padStart(2, '0')}-${String(day.day).padStart(2, '0')}`
}

export function AcceptSuggestionSheet({
  suggestionTitle,
  defaultType,
  dateRange,
  onConfirm,
  onCancel,
}: {
  suggestionTitle: string
  defaultType: ItineraryItemType
  dateRange: CalendarDateRange
  onConfirm: (type: ItineraryItemType, day: CalendarDate, startsAt: Date) => void
  onCancel: () => void
}) {
  const [type, setType] = useState<ItineraryItemType>(defaultType)
  const [dayValue, setDayValue] = useState(toDateInputValue(dateRange.start))
  const [timeValue, setTimeValue] = useState('19:00')

  function handleConfirm() {
    const [y, m, d] = dayValue.split('-').map(Number)
    const day = calendarDate(y, m, d) ?? dateRange.start
    const [h, min] = timeValue.split(':').map(Number)
    const startsAt = new Date(y, m - 1, d, h, min)
    onConfirm(type, day, startsAt)
  }

  return (
    <div className={styles.modalOverlay} onClick={onCancel}>
      <div className={styles.modal} onClick={(e) => e.stopPropagation()}>
        <h2>Accept Suggestion</h2>
        <div>{suggestionTitle}</div>

        <div className={styles.field}>
          <label htmlFor="accept-type">Add to itinerary as</label>
          <select id="accept-type" value={type} onChange={(e) => setType(e.target.value as ItineraryItemType)}>
            {ITINERARY_ITEM_TYPES.map((t) => (
              <option key={t} value={t}>{itineraryItemTypeEmoji(t)} {itineraryItemTypeLabel(t)}</option>
            ))}
          </select>
        </div>

        <div className={styles.field}>
          <label htmlFor="accept-day">Day</label>
          <input
            id="accept-day"
            type="date"
            value={dayValue}
            min={toDateInputValue(dateRange.start)}
            max={toDateInputValue(dateRange.end)}
            onChange={(e) => setDayValue(e.target.value)}
          />
        </div>

        <div className={styles.field}>
          <label htmlFor="accept-time">Starts</label>
          <input id="accept-time" type="time" value={timeValue} onChange={(e) => setTimeValue(e.target.value)} />
        </div>

        <div className={styles.modalActions}>
          <button type="button" className={styles.cancelButton} onClick={onCancel}>Cancel</button>
          <PrimaryButton onClick={handleConfirm}>Add to Itinerary</PrimaryButton>
        </div>
      </div>
    </div>
  )
}
