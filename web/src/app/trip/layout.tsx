'use client'

import { Suspense, useMemo, type ReactNode } from 'react'
import { useLiveQuery } from 'dexie-react-hooks'
import Link from 'next/link'
import { usePathname, useSearchParams } from 'next/navigation'
import { ttidFromString, ttidToString } from '../../core/foundation/ttid'
import type { TripID } from '../../core/domain/identifiers'
import { tripRepository } from '../../viewmodels/useTripListModel'
import { useTribeModel } from '../../viewmodels/useTribeModel'
import { TripShellContext } from '../../features/shell/TripShellContext'
import styles from '../../features/shell/TripShell.module.css'

const TABS = [
  { path: '', label: 'Today', icon: '☀️' },
  { path: 'itinerary', label: 'Itinerary', icon: '🗺️' },
  { path: 'expenses', label: 'Expenses', icon: '💳' },
  { path: 'chat', label: 'Chat', icon: '💬' },
  { path: 'more', label: 'More', icon: '⋯' },
]

/**
 * The per-trip shell: a 5-tab layout (Today/Itinerary/Expenses/Chat/More) matching the
 * native app's `TripDetailView` TabView. Resolves the trip and one shared `TribeModel`
 * once, providing both to every nested tab/page via context — so a member added on the
 * Members screen is instantly visible everywhere else, exactly like the native app's
 * single `TribeModel` shared across all 5 tabs.
 *
 * The trip id travels as `?id=` on every URL under here, not a `[tripId]` path segment —
 * `output: 'export'` can't pre-generate a static file per runtime-only id, so every page
 * resolves to one static HTML file and reads the real id client-side. `useSearchParams()`
 * requires a `<Suspense>` boundary during static export, hence the inner/outer split.
 */
export default function TripShellLayout({ children }: { children: ReactNode }) {
  return (
    <Suspense fallback={<div className={styles.centered}>Loading…</div>}>
      <TripShellInner>{children}</TripShellInner>
    </Suspense>
  )
}

function TripShellInner({ children }: { children: ReactNode }) {
  const searchParams = useSearchParams()
  const pathname = usePathname()
  const tripIdParam = searchParams.get('id')

  const tripID = useMemo(
    () => (tripIdParam !== null ? ttidFromString<'Trip'>(tripIdParam) : undefined),
    [tripIdParam]
  ) as TripID | undefined

  const trip = useLiveQuery(() => (tripID !== undefined ? tripRepository.trip(tripID) : undefined), [tripID])
  const tribe = useTribeModel(tripID ?? (undefined as never))

  if (tripID === undefined) return <div className={styles.centered}>Trip not found.</div>
  if (trip === undefined || tribe.members === undefined) return <div className={styles.centered}>Loading…</div>

  const idQuery = `id=${ttidToString(tripID)}`

  return (
    <TripShellContext.Provider value={{ tripID, trip, tribe }}>
      <div className={styles.shell}>
        <div className={styles.content}>{children}</div>
        <nav className={styles.tabBar}>
          {TABS.map((tab) => {
            const tabPathname = `/trip${tab.path.length > 0 ? `/${tab.path}` : ''}`
            const href = `${tabPathname}?${idQuery}`
            // "Today" (empty path) must match only the exact index route, or it would
            // also light up for every other tab (they all start with "/trip"); the rest
            // match their own subtree too (e.g. "More" stays active while browsing into
            // Suggestions), mirroring the old NavLink's default non-`end` behaviour.
            const isActive = tab.path.length === 0 ? pathname === tabPathname : pathname.startsWith(tabPathname)
            return (
              <Link
                key={tab.label}
                href={href}
                className={isActive ? `${styles.tab} ${styles.tabActive}` : styles.tab}
              >
                <span className={styles.tabIcon}>{tab.icon}</span>
                <span>{tab.label}</span>
              </Link>
            )
          })}
        </nav>
      </div>
    </TripShellContext.Provider>
  )
}
