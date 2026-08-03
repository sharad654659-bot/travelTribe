'use client'

import { useEffect, useRef, useState, type ReactNode } from 'react'
import { CurrentTravelerProvider } from '../viewmodels/currentTravelerContext'
import { LoadingScreen } from '../design-system/LoadingScreen'
import { LoginScreen } from '../features/auth/LoginScreen'
import { applyProfileToAllTrips, loadProfile, type LocalProfile } from '../viewmodels/profile'
import { seedSampleData } from '../data/sampleDataSeeder'
import { tripRepository } from '../viewmodels/useTripListModel'
import { membershipRepository } from '../viewmodels/useTribeModel'
import { itineraryRepository } from '../viewmodels/useItineraryModel'
import { expenseRepository } from '../viewmodels/useExpenseListModel'
import { suggestionRepository } from '../viewmodels/useSuggestionsModel'
import { chatRepository } from '../viewmodels/useChatModel'

/** Gates the whole app behind login + first-launch seeding, exactly like the old
 * `main.tsx`'s `Root` did — relocated here since Next's `app/layout.tsx` is a server
 * component and this needs client-side state (IndexedDB access, login flow). */
export function RootGate({ children }: { children: ReactNode }) {
  const [profile, setProfile] = useState<LocalProfile | undefined>(() => loadProfile())
  const [seeded, setSeeded] = useState(false)
  const isFreshLogin = useRef(false)

  useEffect(() => {
    if (profile === undefined) return
    seedSampleData({
      tripRepository, membershipRepository, itineraryRepository,
      expenseRepository, suggestionRepository, chatRepository,
    })
      .then(() => (isFreshLogin.current ? applyProfileToAllTrips(profile) : undefined))
      .finally(() => setSeeded(true))
  }, [profile])

  if (profile === undefined) {
    return (
      <LoginScreen
        onLogin={(newProfile) => {
          isFreshLogin.current = true
          setProfile(newProfile)
        }}
      />
    )
  }

  if (!seeded) return <LoadingScreen />

  return <CurrentTravelerProvider>{children}</CurrentTravelerProvider>
}
