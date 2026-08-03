import type { ReactNode } from 'react'
import styles from './Chip.module.css'

export type ChipVariant = 'plain' | 'filled' | 'soft' | 'onPhoto'

const VARIANT_CLASS: Record<Exclude<ChipVariant, 'plain'>, string> = {
  filled: styles.selected,
  soft: styles.soft,
  onPhoto: styles.onPhoto,
}

/** A pill used for statuses, categories, filters and travel-role labels. Pass
 * `isSelected` for a simple two-state toggle (mirrors native `TTChip(text:isSelected:)`),
 * or `variant` for the full set — `onPhoto` is the web equivalent of `TTPhotoBadge`, for
 * badges laid directly on a photo. `icon` takes an emoji or small inline element — there's
 * no SF Symbols equivalent on web, so callers pass whatever glyph fits. */
export function Chip({
  children,
  icon,
  isSelected = false,
  variant,
}: {
  children: ReactNode
  icon?: ReactNode
  isSelected?: boolean
  variant?: ChipVariant
}) {
  const resolved: ChipVariant = variant ?? (isSelected ? 'filled' : 'plain')
  const extra = resolved === 'plain' ? '' : ` ${VARIANT_CLASS[resolved]}`
  return (
    <span className={`${styles.chip}${extra}`}>
      {icon !== undefined && <span className={styles.icon}>{icon}</span>}
      {children}
    </span>
  )
}
