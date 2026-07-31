import { Link } from 'react-router-dom'
import { itineraryKindEmoji } from '../../core/domain/itineraryItem'
import { timeline } from '../../core/itinerary-engine/itineraryOrganizer'
import { daysUntilDeparture, isUnderway } from '../../core/domain/trip'
import { ttidToString } from '../../core/foundation/ttid'
import { useItineraryModel } from '../../app/useItineraryModel'
import { Avatar } from '../../design-system/Avatar'
import { useTripShell } from './TripShellContext'
import styles from './DashboardPage.module.css'

export function DashboardPage() {
  const { tripID, trip, tribe } = useTripShell()
  const { items } = useItineraryModel(tripID)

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
        <div className={styles.tripName}>{trip.name}</div>
        <div className={styles.status}>{status}</div>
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
              <Avatar emoji={member.emoji} initials={member.name.slice(0, 2).toUpperCase()} />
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
          upNext.map((item) => (
            <div key={ttidToString(item.id)} className={styles.upNextItem}>
              <span className={styles.upNextEmoji}>{itineraryKindEmoji(item.kind)}</span>
              <div>
                <div className={styles.upNextTitle}>{item.title}</div>
                <div className={styles.upNextTime}>
                  {item.startsAt.toLocaleTimeString(undefined, { hour: 'numeric', minute: '2-digit' })}
                </div>
              </div>
            </div>
          ))
        )}
      </div>
    </div>
  )
}
