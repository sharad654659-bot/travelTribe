import { StrictMode, useEffect, useState } from 'react'
import { createRoot } from 'react-dom/client'
import './index.css'
import App from './App.tsx'
import { CurrentTravelerProvider } from './app/currentTravelerContext'
import { seedSampleData } from './data/sampleDataSeeder'
import { tripRepository } from './app/useTripListModel'
import { membershipRepository } from './app/useTribeModel'
import { itineraryRepository } from './app/useItineraryModel'
import { expenseRepository } from './app/useExpenseListModel'
import { suggestionRepository } from './app/useSuggestionsModel'
import { chatRepository } from './app/useChatModel'

function Root() {
  const [seeded, setSeeded] = useState(false)

  useEffect(() => {
    seedSampleData({
      tripRepository, membershipRepository, itineraryRepository,
      expenseRepository, suggestionRepository, chatRepository,
    }).finally(() => setSeeded(true))
  }, [])

  if (!seeded) return null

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
