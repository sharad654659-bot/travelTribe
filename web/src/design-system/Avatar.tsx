import styles from './Avatar.module.css'

/** A circular avatar: photo when there is one, else the traveller's emoji, else their
 * initials. `isCurrentUser` draws the chrome ring that marks "you" across the app. */
export function Avatar({
  emoji,
  initials,
  size = 40,
  photo,
  isCurrentUser = false,
}: {
  emoji?: string
  initials: string
  size?: number
  photo?: string
  isCurrentUser?: boolean
}) {
  const hasEmoji = emoji !== undefined && emoji.length > 0
  const isInitialsFallback = photo === undefined && !hasEmoji
  const extra = [isCurrentUser ? styles.currentUser : '', isInitialsFallback ? styles.initials : '']
    .filter(Boolean)
    .join(' ')
  return (
    <div className={extra.length > 0 ? `${styles.avatar} ${extra}` : styles.avatar} style={{ width: size, height: size }}>
      {photo !== undefined ? (
        <img src={photo} alt="" className={styles.photo} />
      ) : hasEmoji ? (
        <span style={{ fontSize: size * 0.46 }}>{emoji}</span>
      ) : (
        <span style={{ fontSize: size * 0.36 }}>{initials}</span>
      )}
    </div>
  )
}
