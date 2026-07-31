import type { Currency, CurrencyCode } from './currency'
import { IntegerMath, type RoundingRule } from './integerMath'
import { MoneyError, money, type Money } from './money'

/** Where a rate came from — surfaced in the UI so a converted figure is labelled honestly. */
export type RateSource =
  | { kind: 'provider'; name: string }
  | { kind: 'manualEntry' }
  | { kind: 'cachedOffline' }
  | { kind: 'identity' }

/**
 * A currency conversion rate, stored as an exact rational and stamped with the moment it
 * was captured.
 *
 * Rates are snapshotted onto each expense when entered, NEVER re-applied later at live
 * rates — otherwise a settled debt can reappear when the rate moves, historical reports
 * stop reconciling, and FX risk gets silently transferred to whoever is looking last.
 */
export interface ExchangeRate {
  readonly from: CurrencyCode
  readonly to: CurrencyCode
  readonly numerator: bigint
  readonly denominator: bigint
  readonly asOf: Date
  readonly source: RateSource
}

export function exchangeRate(
  from: CurrencyCode,
  to: CurrencyCode,
  numerator: bigint,
  denominator: bigint,
  asOf: Date,
  source: RateSource
): ExchangeRate | undefined {
  if (numerator <= 0n || denominator <= 0n) return undefined
  return { from, to, numerator, denominator, asOf, source }
}

/** A no-op rate for when an expense is already in the trip's base currency. */
export function identityRate(code: CurrencyCode, asOf: Date): ExchangeRate {
  return exchangeRate(code, code, 1n, 1n, asOf, { kind: 'identity' })!
}

export function isIdentityRate(rate: ExchangeRate): boolean {
  return rate.from === rate.to && rate.numerator === rate.denominator
}

export function invertRate(rate: ExchangeRate): ExchangeRate | undefined {
  return exchangeRate(rate.to, rate.from, rate.denominator, rate.numerator, rate.asOf, rate.source)
}

/**
 * Converts `amount` into `target`, accounting for a difference in minor-unit scale
 * between the two currencies in the SAME rounded division as the rate itself (converting
 * first and rescaling afterwards would round twice and drift).
 */
export function convertMoney(
  rate: ExchangeRate,
  amount: Money,
  target: Currency,
  rounding: RoundingRule = 'halfEven'
): Money {
  if (amount.currency.code !== rate.from) {
    throw new MoneyError('currencyMismatch', { a: amount.currency.code, b: rate.from })
  }
  if (target.code !== rate.to) {
    throw new MoneyError('currencyMismatch', { a: target.code, b: rate.to })
  }

  const scaleDelta = target.minorUnitScale - amount.currency.minorUnitScale
  let multiplier = rate.numerator
  let divisor = rate.denominator

  if (scaleDelta > 0) {
    multiplier *= IntegerMath.powerOfTen(scaleDelta)
  } else if (scaleDelta < 0) {
    divisor *= IntegerMath.powerOfTen(-scaleDelta)
  }

  const converted = IntegerMath.multiplyThenDivide(amount.minorUnits, multiplier, divisor, rounding)
  return money(converted, target)
}
