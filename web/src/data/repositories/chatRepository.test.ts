import { describe, expect, it } from 'vitest'
import { deterministicId } from '../../core/test-support/deterministicIds'
import { createdMetadata } from '../../core/domain/recordMetadata'
import type { ChatMessage } from '../../core/domain/chatMessage'
import type { ChatMessageID, TravelerID, TripID } from '../../core/domain/identifiers'
import { freshTestDb } from '../testSupport'
import { ChatRepository } from './chatRepository'

const trip = deterministicId<'Trip'>(1n) as TripID
const alice = deterministicId<'Traveler'>(1n) as TravelerID

function makeMessage(id: bigint, body: string, sentAt: Date): ChatMessage {
  return {
    id: deterministicId<'ChatMessage'>(id) as ChatMessageID,
    tripID: trip,
    authorID: alice,
    body,
    sentAt,
    metadata: createdMetadata(alice, sentAt),
  }
}

describe('ChatRepository', () => {
  it('delivers messages ordered by sentAt', async () => {
    const repo = new ChatRepository(freshTestDb())
    await repo.send(makeMessage(2n, 'Second', new Date('2027-06-01T12:01:00Z')))
    await repo.send(makeMessage(1n, 'First', new Date('2027-06-01T12:00:00Z')))

    const messages = await repo.messages(trip)
    expect(messages.map((m) => m.body)).toEqual(['First', 'Second'])
  })
})
