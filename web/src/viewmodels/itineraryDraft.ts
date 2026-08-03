import type { CalendarDate } from '../core/foundation/calendarDate'
import { lexoRankBetween, type LexoRank } from '../core/foundation/lexoRank'
import type { Money } from '../core/foundation/money'
import { compareTTID, generateTTIDNow } from '../core/foundation/ttid'
import { createdMetadata, touch, type RecordMetadata } from '../core/domain/recordMetadata'
import type { ItineraryItem, ItineraryKind } from '../core/domain/itineraryItem'
import type { ItineraryItemID, PlaceRef, SuggestionID, TravelerID, TripID } from '../core/domain/identifiers'

/**
 * A flat, form-friendly item type. `ItineraryKind` carries associated details (flight
 * numbers, hotel names) that a simple add/edit form doesn't collect; this is the
 * pickable surface, mapping to/from the richer domain kind.
 */
export type ItineraryItemType =
  | 'flight' | 'hotel' | 'carRental' | 'cruise' | 'train'
  | 'activity' | 'restaurant' | 'shopping' | 'attraction' | 'freeTime'

export const ITINERARY_ITEM_TYPES: ItineraryItemType[] = [
  'flight', 'hotel', 'carRental', 'cruise', 'train',
  'activity', 'restaurant', 'shopping', 'attraction', 'freeTime',
]

export function itineraryItemTypeFromKind(kind: ItineraryKind): ItineraryItemType {
  switch (kind.kind) {
    case 'flight': return 'flight'
    case 'lodging': return 'hotel'
    case 'carRental': return 'carRental'
    case 'cruise': return 'cruise'
    case 'train': return 'train'
    case 'activity': return 'activity'
    case 'restaurant': return 'restaurant'
    case 'shopping': return 'shopping'
    case 'attraction': return 'attraction'
    case 'freeTime': return 'freeTime'
  }
}

/** A domain kind for this type, with empty details — used for a new item or when the
 * type is changed; existing details are preserved when the type is unchanged. */
export function defaultKindFor(type: ItineraryItemType): ItineraryKind {
  switch (type) {
    case 'flight': return { kind: 'flight', details: { airline: '', flightNumber: '', departureAirport: '', arrivalAirport: '' } }
    case 'hotel': return { kind: 'lodging', details: { propertyName: '' } }
    case 'carRental': return { kind: 'carRental', details: { operatorName: '' } }
    case 'cruise': return { kind: 'cruise', details: { operatorName: '' } }
    case 'train': return { kind: 'train', details: { operatorName: '' } }
    case 'activity': return { kind: 'activity' }
    case 'restaurant': return { kind: 'restaurant' }
    case 'shopping': return { kind: 'shopping' }
    case 'attraction': return { kind: 'attraction' }
    case 'freeTime': return { kind: 'freeTime' }
  }
}

export function itineraryItemTypeLabel(type: ItineraryItemType): string {
  switch (defaultKindFor(type).kind) {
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

export function itineraryItemTypeEmoji(type: ItineraryItemType): string {
  switch (defaultKindFor(type).kind) {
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

/** The unsaved form of an itinerary item, for both adding and editing. */
export interface ItineraryDraft {
  id: ItineraryItemID
  tripID: TripID
  type: ItineraryItemType
  title: string
  day: CalendarDate
  startsAt: Date
  endsAt?: Date
  timeZoneID: string
  notes: string
  participants: TravelerID[]

  // Carried through on edit so unchanged details, cost, and provenance survive.
  originalKind?: ItineraryKind
  originalMetadata?: RecordMetadata
  cost?: Money
  place?: PlaceRef
  originSuggestionID?: SuggestionID
}

export function isEditingDraft(draft: ItineraryDraft): boolean {
  return draft.originalMetadata !== undefined
}

/** A blank draft for a new item on the given day. */
export function newItineraryDraft(
  tripID: TripID,
  day: CalendarDate,
  startsAt: Date,
  timeZoneID: string,
  type: ItineraryItemType = 'activity'
): ItineraryDraft {
  return {
    id: generateTTIDNow<'ItineraryItem'>(),
    tripID,
    type,
    title: '',
    day,
    startsAt,
    endsAt: new Date(startsAt.getTime() + 3600 * 1000),
    timeZoneID,
    notes: '',
    participants: [],
  }
}

/** A draft pre-filled from an existing item, for editing. */
export function draftFromItem(item: ItineraryItem): ItineraryDraft {
  return {
    id: item.id,
    tripID: item.tripID,
    type: itineraryItemTypeFromKind(item.kind),
    title: item.title,
    day: item.day,
    startsAt: item.startsAt,
    endsAt: item.endsAt,
    timeZoneID: item.timeZoneID,
    notes: item.notes,
    participants: item.participants,
    originalKind: item.kind,
    originalMetadata: item.metadata,
    cost: item.cost,
    place: item.place,
    originSuggestionID: item.originSuggestionID,
  }
}

/** Builds the domain item. `orderKey` is supplied by the caller, which places the item
 * at the right spot in time. */
export function makeItineraryItem(draft: ItineraryDraft, orderKey: LexoRank, author: TravelerID, now: Date): ItineraryItem {
  // Keep the original rich kind (with its details) when the type hasn't changed.
  const kind = draft.originalKind !== undefined && itineraryItemTypeFromKind(draft.originalKind) === draft.type
    ? draft.originalKind
    : defaultKindFor(draft.type)

  const metadata = draft.originalMetadata !== undefined
    ? touch(draft.originalMetadata, author, now)
    : createdMetadata(author, now)

  return {
    id: draft.id,
    tripID: draft.tripID,
    kind,
    title: draft.title.trim(),
    startsAt: draft.startsAt,
    endsAt: draft.endsAt,
    timeZoneID: draft.timeZoneID,
    day: draft.day,
    place: draft.place,
    cost: draft.cost,
    notes: draft.notes,
    participants: draft.participants,
    orderKey,
    originSuggestionID: draft.originSuggestionID,
    metadata,
  }
}

/**
 * A fractional order key that inserts an item at `startsAt` in the timeline, so the
 * agenda stays time-ordered. Shared by `useItineraryModel.save` and the suggestion
 * accept flow, which both need "find the neighbours by start time" — the Swift side
 * duplicates this in two view models; porting it once as a shared utility is a
 * deliberate, harmless improvement over that duplication.
 */
export function orderKeyForTime(
  startsAt: Date,
  items: readonly ItineraryItem[],
  excluding?: ItineraryItemID
): LexoRank {
  const sorted = items
    .filter((i) => (excluding === undefined || compareTTID(i.id, excluding) !== 0) && i.metadata.deletedAt === undefined)
    .slice()
    .sort((a, b) => a.startsAt.getTime() - b.startsAt.getTime())

  let lower: LexoRank | undefined
  let upper: LexoRank | undefined
  for (const item of sorted) {
    if (item.startsAt.getTime() <= startsAt.getTime()) {
      lower = item.orderKey
    } else {
      upper = item.orderKey
      break
    }
  }
  return lexoRankBetween(lower, upper)
}
