import styles from './Avatar.module.css'

/** A circular avatar showing an emoji or initials, tinted per traveller. */
export function Avatar({
  emoji,
  initials,
  size = 40,
  tint = 'var(--tt-accent-secondary)',
}: {
  emoji?: string
  initials: string
  size?: number
  tint?: string
}) {
  const hasEmoji = emoji !== undefined && emoji.length > 0
  return (
    <div
      className={styles.avatar}
      style={{ width: size, height: size, background: `color-mix(in srgb, ${tint} 20%, transparent)` }}
    >
      {hasEmoji ? (
        <span style={{ fontSize: size * 0.5 }}>{emoji}</span>
      ) : (
        <span style={{ fontSize: size * 0.4, fontWeight: 600, color: tint }}>{initials}</span>
      )}
    </div>
  )
}
