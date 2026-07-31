import type { HTMLAttributes, ReactNode } from 'react'
import styles from './Card.module.css'

/** A rounded content card — the default container for grouped content. */
export function Card({ children, className, ...rest }: { children: ReactNode } & HTMLAttributes<HTMLDivElement>) {
  return (
    <div className={className !== undefined ? `${styles.card} ${className}` : styles.card} {...rest}>
      {children}
    </div>
  )
}
