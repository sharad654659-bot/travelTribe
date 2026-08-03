import type { ButtonHTMLAttributes, ReactNode } from 'react'
import styles from './CircleButton.module.css'

/** A floating circular icon button, dark and semi-opaque, designed to overlap the edge
 * of a photo (favourite, share, map). Mirrors native `TTCircleButton`. */
export function CircleButton({
  icon,
  size = 44,
  className,
  ...rest
}: {
  icon: ReactNode
  size?: number
} & ButtonHTMLAttributes<HTMLButtonElement>) {
  return (
    <button
      type="button"
      className={className !== undefined ? `${styles.button} ${className}` : styles.button}
      style={{ width: size, height: size, fontSize: size * 0.4 }}
      {...rest}
    >
      {icon}
    </button>
  )
}
