import Testing

@testable import TTFoundation

@Suite("Currency")
struct CurrencyTests {

    @Test("Minor-unit scales come from the ISO table, not from Foundation")
    func knownScales() {
        #expect(CurrencyRegistry.minorUnitScale(for: .usd) == 2)
        #expect(CurrencyRegistry.minorUnitScale(for: .eur) == 2)
        #expect(CurrencyRegistry.minorUnitScale(for: .jpy) == 0)
        #expect(CurrencyRegistry.minorUnitScale(for: .kwd) == 3)
        #expect(CurrencyRegistry.minorUnitScale(for: .clf) == 4)
    }

    @Test("Unrecognised but well-formed codes fall back to the ISO default of 2")
    func unknownCodeDefaultsToTwo() throws {
        let code = try #require(CurrencyCode(rawValue: "ZZZ"))
        #expect(CurrencyRegistry.minorUnitScale(for: code) == 2)
        #expect(CurrencyRegistry.hasExplicitScale(for: code) == false)
        #expect(CurrencyRegistry.hasExplicitScale(for: .jpy))
    }

    @Test("Codes are normalised to uppercase")
    func codesNormalise() throws {
        let code = try #require(CurrencyCode(rawValue: "usd"))
        #expect(code.rawValue == "USD")
        #expect(code == .usd)
    }

    @Test("Malformed codes are rejected outright")
    func malformedCodesRejected() {
        #expect(CurrencyCode(rawValue: "US") == nil)
        #expect(CurrencyCode(rawValue: "USDD") == nil)
        #expect(CurrencyCode(rawValue: "U$D") == nil)
        #expect(CurrencyCode(rawValue: "") == nil)
        #expect(CurrencyCode(rawValue: "12 ") == nil)
    }

    @Test("Major-unit conversion factor matches the scale")
    func minorUnitsPerMajorUnit() {
        #expect(Currency.usd.minorUnitsPerMajorUnit == 100)
        #expect(Currency.jpy.minorUnitsPerMajorUnit == 1)
        #expect(Currency.kwd.minorUnitsPerMajorUnit == 1_000)
    }
}

@Suite("Money")
struct MoneyTests {

    // MARK: - Formatting

    @Test("Formatting respects each currency's own scale")
    func decimalStringRespectsScale() {
        #expect(Money(minorUnits: 1_234, currency: .usd).decimalString == "12.34")
        #expect(Money(minorUnits: 1_234, currency: .jpy).decimalString == "1234")
        #expect(Money(minorUnits: 1_234, currency: .kwd).decimalString == "1.234")
    }

    @Test("Amounts below one major unit are zero-padded, not truncated")
    func subUnitAmountsPad() {
        #expect(Money(minorUnits: 5, currency: .usd).decimalString == "0.05")
        #expect(Money(minorUnits: 5, currency: .kwd).decimalString == "0.005")
        #expect(Money(minorUnits: 0, currency: .usd).decimalString == "0.00")
    }

    @Test("Negative amounts keep the sign outside the digits")
    func negativeFormatting() {
        #expect(Money(minorUnits: -1_234, currency: .usd).decimalString == "-12.34")
        #expect(Money(minorUnits: -5, currency: .usd).decimalString == "-0.05")
    }

    // MARK: - Parsing

    @Test("Parsing round-trips through formatting")
    func parseRoundTrip() throws {
        for currency in [Currency.usd, .jpy, .kwd] {
            for units in [Int64(0), 1, 5, 999, 1_234, -1_234, 1_000_000] {
                let original = Money(minorUnits: units, currency: currency)
                let reparsed = try Money(decimalString: original.decimalString, currency: currency)
                #expect(reparsed == original)
            }
        }
    }

    @Test("Group separators are accepted and scale padding applied")
    func parsesGroupedInput() throws {
        // "1,234.5" in a three-decimal currency is 1234.500 → 1_234_500 minor units.
        let parsed = try Money(decimalString: "1,234.5", currency: .kwd)
        #expect(parsed.minorUnits == 1_234_500)
        #expect(parsed.decimalString == "1234.500")
    }

    @Test("Excess fractional digits are rejected rather than silently truncated")
    func rejectsExcessPrecision() {
        // "1.005" in USD is a genuine disagreement about the amount. Dropping the third
        // digit is how half-cents quietly disappear from a ledger.
        #expect(throws: MoneyError.tooManyFractionDigits(allowed: 2)) {
            try Money(decimalString: "1.005", currency: .usd)
        }
        #expect(throws: MoneyError.tooManyFractionDigits(allowed: 0)) {
            try Money(decimalString: "100.5", currency: .jpy)
        }
    }

    @Test("Malformed input is rejected")
    func rejectsMalformedInput() {
        for bad in ["", "abc", "1.2.3", "$12", "--5", "."] {
            #expect(throws: (any Error).self) {
                try Money(decimalString: bad, currency: .usd)
            }
        }
    }

    // MARK: - Arithmetic

    @Test("Same-currency arithmetic is exact")
    func arithmeticIsExact() throws {
        let a = Money(minorUnits: 10, currency: .usd)
        let b = Money(minorUnits: 20, currency: .usd)

        #expect(try a.adding(b).minorUnits == 30)
        #expect(try b.subtracting(a).minorUnits == 10)
        #expect(try a.subtracting(b).minorUnits == -10)
    }

    @Test("The classic floating-point failure does not occur")
    func noFloatingPointDrift() throws {
        // 0.1 + 0.2 == 0.30000000000000004 in Double. Repeated a thousand times, a
        // balance that should reach exactly zero never does, and the UI shows a $0.00
        // row the user can never clear.
        var total = Money.zero(in: .usd)
        for _ in 0..<1_000 {
            total = try total.adding(Money(minorUnits: 10, currency: .usd))
            total = try total.adding(Money(minorUnits: 20, currency: .usd))
        }
        #expect(total.minorUnits == 30_000)

        for _ in 0..<1_000 {
            total = try total.subtracting(Money(minorUnits: 30, currency: .usd))
        }
        #expect(total.isZero)
    }

    @Test("Mixing currencies throws instead of producing a meaningless number")
    func currencyMismatchThrows() {
        let dollars = Money(minorUnits: 100, currency: .usd)
        let yen = Money(minorUnits: 100, currency: .jpy)

        #expect(throws: MoneyError.currencyMismatch(.usd, .jpy)) {
            try dollars.adding(yen)
        }
        #expect(throws: MoneyError.currencyMismatch(.usd, .jpy)) {
            try dollars.subtracting(yen)
        }
    }

    @Test("Basis-point scaling rounds half to even")
    func basisPointScaling() throws {
        let amount = Money(minorUnits: 1_000, currency: .usd)
        #expect(try amount.scaled(byBasisPoints: 10_000).minorUnits == 1_000)
        #expect(try amount.scaled(byBasisPoints: 5_000).minorUnits == 500)
        #expect(try amount.scaled(byBasisPoints: 3_333).minorUnits == 333)
        #expect(try amount.scaled(byBasisPoints: 0).isZero)
    }

    @Test("Overflow is reported, never wrapped")
    func overflowIsReported() {
        let huge = Money(minorUnits: .max, currency: .usd)
        #expect(throws: MoneyError.overflow) {
            try huge.adding(Money(minorUnits: 1, currency: .usd))
        }
    }

    // MARK: - Ordering

    @Test("Ordering is total and never traps across currencies")
    func orderingIsTotal() {
        let usd = Money(minorUnits: 100, currency: .usd)
        let jpy = Money(minorUnits: 1, currency: .jpy)

        // Meaningless as a value comparison, but it must be defined and stable rather
        // than crash: deterministic ordering is relied on throughout the split math.
        #expect((usd < jpy) != (jpy < usd))

        let sorted = [
            Money(minorUnits: 300, currency: .usd),
            Money(minorUnits: 100, currency: .usd),
            Money(minorUnits: 200, currency: .usd),
        ].sorted()
        #expect(sorted.map(\.minorUnits) == [100, 200, 300])
    }

    // MARK: - MoneyBag

    @Test("MoneyBag keeps currencies separate")
    func bagKeepsCurrenciesSeparate() {
        var bag = MoneyBag()
        bag.add(Money(minorUnits: 1_000, currency: .usd))
        bag.add(Money(minorUnits: 500, currency: .usd))
        bag.add(Money(minorUnits: 3_000, currency: .jpy))

        #expect(bag.amount(in: .usd)?.minorUnits == 1_500)
        #expect(bag.amount(in: .jpy)?.minorUnits == 3_000)
        #expect(bag.amount(in: .eur) == nil)
    }

    @Test("MoneyBag enumerates currencies in sorted order, never dictionary order")
    func bagOrderingIsDeterministic() {
        var bag = MoneyBag()
        for code in [CurrencyCode.jpy, .usd, .eur, .gbp, .inr] {
            bag.add(Money(minorUnits: 100, currency: CurrencyRegistry.currency(for: code)))
        }
        #expect(bag.currencies == [.eur, .gbp, .inr, .jpy, .usd])

        // Insertion order must not affect enumeration order.
        var reversed = MoneyBag()
        for code in [CurrencyCode.inr, .gbp, .eur, .usd, .jpy] {
            reversed.add(Money(minorUnits: 100, currency: CurrencyRegistry.currency(for: code)))
        }
        #expect(reversed.currencies == bag.currencies)
    }

    @Test("MoneyBag hides zeroed-out currencies from amounts")
    func bagDropsZeroes() {
        var bag = MoneyBag()
        bag.add(Money(minorUnits: 100, currency: .usd))
        bag.subtract(Money(minorUnits: 100, currency: .usd))
        bag.add(Money(minorUnits: 50, currency: .jpy))

        #expect(bag.amounts.count == 1)
        #expect(bag.amounts.first?.currency == Currency.jpy)
        #expect(bag.allAmounts.count == 2)
    }
}
