import type { EntityKind, Mutation } from '../../core/domain/mutation'
import type { RecordMetadata } from '../../core/domain/recordMetadata'
import { generateTTIDNow, ttidToString } from '../../core/foundation/ttid'
import type { TravelTribeDB } from '../db'
import { MutationOutbox } from '../repositories/mutationOutbox'
import { stringifyForSync } from './syncCoding'
import { toWireValue } from './wirePayload'

/**
 * Builds and enqueues the outbox mutation for a just-written domain record — the web
 * mirror of native's `mutationEntity` helper (`SwiftDataRepositories.swift`). Callers
 * pass the FINAL resolved value (post-merge, if a merge happened), never the raw
 * incoming argument, so a losing/stale write never gets enqueued as if it won.
 *
 * Takes the caller's own `TravelTribeDB` instance (not the shared `db()` singleton
 * directly) so a repository constructed against a test-only database — see
 * `freshTestDb()` — enqueues into that same isolated database, not the app's real one.
 */
export async function enqueueMutation(
  database: TravelTribeDB,
  record: { metadata: RecordMetadata },
  kind: EntityKind,
  entityID: string,
  options: { tripID?: string; extraColumns?: Record<string, string> } = {}
): Promise<void> {
  const mutation: Mutation = {
    id: generateTTIDNow<'Mutation'>(),
    entityKind: kind,
    entityID,
    operation: 'upsert',
    payload: stringifyForSync(toWireValue(record)),
    lamport: record.metadata.lamport,
    createdAt: record.metadata.lastModifiedAt,
    tripID: options.tripID,
    lastModifiedBy: ttidToString(record.metadata.lastModifiedBy),
    deletedAt: record.metadata.deletedAt,
    extraColumns: options.extraColumns ?? {},
  }
  await new MutationOutbox(database).enqueue(mutation)
}
