import { StrictMode, useEffect, useRef, useState } from 'react'
import { createRoot } from 'react-dom/client'
import './index.css'
import App from './App.tsx'
import { CurrentTravelerProvider } from './app/currentTravelerContext'
import { LoadingScreen } from './design-system/LoadingScreen'
import { LoginScreen } from './features/auth/LoginScreen'
import { applyProfileToAllTrips, loadProfile, type LocalProfile } from './app/profile'
import { seedSampleData } from './data/sampleDataSeeder'
import { tripRepository } from './app/useTripListModel'
import { membershipRepository } from './app/useTribeModel'
import { itineraryRepository } from './app/useItineraryModel'
import { expenseRepository } from './app/useExpenseListModel'
import { suggestionRepository } from './app/useSuggestionsModel'
import { chatRepository } from './app/useChatModel'

function Root() {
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

  return (
    <CurrentTravelerProvider>
      <App />
    </CurrentTravelerProvider>
  )
}

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <Root />
  </StrictMode>
)
