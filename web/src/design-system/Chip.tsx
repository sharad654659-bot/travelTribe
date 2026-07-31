import type { ReactNode } from 'react'
import styles from './Chip.module.css'

/** A coloured pill used for statuses, categories, and travel-role labels. `icon` takes
 * an emoji or small inline element — there's no SF Symbols equivalent on web, so callers
 * pass whatever glyph fits (an emoji is usually the simplest 1:1 substitute). */
export function Chip({
  children,
  icon,
  tint = 'var(--tt-accent-secondary)',
}: {
  children: ReactNode
  icon?: ReactNode
  tint?: string
}) {
  return (
    <span className={styles.chip} style={{ color: tint, background: `color-mix(in srgb, ${tint} 15%, transparent)` }}>
      {icon !== undefined && <span className={styles.icon}>{icon}</span>}
      {children}
    </span>
  )
}
