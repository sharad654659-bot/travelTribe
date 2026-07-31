import styles from './EmptyState.module.css'

/** A friendly empty-state placeholder, used across every not-yet-built feature area and
 * every empty list. */
export function EmptyState({ emoji, title, message }: { emoji: string; title: string; message: string }) {
  return (
    <div className={styles.container}>
      <div className={styles.emoji}>{emoji}</div>
      <div className={styles.title}>{title}</div>
      <div className={styles.message}>{message}</div>
    </div>
  )
}
