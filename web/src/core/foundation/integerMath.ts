/** How a division that does not land on an exact integer should resolve. */
export type RoundingRule = 'halfEven' | 'halfAwayFromZero' | 'towardZero'

export class ArithmeticError extends Error {
  readonly kind: 'divisionByZero'

  constructor(kind: 'divisionByZero') {
    super(`Arithmetic error: ${kind}`)
    this.name = 'ArithmeticError'
    this.kind = kind
  }
}

/**
 * Exact integer arithmetic helpers. `bigint` gives free arbitrary-precision products, so
 * unlike the Swift original there is no 128-bit-intermediate overflow concern — but the
 * sign-handling and half-even tie-break rules are ported literally, since those are
 * matters of *rounding correctness*, not overflow avoidance.
 */
export const IntegerMath = {
  /**
   * Computes `(a * b) / d`, applying `rounding` to the remainder.
   *
   * The sign is determined first and arithmetic is performed on magnitudes, so rounding
   * behaves symmetrically for positive and negative results — a refund of `-x` rounds to
   * the mirror of a charge of `+x`.
   */
  multiplyThenDivide(a: bigint, b: bigint, d: bigint, rounding: RoundingRule): bigint {
    if (d === 0n) throw new ArithmeticError('divisionByZero')

    const negativeFactors = (a < 0n ? 1 : 0) + (b < 0n ? 1 : 0) + (d < 0n ? 1 : 0)
    const isNegative = negativeFactors % 2 !== 0

    const divisor = d < 0n ? -d : d
    const product = (a < 0n ? -a : a) * (b < 0n ? -b : b)

    const quotient = product / divisor
    const remainder = product % divisor

    const roundedMagnitude = applyRounding(quotient, remainder, divisor, rounding)
    return isNegative ? -roundedMagnitude : roundedMagnitude
  },

  /** Returns `10^exponent`. */
  powerOfTen(exponent: number): bigint {
    if (exponent < 0) throw new ArithmeticError('divisionByZero')
    return 10n ** BigInt(exponent)
  },
}

/**
 * Rounds `quotient` given the leftover `remainder` from dividing by `divisor`.
 * Comparisons are expressed against `divisor / 2` (an exact tie is only possible when the
 * divisor is even).
 */
function applyRounding(
  quotient: bigint,
  remainder: bigint,
  divisor: bigint,
  rounding: RoundingRule
): bigint {
  const half = divisor / 2n
  const isExactTie = remainder === half && divisor % 2n === 0n

  let roundsUp: boolean
  switch (rounding) {
    case 'towardZero':
      roundsUp = false
      break
    case 'halfAwayFromZero':
      roundsUp = remainder > half || isExactTie
      break
    case 'halfEven':
      if (remainder > half) {
        roundsUp = true
      } else if (isExactTie) {
        // Ties go to the even quotient.
        roundsUp = quotient % 2n !== 0n
      } else {
        roundsUp = false
      }
      break
  }

  return roundsUp ? quotient + 1n : quotient
}
