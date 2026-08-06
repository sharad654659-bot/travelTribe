import { useState } from 'react'
import Link from 'next/link'
import { ttidToString } from '../../core/foundation/ttid'
import type { Trip } from '../../core/domain/trip'
import { useTripListModel, type TripSummary } from '../../viewmodels/useTripListModel'
import { useCurrentTraveler } from '../../viewmodels/useTravelerModel'
import { signOut } from '../../data/sync/supabaseAuth'
import { EmptyState } from '../../design-system/EmptyState'
import { Avatar } from '../../design-system/Avatar'
import { Chip } from '../../design-system/Chip'
import { CircleButton } from '../../design-system/CircleButton'
import { CreateTripForm } from './CreateTripForm'
import styles from './TripListPage.module.css'

function ProfileMenu() {
  const [open, setOpen] = useState(false)
  const traveler = useCurrentTraveler()

  function handleLogOut() {
    void signOut()
  }

  return (
    <div className={styles.profileMenu}>
      <button type="button" className={styles.profileButton} onClick={() => setOpen((v) => !v)} aria-label="Account">
        <Avatar initials={(traveler?.displayName ?? 'You').slice(0, 2).toUpperCase()} size={36} />
      </button>
      {open && (
        <div className={styles.profileDropdown}>
          <div className={styles.profileName}>{traveler?.displayName ?? 'You'}</div>
          {traveler?.email !== undefined && <div className={styles.profileEmail}>{traveler.email}</div>}
          <button type="button" className={styles.logOutButton} onClick={handleLogOut}>Log out</button>
        </div>
      )}
    </div>
  )
}

function formatShortDate(day: { year: number; month: number; day: number }): string {
  return new Date(Date.UTC(day.year, day.month - 1, day.day)).toLocaleDateString(undefined, {
    month: 'short',
    day: 'numeric',
  })
}

function StatusChip({ trip }: { trip: TripSummary }) {
  if (trip.isUnderway) {
    return <Chip variant="onPhoto" icon="✈️">Underway</Chip>
  }
  if (trip.daysUntilDeparture !== undefined && trip.daysUntilDeparture > 0) {
    return <Chip variant="onPhoto" icon="⏱">{trip.daysUntilDeparture} days to go</Chip>
  }
  return <Chip variant="onPhoto" icon="✅">Completed</Chip>
}

function TripCard({ trip, onToggleFavorite }: { trip: TripSummary; onToggleFavorite: (id: TripSummary['id']) => void }) {
  return (
    <Link href={`/trip?id=${ttidToString(trip.id)}`} className={styles.card}>
      <div className={styles.photo}>
        {trip.coverImage?.remoteURL !== undefined ? (
          <img src={trip.coverImage.remoteURL} alt="" className={styles.photoImg} />
        ) : (
          <div className={styles.photoFallback} aria-hidden="true">🧳</div>
        )}
        <CircleButton
          icon={trip.isFavorite ? '★' : '☆'}
          size={34}
          className={styles.favoriteButton}
          aria-label={trip.isFavorite ? 'Remove from favorites' : 'Add to favorites'}
          onClick={(e) => {
            e.preventDefault()
            e.stopPropagation()
            onToggleFavorite(trip.id)
          }}
        />
        <div className={styles.photoBadge}>
          <StatusChip trip={trip} />
        </div>
      </div>
      <div className={styles.cardBody}>
        <div className={styles.tripName}>{trip.name}</div>
        <div className={styles.dateRange}>
          {formatShortDate(trip.dateRange.start)} – {formatShortDate(trip.dateRange.end)}
        </div>
      </div>
    </Link>
  )
}

export function TripListPage() {
  const { trips, createTrip, toggleFavorite } = useTripListModel()
  const [showCreate, setShowCreate] = useState(false)

  async function handleCreate(trip: Trip) {
    await createTrip(trip)
    setShowCreate(false)
  }

  return (
    <div>
      <div className={styles.header}>
        <h1 className={styles.title}>Travel Tribe</h1>
        <div className={styles.headerActions}>
          <ProfileMenu />
          <button type="button" className={styles.addButton} onClick={() => setShowCreate(true)} aria-label="New trip">
            +
          </button>
        </div>
      </div>

      {trips === undefined ? null : trips.length === 0 ? (
        <EmptyState emoji="🧳" title="No trips yet" message="Tap + to plan your first trip together." />
      ) : (
        <div className={styles.grid}>
          {trips.map((trip) => (
            <TripCard key={ttidToString(trip.id)} trip={trip} onToggleFavorite={(id) => void toggleFavorite(id)} />
          ))}
        </div>
      )}

      {showCreate && <CreateTripForm onCreate={handleCreate} onCancel={() => setShowCreate(false)} />}
    </div>
  )
}
