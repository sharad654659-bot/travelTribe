import type { MutationID } from './identifiers'

/** Which entity kind a mutation touches — mirrors native's `EntityKind` (`TTDomain/
 * Mutation.swift`) exactly, so a pushed mutation's `entityKind` string means the same
 * thing regardless of which platform wrote it. */
export type EntityKind =
  | 'trip' | 'membership' | 'traveler' | 'itineraryItem' | 'suggestion'
  | 'vote' | 'comment' | 'expense' | 'settlement' | 'chatMessage'

export type MutationOperation = 'upsert' | 'delete'

/**
 * A record that a local write happened, captured so it can later be pushed to Supabase.
 * Mirrors native's `Mutation` struct field-for-field (see `TTDomain/Mutation.swift`) —
 * `tripID`, `lastModifiedBy`, `deletedAt`, and `extraColumns` are captured explicitly at
 * enqueue time rather than re-derived from `payload` at push time, for the same reasons
 * documented there (e.g. `Vote`/`Comment` don't carry a `tripID` field on the domain
 * struct itself — it's resolved via their parent suggestion by the repository).
 */
export interface Mutation {
  id: MutationID
  entityKind: EntityKind
  entityID: string
  operation: MutationOperation
  /** The entity's SyncCoding-encoded JSON (see `data/sync/syncCoding.ts`) — the same
   * bytes that get pushed to Supabase's `payload` jsonb column unchanged. */
  payload: string
  lamport: bigint
  createdAt: Date
  tripID?: string
  lastModifiedBy: string
  deletedAt?: Date
  extraColumns: Record<string, string>
}
