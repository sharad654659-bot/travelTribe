import { markDeleted } from '../../core/domain/recordMetadata'
import type { Comment, Suggestion, Vote } from '../../core/domain/suggestion'
import type { TravelerID, TripID } from '../../core/domain/identifiers'
import { ttidToString } from '../../core/foundation/ttid'
import { enqueueMutation } from '../sync/enqueueMutation'
import { db, type TravelTribeDB } from '../db'
import {
  fromStoredComment, fromStoredSuggestion, fromStoredVote,
  toStoredComment, toStoredSuggestion, toStoredVote,
} from '../mapping'

export class RepositoryError extends Error {
  readonly kind: 'notFound'
  constructor(kind: 'notFound') {
    super(`Repository error: ${kind}`)
    this.name = 'RepositoryError'
    this.kind = kind
  }
}

/**
 * `Vote`/`Comment` domain types don't carry `tripID` themselves (only `suggestionID`),
 * matching the Swift domain shape exactly — so writing one requires resolving its trip
 * by looking up the parent suggestion first. Throws `notFound` rather than orphaning a
 * vote/comment under no trip if the suggestion doesn't exist locally.
 */
export class SuggestionRepository {
  private readonly database: TravelTribeDB
  constructor(database: TravelTribeDB = db()) {
    this.database = database
  }

  async suggestions(tripId: TripID): Promise<Suggestion[]> {
    const rows = await this.database.suggestions.where('tripID').equals(ttidToString(tripId)).toArray()
    return rows.map(fromStoredSuggestion)
  }

  async votes(tripId: TripID): Promise<Vote[]> {
    const rows = await this.database.votes.where('tripID').equals(ttidToString(tripId)).toArray()
    return rows.map(fromStoredVote)
  }

  async comments(tripId: TripID): Promise<Comment[]> {
    const rows = await this.database.comments.where('tripID').equals(ttidToString(tripId)).toArray()
    return rows.map(fromStoredComment)
  }

  async upsert(suggestion: Suggestion): Promise<void> {
    const key = ttidToString(suggestion.id)
    const existing = await this.database.suggestions.get(key)
    if (existing !== undefined && existing.metadata.lamport > suggestion.metadata.lamport) return
    await this.database.suggestions.put(toStoredSuggestion(suggestion))
    await enqueueMutation(this.database, suggestion, 'suggestion', key, {
      tripID: ttidToString(suggestion.tripID),
    })
  }

  private async tripIdForSuggestion(suggestionId: string): Promise<string> {
    const suggestionRow = await this.database.suggestions.get(suggestionId)
    if (suggestionRow === undefined) throw new RepositoryError('notFound')
    return suggestionRow.tripID
  }

  async upsertVote(vote: Vote): Promise<void> {
    const tripId = await this.tripIdForSuggestion(ttidToString(vote.suggestionID))
    const key = ttidToString(vote.id)
    const existing = await this.database.votes.get(key)
    if (existing !== undefined && existing.metadata.lamport > vote.metadata.lamport) return
    await this.database.votes.put(toStoredVote(vote, tripId))
    await enqueueMutation(this.database, vote, 'vote', key, {
      tripID: tripId,
      extraColumns: { suggestion_id: ttidToString(vote.suggestionID) },
    })
  }

  async upsertComment(comment: Comment): Promise<void> {
    const tripId = await this.tripIdForSuggestion(ttidToString(comment.suggestionID))
    const key = ttidToString(comment.id)
    const existing = await this.database.comments.get(key)
    if (existing !== undefined && existing.metadata.lamport > comment.metadata.lamport) return
    await this.database.comments.put(toStoredComment(comment, tripId))
    await enqueueMutation(this.database, comment, 'comment', key, {
      tripID: tripId,
      extraColumns: { suggestion_id: ttidToString(comment.suggestionID) },
    })
  }

  async softDeleteSuggestion(suggestionId: string, author: TravelerID, instant: Date): Promise<void> {
    const row = await this.database.suggestions.get(suggestionId)
    if (row === undefined) return
    const suggestion = fromStoredSuggestion(row)
    const deleted = { ...suggestion, metadata: markDeleted(suggestion.metadata, author, instant) }
    await this.database.suggestions.put(toStoredSuggestion(deleted))
    await enqueueMutation(this.database, deleted, 'suggestion', suggestionId, {
      tripID: ttidToString(deleted.tripID),
    })
  }
}
