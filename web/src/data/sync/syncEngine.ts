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
    // Snapshot everything pending, then push each independently: a mutation the server
    // rejects is left in the outbox (unacknowledged) and retried on the next drain, but
    // it never blocks the ones behind it — the failure isolation this engine promises.
    // Iterating a fixed snapshot (rather than re-reading the head) is what keeps a
    // persistently-failing head mutation from spinning forever.
    const pending = await outbox.pending(Number.MAX_SAFE_INTEGER)
    for (const mutation of pending) {
      try {
        const { error } = await supabase.from(TABLE_NAMES[mutation.entityKind]).upsert(wireRow(mutation))
        if (error !== null) throw error
        await outbox.acknowledge([mutation.id])
      } catch {
        continue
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
    // Advance the cursor only across rows that actually applied. Stopping at the first
    // failure (rather than skipping past it) means a row that failed for a transient
    // reason is re-fetched on the next pull instead of being silently lost — the cursor
    // never moves beyond a row this device hasn't successfully merged.
    let lastApplied: string | undefined
    for (const row of rows) {
      try {
        await applyRemote(kind, row, database)
        lastApplied = row.updated_at
      } catch {
        break
      }
    }
    if (lastApplied !== undefined) setCursor(kind, lastApplied)
  } catch {
    // Best-effort per entity kind — one table failing to pull (e.g. a transient network
    // error) shouldn't block the others.
  }
}

type ApplyFn = (row: RemoteRow, database: TravelTribeDB) => Promise<void>

/** Builds the decode → get → merge-or-remote → put pipeline shared by every entity kind.
 * `toStored` always receives the row's `trip_id` (as `''` when absent); kinds that don't
 * need it simply ignore the argument. */
function applier<Stored, Domain>(
  table: (db: TravelTribeDB) => { get(id: string): Promise<Stored | undefined>; put(s: Stored): Promise<unknown> },
  decode: (payload: unknown) => Domain,
  fromStored: (s: Stored) => Domain,
  merge: (existing: Domain, remote: Domain) => Domain,
  toStored: (d: Domain, tripId: string) => Stored,
): ApplyFn {
  return async (row, database) => {
    const remote = decode(row.payload)
    const existing = await table(database).get(row.id)
    const merged = existing === undefined ? remote : merge(fromStored(existing), remote)
    await table(database).put(toStored(merged, row.trip_id ?? ''))
  }
}

const APPLIERS: Record<EntityKind, ApplyFn> = {
  trip: applier((d) => d.trips, decodeTrip, fromStoredTrip, mergeTrip, (m) => toStoredTrip(m)),
  membership: applier((d) => d.memberships, decodeMembership, fromStoredMembership, mergeMembership, (m) => toStoredMembership(m)),
  traveler: applier((d) => d.travelers, decodeTraveler, fromStoredTraveler, mergeTraveler, (m) => toStoredTraveler(m)),
  itineraryItem: applier((d) => d.itineraryItems, decodeItineraryItem, fromStoredItineraryItem, mergeItineraryItem, (m) => toStoredItineraryItem(m)),
  suggestion: applier((d) => d.suggestions, decodeSuggestion, fromStoredSuggestion, mergeSuggestion, (m) => toStoredSuggestion(m)),
  vote: applier((d) => d.votes, decodeVote, fromStoredVote, mergeVote, (m, tripId) => toStoredVote(m, tripId)),
  comment: applier((d) => d.comments, decodeComment, fromStoredComment, mergeComment, (m, tripId) => toStoredComment(m, tripId)),
  expense: applier((d) => d.expenses, decodeExpense, fromStoredExpense, mergeExpense, (m) => toStoredExpense(m)),
  settlement: applier((d) => d.settlements, decodeSettlement, fromStoredSettlement, mergeSettlement, (m) => toStoredSettlement(m)),
  chatMessage: applier((d) => d.chatMessages, decodeChatMessage, fromStoredChatMessage, mergeChatMessage, (m) => toStoredChatMessage(m)),
}

async function applyRemote(kind: EntityKind, row: RemoteRow, database: TravelTribeDB): Promise<void> {
  await APPLIERS[kind](row, database)
}
