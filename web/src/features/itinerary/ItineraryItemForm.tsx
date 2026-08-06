import { useState } from 'react'
import {
  ITINERARY_ITEM_TYPES, itineraryItemTypeEmoji, itineraryItemTypeLabel,
  type ItineraryDraft, type ItineraryItemType,
} from '../../viewmodels/itineraryDraft'
import { compareTTID } from '../../core/foundation/ttid'
import type { TravelerID } from '../../core/domain/identifiers'
import type { TribeMember } from '../../viewmodels/useTribeModel'
import { PrimaryButton } from '../../design-system/PrimaryButton'
import styles from './ItineraryPage.module.css'

function toDateTimeLocal(date: Date): string {
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}`
}

function mapsURL(query: string, apple: boolean): string {
  const encoded = encodeURIComponent(query)
  return apple ? `https://maps.apple.com/?q=${encoded}` : `https://www.google.com/maps/search/?api=1&query=${encoded}`
}

export function ItineraryItemForm({
  draft,
  members,
  onSave,
  onCancel,
}: {
  draft: ItineraryDraft
  members: TribeMember[]
  onSave: (draft: ItineraryDraft) => void
  onCancel: () => void
}) {
  const [title, setTitle] = useState(draft.title)
  const [type, setType] = useState<ItineraryItemType>(draft.type)
  const [startsAt, setStartsAt] = useState(toDateTimeLocal(draft.startsAt))
  const [address, setAddress] = useState(draft.place?.name ?? '')
  const [notes, setNotes] = useState(draft.notes)
  const [participants, setParticipants] = useState<TravelerID[]>(draft.participants)

  const canSave = title.trim().length > 0

  function toggleParticipant(id: TravelerID) {
    setParticipants((prev) =>
      prev.some((p) => compareTTID(p, id) === 0) ? prev.filter((p) => compareTTID(p, id) !== 0) : [...prev, id]
    )
  }

  function handleSave() {
    const parsed = new Date(startsAt)
    const trimmedAddress = address.trim()
    onSave({
      ...draft,
      title,
      type,
      startsAt: parsed,
      endsAt: new Date(parsed.getTime() + 90 * 60 * 1000),
      day: { year: parsed.getFullYear(), month: parsed.getMonth() + 1, day: parsed.getDate() },
      notes,
      participants,
      place: trimmedAddress.length > 0 ? { name: trimmedAddress, latitude: 0, longitude: 0 } : undefined,
    })
  }

  return (
    <div className={styles.modalOverlay} onClick={onCancel}>
      <div className={styles.modal} onClick={(e) => e.stopPropagation()}>
        <h2>{draft.originalMetadata !== undefined ? 'Edit Plan' : 'Add Plan'}</h2>

        <div className={styles.field}>
          <label htmlFor="item-title">Title</label>
          <input id="item-title" value={title} onChange={(e) => setTitle(e.target.value)} placeholder="Colosseum tour" />
        </div>

        <div className={styles.field}>
          <label htmlFor="item-type">Type</label>
          <select id="item-type" value={type} onChange={(e) => setType(e.target.value as ItineraryItemType)}>
            {ITINERARY_ITEM_TYPES.map((t) => (
              <option key={t} value={t}>
                {itineraryItemTypeEmoji(t)} {itineraryItemTypeLabel(t)}
              </option>
            ))}
          </select>
        </div>

        <div className={styles.field}>
          <label htmlFor="item-starts">Starts</label>
          <input id="item-starts" type="datetime-local" value={startsAt} onChange={(e) => setStartsAt(e.target.value)} />
        </div>

        <div className={styles.field}>
          <label htmlFor="item-address">Address</label>
          <input id="item-address" value={address} onChange={(e) => setAddress(e.target.value)} placeholder="Colosseum, Rome" />
          {address.trim().length > 0 && (
            <div className={styles.mapButtons}>
              <a href={mapsURL(address, true)} target="_blank" rel="noreferrer">📍 Apple Maps</a>
              <a href={mapsURL(address, false)} target="_blank" rel="noreferrer">🗺️ Google Maps</a>
            </div>
          )}
        </div>

        <div className={styles.field}>
          <label>Who's going</label>
          <div className={styles.participantsRow}>
            {members.map((member) => {
              const active = participants.some((p) => compareTTID(p, member.id) === 0)
              return (
                <button
                  key={member.id.high.toString() + member.id.low.toString()}
                  type="button"
                  className={active ? `${styles.participantChip} ${styles.participantChipActive}` : styles.participantChip}
                  onClick={() => toggleParticipant(member.id)}
                >
                  {member.emoji} {member.isCurrentUser ? 'You' : member.name}
                </button>
              )
            })}
          </div>
        </div>

        <div className={styles.field}>
          <label htmlFor="item-notes">Notes</label>
          <textarea id="item-notes" value={notes} onChange={(e) => setNotes(e.target.value)} rows={2} />
        </div>

        <div className={styles.modalActions}>
          <button type="button" className={styles.cancelButton} onClick={onCancel}>
            Cancel
          </button>
          <PrimaryButton disabled={!canSave} onClick={handleSave}>
            Save
          </PrimaryButton>
        </div>
      </div>
    </div>
  )
}
