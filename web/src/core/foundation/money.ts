import type { Currency, CurrencyCode } from './currency'
import { compareCurrencyCode } from './currency'
import { IntegerMath, type RoundingRule } from './integerMath'

export class MoneyError extends Error {
  readonly kind: 'currencyMismatch' | 'malformedAmount' | 'tooManyFractionDigits'
  readonly detail?: { a?: CurrencyCode; b?: CurrencyCode; raw?: string; allowed?: number }

  constructor(
    kind: 'currencyMismatch' | 'malformedAmount' | 'tooManyFractionDigits',
    detail?: { a?: CurrencyCode; b?: CurrencyCode; raw?: string; allowed?: number }
  ) {
    super(`Money error: ${kind}`)
    this.name = 'MoneyError'
    this.kind = kind
    this.detail = detail
  }
}

/**
 * An exact monetary amount, stored as a whole number of minor units.
 *
 * `number`/float is not an option: `0.1 + 0.2 !== 0.3`, so across a few dozen expenses a
 * balance that should be zero never quite is. `minorUnits` is a `bigint` (not `number`)
 * because Int64-range values exceed `Number.MAX_SAFE_INTEGER`.
 */
export interface Money {
  /** 1234n in a scale-2 currency means 12.34. */
  readonly minorUnits: bigint
  readonly currency: Currency
}

export function money(minorUnits: bigint, currency: Currency): Money {
  return { minorUnits, currency }
}

export function zeroMoney(currency: Currency): Money {
  return money(0n, currency)
}

export function isZero(m: Money): boolean {
  return m.minorUnits === 0n
}
export function isNegative(m: Money): boolean {
  return m.minorUnits < 0n
}
export function isPositive(m: Money): boolean {
  return m.minorUnits > 0n
}
export function magnitude(m: Money): Money {
  return money(m.minorUnits < 0n ? -m.minorUnits : m.minorUnits, m.currency)
}
export function negated(m: Money): Money {
  return money(-m.minorUnits, m.currency)
}

function requireSameCurrency(a: Money, b: Money): void {
  if (a.currency.code !== b.currency.code) {
    throw new MoneyError('currencyMismatch', { a: a.currency.code, b: b.currency.code })
  }
}

/**
 * There is deliberately no operator overloading for `+`. Addition is a named function so
 * every call site confronts the currency question; multi-currency aggregation goes
 * through `MoneyBag` instead.
 */
export function addMoney(a: Money, b: Money): Money {
  requireSameCurrency(a, b)
  return money(a.minorUnits + b.minorUnits, a.currency)
}

export function subtractMoney(a: Money, b: Money): Money {
  requireSameCurrency(a, b)
  return money(a.minorUnits - b.minorUnits, a.currency)
}

/** Scales by a fraction expressed in basis points (10 000 bp === 100%). */
export function scaledByBasisPoints(
  m: Money,
  basisPoints: bigint,
  rounding: RoundingRule = 'halfEven'
): Money {
  const scaled = IntegerMath.multiplyThenDivide(m.minorUnits, basisPoints, 10_000n, rounding)
  return money(scaled, m.currency)
}

/** Sums amounts that are already known to share a currency. */
export function sumMoney(amounts: readonly Money[], currency: Currency): Money {
  return amounts.reduce((total, amount) => addMoney(total, amount), zeroMoney(currency))
}

/**
 * A total order that never throws. Comparing across currencies isn't meaningful, but
 * must still be defined and stable — sorting is used to make split/settlement output
 * deterministic. Currency code orders first so same-currency amounts group together.
 */
export function compareMoney(a: Money, b: Money): number {
  if (a.currency.code !== b.currency.code) {
    return compareCurrencyCode(a.currency.code, b.currency.code)
  }
  return a.minorUnits < b.minorUnits ? -1 : a.minorUnits > b.minorUnits ? 1 : 0
}

/** A plain, locale-independent decimal rendering: `-12.34`, `1000` (JPY), `1.234` (KWD). */
export function decimalString(m: Money): string {
  const scale = m.currency.minorUnitScale
  const sign = m.minorUnits < 0n ? '-' : ''
  const digits = (m.minorUnits < 0n ? -m.minorUnits : m.minorUnits).toString()

  if (scale <= 0) return sign + digits

  const padded = digits.length > scale ? digits : '0'.repeat(scale - digits.length + 1) + digits
  const splitIndex = padded.length - scale
  return sign + padded.slice(0, splitIndex) + '.' + padded.slice(splitIndex)
}

export function moneyDescription(m: Money): string {
  return `${decimalString(m)} ${m.currency.code}`
}

/**
 * Parses a plain decimal string into exact minor units. Accepts an optional sign, comma
 * group separators, and fewer fractional digits than the currency's scale (padded with
 * zeros). REJECTS excess fractional digits rather than truncating — "1.005" in USD is a
 * real disagreement about the amount, not something to round away.
 */
export function parseMoney(decimal: string, currency: Currency): Money {
  const stripped = decimal.replace(/,/g, '').trim()
  if (stripped.length === 0) throw new MoneyError('malformedAmount', { raw: decimal })

  let body = stripped
  let negative = false
  if (body.startsWith('-')) {
    negative = true
    body = body.slice(1)
  } else if (body.startsWith('+')) {
    body = body.slice(1)
  }

  const parts = body.split('.')
  if (parts.length > 2 || parts.length === 0) {
    throw new MoneyError('malformedAmount', { raw: decimal })
  }

  const integerPart = parts[0] ?? ''
  const fractionPart = parts.length === 2 ? (parts[1] ?? '') : ''
  if (integerPart.length === 0 && fractionPart.length === 0) {
    throw new MoneyError('malformedAmount', { raw: decimal })
  }
  const allDigits = integerPart + fractionPart
  if (allDigits.length === 0 || !/^[0-9]+$/.test(allDigits)) {
    throw new MoneyError('malformedAmount', { raw: decimal })
  }

  const scale = currency.minorUnitScale
  if (fractionPart.length > scale) {
    throw new MoneyError('tooManyFractionDigits', { allowed: scale })
  }

  const paddedFraction = fractionPart + '0'.repeat(scale - fractionPart.length)
  const magnitudeValue = BigInt(integerPart + paddedFraction || '0')

  return money(negative ? -magnitudeValue : magnitudeValue, currency)
}

// --- MoneyBag -----------------------------------------------------------------------

/**
 * Accumulates amounts across several currencies without ever mixing them. A trip through
 * three countries genuinely has expenses in three currencies; totals are kept per
 * currency, and conversion becomes an explicit, later, well-labelled step.
 */
export class MoneyBag {
  private buckets = new Map<CurrencyCode, bigint>()
  private scales = new Map<CurrencyCode, number>()

  constructor(amounts: readonly Money[] = []) {
    for (const amount of amounts) this.add(amount)
  }

  add(amount: Money): void {
    const existing = this.buckets.get(amount.currency.code) ?? 0n
    this.buckets.set(amount.currency.code, existing + amount.minorUnits)
    this.scales.set(amount.currency.code, amount.currency.minorUnitScale)
  }

  subtract(amount: Money): void {
    this.add(negated(amount))
  }

  get isEmpty(): boolean {
    return this.buckets.size === 0
  }

  /**
   * Currency codes in sorted order. Never expose raw Map iteration order: it varies by
   * insertion order, and any ordering that reaches split/settlement math makes two
   * clients disagree about who owes the leftover minor unit.
   */
  get currencies(): CurrencyCode[] {
    return [...this.buckets.keys()].sort(compareCurrencyCode)
  }

  amount(code: CurrencyCode): Money | undefined {
    const minorUnits = this.buckets.get(code)
    const scale = this.scales.get(code)
    if (minorUnits === undefined || scale === undefined) return undefined
    return money(minorUnits, { code, minorUnitScale: scale })
  }

  /** All non-zero totals, in deterministic currency order. */
  get amounts(): Money[] {
    return this.currencies
      .map((c) => this.amount(c))
      .filter((m): m is Money => m !== undefined && !isZero(m))
  }

  /** All totals including zeros, in deterministic currency order. */
  get allAmounts(): Money[] {
    return this.currencies
      .map((c) => this.amount(c))
      .filter((m): m is Money => m !== undefined)
  }
}
