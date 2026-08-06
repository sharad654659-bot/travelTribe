import type { ChatMessage } from '../../core/domain/chatMessage'
import { compareChatMessage } from '../../core/domain/chatMessage'
import type { TripID } from '../../core/domain/identifiers'
import { ttidToString } from '../../core/foundation/ttid'
import { enqueueMutation } from '../sync/enqueueMutation'
import { db, type TravelTribeDB } from '../db'
import { fromStoredChatMessage, toStoredChatMessage } from '../mapping'

export class ChatRepository {
  private readonly database: TravelTribeDB
  constructor(database: TravelTribeDB = db()) {
    this.database = database
  }

  async messages(tripId: TripID): Promise<ChatMessage[]> {
    const rows = await this.database.chatMessages.where('tripID').equals(ttidToString(tripId)).toArray()
    return rows
      .map(fromStoredChatMessage)
      .filter((m) => m.metadata.deletedAt === undefined)
      .sort(compareChatMessage)
  }

  async send(message: ChatMessage): Promise<void> {
    await this.database.chatMessages.put(toStoredChatMessage(message))
    await enqueueMutation(this.database, message, 'chatMessage', ttidToString(message.id), {
      tripID: ttidToString(message.tripID),
    })
  }
}
