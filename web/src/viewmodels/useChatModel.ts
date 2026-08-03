import { useLiveQuery } from 'dexie-react-hooks'
import { useMemo, useState } from 'react'
import { compareTTID, generateTTIDNow } from '../core/foundation/ttid'
import { createdMetadata, touch } from '../core/domain/recordMetadata'
import type { ChatMessage } from '../core/domain/chatMessage'
import type { ChatMessageID, TravelerID, TripID } from '../core/domain/identifiers'
import { ChatRepository } from '../data/repositories/chatRepository'
import { TripRepository } from '../data/repositories/tripRepository'
import { useCurrentTravelerID } from './currentTravelerContext'

export interface ChatRow {
  id: ChatMessageID
  authorID: TravelerID
  body: string
  sentAt: Date
  isCurrentUser: boolean
}

const chatRepository = new ChatRepository()
const tripRepositoryForChat = new TripRepository()

/** Drives the group chat for one trip. */
export function useChatModel(tripID: TripID) {
  const currentUser = useCurrentTravelerID()
  const messages = useLiveQuery(() => chatRepository.messages(tripID), [tripID])
  const trip = useLiveQuery(() => tripRepositoryForChat.trip(tripID), [tripID])
  const [errorMessage, setErrorMessage] = useState<string | undefined>(undefined)

  const rows: ChatRow[] = useMemo(() => {
    if (messages === undefined) return []
    return messages.map((m) => ({
      id: m.id,
      authorID: m.authorID,
      body: m.body,
      sentAt: m.sentAt,
      isCurrentUser: compareTTID(m.authorID, currentUser) === 0,
    }))
  }, [messages, currentUser])

  const whatsAppLink = trip?.groupChatLink

  const hasValidWhatsAppLink =
    whatsAppLink !== undefined && (whatsAppLink.includes('chat.whatsapp.com') || whatsAppLink.startsWith('https://wa.me'))

  async function send(text: string): Promise<void> {
    const trimmed = text.trim()
    if (trimmed.length === 0) return
    const now = new Date()
    const message: ChatMessage = {
      id: generateTTIDNow<'ChatMessage'>(),
      tripID,
      authorID: currentUser,
      body: trimmed,
      sentAt: now,
      metadata: createdMetadata(currentUser, now),
    }
    try {
      await chatRepository.send(message)
      setErrorMessage(undefined)
    } catch {
      setErrorMessage("Message didn't send.")
    }
  }

  async function setWhatsAppLink(link: string | undefined): Promise<void> {
    const cleaned = link?.trim()
    const value = cleaned === undefined || cleaned.length === 0 ? undefined : cleaned
    try {
      const current = await tripRepositoryForChat.trip(tripID)
      if (current === undefined) return
      await tripRepositoryForChat.upsert({
        ...current,
        groupChatLink: value,
        metadata: touch(current.metadata, currentUser, new Date()),
      })
      setErrorMessage(undefined)
    } catch {
      setErrorMessage("Couldn't save the WhatsApp link.")
    }
  }

  return { rows, whatsAppLink, hasValidWhatsAppLink, errorMessage, send, setWhatsAppLink }
}

export { chatRepository }
