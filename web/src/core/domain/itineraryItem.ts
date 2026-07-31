import type { CalendarDate } from '../foundation/calendarDate'
import type { LexoRank } from '../foundation/lexoRank'
import type { Money } from '../foundation/money'
import { mergeLastWriterWins, type RecordMetadata, type SyncableRecord } from './recordMetadata'
import type { ItineraryItemID, PlaceRef, SuggestionID, TravelerID, TripID } from './identifiers'

export interface FlightDetails {
  airline: string
  flightNumber: string
  departureAirport: string
  arrivalAirport: string
  confirmationCode?: string
  seat?: string
}

export interface LodgingDetails {
  propertyName: string
  confirmationCode?: string
  roomType?: string
  checkInTime?: string
  checkOutTime?: string
}

export interface TransportDetails {
  operatorName: string
  reference?: string
  origin?: string
  destination?: string
}

/**
 * What kind of thing an itinerary entry is. Free time is a real case, not the absence of
 * one: a group needs to block out an unplanned afternoon so nobody schedules over it.
 */
export type ItineraryKind =
  | { kind: 'flight'; details: FlightDetails }
  | { kind: 'lodging'; details: LodgingDetails }
  | { kind: 'carRental'; details: TransportDetails }
  | { kind: 'cruise'; details: TransportDetails }
  | { kind: 'train'; details: TransportDetails }
  | { kind: 'activity' }
  | { kind: 'restaurant' }
  | { kind: 'shopping' }
  | { kind: 'attraction' }
  | { kind: 'freeTime' }

export function itineraryKindEmoji(k: ItineraryKind): string {
  switch (k.kind) {
    case 'flight': return '✈️'
    case 'lodging': return '🏨'
    case 'carRental': return '🚗'
    case 'cruise': return '🛳️'
    case 'train': return '🚆'
    case 'activity': return '🎯'
    case 'restaurant': return '🍽️'
    case 'shopping': return '🛍️'
    case 'attraction': return '🗺️'
    case 'freeTime': return '🌤️'
  }
}

export function itineraryKindLabel(k: ItineraryKind): string {
  switch (k.kind) {
    case 'flight': return 'Flight'
    case 'lodging': return 'Stay'
    case 'carRental': return 'Car rental'
    case 'cruise': return 'Cruise'
    case 'train': return 'Train'
    case 'activity': return 'Activity'
    case 'restaurant': return 'Restaurant'
    case 'shopping': return 'Shopping'
    case 'attraction': return 'Attraction'
    case 'freeTime': return 'Free time'
  }
}

/** Overnight stays legitimately span days and must not be reported as clashing with
 * everything scheduled during them. */
export function spansMultipleDays(k: ItineraryKind): boolean {
  return k.kind === 'lodging'
}

/** One entry on the shared itinerary. */
export interface ItineraryItem extends SyncableRecord {
  readonly id: ItineraryItemID
  readonly tripID: TripID
  kind: ItineraryKind
  title: string
  /** The absolute instant, for ordering and "what's next". */
  startsAt: Date
  endsAt?: Date
  /** The item's OWN zone — a flight lands in a different one from where it took off. */
  timeZoneID: string
  /** Which trip day this belongs to. Stored, not derived, so it can't drift when a
   * traveller's phone changes zone mid-trip. */
  day: CalendarDate
  place?: PlaceRef
  cost?: Money
  notes: string
  /** Empty means "the whole tribe / unspecified". */
  participants: TravelerID[]
  /** Fractional index for drag-and-drop. Moving one item rewrites only that item. */
  orderKey: LexoRank
  /** Set when this item was promoted from a group suggestion. */
  originSuggestionID?: SuggestionID
  metadata: RecordMetadata
}

export function mergeItineraryItem(lhs: ItineraryItem, rhs: ItineraryItem): ItineraryItem {
  return mergeLastWriterWins(lhs, rhs)
}

/** Treats a missing end as a zero-length instant. */
export function effectiveEnd(item: ItineraryItem): Date {
  return item.endsAt ?? item.startsAt
}

export function itemDuration(item: ItineraryItem): number {
  return effectiveEnd(item).getTime() - item.startsAt.getTime()
}

/**
 * Whether two entries occupy overlapping time. Touching endpoints do NOT overlap: a
 * 10:00-11:00 museum visit followed by an 11:00 lunch is a schedule, not a conflict.
 */
export function itemsOverlap(a: ItineraryItem, b: ItineraryItem): boolean {
  return a.startsAt < effectiveEnd(b) && b.startsAt < effectiveEnd(a)
}
