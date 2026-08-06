import { mergeChatMessage } from '../../core/domain/chatMessage'
import type { EntityKind, Mutation } from '../../core/domain/mutation'
import { mergeExpense, mergeSettlement } from '../../core/domain/expense'
import { mergeComment, mergeSuggestion, mergeVote } from '../../core/domain/suggestion'
import { mergeItineraryItem } from '../../core/domain/itineraryItem'
import { mergeMembership, mergeTraveler, mergeTrip } from '../../core/domain/trip'
import { db, type TravelTribeDB } from '../db'
import {
  fromStoredChatMessage, fromStoredComment, fromStoredExpense, fromStoredItineraryItem,
  fromStoredMembership, fromStoredSettlement, fromStoredSuggestion, fromStoredTraveler,
  fromStoredTrip, fromStoredVote, toStoredChatMessage, toStoredComment, toStoredExpense,
  toStoredItineraryItem, toStoredMembership, toStoredSettlement, toStoredSuggestion,
  toStoredTraveler, toStoredTrip, toStoredVote,
} from '../mapping'
import { MutationOutbox } from '../repositories/mutationOutbox'
import { supabase } from './supabaseClient'
import {
  decodeChatMessage, decodeComment, decodeExpense, decodeItineraryItem, decodeMembership,
  decodeSettlement, decodeSuggestion, decodeTraveler, decodeTrip, decodeVote,
} from './wireDecode'

/**
 * Drains the local `MutationOutbox` to Supabase (push) and fetches everything changed
 * remotely since the last pull (pull) — the web mirror of native's
 * `SupabaseSyncEngine.swift`. See that file for the design rationale shared by both
 * platforms: one-mutation-at-a-time push with failure isolation (so a bad mutation
 * doesn't block the ones behind it forever), and pull applying directly to storage
 * rather than through a repository's `upsert` (which would re-enqueue an outbox
 * mutation for a write that only happened because of an incoming pull, ping-ponging
 * forever). The server's `sync_row_guard` trigger is the actual conflict-resolution
 * backstop for push; this engine doesn't need to pre-check anything before pushing.
 */

const TABLE_NAMES: Record<EntityKind, string> = {
  trip: 'trips',
  membership: 'memberships',
  traveler: 'profiles',
  itineraryItem: 'itinerary_items',
  suggestion: 'suggestions',
  vote: 'votes',
  comment: 'comments',
  expense: 'expenses',
  settlement: 'settlements',
  chatMessage: 'chat_messages',
}

const ENTITY_KINDS: EntityKind[] = [
  'trip', 'membership', 'traveler', 'itineraryItem', 'suggestion',
  'vote', 'comment', 'expense', 'settlement', 'chatMessage',
]

function wireRow(mutation: Mutation): Record<string, unknown> {
  const row: Record<string, unknown> = {
    id: mutation.entityID,
    lamport: Number(mutation.lamport),
    last_modified_by: mutation.lastModifiedBy,
    payload: JSON.parse(mutation.payload) as unknown,
  }
  if (mutation.tripID !== undefined) row.trip_id = mutation.tripID
  if (mutation.deletedAt !== undefined) row.deleted_at = mutation.deletedAt.toISOString()
  for (const [column, value] of Object.entries(mutation.extraColumns)) row[column] = value
  return row
}

let isDraining = false

/** Drains everything currently pending. Safe to call repeatedly/concurrently — a call
 * that arrives while another is already draining just returns immediately. */
export async function push(database: TravelTribeDB = db()): Promise<void> {
  if (isDraining) return
  isDraining = true
  try {
    const outbox = new MutationOutbox(database)
    for (;;) {
      const [mutation] = await outbox.pending(1)
      if (mutation === undefined) break
      try {
        const { error } = await supabase.from(TABLE_NAMES[mutation.entityKind]).upsert(wireRow(mutation))
        if (error !== null) throw error
        await outbox.acknowledge([mutation.id])
      } catch {
        break
      }
    }
  } finally {
    isDraining = false
  }
}

// --- Pull ------------------------------------------------------------------------------

interface RemoteRow {
  id: string
  trip_id?: string | null
  payload: unknown
  updated_at: string
}

/** Per-entity-kind "last pulled `updated_at`" cursor, so a pull only fetches what's
 * changed since the previous one. `localStorage` rather than IndexedDB: this is a
 * device-local sync bookkeeping detail, not app data. */
function cursorKey(kind: EntityKind): string {
  return `tt.sync.cursor.${kind}`
}
function getCursor(kind: EntityKind): string {
  return localStorage.getItem(cursorKey(kind)) ?? '1970-01-01T00:00:00.000Z'
}
function setCursor(kind: EntityKind, value: string): void {
  localStorage.setItem(cursorKey(kind), value)
}

let isPulling = false

/** Fetches everything changed since the last pull, across every entity kind, and merges
 * it into local storage. No per-trip filtering is needed — Row Level Security already
 * scopes every table to rows this signed-in user can see.
 *
 * Known simplification, same as native: this does not re-broadcast to already-open
 * `useLiveQuery` subscriptions beyond what a plain Dexie table write already triggers,
 * so a screen open when a pull lands refreshes on the next natural re-fetch — bounded by
 * pull's own cadence (foreground/trip-open), not continuous. */
export async function pull(database: TravelTribeDB = db()): Promise<void> {
  if (isPulling) return
  isPulling = true
  try {
    for (const kind of ENTITY_KINDS) {
      await pullOne(kind, database)
    }
  } finally {
    isPulling = false
  }
}

async function pullOne(kind: EntityKind, database: TravelTribeDB): Promise<void> {
  try {
    const { data, error } = await supabase
      .from(TABLE_NAMES[kind])
      .select()
      .gt('updated_at', getCursor(kind))
      .order('updated_at', { ascending: true })
    if (error !== null) throw error
    const rows = (data ?? []) as RemoteRow[]
    for (const row of rows) {
      try {
        await applyRemote(kind, row, database)
      } catch {
        // Best-effort per row — one malformed row shouldn't block the rest of the batch.
      }
    }
    const last = rows[rows.length - 1]
    if (last !== undefined) setCursor(kind, last.updated_at)
  } catch {
    // Best-effort per entity kind — one table failing to pull (e.g. a transient network
    // error) shouldn't block the others.
  }
}

async function applyRemote(kind: EntityKind, row: RemoteRow, database: TravelTribeDB): Promise<void> {
  switch (kind) {
    case 'trip': {
      const remote = decodeTrip(row.payload)
      const existing = await database.trips.get(row.id)
      const merged = existing === undefined ? remote : mergeTrip(fromStoredTrip(existing), remote)
      await database.trips.put(toStoredTrip(merged))
      return
    }
    case 'membership': {
      const remote = decodeMembership(row.payload)
      const existing = await database.memberships.get(row.id)
      const merged = existing === undefined ? remote : mergeMembership(fromStoredMembership(existing), remote)
      await database.memberships.put(toStoredMembership(merged))
      return
    }
    case 'traveler': {
      const remote = decodeTraveler(row.payload)
      const existing = await database.travelers.get(row.id)
      const merged = existing === undefined ? remote : mergeTraveler(fromStoredTraveler(existing), remote)
      await database.travelers.put(toStoredTraveler(merged))
      return
    }
    case 'itineraryItem': {
      const remote = decodeItineraryItem(row.payload)
      const existing = await database.itineraryItems.get(row.id)
      const merged = existing === undefined ? remote : mergeItineraryItem(fromStoredItineraryItem(existing), remote)
      await database.itineraryItems.put(toStoredItineraryItem(merged))
      return
    }
    case 'suggestion': {
      const remote = decodeSuggestion(row.payload)
      const existing = await database.suggestions.get(row.id)
      const merged = existing === undefined ? remote : mergeSuggestion(fromStoredSuggestion(existing), remote)
      await database.suggestions.put(toStoredSuggestion(merged))
      return
    }
    case 'vote': {
      const remote = decodeVote(row.payload)
      const tripId = row.trip_id ?? ''
      const existing = await database.votes.get(row.id)
      const merged = existing === undefined ? remote : mergeVote(fromStoredVote(existing), remote)
      await database.votes.put(toStoredVote(merged, tripId))
      return
    }
    case 'comment': {
      const remote = decodeComment(row.payload)
      const tripId = row.trip_id ?? ''
      const existing = await database.comments.get(row.id)
      const merged = existing === undefined ? remote : mergeComment(fromStoredComment(existing), remote)
      await database.comments.put(toStoredComment(merged, tripId))
      return
    }
    case 'expense': {
      const remote = decodeExpense(row.payload)
      const existing = await database.expenses.get(row.id)
      const merged = existing === undefined ? remote : mergeExpense(fromStoredExpense(existing), remote)
      await database.expenses.put(toStoredExpense(merged))
      return
    }
    case 'settlement': {
      const remote = decodeSettlement(row.payload)
      const existing = await database.settlements.get(row.id)
      const merged = existing === undefined ? remote : mergeSettlement(fromStoredSettlement(existing), remote)
      await database.settlements.put(toStoredSettlement(merged))
      return
    }
    case 'chatMessage': {
      const remote = decodeChatMessage(row.payload)
      const existing = await database.chatMessages.get(row.id)
      const merged = existing === undefined ? remote : mergeChatMessage(fromStoredChatMessage(existing), remote)
      await database.chatMessages.put(toStoredChatMessage(merged))
      return
    }
  }
}
