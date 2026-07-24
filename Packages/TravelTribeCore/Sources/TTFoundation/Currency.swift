/// An ISO 4217 alpha-3 currency code, normalised to uppercase.
public struct CurrencyCode: RawRepresentable, Hashable, Sendable, Codable, Comparable,
                            CustomStringConvertible {
    public let rawValue: String

    /// Fails for anything that is not three ASCII letters, so a malformed code can
    /// never reach the money layer.
    public init?(rawValue: String) {
        let normalized = rawValue.uppercased()
        // ASCII "A"..."Z" by scalar value — avoids any locale-sensitive character logic.
        guard normalized.count == 3,
              normalized.unicodeScalars.allSatisfy({ (65...90).contains($0.value) })
        else { return nil }
        self.rawValue = normalized
    }

    public var description: String { rawValue }

    public static func < (lhs: CurrencyCode, rhs: CurrencyCode) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

extension CurrencyCode {
    // Convenience constants for the codes used most in fixtures and tests.
    public static let usd = CurrencyCode(rawValue: "USD")!
    public static let eur = CurrencyCode(rawValue: "EUR")!
    public static let gbp = CurrencyCode(rawValue: "GBP")!
    public static let inr = CurrencyCode(rawValue: "INR")!
    public static let jpy = CurrencyCode(rawValue: "JPY")!
    public static let kwd = CurrencyCode(rawValue: "KWD")!
    public static let chf = CurrencyCode(rawValue: "CHF")!
    public static let aud = CurrencyCode(rawValue: "AUD")!
    public static let cad = CurrencyCode(rawValue: "CAD")!
    public static let clf = CurrencyCode(rawValue: "CLF")!
}

/// A currency plus the number of decimal places it actually subdivides into.
///
/// The scale is carried alongside the code rather than looked up on demand, so a
/// `Money` value is always self-describing and can be formatted or compared without
/// consulting a registry.
public struct Currency: Hashable, Sendable, Codable, CustomStringConvertible {
    public let code: CurrencyCode
    /// The ISO 4217 exponent: 2 for USD, 0 for JPY, 3 for KWD.
    public let minorUnitScale: UInt8

    public init(code: CurrencyCode, minorUnitScale: UInt8) {
        self.code = code
        self.minorUnitScale = minorUnitScale
    }

    /// The number of minor units in one major unit, e.g. 100 for USD, 1 for JPY.
    public var minorUnitsPerMajorUnit: Int64 {
        (try? IntegerMath.powerOfTen(Int(minorUnitScale))) ?? 1
    }

    public var description: String { code.rawValue }
}

extension Currency {
    public static let usd = CurrencyRegistry.currency(for: .usd)
    public static let eur = CurrencyRegistry.currency(for: .eur)
    public static let gbp = CurrencyRegistry.currency(for: .gbp)
    public static let inr = CurrencyRegistry.currency(for: .inr)
    public static let jpy = CurrencyRegistry.currency(for: .jpy)
    public static let kwd = CurrencyRegistry.currency(for: .kwd)
}

/// Maps currency codes to their ISO 4217 minor-unit exponent.
///
/// Deliberately a baked-in table rather than `Locale` / `NumberFormatter`. Foundation's
/// answer varies by locale and by OS version, and would differ between a device and any
/// future server — so the same expense could be stored at two different scales, silently
/// dropping or inventing a factor of ten.
public enum CurrencyRegistry {

    /// Currencies with no minor unit at all. Splitting ¥1000 three ways must yield whole
    /// yen; producing "¥333.33" invents a denomination that does not exist.
    public static let zeroDecimalCodes: Set<String> = [
        "BIF", "CLP", "DJF", "GNF", "ISK", "JPY", "KMF", "KRW", "PYG",
        "RWF", "UGX", "UYI", "VND", "VUV", "XAF", "XOF", "XPF",
    ]

    /// Currencies subdivided into thousandths. Storing these at scale 2 discards a fils
    /// on every single transaction.
    public static let threeDecimalCodes: Set<String> = [
        "BHD", "IQD", "JOD", "KWD", "LYD", "OMR", "TND",
    ]

    /// Currencies subdivided into ten-thousandths.
    public static let fourDecimalCodes: Set<String> = ["CLF", "UYW"]

    /// The ISO 4217 exponent for `code`.
    ///
    /// The special cases are a small, closed, knowable set; two decimals is the ISO
    /// default and the correct answer for every other well-formed code. That means a
    /// currency this table has never heard of still behaves sensibly instead of failing.
    public static func minorUnitScale(for code: CurrencyCode) -> UInt8 {
        if zeroDecimalCodes.contains(code.rawValue) { return 0 }
        if threeDecimalCodes.contains(code.rawValue) { return 3 }
        if fourDecimalCodes.contains(code.rawValue) { return 4 }
        return 2
    }

    public static func currency(for code: CurrencyCode) -> Currency {
        Currency(code: code, minorUnitScale: minorUnitScale(for: code))
    }

    /// Whether this table has an explicit opinion about `code`, as opposed to falling
    /// back to the two-decimal default. Useful for flagging unrecognised input in the UI.
    public static func hasExplicitScale(for code: CurrencyCode) -> Bool {
        zeroDecimalCodes.contains(code.rawValue)
            || threeDecimalCodes.contains(code.rawValue)
            || fourDecimalCodes.contains(code.rawValue)
    }
}
