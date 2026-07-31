import { BrowserRouter, Route, Routes } from 'react-router-dom'
import { TripListPage } from './features/trips/TripListPage'
import { TripShell } from './features/shell/TripShell'
import { DashboardPage } from './features/shell/DashboardPage'
import { ItineraryPage } from './features/itinerary/ItineraryPage'
import { ExpensesPage } from './features/expenses/ExpensesPage'
import { ChatPage } from './features/chat/ChatPage'
import { MorePage } from './features/more/MorePage'
import { SuggestionsListPage } from './features/suggestions/SuggestionsListPage'
import { SuggestionDetailPage } from './features/suggestions/SuggestionDetailPage'
import { MembersPage } from './features/members/MembersPage'

export default function App() {
  return (
    <BrowserRouter>
      <Routes>
        <Route path="/" element={<TripListPage />} />
        <Route path="/trips/:tripId" element={<TripShell />}>
          <Route index element={<DashboardPage />} />
          <Route path="itinerary" element={<ItineraryPage />} />
          <Route path="expenses" element={<ExpensesPage />} />
          <Route path="chat" element={<ChatPage />} />
          <Route path="more" element={<MorePage />} />
          <Route path="more/suggestions" element={<SuggestionsListPage />} />
          <Route path="more/suggestions/:suggestionId" element={<SuggestionDetailPage />} />
          <Route path="members" element={<MembersPage />} />
        </Route>
      </Routes>
    </BrowserRouter>
  )
}
