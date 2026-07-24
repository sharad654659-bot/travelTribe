import Foundation

public enum MoneyError: Error, Sendable, Hashable {
    /// Two amounts in different currencies were combined. Prevented at the type level
    /// wherever possible; this is the runtime backstop.
    case currencyMismatch(CurrencyCode, CurrencyCode)
    case overflow
    case malformedAmount(String)
    /// The string carried more fractional digits than the currency actually has,
    /// e.g. "1.005" in USD. Silently truncating here is how fractions of a cent leak.
    case tooManyFractionDigits(allowed: UInt8)
}

/// An exact monetary amount, stored as a whole number of minor units.
///
/// `Double` is not an option. `0.1 + 0.2 != 0.3`, so across a few dozen expenses a
/// balance that should be zero never quite is — the app then shows a "$0.00" row the
/// user can never clear, which is the single most-reported bug class in split-the-bill
/// apps. `Decimal` is exact but leaves the scale open, letting `33.333333` be written
/// into a share and scattering the rounding decision across every call site. Integer
/// minor units make an unrepresentable amount impossible to construct, which forces all
/// rounding through exactly one function: `Allocator`.
public struct Money: Hashable, Sendable, Codable, Comparable, CustomStringConvertible {
    /// 1234 in a scale-2 currency means 12.34.
    public let minorUnits: Int64
    public let currency: Currency

    public init(minorUnits: Int64, currency: Currency) {
        self.minorUnits = minorUnits
        self.currency = currency
    }

    public static func zero(in currency: Currency) -> Money {
        Money(minorUnits: 0, currency: currency)
    }

    public var isZero: Bool { minorUnits == 0 }
    public var isNegative: Bool { minorUnits < 0 }
    public var isPositive: Bool { minorUnits > 0 }

    public var magnitude: Money {
        Money(minorUnits: minorUnits < 0 ? -minorUnits : minorUnits, currency: currency)
    }

    public var negated: Money {
        Money(minorUnits: -minorUnits, currency: currency)
    }
}

// MARK: - Arithmetic

extension Money {
    /// There is deliberately no `+` operator on `Money`.
    ///
    /// An operator invites `usdAmount + jpyAmount` to compile and produce a number that
    /// means nothing — the classic "your trip total is 41,382" screen. Addition is
    /// spelled as a throwing method so every call site has to confront the currency
    /// question, and multi-currency aggregation goes through `MoneyBag` instead.
    public func adding(_ other: Money) throws(MoneyError) -> Money {
        try requireSameCurrency(as: other)
        let (sum, overflowed) = minorUnits.addingReportingOverflow(other.minorUnits)
        guard !overflowed else { throw .overflow }
        return Money(minorUnits: sum, currency: currency)
    }

    public func subtracting(_ other: Money) throws(MoneyError) -> Money {
        try requireSameCurrency(as: other)
        let (difference, overflowed) = minorUnits.subtractingReportingOverflow(other.minorUnits)
        guard !overflowed else { throw .overflow }
        return Money(minorUnits: difference, currency: currency)
    }

    /// Scales by a fraction expressed in basis points (10 000 bp == 100%).
    public func scaled(
        byBasisPoints basisPoints: Int64,
        rounding: RoundingRule = .halfEven
    ) throws(MoneyError) -> Money {
        do {
            let scaled = try IntegerMath.multiplyThenDivide(
                minorUnits, basisPoints, dividingBy: 10_000, rounding: rounding
            )
            return Money(minorUnits: scaled, currency: currency)
        } catch {
            throw MoneyError.overflow
        }
    }

    public func requireSameCurrency(as other: Money) throws(MoneyError) {
        guard currency.code == other.currency.code else {
            throw .currencyMismatch(currency.code, other.currency.code)
        }
    }

    /// Sums amounts that are already known to share a currency.
    public static func sum(_ amounts: [Money], in currency: Currency) throws(MoneyError) -> Money {
        var total = Money.zero(in: currency)
        for amount in amounts {
            total = try total.adding(amount)
        }
        return total
    }
}

// MARK: - Ordering

extension Money {
    /// A total order that never traps.
    ///
    /// Comparing across currencies is not meaningful, but it must still be *defined* and
    /// stable: sorting is used to make split and settlement output deterministic, and a
    /// comparator that trapped would turn a display-ordering bug into a crash. Currency
    /// code orders first so same-currency amounts always group together.
    public static func < (lhs: Money, rhs: Money) -> Bool {
        if lhs.currency.code != rhs.currency.code {
            return lhs.currency.code < rhs.currency.code
        }
        return lhs.minorUnits < rhs.minorUnits
    }
}

// MARK: - Text

extension Money {
    /// A plain, locale-independent decimal rendering: `-12.34`, `1000` (JPY), `1.234` (KWD).
    ///
    /// This is for tests, logs, and exports that must be byte-stable. User-facing display
    /// is the UI layer's job, where locale genuinely should apply.
    public var decimalString: String {
        let scale = Int(currency.minorUnitScale)
        let sign = minorUnits < 0 ? "-" : ""
        let digits = String(minorUnits.magnitude)

        guard scale > 0 else { return sign + digits }

        let padded = digits.count > scale
            ? digits
            : String(repeating: "0", count: scale - digits.count + 1) + digits
        let splitIndex = padded.index(padded.endIndex, offsetBy: -scale)
        return sign + padded[..<splitIndex] + "." + padded[splitIndex...]
    }

    public var description: String { "\(decimalString) \(currency.code)" }

    /// Parses a plain decimal string into exact minor units.
    ///
    /// Accepts an optional sign, comma group separators, and fewer fractional digits than
    /// the currency's scale (padded with zeros). Rejects excess fractional digits rather
    /// than truncating — "1.005" in USD is a real disagreement about the amount, and
    /// silently dropping the third digit is how half-cents go missing.
    public init(decimalString: String, currency: Currency) throws(MoneyError) {
        let stripped = decimalString
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard !stripped.isEmpty else { throw .malformedAmount(decimalString) }

        var body = Substring(stripped)
        var isNegative = false
        if body.hasPrefix("-") {
            isNegative = true
            body = body.dropFirst()
        } else if body.hasPrefix("+") {
            body = body.dropFirst()
        }

        let parts = body.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, !parts.isEmpty else { throw .malformedAmount(decimalString) }

        let integerPart = parts[0]
        let fractionPart = parts.count == 2 ? parts[1] : ""
        guard !(integerPart.isEmpty && fractionPart.isEmpty) else {
            throw .malformedAmount(decimalString)
        }
        let allDigits = (integerPart + fractionPart)
        guard !allDigits.isEmpty, allDigits.allSatisfy(\.isASCIIDigit) else {
            throw .malformedAmount(decimalString)
        }

        let scale = Int(currency.minorUnitScale)
        guard fractionPart.count <= scale else {
            throw .tooManyFractionDigits(allowed: currency.minorUnitScale)
        }

        let paddedFraction = fractionPart + String(
            repeating: "0", count: scale - fractionPart.count
        )
        guard let magnitude = Int64(integerPart + paddedFraction) else { throw .overflow }

        self.init(minorUnits: isNegative ? -magnitude : magnitude, currency: currency)
    }
}

extension Character {
    fileprivate var isASCIIDigit: Bool { isASCII && isNumber }
}

// MARK: - MoneyBag

/// Accumulates amounts across several currencies without ever mixing them.
///
/// A trip through three countries genuinely has expenses in three currencies. Rather
/// than convert eagerly — which bakes in a rate and loses the original — totals are kept
/// per currency, and conversion becomes an explicit, later, well-labelled step.
public struct MoneyBag: Sendable, Equatable {
    private var buckets: [CurrencyCode: Int64]
    private var scales: [CurrencyCode: UInt8]

    public init() {
        buckets = [:]
        scales = [:]
    }

    public init(_ amounts: [Money]) {
        self.init()
        for amount in amounts { add(amount) }
    }

    public mutating func add(_ amount: Money) {
        buckets[amount.currency.code, default: 0] += amount.minorUnits
        scales[amount.currency.code] = amount.currency.minorUnitScale
    }

    public mutating func subtract(_ amount: Money) {
        add(amount.negated)
    }

    public var isEmpty: Bool { buckets.isEmpty }

    /// Currency codes in sorted order. Never expose raw dictionary iteration: its order
    /// varies per process, and any ordering that reaches the split or settlement math
    /// makes two devices disagree about who owes the leftover minor unit.
    public var currencies: [CurrencyCode] { buckets.keys.sorted() }

    public func amount(in code: CurrencyCode) -> Money? {
        guard let minorUnits = buckets[code], let scale = scales[code] else { return nil }
        return Money(minorUnits: minorUnits, currency: Currency(code: code, minorUnitScale: scale))
    }

    /// All non-zero totals, in deterministic currency order.
    public var amounts: [Money] {
        currencies.compactMap { amount(in: $0) }.filter { !$0.isZero }
    }

    /// All totals including zeros, in deterministic currency order.
    public var allAmounts: [Money] {
        currencies.compactMap { amount(in: $0) }
    }
}
