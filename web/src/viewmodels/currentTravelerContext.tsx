import { createContext, useContext, type ReactNode } from 'react'
import { CURRENT_USER_ID } from '../data/sampleDataSeeder'
import type { TravelerID } from '../core/domain/identifiers'

/**
 * The signed-in traveller. Milestone 1 has a single, fixed local identity — no
 * accounts/sync backend yet — mirroring the native app's `AppEnvironment.currentUser`.
 * A real context still exists (rather than importing the constant everywhere) so the
 * rest of the app doesn't hard-code an assumption that breaks the moment accounts land.
 */
const CurrentTravelerContext = createContext<TravelerID>(CURRENT_USER_ID)

export function CurrentTravelerProvider({ children }: { children: ReactNode }) {
  return <CurrentTravelerContext.Provider value={CURRENT_USER_ID}>{children}</CurrentTravelerContext.Provider>
}

export function useCurrentTravelerID(): TravelerID {
  return useContext(CurrentTravelerContext)
}
