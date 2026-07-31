import type { ButtonHTMLAttributes } from 'react'
import styles from './PrimaryButton.module.css'

/** The primary call-to-action button: filled with the brand accent, with a gentle press
 * animation. */
export function PrimaryButton({ className, ...rest }: ButtonHTMLAttributes<HTMLButtonElement>) {
  return <button className={className !== undefined ? `${styles.button} ${className}` : styles.button} {...rest} />
}
