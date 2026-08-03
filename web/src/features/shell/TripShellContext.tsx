import { createContext, useContext } from 'react'
import type { Trip } from '../../core/domain/trip'
import type { TripID } from '../../core/domain/identifiers'
import type { useTribeModel } from '../../viewmodels/useTribeModel'

export interface TripShellContextValue {
  tripID: TripID
  trip: Trip
  tribe: ReturnType<typeof useTribeModel>
}

export const TripShellContext = createContext<TripShellContextValue | undefined>(undefined)

/** The current trip, its id, and the shared tribe (members/roles) model — provided once
 * by `TripShell` and read by every tab/page nested under it, mirroring how the native
 * app creates one `TribeModel` per trip and injects it via the SwiftUI environment. */
export function useTripShell(): TripShellContextValue {
  const value = useContext(TripShellContext)
  if (value === undefined) throw new Error('useTripShell must be used within a TripShell route')
  return value
}
