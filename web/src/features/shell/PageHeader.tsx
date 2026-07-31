import type { ReactNode } from 'react'
import { Link } from 'react-router-dom'
import styles from './PageHeader.module.css'

/**
 * Shared page chrome: a "‹ Trips" back link (matching the native per-tab closeButton
 * that dismisses back to the trip list) plus a large title and an optional trailing
 * action (a "+" add button, most commonly).
 */
export function PageHeader({
  title,
  backTo = '/',
  backLabel = 'Trips',
  action,
}: {
  title: string
  backTo?: string
  backLabel?: string
  action?: ReactNode
}) {
  return (
    <div>
      <div className={styles.header}>
        <Link to={backTo} className={styles.back}>
          ‹ {backLabel}
        </Link>
      </div>
      <div className={styles.titleRow}>
        <h1 className={styles.title}>{title}</h1>
        {action}
      </div>
    </div>
  )
}
