'use client'

import { useEffect, useRef, useState, type ReactNode } from 'react'
import type { Session } from '@supabase/supabase-js'
import { createdMetadata } from '../core/domain/recordMetadata'
import type { Traveler } from '../core/domain/trip'
import { ttidFromString, type TTID } from '../core/foundation/ttid'
import { CurrentTravelerProvider } from '../viewmodels/currentTravelerContext'
import { LoadingScreen } from '../design-system/LoadingScreen'
import { LoginScreen } from '../features/auth/LoginScreen'
import { onAuthStateChange } from '../data/sync/supabaseAuth'
import { runIdentityMigration } from '../data/sync/identityMigration'
import { pull, push } from '../data/sync/syncEngine'
import { seedSampleData } from '../data/sampleDataSeeder'
import { tripRepository } from '../viewmodels/useTripListModel'
import { membershipRepository } from '../viewmodels/useTribeModel'
import { itineraryRepository } from '../viewmodels/useItineraryModel'
import { expenseRepository } from '../viewmodels/useExpenseListModel'
import { suggestionRepository } from '../viewmodels/useSuggestionsModel'
import { chatRepository } from '../viewmodels/useChatModel'
import { travelerRepository } from '../viewmodels/useTravelerModel'

/** Gates the whole app behind a real Supabase Auth session, first-launch seeding, and an
 * initial sync pull/push — mirroring native's `RootView`/`SignedInRootView` split.
 * `session === undefined` means "not checked yet" (Supabase restoring a persisted
 * session, or confirming there isn't one); `null` means signed out. */
export function RootGate({ children }: { children: ReactNode }) {
  const [session, setSession] = useState<Session | null | undefined>(undefined)
  const [currentUser, setCurrentUser] = useState<Traveler | undefined>(undefined)
  const [startedUp, setStartedUp] = useState(false)
  const pendingDisplayName = useRef<string | undefined>(undefined)

  useEffect(() => {
    return onAuthStateChange((next) => {
      setSession(next)
      if (next === null) {
        setCurrentUser(undefined)
        setStartedUp(false)
      }
    })
  }, [])

  // Resolves (or creates, on first sign-up) the local `Traveler` profile for the
  // signed-in account.
  useEffect(() => {
    if (session === undefined || session === null) return
    let cancelled = false
    const travelerID: TTID<'Traveler'> | undefined = ttidFromString<'Traveler'>(session.user.id)
    if (travelerID === undefined) return

    void (async () => {
      const existing = await travelerRepository.traveler(travelerID)
      if (existing !== undefined) {
        if (!cancelled) setCurrentUser(existing)
        return
      }
      const displayName = pendingDisplayName.current ?? session.user.email?.split('@')[0] ?? 'You'
      const traveler: Traveler = {
        id: travelerID,
        displayName,
        email: session.user.email,
        metadata: createdMetadata(travelerID, new Date()),
      }
      await travelerRepository.upsert(traveler)
      pendingDisplayName.current = undefined
      if (!cancelled) setCurrentUser(traveler)
    })()

    return () => { cancelled = true }
  }, [session])

  // Claims pre-existing local trips under the real identity, seeds demo data on a
  // genuinely empty store, then does one pull/push round trip.
  useEffect(() => {
    if (currentUser === undefined) return
    let cancelled = false
    void (async () => {
      await runIdentityMigration(currentUser.id, tripRepository, membershipRepository)
      await seedSampleData({
        tripRepository, membershipRepository, itineraryRepository,
        expenseRepository, suggestionRepository, chatRepository,
      })
      await pull()
      await push()
      if (!cancelled) setStartedUp(true)
    })()
    return () => { cancelled = true }
  }, [currentUser])

  if (session === undefined) return <LoadingScreen />

  if (session === null) {
    return <LoginScreen onRegisterName={(name) => { pendingDisplayName.current = name }} />
  }

  if (currentUser === undefined || !startedUp) return <LoadingScreen />

  return <CurrentTravelerProvider travelerID={currentUser.id}>{children}</CurrentTravelerProvider>
}
