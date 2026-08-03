import { useState } from 'react'
import Link from 'next/link'
import { decimalString } from '../../core/foundation/money'
import { ttidToString } from '../../core/foundation/ttid'
import { suggestionKindEmoji } from '../../core/domain/suggestion'
import type { SuggestionRow } from '../../viewmodels/useSuggestionsModel'
import { useSuggestionsModel } from '../../viewmodels/useSuggestionsModel'
import { EmptyState } from '../../design-system/EmptyState'
import { useTripShell } from '../shell/TripShellContext'
import { PageHeader } from '../shell/PageHeader'
import { AddSuggestionForm } from './AddSuggestionForm'
import styles from './SuggestionsListPage.module.css'

function SuggestionRowView({ row, tripID }: { row: SuggestionRow; tripID: string }) {
  return (
    <Link href={`/trip/more/suggestions/detail?id=${tripID}&suggestionId=${ttidToString(row.id)}`} className={styles.row}>
      <span className={styles.emoji}>{suggestionKindEmoji(row.kind)}</span>
      <div style={{ flex: 1 }}>
        <div className={styles.rowTitle}>{row.title}</div>
        <div className={styles.rowMeta}>
          {row.estimatedCost !== undefined && (
            <span>💰 {decimalString(row.estimatedCost)} {row.estimatedCost.currency.code}</span>
          )}
          {row.commentCount > 0 && <span>💬 {row.commentCount}</span>}
        </div>
      </div>
      <div className={styles.voteBox}>
        <span className={row.myVote === 'up' ? styles.voteUp : ''}>▲</span>
        <span>{row.score}</span>
        <span className={row.myVote === 'down' ? styles.voteDown : ''}>▼</span>
      </div>
    </Link>
  )
}

export function SuggestionsListPage() {
  const { tripID, tribe } = useTripShell()
  const { open, savedForLater, decided, submit } = useSuggestionsModel(tripID, tribe.permissionContext)
  const [showAdd, setShowAdd] = useState(false)

  const isEmpty = open.length === 0 && savedForLater.length === 0 && decided.length === 0
  const tripIdStr = ttidToString(tripID)

  return (
    <div>
      <PageHeader
        title="Suggestions"
        backTo={`/trip/more?id=${ttidToString(tripID)}`}
        backLabel="More"
        action={
          <button type="button" className={styles.addButton} onClick={() => setShowAdd(true)} aria-label="Add suggestion">
            +
          </button>
        }
      />

      {isEmpty ? (
        <EmptyState emoji="🗳️" title="No suggestions yet" message="Tap + to propose a restaurant, sight, or hidden gem." />
      ) : (
        <>
          {open.length > 0 && (
            <>
              <div className={styles.sectionHeader}>Open</div>
              {open.map((row) => <SuggestionRowView key={ttidToString(row.id)} row={row} tripID={tripIdStr} />)}
            </>
          )}
          {savedForLater.length > 0 && (
            <>
              <div className={styles.sectionHeader}>Saved for later</div>
              {savedForLater.map((row) => <SuggestionRowView key={ttidToString(row.id)} row={row} tripID={tripIdStr} />)}
            </>
          )}
          {decided.length > 0 && (
            <>
              <div className={styles.sectionHeader}>Decided</div>
              {decided.map((row) => <SuggestionRowView key={ttidToString(row.id)} row={row} tripID={tripIdStr} />)}
            </>
          )}
        </>
      )}

      {showAdd && (
        <AddSuggestionForm
          onSubmit={async (draft) => {
            const ok = await submit(draft)
            if (ok) setShowAdd(false)
            return ok
          }}
          onCancel={() => setShowAdd(false)}
        />
      )}
    </div>
  )
}
