import { ttidToString, type TTID } from '../../core/foundation/ttid'

function isTTID(value: unknown): value is TTID<string> {
  return (
    typeof value === 'object' && value !== null &&
    typeof (value as { high?: unknown }).high === 'bigint' &&
    typeof (value as { low?: unknown }).low === 'bigint'
  )
}

/**
 * Recursively converts a domain object into the shape that becomes an outbox mutation's
 * `payload` — the same bytes that get pushed to Supabase's `payload` jsonb column
 * unchanged. Matches what native's Codable-based `SyncCoding` produces for the same
 * domain struct: a `TTID` ({high, low} bigint pair) becomes its uuid string (TTID's own
 * Swift `Codable` conformance does exactly this), and any other `bigint` (lamport, money
 * minor units) becomes a plain JSON number — see `stringifyForSync` in
 * `data/sync/syncCoding.ts`, which this is meant to be passed through afterward.
 *
 * This is push-direction only. The inverse (turning a pulled wire payload back into a
 * typed domain object) can't be done generically the same way — a plain string field
 * doesn't self-announce "reconstruct me as a TTID" the way a Swift field's static type
 * does for its decoder — so pull applies the existing per-entity `fromStoredX`-style
 * knowledge instead (see the sync engine's pull path).
 */
export function toWireValue(value: unknown): unknown {
  if (value === null || value === undefined) return value
  if (isTTID(value)) return ttidToString(value)
  if (typeof value === 'bigint') return Number(value)
  if (value instanceof Date) return value
  if (Array.isArray(value)) return value.map(toWireValue)
  if (typeof value === 'object') {
    const result: Record<string, unknown> = {}
    for (const [key, v] of Object.entries(value)) {
      if (key === '__tag') continue
      result[key] = toWireValue(v)
    }
    return result
  }
  return value
}
