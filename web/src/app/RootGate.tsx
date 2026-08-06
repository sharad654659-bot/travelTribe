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
  // `loadProfile()` reads localStorage, which doesn't exist during Next's server render —
  // reading it in the initial state (even lazily) makes the server render LoginScreen
  // while the client's first render already has the real profile, a hydration mismatch.
  // Starting both at "unchecked" and reading localStorage in an effect keeps the very
  // first client render identical to the server's.
  const [profile, setProfile] = useState<LocalProfile | undefined>(undefined)
  const [profileChecked, setProfileChecked] = useState(false)
  const [seeded, setSeeded] = useState(false)
  const isFreshLogin = useRef(false)

  useEffect(() => {
    setProfile(loadProfile())
    setProfileChecked(true)
  }, [])

  useEffect(() => {
    if (profile === undefined) return
    seedSampleData({
      tripRepository, membershipRepository, itineraryRepository,
      expenseRepository, suggestionRepository, chatRepository,
    })
      .then(() => (isFreshLogin.current ? applyProfileToAllTrips(profile) : undefined))
      .finally(() => setSeeded(true))
  }, [profile])

  if (!profileChecked) return <LoadingScreen />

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
