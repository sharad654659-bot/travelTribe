import { useState } from 'react'
import { ttidToString } from '../../core/foundation/ttid'
import { useChatModel } from '../../viewmodels/useChatModel'
import { EmptyState } from '../../design-system/EmptyState'
import { useTripShell } from '../shell/TripShellContext'
import { PageHeader } from '../shell/PageHeader'
import styles from './ChatPage.module.css'

export function ChatPage() {
  const { tripID, tribe } = useTripShell()
  const { rows, send } = useChatModel(tripID)
  const [text, setText] = useState('')

  function nameFor(id: { high: bigint; low: bigint }): string {
    const member = (tribe.members ?? []).find((m) => m.id.high === id.high && m.id.low === id.low)
    return member?.name ?? 'Traveller'
  }

  async function handleSend() {
    const trimmed = text.trim()
    if (trimmed.length === 0) return
    setText('')
    await send(trimmed)
  }

  return (
    <div style={{ display: 'flex', flexDirection: 'column', height: '100%' }}>
      <PageHeader title="Chat" />

      <div style={{ flex: 1, overflowY: 'auto' }}>
        {rows.length === 0 ? (
          <EmptyState emoji="💬" title="Say hi to your tribe" message="Messages you send here are visible to everyone on the trip." />
        ) : (
          <div className={styles.messages}>
            {rows.map((row) => (
              <div key={ttidToString(row.id)} className={row.isCurrentUser ? `${styles.bubbleRow} ${styles.bubbleRowMine}` : styles.bubbleRow}>
                <div className={row.isCurrentUser ? `${styles.bubble} ${styles.bubbleMine}` : styles.bubble}>
                  {!row.isCurrentUser && <div className={styles.bubbleAuthor}>{nameFor(row.authorID)}</div>}
                  <div>{row.body}</div>
                </div>
              </div>
            ))}
          </div>
        )}
      </div>

      <div className={styles.composer}>
        <input
          value={text}
          onChange={(e) => setText(e.target.value)}
          placeholder="Message"
          onKeyDown={(e) => {
            if (e.key === 'Enter') void handleSend()
          }}
        />
        <button type="button" className={styles.sendButton} disabled={text.trim().length === 0} onClick={() => void handleSend()}>
          ↑
        </button>
      </div>
    </div>
  )
}
