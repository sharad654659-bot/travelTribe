import { useSearchParams } from 'next/navigation'
import Link from 'next/link'
import { PageHeader } from '../shell/PageHeader'
import styles from './MorePage.module.css'

const PLACEHOLDER_FEATURES = [
  { emoji: '🔐', title: 'Travel Vault', detail: 'Encrypted boarding passes, passports, and reservations, offline.' },
  { emoji: '📸', title: 'Photo Gallery', detail: 'A shared album everyone contributes to, grouped by place and face.' },
  { emoji: '📔', title: 'Experience Journal', detail: 'Capture memories with photos, ratings, and location.' },
  { emoji: '🗺️', title: 'Live Map', detail: 'See the tribe on a map with meeting points and ETAs.' },
  { emoji: '🏅', title: 'Badges', detail: 'Earn playful achievements as the trip unfolds.' },
  { emoji: '🤖', title: 'AI Assistant', detail: 'Itineraries, packing lists, and recommendations on demand.' },
  { emoji: '📖', title: 'Trip Yearbook', detail: "An AI-written recap and highlight reel when the trip ends." },
]

/** A grid of the feature areas not yet built for milestone 1, each a styled, inert
 * placeholder — plus Suggestions, which is fully built and links to a real screen. */
export function MorePage() {
  const searchParams = useSearchParams()
  const tripId = searchParams.get('id')

  return (
    <div>
      <PageHeader title="More" />
      <div className={styles.grid}>
        <Link href={`/trip/more/suggestions?id=${tripId}`} className={styles.tile}>
          <span className={styles.emoji}>🗳️</span>
          <span className={styles.tileTitle}>Suggestions</span>
          <span className={styles.tileDetail}>Propose places and vote them onto the itinerary together.</span>
        </Link>
        {PLACEHOLDER_FEATURES.map((f) => (
          <div key={f.title} className={styles.tile}>
            <span className={styles.emoji}>{f.emoji}</span>
            <span className={styles.tileTitle}>{f.title}</span>
            <span className={styles.tileDetail}>{f.detail}</span>
          </div>
        ))}
      </div>
    </div>
  )
}
