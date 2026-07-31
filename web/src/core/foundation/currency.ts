/** An ISO 4217 alpha-3 currency code, normalised to uppercase. */
export type CurrencyCode = string & { readonly __brand: 'CurrencyCode' }

/** Fails (returns undefined) for anything that is not three ASCII letters. */
export function currencyCode(raw: string): CurrencyCode | undefined {
  const normalized = raw.toUpperCase()
  if (normalized.length !== 3) return undefined
  for (let i = 0; i < 3; i++) {
    const c = normalized.charCodeAt(i)
    if (c < 65 || c > 90) return undefined
  }
  return normalized as CurrencyCode
}

export function compareCurrencyCode(a: CurrencyCode, b: CurrencyCode): number {
  return a < b ? -1 : a > b ? 1 : 0
}

// Convenience constants for the codes used most in fixtures and tests.
export const USD = currencyCode('USD')!
export const EUR = currencyCode('EUR')!
export const GBP = currencyCode('GBP')!
export const INR = currencyCode('INR')!
export const JPY = currencyCode('JPY')!
export const KWD = currencyCode('KWD')!
export const CHF = currencyCode('CHF')!
export const AUD = currencyCode('AUD')!
export const CAD = currencyCode('CAD')!
export const CLF = currencyCode('CLF')!

/** A currency plus the number of decimal places it actually subdivides into. */
export interface Currency {
  readonly code: CurrencyCode
  /** The ISO 4217 exponent: 2 for USD, 0 for JPY, 3 for KWD. */
  readonly minorUnitScale: number
}

/** The number of minor units in one major unit, e.g. 100 for USD, 1 for JPY. */
export function minorUnitsPerMajorUnit(currency: Currency): bigint {
  return 10n ** BigInt(currency.minorUnitScale)
}

/**
 * Maps currency codes to their ISO 4217 minor-unit exponent.
 *
 * Deliberately a baked-in table rather than `Intl.NumberFormat`, whose answer can vary by
 * locale/runtime/version — the same expense must resolve to the same scale everywhere.
 */
const ZERO_DECIMAL_CODES = new Set([
  'BIF', 'CLP', 'DJF', 'GNF', 'ISK', 'JPY', 'KMF', 'KRW', 'PYG',
  'RWF', 'UGX', 'UYI', 'VND', 'VUV', 'XAF', 'XOF', 'XPF',
])

const THREE_DECIMAL_CODES = new Set(['BHD', 'IQD', 'JOD', 'KWD', 'LYD', 'OMR', 'TND'])

const FOUR_DECIMAL_CODES = new Set(['CLF', 'UYW'])

export const CurrencyRegistry = {
  zeroDecimalCodes: ZERO_DECIMAL_CODES,
  threeDecimalCodes: THREE_DECIMAL_CODES,
  fourDecimalCodes: FOUR_DECIMAL_CODES,

  /** The ISO 4217 exponent for `code`. Unrecognised codes default to 2 (the ISO default). */
  minorUnitScale(code: CurrencyCode): number {
    if (ZERO_DECIMAL_CODES.has(code)) return 0
    if (THREE_DECIMAL_CODES.has(code)) return 3
    if (FOUR_DECIMAL_CODES.has(code)) return 4
    return 2
  },

  currency(code: CurrencyCode): Currency {
    return { code, minorUnitScale: CurrencyRegistry.minorUnitScale(code) }
  },

  /** Whether this table has an explicit opinion, vs. falling back to the 2-decimal default. */
  hasExplicitScale(code: CurrencyCode): boolean {
    return ZERO_DECIMAL_CODES.has(code) || THREE_DECIMAL_CODES.has(code) || FOUR_DECIMAL_CODES.has(code)
  },
}

export const Currencies = {
  usd: CurrencyRegistry.currency(USD),
  eur: CurrencyRegistry.currency(EUR),
  gbp: CurrencyRegistry.currency(GBP),
  inr: CurrencyRegistry.currency(INR),
  jpy: CurrencyRegistry.currency(JPY),
  kwd: CurrencyRegistry.currency(KWD),
}
