import { describe, expect, it } from 'vitest'
import { deterministicId } from '../../core/test-support/deterministicIds'
import { createdMetadata } from '../../core/domain/recordMetadata'
import type { Comment, Suggestion, Vote } from '../../core/domain/suggestion'
import type { CommentID, SuggestionID, TravelerID, TripID, VoteID } from '../../core/domain/identifiers'
import { freshTestDb } from '../testSupport'
import { RepositoryError, SuggestionRepository } from './suggestionRepository'

const trip = deterministicId<'Trip'>(1n) as TripID
const author = deterministicId<'Traveler'>(1n) as TravelerID
const now = new Date('2027-06-01T12:00:00Z')

function makeSuggestion(id: bigint): Suggestion {
  return {
    id: deterministicId<'Suggestion'>(id) as SuggestionID,
    tripID: trip,
    authorID: author,
    kind: 'restaurant',
    title: 'Trattoria',
    details: '',
    photos: [],
    status: { kind: 'open' },
    metadata: createdMetadata(author, now),
  }
}

describe('SuggestionRepository', () => {
  it('round-trips a suggestion intact', async () => {
    const repo = new SuggestionRepository(freshTestDb())
    const suggestion = makeSuggestion(1n)
    await repo.upsert(suggestion)

    const [fetched] = await repo.suggestions(trip)
    expect(fetched).toEqual(suggestion)
  })

  it("resolves a vote's tripID automatically from its parent suggestion", async () => {
    const repo = new SuggestionRepository(freshTestDb())
    const suggestion = makeSuggestion(1n)
    await repo.upsert(suggestion)

    const vote: Vote = {
      id: deterministicId<'Vote'>(1n) as VoteID,
      suggestionID: suggestion.id,
      travelerID: author,
      value: 'up',
      metadata: createdMetadata(author, now),
    }
    await repo.upsertVote(vote)

    const votes = await repo.votes(trip)
    expect(votes.length).toBe(1)
    expect(votes[0]).toEqual(vote)
  })

  it("resolves a comment's tripID automatically from its parent suggestion", async () => {
    const repo = new SuggestionRepository(freshTestDb())
    const suggestion = makeSuggestion(1n)
    await repo.upsert(suggestion)

    const comment: Comment = {
      id: deterministicId<'Comment'>(1n) as CommentID,
      suggestionID: suggestion.id,
      authorID: author,
      body: 'Sounds great!',
      metadata: createdMetadata(author, now),
    }
    await repo.upsertComment(comment)

    const comments = await repo.comments(trip)
    expect(comments.length).toBe(1)
    expect(comments[0]).toEqual(comment)
  })

  it('fails rather than orphaning a vote on a suggestion that does not exist locally', async () => {
    const repo = new SuggestionRepository(freshTestDb())
    const orphanVote: Vote = {
      id: deterministicId<'Vote'>(99n) as VoteID,
      suggestionID: deterministicId<'Suggestion'>(999n) as SuggestionID,
      travelerID: author,
      value: 'up',
      metadata: createdMetadata(author, now),
    }
    await expect(repo.upsertVote(orphanVote)).rejects.toThrowError(
      expect.objectContaining({ kind: 'notFound' } satisfies Partial<RepositoryError>)
    )
  })
})
