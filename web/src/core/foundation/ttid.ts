/**
 * A 128-bit, time-ordered, client-generated identifier (UUID version 7), branded with a
 * phantom tag so identifiers for different entities cannot be confused.
 *
 * Client-generated: a trip is planned with no signal, so IDs can't wait on a server.
 * Time-ordered: the timestamp occupies the high bits, so sorting by ID sorts by creation
 * time for free.
 *
 * `Tag` is a phantom type parameter (never actually stored) — `TTID<'Trip'>` and
 * `TTID<'Expense'>` are different types, so passing one where the other is expected is a
 * compile error. See core/domain/identifiers.ts for the concrete tagged aliases.
 */
export interface TTID<Tag extends string> {
  readonly __tag: Tag
  readonly high: bigint
  readonly low: bigint
}

const HIGH_MASK_48 = (1n << 48n) - 1n
const RANDOM_A_MASK_12 = (1n << 12n) - 1n
const RANDOM_B_MASK_62 = (1n << 62n) - 1n

export function makeTTID<Tag extends string>(high: bigint, low: bigint): TTID<Tag> {
  return { __tag: undefined as unknown as Tag, high, low }
}

/** Sorts by the full 128-bit value, timestamp first. */
export function compareTTID<Tag extends string>(a: TTID<Tag>, b: TTID<Tag>): number {
  if (a.high !== b.high) return a.high < b.high ? -1 : 1
  if (a.low !== b.low) return a.low < b.low ? -1 : 1
  return 0
}

export function ttidLessThan<Tag extends string>(a: TTID<Tag>, b: TTID<Tag>): boolean {
  return compareTTID(a, b) < 0
}

/**
 * A `TTID` is a plain object, so `===`/`Map`/`Set` compare it by reference, not by value
 * — unlike Swift's `Hashable`/`Equatable` structs, where two `TTID`s with equal
 * `high`/`low` are the same key. Every place the Swift code keys a `Dictionary` or `Set`
 * by a `TTID` (traveler, suggestion, etc.), the TS port must key by `ttidKey(id)` instead
 * of the raw object, or duplicate-traveler merging and dedup logic silently breaks.
 */
export function ttidKey<Tag extends string>(id: TTID<Tag>): string {
  return `${id.high}:${id.low}`
}

/** A source of random bits, injected so tests can produce reproducible IDs. */
export interface RandomSource {
  /** Returns a bigint with at least `bits` low bits of randomness. */
  nextBits(bits: number): bigint
}

export class CryptoRandomSource implements RandomSource {
  nextBits(bits: number): bigint {
    const bytes = Math.ceil(bits / 8)
    const buf = new Uint8Array(bytes)
    crypto.getRandomValues(buf)
    let value = 0n
    for (const byte of buf) value = (value << 8n) | BigInt(byte)
    const mask = (1n << BigInt(bits)) - 1n
    return value & mask
  }
}

/**
 * Builds a UUIDv7 from an explicit timestamp and random source. Both are injected rather
 * than read from the environment, so tests can produce byte-identical identifiers.
 *
 * Layout: 48 bits timestamp | 4 bits version (0x7) | 12 bits random | 2 bits variant
 * (0b10) | 62 bits random.
 */
export function generateTTID<Tag extends string>(
  millisecondsSinceEpoch: bigint,
  random: RandomSource
): TTID<Tag> {
  const timestamp = millisecondsSinceEpoch & HIGH_MASK_48
  const randomA = random.nextBits(12) & RANDOM_A_MASK_12
  const high = (timestamp << 16n) | (0x7n << 12n) | randomA

  const randomB = random.nextBits(62) & RANDOM_B_MASK_62
  const low = (0b10n << 62n) | randomB

  return makeTTID<Tag>(high, low)
}

export function generateTTIDNow<Tag extends string>(
  random: RandomSource = new CryptoRandomSource()
): TTID<Tag> {
  return generateTTID<Tag>(BigInt(Date.now()), random)
}

export function ttidTimestampMilliseconds<Tag extends string>(id: TTID<Tag>): bigint {
  return id.high >> 16n
}

export function ttidVersion<Tag extends string>(id: TTID<Tag>): number {
  return Number((id.high >> 12n) & 0xfn)
}

function hex(value: bigint, digits: number): string {
  return value.toString(16).padStart(digits, '0')
}

/** Canonical 8-4-4-4-12 lowercase hex form. */
export function ttidToString<Tag extends string>(id: TTID<Tag>): string {
  const group1 = hex((id.high >> 32n) & 0xffffffffn, 8)
  const group2 = hex((id.high >> 16n) & 0xffffn, 4)
  const group3 = hex(id.high & 0xffffn, 4)
  const group4 = hex((id.low >> 48n) & 0xffffn, 4)
  const group5 = hex(id.low & 0xffffffffffffn, 12)
  return `${group1}-${group2}-${group3}-${group4}-${group5}`
}

export function ttidFromString<Tag extends string>(value: string): TTID<Tag> | undefined {
  const hexOnly = value.replace(/-/g, '')
  if (hexOnly.length !== 32) return undefined
  if (!/^[0-9a-fA-F]{32}$/.test(hexOnly)) return undefined
  const high = BigInt('0x' + hexOnly.slice(0, 16))
  const low = BigInt('0x' + hexOnly.slice(16, 32))
  return makeTTID<Tag>(high, low)
}
