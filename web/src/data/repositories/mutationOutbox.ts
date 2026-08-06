import type { Mutation } from '../../core/domain/mutation'
import type { MutationID } from '../../core/domain/identifiers'
import { ttidToString } from '../../core/foundation/ttid'
import { db, type TravelTribeDB } from '../db'
import { fromStoredMutation, toStoredMutation } from '../mapping'

/** Records local writes so they can later be pushed to Supabase — the web mirror of
 * native's `SwiftDataMutationOutbox` (see `MutationOutbox.swift`/`SwiftDataMutationOutbox.swift`).
 * Every existing repository's write methods enqueue directly into this table (see the
 * `enqueue` calls added to `tripRepository.ts` etc.) rather than through a shared
 * instance, so a write is never recorded without its mutation, in the same spirit as the
 * native `MutationOutbox` protocol's own doc comment. */
export class MutationOutbox {
  private readonly database: TravelTribeDB
  constructor(database: TravelTribeDB = db()) {
    this.database = database
  }

  async enqueue(mutation: Mutation): Promise<void> {
    await this.database.mutations.put(toStoredMutation(mutation))
  }

  async pending(limit: number): Promise<Mutation[]> {
    const rows = await this.database.mutations.orderBy('lamport').limit(limit).toArray()
    return rows.map(fromStoredMutation)
  }

  async acknowledge(ids: MutationID[]): Promise<void> {
    await this.database.mutations.bulkDelete(ids.map((id) => ttidToString(id)))
  }

  async pendingCount(): Promise<number> {
    return this.database.mutations.count()
  }
}
