import { useLiveQuery } from 'dexie-react-hooks'
import { useMemo, useState } from 'react'
import type { CalendarDate } from '../core/foundation/calendarDate'
import type { Money } from '../core/foundation/money'
import { compareTTID, generateTTIDNow, ttidKey } from '../core/foundation/ttid'
import { createdMetadata, touch } from '../core/domain/recordMetadata'
import type { MediaRef, PlaceRef, SuggestionID, TravelerID, TripID } from '../core/domain/identifiers'
import type { Comment, Suggestion, SuggestionKind, SuggestionStatus, Vote, VoteValue } from '../core/domain/suggestion'
import type { ItineraryItemType } from './itineraryDraft'
import { defaultKindFor, orderKeyForTime } from './itineraryDraft'
import { promote, ranked } from '../core/itinerary-engine/suggestionEngine'
import { evaluate, requirePermission, type PermissionContext } from '../core/permissions/permissions'
import { SuggestionRepository } from '../data/repositories/suggestionRepository'
import { itineraryRepository } from './useItineraryModel'
import { useCurrentTravelerID } from './currentTravelerContext'

export interface SuggestionDraft {
  kind: SuggestionKind
  title: string
  details: string
  estimatedCost?: Money
  estimatedDurationMinutes?: number
  place?: PlaceRef
  photos: MediaRef[]
}

export interface SuggestionRow {
  id: SuggestionID
  authorID: TravelerID
  kind: SuggestionKind
  title: string
  details: string
  estimatedCost?: Money
  estimatedDuration?: number
  place?: PlaceRef
  photos: MediaRef[]
  status: SuggestionStatus
  upvotes: number
  downvotes: number
  score: number
  commentCount: number
  myVote?: VoteValue
}

export interface SuggestionCommentRow {
  id: string
  authorID: TravelerID
  body: string
  createdAt: Date
}

const suggestionRepository = new SuggestionRepository()

/** Maps a suggestion kind to a sensible default itinerary type when it's accepted. */
export function defaultItineraryTypeFor(kind: SuggestionKind): ItineraryItemType {
  switch (kind) {
    case 'destination': return 'attraction'
    case 'restaurant': return 'restaurant'
    case 'attraction': return 'attraction'
    case 'shopping': return 'shopping'
    case 'scenicRoute': return 'activity'
    case 'coffeeStop': return 'restaurant'
    case 'hiddenGem': return 'activity'
  }
}

export function useSuggestionsModel(tripID: TripID, permissionContext: PermissionContext) {
  const currentUser = useCurrentTravelerID()
  const suggestions = useLiveQuery(() => suggestionRepository.suggestions(tripID), [tripID])
  const votes = useLiveQuery(() => suggestionRepository.votes(tripID), [tripID])
  const comments = useLiveQuery(() => suggestionRepository.comments(tripID), [tripID])
  const [errorMessage, setErrorMessage] = useState<string | undefined>(undefined)

  const canDecide = evaluate({ kind: 'decideSuggestion' }, permissionContext).allowed

  const makeRow = useMemo(() => {
    return (suggestion: Suggestion, tally: { upvotes: number; downvotes: number }): SuggestionRow => {
      const myVoteRecord = (votes ?? []).find(
        (v) => ttidKey(v.suggestionID) === ttidKey(suggestion.id)
          && compareTTID(v.travelerID, currentUser) === 0
          && v.metadata.deletedAt === undefined
      )
      const myVote = myVoteRecord !== undefined && myVoteRecord.value !== 'neutral' ? myVoteRecord.value : undefined
      const commentCount = (comments ?? []).filter(
        (c) => ttidKey(c.suggestionID) === ttidKey(suggestion.id) && c.metadata.deletedAt === undefined
      ).length
      return {
        id: suggestion.id,
        authorID: suggestion.authorID,
        kind: suggestion.kind,
        title: suggestion.title,
        details: suggestion.details,
        estimatedCost: suggestion.estimatedCost,
        estimatedDuration: suggestion.estimatedDuration,
        place: suggestion.place,
        photos: suggestion.photos,
        status: suggestion.status,
        upvotes: tally.upvotes,
        downvotes: tally.downvotes,
        score: tally.upvotes - tally.downvotes,
        commentCount,
        myVote,
      }
    }
  }, [votes, comments, currentUser])

  const { open, savedForLater, decided } = useMemo(() => {
    if (suggestions === undefined || votes === undefined) {
      return { open: [] as SuggestionRow[], savedForLater: [] as SuggestionRow[], decided: [] as SuggestionRow[] }
    }
    const rankedAll = ranked(suggestions, votes)
    const toRows = (predicate: (s: Suggestion) => boolean) =>
      rankedAll.filter((r) => predicate(r.suggestion)).map((r) => makeRow(r.suggestion, r.tally))

    return {
      open: toRows((s) => s.status.kind === 'open'),
      savedForLater: toRows((s) => s.status.kind === 'savedForLater'),
      decided: toRows((s) => s.status.kind === 'accepted' || s.status.kind === 'rejected'),
    }
  }, [suggestions, votes, makeRow])

  function row(suggestionID: SuggestionID): SuggestionRow | undefined {
    return [...open, ...savedForLater, ...decided].find((r) => ttidKey(r.id) === ttidKey(suggestionID))
  }

  function commentsFor(suggestionID: SuggestionID): SuggestionCommentRow[] {
    return (comments ?? [])
      .filter((c) => ttidKey(c.suggestionID) === ttidKey(suggestionID) && c.metadata.deletedAt === undefined)
      .sort((a, b) => (a.metadata.lamport !== b.metadata.lamport
        ? Number(a.metadata.lamport - b.metadata.lamport)
        : ttidKey(a.id) < ttidKey(b.id) ? -1 : 1))
      .map((c) => ({ id: ttidKey(c.id), authorID: c.authorID, body: c.body, createdAt: c.metadata.createdAt }))
  }

  async function submit(draft: SuggestionDraft): Promise<boolean> {
    const title = draft.title.trim()
    if (title.length === 0) {
      setErrorMessage('Give this suggestion a title.')
      return false
    }
    try {
      requirePermission({ kind: 'createSuggestion' }, permissionContext)
      const now = new Date()
      const suggestion: Suggestion = {
        id: generateTTIDNow<'Suggestion'>(),
        tripID,
        authorID: currentUser,
        kind: draft.kind,
        title,
        details: draft.details.trim(),
        photos: draft.photos,
        estimatedCost: draft.estimatedCost,
        estimatedDuration: draft.estimatedDurationMinutes !== undefined ? draft.estimatedDurationMinutes * 60 : undefined,
        place: draft.place,
        status: { kind: 'open' },
        metadata: createdMetadata(currentUser, now),
      }
      await suggestionRepository.upsert(suggestion)
      setErrorMessage(undefined)
      return true
    } catch {
      setErrorMessage("Couldn't submit that suggestion.")
      return false
    }
  }

  async function vote(suggestionID: SuggestionID, value: VoteValue): Promise<void> {
    try {
      requirePermission({ kind: 'voteOnSuggestion' }, permissionContext)
      const existing = (votes ?? []).find(
        (v) => ttidKey(v.suggestionID) === ttidKey(suggestionID) && compareTTID(v.travelerID, currentUser) === 0
      )
      const resolvedValue: VoteValue = existing !== undefined && existing.value === value ? 'neutral' : value
      const now = new Date()
      const updated: Vote = existing !== undefined
        ? { ...existing, value: resolvedValue, metadata: touch(existing.metadata, currentUser, now) }
        : {
            id: generateTTIDNow<'Vote'>(),
            suggestionID,
            travelerID: currentUser,
            value: resolvedValue,
            metadata: createdMetadata(currentUser, now),
          }
      await suggestionRepository.upsertVote(updated)
      setErrorMessage(undefined)
    } catch {
      setErrorMessage("Couldn't record that vote.")
    }
  }

  async function addComment(suggestionID: SuggestionID, body: string): Promise<void> {
    const trimmed = body.trim()
    if (trimmed.length === 0) return
    try {
      requirePermission({ kind: 'commentOnSuggestion' }, permissionContext)
      const now = new Date()
      const comment: Comment = {
        id: generateTTIDNow<'Comment'>(),
        suggestionID,
        authorID: currentUser,
        body: trimmed,
        metadata: createdMetadata(currentUser, now),
      }
      await suggestionRepository.upsertComment(comment)
      setErrorMessage(undefined)
    } catch {
      setErrorMessage("Couldn't post that comment.")
    }
  }

  async function decide(suggestionID: SuggestionID, status: SuggestionStatus): Promise<void> {
    try {
      requirePermission({ kind: 'decideSuggestion' }, permissionContext)
      const suggestion = (suggestions ?? []).find((s) => ttidKey(s.id) === ttidKey(suggestionID))
      if (suggestion === undefined) return
      await suggestionRepository.upsert({
        ...suggestion,
        status,
        metadata: touch(suggestion.metadata, currentUser, new Date()),
      })
      setErrorMessage(undefined)
    } catch {
      setErrorMessage("Couldn't update that suggestion.")
    }
  }

  async function reject(suggestionID: SuggestionID): Promise<void> {
    await decide(suggestionID, { kind: 'rejected' })
  }
  async function saveForLater(suggestionID: SuggestionID): Promise<void> {
    await decide(suggestionID, { kind: 'savedForLater' })
  }

  /** Promotes an accepted suggestion into a real itinerary item. */
  async function accept(
    suggestionID: SuggestionID,
    asType: ItineraryItemType,
    day: CalendarDate,
    startingAt: Date,
    timeZoneID: string
  ): Promise<boolean> {
    try {
      requirePermission({ kind: 'decideSuggestion' }, permissionContext)
      const suggestion = (suggestions ?? []).find((s) => ttidKey(s.id) === ttidKey(suggestionID))
      if (suggestion === undefined) {
        setErrorMessage('That suggestion no longer exists.')
        return false
      }
      // Fetch the current itinerary items fresh — accepting is occasional, not worth a
      // permanent live subscription just for this.
      const items = await itineraryRepository.items(tripID)
      const orderKey = orderKeyForTime(startingAt, items)
      const kind = defaultKindFor(asType)
      const now = new Date()
      const itemID = generateTTIDNow<'ItineraryItem'>()

      const { item, updatedSuggestion } = promote(
        suggestion, kind, day, startingAt, timeZoneID, orderKey, itemID, currentUser, now
      )
      await itineraryRepository.upsert(item)
      await suggestionRepository.upsert(updatedSuggestion)
      setErrorMessage(undefined)
      return true
    } catch (error) {
      setErrorMessage(
        error instanceof Error && error.name === 'PromotionError'
          ? 'This suggestion was already decided.'
          : "Couldn't accept that suggestion."
      )
      return false
    }
  }

  return {
    open, savedForLater, decided, canDecide, errorMessage,
    row, comments: commentsFor, submit, vote, addComment, reject, saveForLater, accept,
  }
}

export { suggestionRepository }
