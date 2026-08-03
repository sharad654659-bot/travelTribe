import type { ReactNode } from 'react'
import styles from './EmptyState.module.css'

/** A friendly empty-state placeholder, used across every not-yet-built feature area and
 * every empty list. Leads with a photo plate when `image` is given, falling back to the
 * `emoji`; `action` is an optional slot for the screen's primary CTA. */
export function EmptyState({
  emoji,
  title,
  message,
  image,
  action,
}: {
  emoji: string
  title: string
  message: string
  image?: string
  action?: ReactNode
}) {
  return (
    <div className={styles.container}>
      <div className={styles.plate}>{image !== undefined ? <img src={image} alt="" /> : emoji}</div>
      <div className={styles.title}>{title}</div>
      <div className={styles.message}>{message}</div>
      {action !== undefined && <div className={styles.action}>{action}</div>}
    </div>
  )
}
