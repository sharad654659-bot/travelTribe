import { describe, expect, it } from 'vitest'
import { Currencies, EUR, JPY, USD } from './currency'
import {
  convertMoney,
  exchangeRate,
  identityRate,
  invertRate,
  isIdentityRate,
} from './exchangeRate'
import { money } from './money'

const asOf = new Date(1_800_000_000 * 1000)

describe('ExchangeRate', () => {
  it('folds in a change of minor-unit scale during conversion', () => {
    // $10.00 at 150 JPY/USD is ¥1500 — USD has two decimals, JPY has none.
    const rate = exchangeRate(USD, JPY, 150n, 1n, asOf, { kind: 'provider', name: 'test' })!
    const converted = convertMoney(rate, money(1000n, Currencies.usd), Currencies.jpy)
    expect(converted.minorUnits).toBe(1500n)
    expect(converted.currency.code).toBe(JPY)
  })

  it('converts back the other way and restores the original', () => {
    const rate = exchangeRate(JPY, USD, 1n, 150n, asOf, { kind: 'provider', name: 'test' })!
    const converted = convertMoney(rate, money(1500n, Currencies.jpy), Currencies.usd)
    expect(converted.minorUnits).toBe(1000n)
  })

  it('avoids the drift a float rate would accumulate', () => {
    // 1/3 has no exact binary float representation; as a rational it is exact.
    const rate = exchangeRate(USD, EUR, 1n, 3n, asOf, { kind: 'manualEntry' })!
    const converted = convertMoney(rate, money(300n, Currencies.usd), Currencies.eur)
    expect(converted.minorUnits).toBe(100n)
  })

  it('leaves the amount untouched at an identity rate', () => {
    const rate = identityRate(USD, asOf)
    expect(isIdentityRate(rate)).toBe(true)
    const amount = money(12_345n, Currencies.usd)
    expect(convertMoney(rate, amount, Currencies.usd)).toEqual(amount)
  })

  it('swaps the currencies and the ratio when inverted', () => {
    const rate = exchangeRate(USD, JPY, 150n, 1n, asOf, { kind: 'provider', name: 'test' })!
    const inverted = invertRate(rate)!
    expect(inverted.from).toBe(JPY)
    expect(inverted.to).toBe(USD)
    expect(inverted.numerator).toBe(1n)
    expect(inverted.denominator).toBe(150n)
  })

  it('throws when applied to the wrong currency', () => {
    const rate = exchangeRate(USD, JPY, 150n, 1n, asOf, { kind: 'provider', name: 'test' })!
    expect(() => convertMoney(rate, money(100n, Currencies.eur), Currencies.jpy)).toThrowError(
      expect.objectContaining({ kind: 'currencyMismatch' })
    )
    expect(() => convertMoney(rate, money(100n, Currencies.usd), Currencies.eur)).toThrowError(
      expect.objectContaining({ kind: 'currencyMismatch' })
    )
  })

  it('rejects non-positive ratios', () => {
    expect(exchangeRate(USD, EUR, 0n, 1n, asOf, { kind: 'manualEntry' })).toBeUndefined()
    expect(exchangeRate(USD, EUR, 1n, 0n, asOf, { kind: 'manualEntry' })).toBeUndefined()
    expect(exchangeRate(USD, EUR, -1n, 1n, asOf, { kind: 'manualEntry' })).toBeUndefined()
  })
})
