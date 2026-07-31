import { compareTTID } from '../foundation/ttid'
import type { TravelerID } from './identifiers'

/**
 * Bookkeeping attached to every synchronisable record. Present from the very first
 * schema even though nothing syncs yet — adding it later would mean a migration over
 * live data, and every record written before the migration would have no logical clock
 * and no tombstone, so it could never be merged safely.
 */
export interface RecordMetadata {
  createdAt: Date
  lastModifiedAt: Date
  lastModifiedBy: TravelerID
  /**
   * A logical clock, incremented on every local edit. Merges key on this rather than on
   * `lastModifiedAt` because device wall clocks genuinely lie — travellers cross time
   * zones and change their clocks constantly.
   */
  lamport: bigint
  /** Soft-delete marker. Records are never physically removed. */
  deletedAt?: Date
}

/** Metadata for a brand-new record. */
export function createdMetadata(author: TravelerID, instant: Date): RecordMetadata {
  return { createdAt: instant, lastModifiedAt: instant, lastModifiedBy: author, lamport: 1n }
}

export function isDeleted(metadata: RecordMetadata): boolean {
  return metadata.deletedAt !== undefined
}

/** Advances the logical clock for a local edit. Returns a new metadata object (the
 * domain types here are treated as immutable, matching how they're used elsewhere). */
export function touch(metadata: RecordMetadata, author: TravelerID, instant: Date): RecordMetadata {
  return {
    ...metadata,
    lastModifiedAt: instant,
    lastModifiedBy: author,
    lamport: metadata.lamport + 1n,
  }
}

/** Marks the record deleted without destroying it. */
export function markDeleted(metadata: RecordMetadata, author: TravelerID, instant: Date): RecordMetadata {
  return { ...touch(metadata, author, instant), deletedAt: instant }
}

/** Advances past a remote clock so a subsequent local edit is ordered after it. */
export function observeRemoteLamport(metadata: RecordMetadata, remoteLamport: bigint): RecordMetadata {
  return { ...metadata, lamport: metadata.lamport > remoteLamport ? metadata.lamport : remoteLamport }
}

/** A record that can be reconciled with a concurrently-edited copy of itself. */
export interface SyncableRecord {
  readonly metadata: RecordMetadata
}

/**
 * Whole-record last-writer-wins, ordered by logical clock. Every entity's `merge` in
 * this codebase reduces to this one function.
 *
 * The tiebreak on `lastModifiedBy` is not cosmetic: without it, two devices with equal
 * Lamport values could each pick themselves as the winner and never converge.
 */
export function mergeLastWriterWins<T extends SyncableRecord>(lhs: T, rhs: T): T {
  if (lhs.metadata.lamport !== rhs.metadata.lamport) {
    return lhs.metadata.lamport > rhs.metadata.lamport ? lhs : rhs
  }
  // TTID is a plain object, so compare structurally (by value), not by reference.
  const authorComparison = compareTTID(lhs.metadata.lastModifiedBy, rhs.metadata.lastModifiedBy)
  if (authorComparison !== 0) {
    // "Greater" is an arbitrary but deterministic tiebreak — the point is both sides
    // compute the same one, not that it's semantically meaningful.
    return authorComparison > 0 ? lhs : rhs
  }
  // Fully identical clocks: prefer the deleted copy, so a delete is not lost to a
  // simultaneous edit.
  return isDeleted(lhs.metadata) ? lhs : rhs
}
