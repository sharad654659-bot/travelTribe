import { useState } from 'react'
import { useRouter } from 'next/navigation'
import { ttidToString } from '../../core/foundation/ttid'
import type { TripRole } from '../../core/domain/trip'
import { tribeMemberWhatsAppURL, type TribeMember } from '../../viewmodels/useTribeModel'
import { tripRepository } from '../../viewmodels/useTripListModel'
import { useCurrentTravelerID } from '../../viewmodels/currentTravelerContext'
import { Avatar } from '../../design-system/Avatar'
import { useTripShell } from '../shell/TripShellContext'
import { PageHeader } from '../shell/PageHeader'
import styles from './MembersPage.module.css'

const ASSIGNABLE_ROLES: TripRole[] = ['organizer', 'traveler', 'guest']

function MemberRow({ member, onRemove, canRemove }: { member: TribeMember; onRemove: () => void; canRemove: boolean }) {
  const whatsAppURL = tribeMemberWhatsAppURL(member)
  return (
    <div className={styles.row}>
      <Avatar emoji={member.emoji} initials={member.name.slice(0, 2).toUpperCase()} size={48} isCurrentUser={member.isCurrentUser} />
      <div style={{ flex: 1 }}>
        <div className={styles.name}>
          {member.isCurrentUser ? 'You' : member.name}
          {member.role === 'owner' && <span className={styles.crown}>👑</span>}
        </div>
        <div className={styles.role}>
          {member.role}
          {member.phoneNumber !== undefined && whatsAppURL !== undefined && (
            <>
              {' · '}
              <a href={whatsAppURL} target="_blank" rel="noreferrer">{member.phoneNumber}</a>
            </>
          )}
        </div>
      </div>
      {canRemove && !member.isCurrentUser && (
        <button type="button" className={styles.removeButton} onClick={onRemove}>Remove</button>
      )}
    </div>
  )
}

export function MembersPage() {
  const { tripID, trip, tribe } = useTripShell()
  const currentUserID = useCurrentTravelerID()
  const router = useRouter()
  const [showAdd, setShowAdd] = useState(false)
  const [name, setName] = useState('')
  const [role, setRole] = useState<TripRole>('traveler')
  const [phone, setPhone] = useState('')
  const [showDeleteConfirm, setShowDeleteConfirm] = useState(false)

  const members = tribe.members ?? []

  async function handleAdd() {
    if (name.trim().length === 0) return
    await tribe.addMember(name, role, phone.trim().length > 0 ? phone.trim() : undefined)
    setName('')
    setPhone('')
    setShowAdd(false)
  }

  async function handleDeleteTrip() {
    await tripRepository.softDelete(tripID, currentUserID, new Date())
    router.push('/')
  }

  return (
    <div>
      <PageHeader title="Travel Tribe" />

      <div className={styles.section}>
        <div className={styles.sectionTitle}>Tribe ({members.length})</div>
        <div className={styles.card}>
          {members.map((member) => (
            <MemberRow
              key={ttidToString(member.id)}
              member={member}
              canRemove={tribe.canRemove(member)}
              onRemove={() => void tribe.removeMember(member)}
            />
          ))}
        </div>

        {showAdd ? (
          <div className={styles.addForm}>
            <input placeholder="Name" value={name} onChange={(e) => setName(e.target.value)} />
            <input placeholder="Phone (optional)" value={phone} onChange={(e) => setPhone(e.target.value)} />
            <select value={role} onChange={(e) => setRole(e.target.value as TripRole)}>
              {ASSIGNABLE_ROLES.map((r) => <option key={r} value={r}>{r}</option>)}
            </select>
            <button type="button" onClick={handleAdd}>Add member</button>
          </div>
        ) : (
          <button type="button" className={styles.deleteButton} style={{ marginTop: 'var(--tt-space-sm)', color: 'var(--tt-chrome)' }} onClick={() => setShowAdd(true)}>
            + Add member
          </button>
        )}
      </div>

      {tribe.currentUserHas('tripDelete') && (
        <div className={styles.section}>
          <div className={styles.sectionTitle}>Danger zone</div>
          {showDeleteConfirm ? (
            <div className={styles.addForm}>
              <div>Delete {trip.name}? This removes the trip, its itinerary, expenses, and chat for everyone.</div>
              <button type="button" onClick={handleDeleteTrip} className={styles.dangerZone}>Confirm delete</button>
              <button type="button" onClick={() => setShowDeleteConfirm(false)}>Cancel</button>
            </div>
          ) : (
            <button type="button" className={styles.deleteButton} onClick={() => setShowDeleteConfirm(true)}>
              🗑 Delete Trip
            </button>
          )}
          <div className={styles.footerNote}>Permanently deletes {trip.name} for everyone. This can't be undone.</div>
        </div>
      )}
    </div>
  )
}
