import { useMemo } from 'react'
import { useLiveQuery } from 'dexie-react-hooks'
import { NavLink, Outlet, useParams } from 'react-router-dom'
import { ttidFromString } from '../../core/foundation/ttid'
import type { TripID } from '../../core/domain/identifiers'
import { tripRepository } from '../../app/useTripListModel'
import { useTribeModel } from '../../app/useTribeModel'
import { TripShellContext } from './TripShellContext'
import styles from './TripShell.module.css'

const TABS = [
  { to: '', label: 'Today', icon: '☀️', end: true },
  { to: 'itinerary', label: 'Itinerary', icon: '🗺️' },
  { to: 'expenses', label: 'Expenses', icon: '💳' },
  { to: 'chat', label: 'Chat', icon: '💬' },
  { to: 'more', label: 'More', icon: '⋯' },
]

/**
 * The per-trip shell: a 5-tab layout (Today/Itinerary/Expenses/Chat/More) matching the
 * native app's `TripDetailView` TabView. Resolves the trip and one shared `TribeModel`
 * once, providing both to every nested tab/page via context — so a member added on the
 * Members screen is instantly visible everywhere else, exactly like the native app's
 * single `TribeModel` shared across all 5 tabs.
 */
export function TripShell() {
  const { tripId } = useParams<{ tripId: string }>()
  const tripID = useMemo(() => (tripId !== undefined ? ttidFromString<'Trip'>(tripId) : undefined), [tripId]) as
    | TripID
    | undefined

  const trip = useLiveQuery(() => (tripID !== undefined ? tripRepository.trip(tripID) : undefined), [tripID])
  const tribe = useTribeModel(tripID ?? (undefined as never))

  if (tripID === undefined) return <div className={styles.centered}>Trip not found.</div>
  if (trip === undefined || tribe.members === undefined) return <div className={styles.centered}>Loading…</div>

  return (
    <TripShellContext.Provider value={{ tripID, trip, tribe }}>
      <div className={styles.shell}>
        <div className={styles.content}>
          <Outlet />
        </div>
        <nav className={styles.tabBar}>
          {TABS.map((tab) => (
            <NavLink
              key={tab.label}
              to={tab.to}
              end={tab.end}
              className={({ isActive }) => (isActive ? `${styles.tab} ${styles.tabActive}` : styles.tab)}
            >
              <span className={styles.tabIcon}>{tab.icon}</span>
              <span>{tab.label}</span>
            </NavLink>
          ))}
        </nav>
      </div>
    </TripShellContext.Provider>
  )
}
