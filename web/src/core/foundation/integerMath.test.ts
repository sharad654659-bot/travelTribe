import { describe, expect, it } from 'vitest'
import { ArithmeticError, IntegerMath, type RoundingRule } from './integerMath'

describe('IntegerMath.multiplyThenDivide', () => {
  it('sends ties to the even quotient under halfEven', () => {
    // 5/2 = 2.5 -> 2 (already even); 7/2 = 3.5 -> 4 (3 is odd)
    expect(IntegerMath.multiplyThenDivide(5n, 1n, 2n, 'halfEven')).toBe(2n)
    expect(IntegerMath.multiplyThenDivide(7n, 1n, 2n, 'halfEven')).toBe(4n)
  })

  it('avoids the upward bias that plain half-away-from-zero rounding accumulates', () => {
    let halfEvenTotal = 0n
    let awayTotal = 0n
    for (let odd = 1n; odd <= 99n; odd += 2n) {
      halfEvenTotal += IntegerMath.multiplyThenDivide(odd, 1n, 2n, 'halfEven')
      awayTotal += IntegerMath.multiplyThenDivide(odd, 1n, 2n, 'halfAwayFromZero')
    }
    expect(halfEvenTotal < awayTotal).toBe(true)
  })

  it('behaves as documented for each rounding rule', () => {
    expect(IntegerMath.multiplyThenDivide(5n, 1n, 2n, 'halfAwayFromZero')).toBe(3n)
    expect(IntegerMath.multiplyThenDivide(5n, 1n, 2n, 'towardZero')).toBe(2n)
    expect(IntegerMath.multiplyThenDivide(9n, 1n, 10n, 'towardZero')).toBe(0n)
    expect(IntegerMath.multiplyThenDivide(9n, 1n, 10n, 'halfEven')).toBe(1n)
  })

  it('mirrors negative results exactly, for every rounding rule', () => {
    const rules: RoundingRule[] = ['halfEven', 'halfAwayFromZero', 'towardZero']
    for (const rule of rules) {
      for (let value = 1n; value <= 50n; value++) {
        const positive = IntegerMath.multiplyThenDivide(value, 7n, 3n, rule)
        const negative = IntegerMath.multiplyThenDivide(-value, 7n, 3n, rule)
        expect(negative).toBe(-positive)
      }
    }
  })

  it('handles values well beyond Int64 range (bigint has no overflow)', () => {
    const int64Max = 9_223_372_036_854_775_807n
    const result = IntegerMath.multiplyThenDivide(int64Max, 4n, 2n, 'halfEven')
    expect(result).toBe(int64Max * 2n)
  })

  it('rejects division by zero', () => {
    expect(() => IntegerMath.multiplyThenDivide(1n, 1n, 0n, 'halfEven')).toThrowError(
      expect.objectContaining({ kind: 'divisionByZero' } satisfies Partial<ArithmeticError>)
    )
  })
})

describe('IntegerMath.powerOfTen', () => {
  it('is exact', () => {
    expect(IntegerMath.powerOfTen(0)).toBe(1n)
    expect(IntegerMath.powerOfTen(3)).toBe(1_000n)
    expect(IntegerMath.powerOfTen(18)).toBe(1_000_000_000_000_000_000n)
    // No Int64 ceiling with bigint — extend well past where Swift would overflow.
    expect(IntegerMath.powerOfTen(30)).toBe(10n ** 30n)
  })

  it('rejects a negative exponent', () => {
    expect(() => IntegerMath.powerOfTen(-1)).toThrow()
  })
})
