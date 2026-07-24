/// How a division that does not land on an exact integer should resolve.
public enum RoundingRule: Sendable, Hashable, Codable {
    /// Ties go to the even quotient. The default for money: repeated `.halfAwayFromZero`
    /// rounding introduces a systematic upward bias, which across hundreds of currency
    /// conversions on a long trip shows up as real money appearing from nowhere.
    case halfEven
    /// Ties round away from zero, matching how most people round by hand.
    case halfAwayFromZero
    /// Truncate. Never rounds up, regardless of remainder.
    case towardZero
}

public enum ArithmeticError: Error, Sendable, Hashable {
    case overflow
    case divisionByZero
}

/// Exact integer arithmetic helpers.
///
/// Everything here avoids floating point entirely and uses full-width (128-bit)
/// intermediates, so `a * b / d` is computed without the intermediate `a * b`
/// overflowing `Int64`.
public enum IntegerMath {

    /// Computes `(a * b) / d` with an exact 128-bit intermediate, applying `rounding`
    /// to the remainder.
    ///
    /// The sign is determined first and the arithmetic is performed on magnitudes, so
    /// rounding behaves symmetrically for positive and negative results — a refund of
    /// `-x` rounds to the mirror of a charge of `+x`. Naive truncating division does
    /// not have this property, because Swift's `/` truncates toward zero rather than
    /// flooring, which quietly makes negative splits round differently from positive
    /// ones.
    public static func multiplyThenDivide(
        _ a: Int64,
        _ b: Int64,
        dividingBy d: Int64,
        rounding: RoundingRule
    ) throws(ArithmeticError) -> Int64 {
        guard d != 0 else { throw .divisionByZero }

        var negativeFactors = 0
        if a < 0 { negativeFactors += 1 }
        if b < 0 { negativeFactors += 1 }
        if d < 0 { negativeFactors += 1 }
        let isNegative = negativeFactors.isMultiple(of: 2) == false

        let divisor = d.magnitude
        let product = a.magnitude.multipliedFullWidth(by: b.magnitude)

        // `dividingFullWidth` traps rather than reporting overflow, so the quotient
        // must be proven to fit before the call.
        guard product.high < divisor else { throw .overflow }
        let (quotient, remainder) = divisor.dividingFullWidth(product)

        let magnitude = try applyRounding(
            quotient: quotient,
            remainder: remainder,
            divisor: divisor,
            rounding: rounding
        )
        return try signedValue(magnitude: magnitude, isNegative: isNegative)
    }

    /// Rounds `quotient` given the leftover `remainder` from dividing by `divisor`.
    ///
    /// Comparisons are expressed against `divisor / 2` rather than by doubling the
    /// remainder, because `remainder * 2` can itself overflow `UInt64`.
    private static func applyRounding(
        quotient: UInt64,
        remainder: UInt64,
        divisor: UInt64,
        rounding: RoundingRule
    ) throws(ArithmeticError) -> UInt64 {
        let half = divisor / 2
        // `2 * remainder > divisor` reduces to `remainder > half` for both even and
        // odd divisors. An exact tie is only possible when the divisor is even.
        let isExactTie = remainder == half && divisor.isMultiple(of: 2)

        let roundsUp: Bool
        switch rounding {
        case .towardZero:
            roundsUp = false
        case .halfAwayFromZero:
            roundsUp = remainder > half || isExactTie
        case .halfEven:
            if remainder > half {
                roundsUp = true
            } else if isExactTie {
                roundsUp = quotient.isMultiple(of: 2) == false
            } else {
                roundsUp = false
            }
        }

        guard roundsUp else { return quotient }
        let (incremented, overflowed) = quotient.addingReportingOverflow(1)
        guard !overflowed else { throw .overflow }
        return incremented
    }

    /// Re-applies the sign to a magnitude, treating `Int64.min` correctly.
    private static func signedValue(
        magnitude: UInt64,
        isNegative: Bool
    ) throws(ArithmeticError) -> Int64 {
        if isNegative {
            // `Int64.min` has a magnitude one larger than `Int64.max`.
            let minMagnitude = UInt64(Int64.max) + 1
            if magnitude == minMagnitude { return Int64.min }
            guard magnitude < minMagnitude else { throw .overflow }
            return -Int64(magnitude)
        } else {
            guard magnitude <= UInt64(Int64.max) else { throw .overflow }
            return Int64(magnitude)
        }
    }

    /// Returns `10^exponent` as an `Int64`, or throws if it does not fit.
    public static func powerOfTen(_ exponent: Int) throws(ArithmeticError) -> Int64 {
        guard exponent >= 0 else { throw .overflow }
        var result: Int64 = 1
        for _ in 0..<exponent {
            let (next, overflowed) = result.multipliedReportingOverflow(by: 10)
            guard !overflowed else { throw .overflow }
            result = next
        }
        return result
    }
}
