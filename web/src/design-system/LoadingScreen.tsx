import styles from './LoadingScreen.module.css'

/** Shown while the sample data seeds on startup — a brief travel-themed animation so the
 * initial IndexedDB seed doesn't read as a blank/broken screen. */
export function LoadingScreen() {
  return (
    <div className={styles.container}>
      <div className={styles.sky}>
        <span className={`${styles.cloud} ${styles.cloud1}`}>☁️</span>
        <span className={`${styles.cloud} ${styles.cloud2}`}>☁️</span>
        <div className={styles.dashedLine} />
        <span className={styles.plane}>✈️</span>
      </div>
      <div className={styles.wordmark}>Travel Tribe</div>
      <div className={styles.caption}>Packing your bags…</div>
    </div>
  )
}
