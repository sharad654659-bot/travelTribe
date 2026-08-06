import { createContext, useContext, type ReactNode } from 'react'
import type { TravelerID } from '../core/domain/identifiers'

/**
 * The signed-in traveller. Backed by a real Supabase Auth session — `RootGate` resolves
 * the session's user id into a local `Traveler` record and provides it here, mirroring
 * native's `AppEnvironment.currentUser`. `undefined` outside a provider is a programmer
 * error: every screen renders inside `RootGate`, which never mounts `children` until a
 * traveller id is resolved.
 */
const CurrentTravelerContext = createContext<TravelerID | undefined>(undefined)

export function CurrentTravelerProvider({ travelerID, children }: { travelerID: TravelerID; children: ReactNode }) {
  return <CurrentTravelerContext.Provider value={travelerID}>{children}</CurrentTravelerContext.Provider>
}

export function useCurrentTravelerID(): TravelerID {
  const value = useContext(CurrentTravelerContext)
  if (value === undefined) throw new Error('useCurrentTravelerID() called outside CurrentTravelerProvider')
  return value
}
