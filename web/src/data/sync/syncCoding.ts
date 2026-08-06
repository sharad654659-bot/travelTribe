/**
 * JSON encoding for anything crossing the wire to Supabase — the outbox's mutation
 * payload and the `payload` jsonb column pushed to and pulled from Postgres.
 *
 * `JSON.stringify` throws outright on `bigint` (used for `lamport` and every money
 * `minorUnits` field in this app), so encoding needs an explicit replacer converting it
 * to a plain `number` — safe for realistic lamport/money magnitudes, and it matches what
 * the native platform's `SyncCoding` produces for its `UInt64`/`Int64` fields (Swift's
 * default `Codable` also emits those as plain JSON numbers, not strings), so the two
 * platforms' payloads for the same logical field look identical on the wire.
 *
 * `Date` needs no special handling here: `JSON.stringify` already calls a `Date`'s own
 * `toJSON()`, which produces ISO-8601 with millisecond precision
 * (`2027-06-12T09:30:00.500Z`) — the same format the native platform's `SyncCoding`
 * encoder emits via `ISO8601DateFormatter` with `.withFractionalSeconds`.
 *
 * This does NOT attempt to generically serialize a raw domain object (e.g. a `Trip`
 * as-is) — `TTID` is `{high: bigint, low: bigint}` at the domain level, but the wire
 * format needs it as the single uuid string native's `TTID: Codable` produces, so ID
 * fields must go through the existing `ttidToString`-based mapping helpers
 * (`mapping.ts`'s `id()`) explicitly, not a generic bigint pass over the object tree.
 * That per-entity conversion belongs with the sync engine that actually builds each
 * entity's wire payload, not here.
 */
export function stringifyForSync(value: unknown): string {
  return JSON.stringify(value, (_key, v) => (typeof v === 'bigint' ? Number(v) : v))
}
