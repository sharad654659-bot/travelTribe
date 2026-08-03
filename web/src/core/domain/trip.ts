import type { Currency } from '../foundation/currency'
import {
  calendarDateFromInstant,
  daysUntil,
  dayCount as rangeDayCount,
  rangeContains,
  type CalendarDate,
  type CalendarDateRange,
} from '../foundation/calendarDate'
import type { Money } from '../foundation/money'
import { mergeLastWriterWins, type RecordMetadata, type SyncableRecord } from './recordMetadata'
import type { CountryCode, MediaRef, MembershipID, PlaceRef, TravelerID, TripID } from './identifiers'

/** A place the trip visits. */
export interface Destination {
  readonly id: string
  name: string
  countryCode?: CountryCode
  place?: PlaceRef
  arrival?: CalendarDate
  departure?: CalendarDate
}

/** A shared trip — the root object everything else hangs from. */
export interface Trip extends SyncableRecord {
  readonly id: TripID
  name: string
  coverImage?: MediaRef
  /** Trip-local days, deliberately not a real Date. */
  dateRange: CalendarDateRange
  /** IANA identifier, e.g. "Europe/Rome" — the trip's own zone, independent of any
   * traveller's device zone. */
  homeTimeZoneID: string
  destinations: Destination[]
  /** The single currency every balance is ultimately expressed in — there must be
   * exactly one, or "do I owe €40 or $43?" answers differently on two screens. */
  baseCurrency: Currency
  budget?: Money
  summary: string
  isArchived: boolean
  isFavorite: boolean
  /** A WhatsApp group invite link, if the group keeps its main chat there. */
  groupChatLink?: string
  metadata: RecordMetadata
}

export function mergeTrip(lhs: Trip, rhs: Trip): Trip {
  return mergeLastWriterWins(lhs, rhs)
}

export function tripDayCount(trip: Trip): number {
  return rangeDayCount(trip.dateRange)
}

/** Whole days until departure, relative to the trip's own zone rather than the viewer's
 * — so two travellers in different countries see the same countdown. */
export function daysUntilDeparture(trip: Trip, now: Date): number | undefined {
  const today = calendarDateFromInstant(now, trip.homeTimeZoneID)
  if (today === undefined) return undefined
  return daysUntil(today, trip.dateRange.start)
}

export function isUnderway(trip: Trip, now: Date): boolean {
  const today = calendarDateFromInstant(now, trip.homeTimeZoneID)
  if (today === undefined) return false
  return rangeContains(trip.dateRange, today)
}

// --- Roles ---------------------------------------------------------------------------

/** Ordered by privilege, lowest first, so a numeric comparison expresses "at least this
 * powerful". */
export type TripRole = 'guest' | 'traveler' | 'organizer' | 'owner'

const ROLE_RANK: Record<TripRole, number> = { guest: 0, traveler: 1, organizer: 2, owner: 3 }

export function compareTripRole(a: TripRole, b: TripRole): number {
  return ROLE_RANK[a] - ROLE_RANK[b]
}

export function roleAtLeast(role: TripRole, minimum: TripRole): boolean {
  return ROLE_RANK[role] >= ROLE_RANK[minimum]
}

/** A playful role label shown next to a traveller's avatar. */
export type TravelRoleLabel =
  | { kind: 'chiefNavigator' }
  | { kind: 'budgetBoss' }
  | { kind: 'memoryMaker' }
  | { kind: 'foodHunter' }
  | { kind: 'coffeeAddict' }
  | { kind: 'shoppingExpert' }
  | { kind: 'partyStarter' }
  | { kind: 'roadTripCaptain' }
  | { kind: 'custom'; title: string }

export function travelRoleEmoji(label: TravelRoleLabel): string {
  switch (label.kind) {
    case 'chiefNavigator': return '🧭'
    case 'budgetBoss': return '💰'
    case 'memoryMaker': return '📷'
    case 'foodHunter': return '🍕'
    case 'coffeeAddict': return '☕'
    case 'shoppingExpert': return '🛍️'
    case 'partyStarter': return '🎉'
    case 'roadTripCaptain': return '🚗'
    case 'custom': return '⭐'
  }
}

export function travelRoleTitle(label: TravelRoleLabel): string {
  switch (label.kind) {
    case 'chiefNavigator': return 'Chief Navigator'
    case 'budgetBoss': return 'Budget Boss'
    case 'memoryMaker': return 'Memory Maker'
    case 'foodHunter': return 'Food Hunter'
    case 'coffeeAddict': return 'Coffee Addict'
    case 'shoppingExpert': return 'Shopping Expert'
    case 'partyStarter': return 'Party Starter'
    case 'roadTripCaptain': return 'Road Trip Captain'
    case 'custom': return label.title
  }
}

export const TRAVEL_ROLE_PRESETS: TravelRoleLabel[] = [
  { kind: 'chiefNavigator' }, { kind: 'budgetBoss' }, { kind: 'memoryMaker' }, { kind: 'foodHunter' },
  { kind: 'coffeeAddict' }, { kind: 'shoppingExpert' }, { kind: 'partyStarter' }, { kind: 'roadTripCaptain' },
]

/** How a traveller presents themselves *on one particular trip* — per-trip rather than
 * per-account, since the same person can be "Budget Boss" on one trip and "Party
 * Starter" on another. */
export interface TripProfile {
  nickname?: string
  avatar?: MediaRef
  favoriteEmoji?: string
  countryFlag?: CountryCode
  travelRole?: TravelRoleLabel
  /** International form (e.g. "+39 06 1234 5678"), used for 1:1 WhatsApp deep links. */
  phoneNumber?: string
}

export function emptyTripProfile(): TripProfile {
  return {}
}

/** Links a traveller to a trip, carrying their role and per-trip persona. */
export interface Membership extends SyncableRecord {
  readonly id: MembershipID
  readonly tripID: TripID
  readonly travelerID: TravelerID
  role: TripRole
  profile: TripProfile
  joinedAt: Date
  metadata: RecordMetadata
}

export function mergeMembership(lhs: Membership, rhs: Membership): Membership {
  // Callers must re-assert the "trip always has an owner" invariant across the whole
  // roster after merging; it can't be enforced by looking at one record alone.
  return mergeLastWriterWins(lhs, rhs)
}

/** A person, independent of any trip. */
export interface Traveler extends SyncableRecord {
  readonly id: TravelerID
  displayName: string
  email?: string
  avatar?: MediaRef
  homeCountry?: CountryCode
  preferredCurrency?: Currency
  preferredLanguage?: string
  metadata: RecordMetadata
}

export function mergeTraveler(lhs: Traveler, rhs: Traveler): Traveler {
  return mergeLastWriterWins(lhs, rhs)
}
