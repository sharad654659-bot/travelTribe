import { useState } from 'react'
import { calendarDateToString } from '../../core/foundation/calendarDate'
import { itineraryKindEmoji } from '../../core/domain/itineraryItem'
import { ttidToString } from '../../core/foundation/ttid'
import type { ItineraryItem } from '../../core/domain/itineraryItem'
import { useItineraryModel } from '../../viewmodels/useItineraryModel'
import { newItineraryDraft, draftFromItem, type ItineraryDraft } from '../../viewmodels/itineraryDraft'
import { EmptyState } from '../../design-system/EmptyState'
import { useTripShell } from '../shell/TripShellContext'
import { PageHeader } from '../shell/PageHeader'
import { ItineraryItemForm } from './ItineraryItemForm'
import styles from './ItineraryPage.module.css'

function formatTime(date: Date): string {
  return date.toLocaleTimeString(undefined, { hour: 'numeric', minute: '2-digit' })
}

export function ItineraryPage() {
  const { tripID, trip, tribe } = useTripShell()
  const { days, hasConflict, isEmpty, save, delete: deleteItem } = useItineraryModel(tripID)
  const [draft, setDraft] = useState<ItineraryDraft | undefined>(undefined)

  function openNewItemForm() {
    setDraft(newItineraryDraft(tripID, trip.dateRange.start, new Date(), trip.homeTimeZoneID))
  }

  function openEditForm(item: ItineraryItem) {
    setDraft(draftFromItem(item))
  }

  async function handleSave(updated: ItineraryDraft) {
    const ok = await save(updated)
    if (ok) setDraft(undefined)
  }

  return (
    <div>
      <PageHeader
        title="Itinerary"
        action={
          <button type="button" className={styles.deleteButton} style={{ fontSize: '1.6rem' }} onClick={openNewItemForm} aria-label="Add plan">
            +
          </button>
        }
      />

      {isEmpty ? (
        <EmptyState emoji="🗺️" title="No plans yet" message="Tap + to add a flight, stay, or activity." />
      ) : (
        days.map((day) => (
          <div key={calendarDateToString(day.day)}>
            <div className={styles.dayHeader}>{calendarDateToString(day.day)}</div>
            {day.items.map((item) => (
              <button key={ttidToString(item.id)} type="button" className={styles.row} onClick={() => openEditForm(item)}>
                <span className={styles.emoji}>{itineraryKindEmoji(item.kind)}</span>
                <div style={{ flex: 1 }}>
                  <div className={styles.rowTitle}>
                    {item.title}
                    {hasConflict(item.id) && <span className={styles.conflictBadge}>⚠️</span>}
                  </div>
                  <div className={styles.rowMeta}>
                    {formatTime(item.startsAt)}
                    {item.place !== undefined ? ` · ${item.place.name}` : ''}
                  </div>
                </div>
                <span
                  className={styles.deleteButton}
                  role="button"
                  tabIndex={0}
                  onClick={(e) => {
                    e.stopPropagation()
                    void deleteItem(item.id)
                  }}
                >
                  🗑
                </span>
              </button>
            ))}
          </div>
        ))
      )}

      {draft !== undefined && (
        <ItineraryItemForm
          draft={draft}
          members={tribe.members ?? []}
          onSave={handleSave}
          onCancel={() => setDraft(undefined)}
        />
      )}
    </div>
  )
}
