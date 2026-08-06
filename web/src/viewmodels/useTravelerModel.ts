import { useLiveQuery } from 'dexie-react-hooks'
import type { Traveler } from '../core/domain/trip'
import { TravelerRepository } from '../data/repositories/travelerRepository'
import { useCurrentTravelerID } from './currentTravelerContext'

const travelerRepository = new TravelerRepository()

/** The signed-in traveller's own synced profile record — display name, email, avatar. */
export function useCurrentTraveler(): Traveler | undefined {
  const travelerID = useCurrentTravelerID()
  return useLiveQuery(() => travelerRepository.traveler(travelerID), [travelerID])
}

export { travelerRepository }
