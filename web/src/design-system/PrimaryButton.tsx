import type { ButtonHTMLAttributes } from 'react'
import styles from './PrimaryButton.module.css'

/** The primary call-to-action: a chartreuse capsule with near-black label, one per screen.
 * Pass `variant="secondary"` for the quieter outlined sibling (mirrors native
 * `TTSecondaryButtonStyle`) — used for the second action in a pair. */
export function PrimaryButton({
  className,
  variant = 'primary',
  ...rest
}: ButtonHTMLAttributes<HTMLButtonElement> & { variant?: 'primary' | 'secondary' }) {
  const base = variant === 'secondary' ? styles.secondary : styles.button
  return <button className={className !== undefined ? `${base} ${className}` : base} {...rest} />
}
