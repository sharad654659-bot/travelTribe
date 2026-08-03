import { Link } from 'react-router-dom'
import { itineraryKindEmoji } from '../../core/domain/itineraryItem'
import { timeline } from '../../core/itinerary-engine/itineraryOrganizer'
import { daysUntilDeparture, isUnderway } from '../../core/domain/trip'
import { ttidToString } from '../../core/foundation/ttid'
import { useItineraryModel } from '../../app/useItineraryModel'
import { toggleTripFavorite } from '../../app/useTripListModel'
import { useCurrentTravelerID } from '../../app/currentTravelerContext'
import { Avatar } from '../../design-system/Avatar'
import { Chip } from '../../design-system/Chip'
import { CircleButton } from '../../design-system/CircleButton'
import { useTripShell } from './TripShellContext'
import styles from './DashboardPage.module.css'

export function DashboardPage() {
  const { tripID, trip, tribe } = useTripShell()
  const { items } = useItineraryModel(tripID)
  const currentUserID = useCurrentTravelerID()

  const now = new Date()
  const underway = isUnderway(trip, now)
  const days = daysUntilDeparture(trip, now)
  const status = underway ? 'Underway' : days !== undefined && days > 0 ? `${days} days to go` : 'Ready for the adventure'

  const upNext = timeline(items)
    .filter((i) => i.startsAt.getTime() >= now.getTime())
    .slice(0, 3)

  return (
    <div>
      <div className={styles.hero}>
        <div className={styles.heroClip}>
          {trip.coverImage?.remoteURL !== undefined ? (
            <img src={trip.coverImage.remoteURL} alt="" className={styles.heroImg} />
          ) : (
            <div className={styles.heroFallback} aria-hidden="true" />
          )}
          <div className={styles.heroScrim} />
        </div>
        <div className={styles.heroContent}>
          <Chip variant="onPhoto">{status.toUpperCase()}</Chip>
          <div className={styles.tripName}>{trip.name}</div>
        </div>
        <CircleButton
          icon={trip.isFavorite ? '★' : '☆'}
          size={56}
          className={styles.favoriteButton}
          aria-label={trip.isFavorite ? 'Remove from favorites' : 'Add to favorites'}
          onClick={() => void toggleTripFavorite(tripID, currentUserID)}
        />
      </div>

      <div className={styles.section}>
        <div className={styles.sectionHeader}>
          {/* Absolute path, not relative "../members" — this page renders at the INDEX
              route for "/trips/:tripId", where a relative ".." resolves past the parent
              (to "/") rather than to the trip root, a well-known React Router index-route
              gotcha. */}
          <Link to={`/trips/${ttidToString(tripID)}/members`} className={styles.linkTitle}>
            <span className={styles.sectionTitle}>Your travel tribe ›</span>
          </Link>
        </div>
        <div className={styles.tribeRow}>
          {(tribe.members ?? []).map((member) => (
            <div key={ttidToString(member.id)} className={styles.tribeMember}>
              <Avatar emoji={member.emoji} initials={member.name.slice(0, 2).toUpperCase()} size={56} isCurrentUser={member.isCurrentUser} />
              <span>{member.isCurrentUser ? 'You' : member.name}</span>
            </div>
          ))}
        </div>
      </div>

      <div className={styles.section}>
        <div className={styles.sectionHeader}>
          <span className={styles.sectionTitle}>Up next</span>
        </div>
        {upNext.length === 0 ? (
          <div>Nothing planned yet.</div>
        ) : (
          <div className={styles.upNextCard}>
            {upNext.map((item) => (
              <div key={ttidToString(item.id)} className={styles.upNextItem}>
                <span className={styles.upNextEmoji}>{itineraryKindEmoji(item.kind)}</span>
                <div>
                  <div className={styles.upNextTitle}>{item.title}</div>
                  <div className={styles.upNextTime}>
                    {item.startsAt.toLocaleTimeString(undefined, { hour: 'numeric', minute: '2-digit' })}
                  </div>
                </div>
              </div>
            ))}
          </div>
        )}
      </div>
    </div>
  )
}
