import Dexie, { type EntityTable } from 'dexie'

/**
 * Stored row shapes mirror the domain entities, except every TTID field (id, tripID,
 * and any foreign-key-like id) is stored as its canonical string form instead of the
 * branded `{high, low}` object — IndexedDB key paths only support string/number/date/
 * binary (and arrays thereof), not arbitrary objects, so an ID used as a primary key or
 * index has to be a string. Everything else (bigint amounts, lamport, nested objects,
 * Dates) is stored as-is: IndexedDB's structured-clone storage handles bigint and plain
 * objects fine as non-indexed VALUES, just not as keys.
 *
 * Mapping between the domain shape and this stored shape lives in `mapping.ts`.
 */

export interface StoredTrip {
  id: string
  name: string
  coverImage?: unknown
  dateRangeStartDays: number
  dateRangeEndDays: number
  homeTimeZoneID: string
  destinations: unknown[]
  baseCurrencyCode: string
  baseCurrencyScale: number
  budgetMinorUnits?: bigint
  summary: string
  isArchived: boolean
  isFavorite: boolean
  groupChatLink?: string
  metadata: StoredMetadata
}

export interface StoredMetadata {
  createdAt: Date
  lastModifiedAt: Date
  lastModifiedBy: string
  lamport: bigint
  deletedAt?: Date
}

export interface StoredTraveler {
  id: string
  displayName: string
  email?: string
  avatar?: unknown
  homeCountry?: string
  preferredCurrency?: unknown
  preferredLanguage?: string
  metadata: StoredMetadata
}

export interface StoredMembership {
  id: string
  tripID: string
  travelerID: string
  role: string
  profile: unknown
  joinedAt: Date
  metadata: StoredMetadata
}

export interface StoredItineraryItem {
  id: string
  tripID: string
  kind: unknown
  title: string
  startsAt: Date
  endsAt?: Date
  timeZoneID: string
  dayYear: number
  dayMonth: number
  dayDay: number
  place?: unknown
  costMinorUnits?: bigint
  costCurrencyCode?: string
  costCurrencyScale?: number
  notes: string
  participants: string[]
  orderKey: string
  originSuggestionID?: string
  metadata: StoredMetadata
}

export interface StoredExpense {
  id: string
  tripID: string
  title: string
  originalAmountMinorUnits: bigint
  originalAmountCurrencyCode: string
  originalAmountCurrencyScale: number
  rateToTripCurrency?: unknown
  tripCurrencyAmountMinorUnits?: bigint
  tripCurrencyAmountCurrencyCode?: string
  tripCurrencyAmountCurrencyScale?: number
  paidBy: string
  method: unknown
  shares: unknown[]
  incurredOnYear: number
  incurredOnMonth: number
  incurredOnDay: number
  category: string
  receipts: unknown[]
  notes: string
  metadata: StoredMetadata
}

export interface StoredSettlement {
  id: string
  tripID: string
  from: string
  to: string
  amountMinorUnits: bigint
  amountCurrencyCode: string
  amountCurrencyScale: number
  rateToTripCurrency?: unknown
  tripCurrencyAmountMinorUnits?: bigint
  tripCurrencyAmountCurrencyCode?: string
  tripCurrencyAmountCurrencyScale?: number
  settledOnYear: number
  settledOnMonth: number
  settledOnDay: number
  method: unknown
  note: string
  metadata: StoredMetadata
}

export interface StoredSuggestion {
  id: string
  tripID: string
  authorID: string
  kind: string
  title: string
  details: string
  photos: unknown[]
  estimatedCostMinorUnits?: bigint
  estimatedCostCurrencyCode?: string
  estimatedCostCurrencyScale?: number
  estimatedDuration?: number
  place?: unknown
  proposedDayYear?: number
  proposedDayMonth?: number
  proposedDayDay?: number
  status: unknown
  metadata: StoredMetadata
}

export interface StoredVote {
  id: string
  suggestionID: string
  tripID: string
  travelerID: string
  value: string
  metadata: StoredMetadata
}

export interface StoredComment {
  id: string
  suggestionID: string
  tripID: string
  authorID: string
  body: string
  metadata: StoredMetadata
}

export interface StoredChatMessage {
  id: string
  tripID: string
  authorID: string
  body: string
  sentAt: Date
  metadata: StoredMetadata
}

export interface StoredMedia {
  id: string
  contentType: string
  blob: Blob
}

/** A queued outbox mutation, mirroring native's `MutationEntity` — see `core/domain/
 * mutation.ts`. `payload` is already the SyncCoding-encoded JSON string; nothing here
 * re-derives it. */
export interface StoredMutation {
  id: string
  entityKind: string
  entityID: string
  operation: string
  payload: string
  lamport: bigint
  createdAt: Date
  tripID?: string
  lastModifiedBy: string
  deletedAt?: Date
  extraColumns: Record<string, string>
}

export class TravelTribeDB extends Dexie {
  trips!: EntityTable<StoredTrip, 'id'>
  memberships!: EntityTable<StoredMembership, 'id'>
  itineraryItems!: EntityTable<StoredItineraryItem, 'id'>
  expenses!: EntityTable<StoredExpense, 'id'>
  settlements!: EntityTable<StoredSettlement, 'id'>
  suggestions!: EntityTable<StoredSuggestion, 'id'>
  votes!: EntityTable<StoredVote, 'id'>
  comments!: EntityTable<StoredComment, 'id'>
  chatMessages!: EntityTable<StoredChatMessage, 'id'>
  media!: EntityTable<StoredMedia, 'id'>
  travelers!: EntityTable<StoredTraveler, 'id'>
  mutations!: EntityTable<StoredMutation, 'id'>

  constructor(name = 'travel-tribe') {
    super(name)
    this.version(1).stores({
      trips: 'id, isArchived',
      memberships: 'id, tripID, travelerID',
      itineraryItems: 'id, tripID',
      expenses: 'id, tripID',
      settlements: 'id, tripID',
      suggestions: 'id, tripID',
      votes: 'id, tripID, suggestionID',
      comments: 'id, tripID, suggestionID',
      chatMessages: 'id, tripID, sentAt',
      media: 'id',
    })
    // A traveler's own synced profile (display name, avatar, preferences) — global and
    // shared across every trip they're part of, distinct from the trip-scoped `memberships`
    // table. Added in a new version rather than folded into version(1) so Dexie upgrades
    // any already-created local database cleanly instead of requiring a wipe.
    this.version(2).stores({
      travelers: 'id',
    })
    // The sync outbox — see core/domain/mutation.ts. Indexed by lamport so the drainer
    // can read pending mutations oldest-first without a full-table scan.
    this.version(3).stores({
      mutations: 'id, lamport',
    })
  }
}

let sharedDb: TravelTribeDB | undefined

/** The single shared database instance for the app. Tests construct their own named
 * instance instead of calling this, so they don't share state with each other. */
export function db(): TravelTribeDB {
  if (sharedDb === undefined) sharedDb = new TravelTribeDB()
  return sharedDb
}
