import { useState } from 'react'
import { useSearchParams } from 'next/navigation'
import { decimalString } from '../../core/foundation/money'
import { ttidFromString, ttidToString } from '../../core/foundation/ttid'
import { suggestionKindEmoji, suggestionKindLabel } from '../../core/domain/suggestion'
import type { TravelerID } from '../../core/domain/identifiers'
import { defaultItineraryTypeFor, useSuggestionsModel } from '../../viewmodels/useSuggestionsModel'
import { EmptyState } from '../../design-system/EmptyState'
import { useTripShell } from '../shell/TripShellContext'
import { PageHeader } from '../shell/PageHeader'
import { AcceptSuggestionSheet } from './AcceptSuggestionSheet'
import styles from './SuggestionDetailPage.module.css'

function durationText(seconds: number): string {
  const minutes = Math.round(seconds / 60)
  const hours = Math.floor(minutes / 60)
  const rem = minutes % 60
  if (hours === 0) return `${minutes} min`
  if (rem === 0) return `${hours}h`
  return `${hours}h ${rem}m`
}

function mapsURL(query: string, apple: boolean): string {
  const encoded = encodeURIComponent(query)
  return apple ? `https://maps.apple.com/?q=${encoded}` : `https://www.google.com/maps/search/?api=1&query=${encoded}`
}

export function SuggestionDetailPage() {
  const searchParams = useSearchParams()
  const suggestionId = searchParams.get('suggestionId')
  const { tripID, trip, tribe } = useTripShell()
  const model = useSuggestionsModel(tripID, tribe.permissionContext)
  const [showAccept, setShowAccept] = useState(false)
  const [commentText, setCommentText] = useState('')

  const suggestionID = suggestionId !== null ? ttidFromString<'Suggestion'>(suggestionId) : undefined
  const row = suggestionID !== undefined ? model.row(suggestionID) : undefined

  if (suggestionID === undefined || row === undefined) {
    return (
      <div>
        <PageHeader title="Suggestion" backTo={`/trip/more/suggestions?id=${ttidToString(tripID)}`} backLabel="Suggestions" />
        <EmptyState emoji="🗑️" title="Suggestion removed" message="This suggestion is no longer available." />
      </div>
    )
  }

  function nameFor(id: TravelerID) {
    const member = (tribe.members ?? []).find((m) => m.id.high === id.high && m.id.low === id.low)
    return member === undefined ? 'Traveller' : member.isCurrentUser ? 'You' : member.name
  }

  const isPending = row.status.kind === 'open' || row.status.kind === 'savedForLater'
  const comments = model.comments(suggestionID)

  return (
    <div>
      <PageHeader title="Suggestion" backTo={`/trip/more/suggestions?id=${ttidToString(tripID)}`} backLabel="Suggestions" />
      <div className={styles.container}>
        <div className={styles.header}>
          <span className={styles.emoji}>{suggestionKindEmoji(row.kind)}</span>
          <div>
            <div className={styles.title}>{row.title}</div>
            <div className={styles.subtitle}>{suggestionKindLabel(row.kind)} · suggested by {nameFor(row.authorID)}</div>
          </div>
        </div>

        {row.details.length > 0 && <div className={styles.details}>{row.details}</div>}

        <div className={styles.metaRow}>
          {row.estimatedCost !== undefined && <span>💰 {decimalString(row.estimatedCost)} {row.estimatedCost.currency.code}</span>}
          {row.estimatedDuration !== undefined && <span>⏱ {durationText(row.estimatedDuration)}</span>}
        </div>

        {row.place !== undefined && (
          <div className={styles.mapButtons}>
            <a href={mapsURL(row.place.name, true)} target="_blank" rel="noreferrer">📍 {row.place.name}</a>
            <a href={mapsURL(row.place.name, false)} target="_blank" rel="noreferrer">🗺️ Google Maps</a>
          </div>
        )}

        <div className={styles.voteRow}>
          <button
            type="button"
            className={row.myVote === 'up' ? `${styles.voteButton} ${styles.voteActiveUp}` : styles.voteButton}
            onClick={() => void model.vote(suggestionID, 'up')}
          >
            ▲ {row.upvotes}
          </button>
          <button
            type="button"
            className={row.myVote === 'down' ? `${styles.voteButton} ${styles.voteActiveDown}` : styles.voteButton}
            onClick={() => void model.vote(suggestionID, 'down')}
          >
            ▼ {row.downvotes}
          </button>
          <span>Score {row.score}</span>
        </div>

        {isPending && model.canDecide ? (
          <div className={styles.decisionRow}>
            <button type="button" className={styles.acceptButton} onClick={() => setShowAccept(true)}>✓ Accept</button>
            <button type="button" className={styles.saveButton} onClick={() => void model.saveForLater(suggestionID)}>🔖 Save</button>
            <button type="button" className={styles.rejectButton} onClick={() => void model.reject(suggestionID)}>✕ Reject</button>
          </div>
        ) : (
          <div className={styles.statusBadge}>
            {row.status.kind === 'accepted' && '✅ Added to itinerary'}
            {row.status.kind === 'rejected' && '❌ Not this trip'}
            {row.status.kind === 'savedForLater' && '🔖 Saved for later'}
          </div>
        )}

        <div className={styles.commentsSection}>
          <h3>Comments</h3>
          {comments.length === 0 && <div>No comments yet.</div>}
          {comments.map((c) => (
            <div key={c.id} className={styles.comment}>
              <div className={styles.commentAuthor}>{nameFor(c.authorID)}</div>
              <div>{c.body}</div>
            </div>
          ))}
        </div>
      </div>

      <div className={styles.composer}>
        <input
          value={commentText}
          onChange={(e) => setCommentText(e.target.value)}
          placeholder="Add a comment"
          onKeyDown={(e) => {
            if (e.key === 'Enter' && commentText.trim().length > 0) {
              void model.addComment(suggestionID, commentText)
              setCommentText('')
            }
          }}
        />
        <button
          type="button"
          className={styles.sendButton}
          disabled={commentText.trim().length === 0}
          onClick={() => {
            void model.addComment(suggestionID, commentText)
            setCommentText('')
          }}
        >
          ↑
        </button>
      </div>

      {showAccept && (
        <AcceptSuggestionSheet
          suggestionTitle={row.title}
          defaultType={defaultItineraryTypeFor(row.kind)}
          dateRange={trip.dateRange}
          onConfirm={(type, day, startsAt) => {
            void model.accept(suggestionID, type, day, startsAt, trip.homeTimeZoneID)
            setShowAccept(false)
          }}
          onCancel={() => setShowAccept(false)}
        />
      )}
    </div>
  )
}
