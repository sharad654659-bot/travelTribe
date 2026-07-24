import Foundation

/// Where a rate came from. Surfaced in the UI so a converted figure can be labelled
/// honestly — "at yesterday's cached rate" is very different from a live quote.
public enum RateSource: Hashable, Sendable, Codable {
    case provider(String)
    case manualEntry
    /// Taken from the last rate table fetched before going offline.
    case cachedOffline
    /// Both sides are the same currency; no conversion happened.
    case identity
}

/// A currency conversion rate, stored as an exact rational and stamped with the moment
/// it was captured.
///
/// The rate is a `numerator`/`denominator` pair rather than a `Double` for the same
/// reason `Money` is an integer: a rate like 1/3 has no exact binary representation, and
/// the error compounds through every conversion.
///
/// Rates are **snapshotted onto each expense when it is entered**, never re-applied
/// later at live rates. That single decision prevents four separate failures:
///
/// 1. **The debt that will not die.** Bob settles his ¥18,000 share. Tomorrow the rate
///    moves 0.3% and, under live conversion, the debt reappears as $1.40. Users read
///    that as the app taking money from them.
/// 2. **Reports that will not reconcile.** A trip report exported in July must show the
///    same numbers in December. Live rates make every historical export a moving target.
/// 3. **Misplaced FX risk.** The debt was incurred at the rate the payer actually got.
///    Re-pricing it later transfers currency risk to someone who never agreed to carry it.
/// 4. **Offline entry.** Rates cannot be fetched on a plane — which is exactly where
///    people sit down and enter the day's expenses.
public struct ExchangeRate: Hashable, Sendable, Codable {
    public let from: CurrencyCode
    public let to: CurrencyCode
    public let numerator: Int64
    public let denominator: Int64
    public let asOf: Date
    public let source: RateSource

    public init?(
        from: CurrencyCode,
        to: CurrencyCode,
        numerator: Int64,
        denominator: Int64,
        asOf: Date,
        source: RateSource
    ) {
        guard numerator > 0, denominator > 0 else { return nil }
        self.from = from
        self.to = to
        self.numerator = numerator
        self.denominator = denominator
        self.asOf = asOf
        self.source = source
    }

    /// A no-op rate for when an expense is already in the trip's base currency.
    public static func identity(for code: CurrencyCode, asOf: Date) -> ExchangeRate {
        ExchangeRate(
            from: code, to: code, numerator: 1, denominator: 1, asOf: asOf, source: .identity
        )!
    }

    public var isIdentity: Bool { from == to && numerator == denominator }

    public var inverted: ExchangeRate? {
        ExchangeRate(
            from: to,
            to: from,
            numerator: denominator,
            denominator: numerator,
            asOf: asOf,
            source: source
        )
    }
}

extension ExchangeRate {
    /// Converts `amount` into `target`, accounting for a difference in minor-unit scale
    /// between the two currencies.
    ///
    /// USD→JPY drops two decimal places and JPY→KWD gains three, so the scale delta is
    /// folded into the same single rounded division as the rate itself. Converting first
    /// and rescaling afterwards would round twice and drift.
    ///
    /// Defaults to banker's rounding: `.halfAwayFromZero` applied across hundreds of
    /// conversions biases every total slightly upward.
    public func convert(
        _ amount: Money,
        to target: Currency,
        rounding: RoundingRule = .halfEven
    ) throws(MoneyError) -> Money {
        guard amount.currency.code == from else {
            throw .currencyMismatch(amount.currency.code, from)
        }
        guard target.code == to else {
            throw .currencyMismatch(target.code, to)
        }

        let scaleDelta = Int(target.minorUnitScale) - Int(amount.currency.minorUnitScale)
        var multiplier = numerator
        var divisor = denominator

        do {
            if scaleDelta > 0 {
                let factor = try IntegerMath.powerOfTen(scaleDelta)
                let (scaled, overflowed) = multiplier.multipliedReportingOverflow(by: factor)
                guard !overflowed else { throw MoneyError.overflow }
                multiplier = scaled
            } else if scaleDelta < 0 {
                let factor = try IntegerMath.powerOfTen(-scaleDelta)
                let (scaled, overflowed) = divisor.multipliedReportingOverflow(by: factor)
                guard !overflowed else { throw MoneyError.overflow }
                divisor = scaled
            }

            let converted = try IntegerMath.multiplyThenDivide(
                amount.minorUnits, multiplier, dividingBy: divisor, rounding: rounding
            )
            return Money(minorUnits: converted, currency: target)
        } catch let error as MoneyError {
            throw error
        } catch {
            throw MoneyError.overflow
        }
    }
}
