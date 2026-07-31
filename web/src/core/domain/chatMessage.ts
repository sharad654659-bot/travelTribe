import { compareTTID } from '../foundation/ttid'
import { mergeLastWriterWins, type RecordMetadata, type SyncableRecord } from './recordMetadata'
import type { ChatMessageID, TravelerID, TripID } from './identifiers'

/**
 * A message in a trip's group chat. Text-only for now. Messages are append-only and
 * ordered by (sentAt, id), so a sync merge never loses or reorders someone's words.
 */
export interface ChatMessage extends SyncableRecord {
  readonly id: ChatMessageID
  readonly tripID: TripID
  readonly authorID: TravelerID
  body: string
  sentAt: Date
  metadata: RecordMetadata
}

export function mergeChatMessage(lhs: ChatMessage, rhs: ChatMessage): ChatMessage {
  // A message body is never edited in milestone 1, so last-writer-wins on the clock is
  // safe; it also lets a delete (tombstone) win.
  return mergeLastWriterWins(lhs, rhs)
}

export function compareChatMessage(a: ChatMessage, b: ChatMessage): number {
  const timeDiff = a.sentAt.getTime() - b.sentAt.getTime()
  if (timeDiff !== 0) return timeDiff
  return compareTTID(a.id, b.id)
}
