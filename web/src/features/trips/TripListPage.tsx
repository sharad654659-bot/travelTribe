import { useState } from 'react'
import { Link } from 'react-router-dom'
import { ttidToString } from '../../core/foundation/ttid'
import type { Trip } from '../../core/domain/trip'
import { useTripListModel, type TripSummary } from '../../app/useTripListModel'
import { EmptyState } from '../../design-system/EmptyState'
import { CreateTripForm } from './CreateTripForm'
import styles from './TripListPage.module.css'

function formatShortDate(day: { year: number; month: number; day: number }): string {
  return new Date(Date.UTC(day.year, day.month - 1, day.day)).toLocaleDateString(undefined, {
    month: 'short',
    day: 'numeric',
  })
}

function StatusChip({ trip }: { trip: TripSummary }) {
  if (trip.isUnderway) {
    return <span className={`${styles.statusChip} ${styles.statusUnderway}`}>✈️ Underway</span>
  }
  if (trip.daysUntilDeparture !== undefined && trip.daysUntilDeparture > 0) {
    return <span className={`${styles.statusChip} ${styles.statusUpcoming}`}>⏱ {trip.daysUntilDeparture} days to go</span>
  }
  return <span className={`${styles.statusChip} ${styles.statusCompleted}`}>✅ Completed</span>
}

export function TripListPage() {
  const { trips, createTrip } = useTripListModel()
  const [showCreate, setShowCreate] = useState(false)

  async function handleCreate(trip: Trip) {
    await createTrip(trip)
    setShowCreate(false)
  }

  return (
    <div>
      <div className={styles.header}>
        <h1 className={styles.title}>Travel Tribe</h1>
        <button type="button" className={styles.addButton} onClick={() => setShowCreate(true)} aria-label="New trip">
          +
        </button>
      </div>

      {trips === undefined ? null : trips.length === 0 ? (
        <EmptyState emoji="🧳" title="No trips yet" message="Tap + to plan your first trip together." />
      ) : (
        <div className={styles.list}>
          {trips.map((trip) => (
            <Link key={ttidToString(trip.id)} to={`/trips/${ttidToString(trip.id)}`} className={styles.card}>
              <div className={styles.hero}>
                <div className={styles.tripName}>{trip.name}</div>
                <div className={styles.destinations}>{trip.destinationSummary}</div>
              </div>
              <div className={styles.footer}>
                <span>
                  {formatShortDate(trip.dateRange.start)} – {formatShortDate(trip.dateRange.end)}
                </span>
                <StatusChip trip={trip} />
              </div>
            </Link>
          ))}
        </div>
      )}

      {showCreate && <CreateTripForm onCreate={handleCreate} onCancel={() => setShowCreate(false)} />}
    </div>
  )
}
