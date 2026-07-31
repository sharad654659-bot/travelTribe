import { describe, expect, it } from 'vitest'
import {
  CurrencyRegistry,
  Currencies,
  currencyCode,
  JPY, KWD, USD, EUR, GBP, INR,
  minorUnitsPerMajorUnit,
} from './currency'
import {
  MoneyError,
  MoneyBag,
  addMoney,
  compareMoney,
  decimalString,
  isZero,
  money,
  parseMoney,
  scaledByBasisPoints,
  subtractMoney,
  zeroMoney,
} from './money'

describe('Currency', () => {
  it('minor-unit scales come from the ISO table, not from Intl', () => {
    expect(CurrencyRegistry.minorUnitScale(USD)).toBe(2)
    expect(CurrencyRegistry.minorUnitScale(EUR)).toBe(2)
    expect(CurrencyRegistry.minorUnitScale(JPY)).toBe(0)
    expect(CurrencyRegistry.minorUnitScale(KWD)).toBe(3)
  })

  it('unrecognised but well-formed codes fall back to the ISO default of 2', () => {
    const code = currencyCode('ZZZ')!
    expect(CurrencyRegistry.minorUnitScale(code)).toBe(2)
    expect(CurrencyRegistry.hasExplicitScale(code)).toBe(false)
    expect(CurrencyRegistry.hasExplicitScale(JPY)).toBe(true)
  })

  it('codes are normalised to uppercase', () => {
    const code = currencyCode('usd')!
    expect(code).toBe('USD')
    expect(code).toBe(USD)
  })

  it('malformed codes are rejected outright', () => {
    expect(currencyCode('US')).toBeUndefined()
    expect(currencyCode('USDD')).toBeUndefined()
    expect(currencyCode('U$D')).toBeUndefined()
    expect(currencyCode('')).toBeUndefined()
    expect(currencyCode('12 ')).toBeUndefined()
  })

  it('major-unit conversion factor matches the scale', () => {
    expect(minorUnitsPerMajorUnit(Currencies.usd)).toBe(100n)
    expect(minorUnitsPerMajorUnit(Currencies.jpy)).toBe(1n)
    expect(minorUnitsPerMajorUnit(Currencies.kwd)).toBe(1000n)
  })
})

describe('Money — formatting', () => {
  it("respects each currency's own scale", () => {
    expect(decimalString(money(1234n, Currencies.usd))).toBe('12.34')
    expect(decimalString(money(1234n, Currencies.jpy))).toBe('1234')
    expect(decimalString(money(1234n, Currencies.kwd))).toBe('1.234')
  })

  it('zero-pads sub-unit amounts rather than truncating', () => {
    expect(decimalString(money(5n, Currencies.usd))).toBe('0.05')
    expect(decimalString(money(5n, Currencies.kwd))).toBe('0.005')
    expect(decimalString(money(0n, Currencies.usd))).toBe('0.00')
  })

  it('keeps the sign outside the digits for negative amounts', () => {
    expect(decimalString(money(-1234n, Currencies.usd))).toBe('-12.34')
    expect(decimalString(money(-5n, Currencies.usd))).toBe('-0.05')
  })
})

describe('Money — parsing', () => {
  it('round-trips through formatting', () => {
    for (const currency of [Currencies.usd, Currencies.jpy, Currencies.kwd]) {
      for (const units of [0n, 1n, 5n, 999n, 1234n, -1234n, 1_000_000n]) {
        const original = money(units, currency)
        const reparsed = parseMoney(decimalString(original), currency)
        expect(reparsed).toEqual(original)
      }
    }
  })

  it('accepts group separators and applies scale padding', () => {
    // "1,234.5" in a three-decimal currency is 1234.500 -> 1_234_500 minor units.
    const parsed = parseMoney('1,234.5', Currencies.kwd)
    expect(parsed.minorUnits).toBe(1_234_500n)
    expect(decimalString(parsed)).toBe('1234.500')
  })

  it('rejects excess fractional digits rather than silently truncating', () => {
    expect(() => parseMoney('1.005', Currencies.usd)).toThrowError(
      expect.objectContaining({ kind: 'tooManyFractionDigits', detail: { allowed: 2 } })
    )
    expect(() => parseMoney('100.5', Currencies.jpy)).toThrowError(
      expect.objectContaining({ kind: 'tooManyFractionDigits', detail: { allowed: 0 } })
    )
  })

  it('rejects malformed input', () => {
    for (const bad of ['', 'abc', '1.2.3', '$12', '--5', '.']) {
      expect(() => parseMoney(bad, Currencies.usd)).toThrow()
    }
  })
})

describe('Money — arithmetic', () => {
  it('is exact for same-currency operands', () => {
    const a = money(10n, Currencies.usd)
    const b = money(20n, Currencies.usd)
    expect(addMoney(a, b).minorUnits).toBe(30n)
    expect(subtractMoney(b, a).minorUnits).toBe(10n)
    expect(subtractMoney(a, b).minorUnits).toBe(-10n)
  })

  it('does not exhibit the classic floating-point drift', () => {
    // 0.1 + 0.2 === 0.30000000000000004 in a float — bigint has no such failure mode.
    let total = zeroMoney(Currencies.usd)
    for (let i = 0; i < 1000; i++) {
      total = addMoney(total, money(10n, Currencies.usd))
      total = addMoney(total, money(20n, Currencies.usd))
    }
    expect(total.minorUnits).toBe(30_000n)

    for (let i = 0; i < 1000; i++) {
      total = subtractMoney(total, money(30n, Currencies.usd))
    }
    expect(isZero(total)).toBe(true)
  })

  it('throws instead of producing a meaningless number when mixing currencies', () => {
    const dollars = money(100n, Currencies.usd)
    const yen = money(100n, Currencies.jpy)
    expect(() => addMoney(dollars, yen)).toThrowError(
      expect.objectContaining({ kind: 'currencyMismatch' })
    )
    expect(() => subtractMoney(dollars, yen)).toThrowError(
      expect.objectContaining({ kind: 'currencyMismatch' })
    )
  })

  it('rounds basis-point scaling half to even', () => {
    const amount = money(1000n, Currencies.usd)
    expect(scaledByBasisPoints(amount, 10_000n).minorUnits).toBe(1000n)
    expect(scaledByBasisPoints(amount, 5_000n).minorUnits).toBe(500n)
    expect(scaledByBasisPoints(amount, 3_333n).minorUnits).toBe(333n)
    expect(isZero(scaledByBasisPoints(amount, 0n))).toBe(true)
  })
})

describe('Money — ordering', () => {
  it('is total and never throws across currencies', () => {
    const usd = money(100n, Currencies.usd)
    const jpy = money(1n, Currencies.jpy)
    expect(compareMoney(usd, jpy) < 0).not.toBe(compareMoney(jpy, usd) < 0)

    const sorted = [money(300n, Currencies.usd), money(100n, Currencies.usd), money(200n, Currencies.usd)]
      .sort(compareMoney)
    expect(sorted.map((m) => m.minorUnits)).toEqual([100n, 200n, 300n])
  })
})

describe('MoneyBag', () => {
  it('keeps currencies separate', () => {
    const bag = new MoneyBag()
    bag.add(money(1000n, Currencies.usd))
    bag.add(money(500n, Currencies.usd))
    bag.add(money(3000n, Currencies.jpy))

    expect(bag.amount(USD)?.minorUnits).toBe(1500n)
    expect(bag.amount(JPY)?.minorUnits).toBe(3000n)
    expect(bag.amount(currencyCode('EUR')!)).toBeUndefined()
  })

  it('enumerates currencies in sorted order, never insertion order', () => {
    const bag = new MoneyBag()
    for (const code of [JPY, USD, EUR, GBP, INR]) {
      bag.add(money(100n, CurrencyRegistry.currency(code)))
    }
    expect(bag.currencies).toEqual([EUR, GBP, INR, JPY, USD])

    const reversed = new MoneyBag()
    for (const code of [INR, GBP, EUR, USD, JPY]) {
      reversed.add(money(100n, CurrencyRegistry.currency(code)))
    }
    expect(reversed.currencies).toEqual(bag.currencies)
  })

  it('hides zeroed-out currencies from amounts but not allAmounts', () => {
    const bag = new MoneyBag()
    bag.add(money(100n, Currencies.usd))
    bag.subtract(money(100n, Currencies.usd))
    bag.add(money(50n, Currencies.jpy))

    expect(bag.amounts.length).toBe(1)
    expect(bag.amounts[0]?.currency.code).toBe(JPY)
    expect(bag.allAmounts.length).toBe(2)
  })
})

// Note: Swift's Allocator/Money suites include an "overflow is reported, never wrapped"
// test guarding Int64 overflow — moot here since `minorUnits` is a `bigint` (arbitrary
// precision), so there is no overflow case to test.
void MoneyError
