import { useState } from 'react'
import { Currencies } from '../../core/foundation/currency'
import { parseMoney } from '../../core/foundation/money'
import { SUGGESTION_KINDS, suggestionKindEmoji, suggestionKindLabel } from '../../core/domain/suggestion'
import type { SuggestionKind } from '../../core/domain/suggestion'
import type { SuggestionDraft } from '../../viewmodels/useSuggestionsModel'
import { PrimaryButton } from '../../design-system/PrimaryButton'
import styles from './AddSuggestionForm.module.css'

function mapsURL(query: string, apple: boolean): string {
  const encoded = encodeURIComponent(query)
  return apple ? `https://maps.apple.com/?q=${encoded}` : `https://www.google.com/maps/search/?api=1&query=${encoded}`
}

export function AddSuggestionForm({
  onSubmit,
  onCancel,
}: {
  onSubmit: (draft: SuggestionDraft) => Promise<boolean>
  onCancel: () => void
}) {
  const [kind, setKind] = useState<SuggestionKind>('restaurant')
  const [title, setTitle] = useState('')
  const [details, setDetails] = useState('')
  const [location, setLocation] = useState('')
  const [costText, setCostText] = useState('')
  const [durationMinutes, setDurationMinutes] = useState(0)

  const canSubmit = title.trim().length > 0

  async function handleSubmit() {
    let estimatedCost
    try {
      estimatedCost = costText.trim().length > 0 ? parseMoney(costText, Currencies.eur) : undefined
    } catch {
      estimatedCost = undefined
    }
    const ok = await onSubmit({
      kind,
      title,
      details,
      estimatedCost,
      estimatedDurationMinutes: durationMinutes > 0 ? durationMinutes : undefined,
      place: location.trim().length > 0 ? { name: location.trim(), latitude: 0, longitude: 0 } : undefined,
      photos: [],
    })
    if (!ok) return
  }

  return (
    <div className={styles.modalOverlay} onClick={onCancel}>
      <div className={styles.modal} onClick={(e) => e.stopPropagation()}>
        <h2>New Suggestion</h2>

        <div className={styles.field}>
          <label htmlFor="s-kind">Kind</label>
          <select id="s-kind" value={kind} onChange={(e) => setKind(e.target.value as SuggestionKind)}>
            {SUGGESTION_KINDS.map((k) => (
              <option key={k} value={k}>{suggestionKindEmoji(k)} {suggestionKindLabel(k)}</option>
            ))}
          </select>
        </div>

        <div className={styles.field}>
          <label htmlFor="s-title">Title</label>
          <input id="s-title" value={title} onChange={(e) => setTitle(e.target.value)} placeholder="Gelateria dei Gracchi" />
        </div>

        <div className={styles.field}>
          <label htmlFor="s-details">Description</label>
          <textarea id="s-details" value={details} onChange={(e) => setDetails(e.target.value)} rows={2} />
        </div>

        <div className={styles.field}>
          <label htmlFor="s-location">Location</label>
          <input id="s-location" value={location} onChange={(e) => setLocation(e.target.value)} placeholder="Rome, Italy" />
          {location.trim().length > 0 && (
            <div className={styles.mapButtons}>
              <a href={mapsURL(location, true)} target="_blank" rel="noreferrer">📍 Apple Maps</a>
              <a href={mapsURL(location, false)} target="_blank" rel="noreferrer">🗺️ Google Maps</a>
            </div>
          )}
        </div>

        <div className={styles.field}>
          <label htmlFor="s-cost">Estimated cost (EUR)</label>
          <input id="s-cost" inputMode="decimal" value={costText} onChange={(e) => setCostText(e.target.value)} placeholder="5.00" />
        </div>

        <div className={styles.field}>
          <label htmlFor="s-duration">Estimated duration (minutes)</label>
          <input
            id="s-duration"
            type="number"
            min={0}
            step={15}
            value={durationMinutes}
            onChange={(e) => setDurationMinutes(Number(e.target.value))}
          />
        </div>

        <div className={styles.modalActions}>
          <button type="button" className={styles.cancelButton} onClick={onCancel}>Cancel</button>
          <PrimaryButton disabled={!canSubmit} onClick={handleSubmit}>Add</PrimaryButton>
        </div>
      </div>
    </div>
  )
}
