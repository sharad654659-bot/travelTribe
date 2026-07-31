import { TravelTribeDB } from './db'

let counter = 0

/** A fresh, uniquely-named database per call, so persistence tests never share state
 * with each other (unlike the shared `db()` singleton the app itself uses). */
export function freshTestDb(): TravelTribeDB {
  counter += 1
  return new TravelTribeDB(`test-db-${counter}-${Date.now()}`)
}
