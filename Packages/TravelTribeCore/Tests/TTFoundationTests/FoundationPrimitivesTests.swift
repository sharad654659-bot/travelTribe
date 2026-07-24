import Foundation
import Testing

@testable import TTFoundation

@Suite("IntegerMath")
struct IntegerMathTests {

    @Test("Half-even sends ties to the even quotient")
    func halfEvenTies() throws {
        // 5/2 = 2.5 → 2 (already even); 7/2 = 3.5 → 4 (3 is odd)
        #expect(try IntegerMath.multiplyThenDivide(5, 1, dividingBy: 2, rounding: .halfEven) == 2)
        #expect(try IntegerMath.multiplyThenDivide(7, 1, dividingBy: 2, rounding: .halfEven) == 4)
    }

    @Test("Half-even avoids the upward bias that plain rounding accumulates")
    func halfEvenIsUnbiased() throws {
        // Rounding .5 always away from zero drifts upward; over hundreds of currency
        // conversions on a long trip that drift becomes real money.
        var halfEvenTotal: Int64 = 0
        var awayTotal: Int64 = 0
        for odd in stride(from: Int64(1), through: 99, by: 2) {
            halfEvenTotal += try IntegerMath.multiplyThenDivide(
                odd, 1, dividingBy: 2, rounding: .halfEven
            )
            awayTotal += try IntegerMath.multiplyThenDivide(
                odd, 1, dividingBy: 2, rounding: .halfAwayFromZero
            )
        }
        #expect(halfEvenTotal < awayTotal)
    }

    @Test("Rounding rules behave as documented")
    func roundingRules() throws {
        #expect(try IntegerMath.multiplyThenDivide(5, 1, dividingBy: 2, rounding: .halfAwayFromZero) == 3)
        #expect(try IntegerMath.multiplyThenDivide(5, 1, dividingBy: 2, rounding: .towardZero) == 2)
        #expect(try IntegerMath.multiplyThenDivide(9, 1, dividingBy: 10, rounding: .towardZero) == 0)
        #expect(try IntegerMath.multiplyThenDivide(9, 1, dividingBy: 10, rounding: .halfEven) == 1)
    }

    @Test("Negative results are the exact mirror of positive ones")
    func negativesMirror() throws {
        // Swift's `/` truncates toward zero rather than flooring, so signed division
        // would round refunds in the opposite direction from charges and the two would
        // never reconcile.
        for rule in [RoundingRule.halfEven, .halfAwayFromZero, .towardZero] {
            for value in Int64(1)...50 {
                let positive = try IntegerMath.multiplyThenDivide(value, 7, dividingBy: 3, rounding: rule)
                let negative = try IntegerMath.multiplyThenDivide(-value, 7, dividingBy: 3, rounding: rule)
                #expect(negative == -positive)
            }
        }
    }

    @Test("128-bit intermediate prevents overflow that Int64 multiplication cannot survive")
    func noIntermediateOverflow() throws {
        // Int64.max * 2 overflows; (Int64.max * 2) / 2 is nonetheless representable.
        let result = try IntegerMath.multiplyThenDivide(
            .max, 2, dividingBy: 2, rounding: .halfEven
        )
        #expect(result == .max)
    }

    @Test("Genuine overflow is reported, never wrapped")
    func overflowReported() {
        #expect(throws: ArithmeticError.overflow) {
            try IntegerMath.multiplyThenDivide(.max, 4, dividingBy: 2, rounding: .halfEven)
        }
    }

    @Test("Division by zero is rejected")
    func divisionByZero() {
        #expect(throws: ArithmeticError.divisionByZero) {
            try IntegerMath.multiplyThenDivide(1, 1, dividingBy: 0, rounding: .halfEven)
        }
    }

    @Test("Powers of ten are exact up to the Int64 limit")
    func powersOfTen() throws {
        #expect(try IntegerMath.powerOfTen(0) == 1)
        #expect(try IntegerMath.powerOfTen(3) == 1_000)
        #expect(try IntegerMath.powerOfTen(18) == 1_000_000_000_000_000_000)
        #expect(throws: ArithmeticError.overflow) { try IntegerMath.powerOfTen(19) }
    }
}

@Suite("CalendarDate")
struct CalendarDateTests {

    @Test("Invalid dates cannot be constructed")
    func rejectsInvalidDates() {
        #expect(CalendarDate(year: 2027, month: 2, day: 30) == nil)
        #expect(CalendarDate(year: 2027, month: 13, day: 1) == nil)
        #expect(CalendarDate(year: 2027, month: 0, day: 1) == nil)
        #expect(CalendarDate(year: 2027, month: 4, day: 31) == nil)
        #expect(CalendarDate(year: 2027, month: 1, day: 0) == nil)
    }

    @Test("Leap years follow the full Gregorian rule, including the century cases")
    func leapYears() {
        #expect(CalendarDate.isLeapYear(2024))
        #expect(CalendarDate.isLeapYear(2000))
        #expect(!CalendarDate.isLeapYear(2023))
        #expect(!CalendarDate.isLeapYear(1900))

        #expect(CalendarDate(year: 2024, month: 2, day: 29) != nil)
        #expect(CalendarDate(year: 2000, month: 2, day: 29) != nil)
        #expect(CalendarDate(year: 1900, month: 2, day: 29) == nil)
        #expect(CalendarDate(year: 2023, month: 2, day: 29) == nil)
    }

    @Test("Epoch conversion round-trips across two centuries")
    func epochRoundTrip() {
        for offset in stride(from: -40_000, through: 40_000, by: 7) {
            let date = CalendarDate(daysSinceEpoch: offset)
            #expect(date.daysSinceEpoch == offset)
            #expect(CalendarDate(year: date.year, month: date.month, day: date.day) != nil)
        }
    }

    @Test("The Unix epoch is day zero")
    func epochIsDayZero() throws {
        let epoch = try #require(CalendarDate(year: 1970, month: 1, day: 1))
        #expect(epoch.daysSinceEpoch == 0)
    }

    @Test("Day arithmetic crosses month and year boundaries")
    func dayArithmetic() throws {
        let newYearEve = try #require(CalendarDate(year: 2027, month: 12, day: 31))
        #expect(newYearEve.adding(days: 1).description == "2028-01-01")

        let leapDayEve = try #require(CalendarDate(year: 2024, month: 2, day: 28))
        #expect(leapDayEve.adding(days: 1).description == "2024-02-29")

        let commonYearFeb = try #require(CalendarDate(year: 2023, month: 2, day: 28))
        #expect(commonYearFeb.adding(days: 1).description == "2023-03-01")
    }

    @Test("Distance between dates is signed")
    func daysBetween() throws {
        let start = try #require(CalendarDate(year: 2027, month: 6, day: 1))
        let end = try #require(CalendarDate(year: 2027, month: 6, day: 15))
        #expect(start.days(until: end) == 14)
        #expect(end.days(until: start) == -14)
    }

    @Test("One instant falls on different days either side of the date line")
    func dateLineCrossing() throws {
        // The bug this type exists to prevent: an itinerary item filed under the wrong
        // day because the device's time zone changed mid-trip.
        let instant = Date(timeIntervalSince1970: 1_812_938_400)  // 2027-06-14T02:00:00Z

        let sydney = try #require(
            CalendarDate(instant: instant, timeZoneIdentifier: "Australia/Sydney")
        )
        let losAngeles = try #require(
            CalendarDate(instant: instant, timeZoneIdentifier: "America/Los_Angeles")
        )

        #expect(sydney.description == "2027-06-14")
        #expect(losAngeles.description == "2027-06-13")
        #expect(sydney != losAngeles)
    }

    @Test("An unknown time zone identifier fails rather than defaulting")
    func unknownZoneFails() {
        #expect(CalendarDate(instant: Date(), timeZoneIdentifier: "Mars/Olympus") == nil)
    }

    @Test("Inclusive ranges count both endpoints")
    func rangeIsInclusive() throws {
        let start = try #require(CalendarDate(year: 2027, month: 6, day: 1))
        let end = try #require(CalendarDate(year: 2027, month: 6, day: 10))
        let range = try #require(CalendarDateRange(start: start, end: end))

        #expect(range.dayCount == 10)
        #expect(range.days.count == 10)
        #expect(range.contains(start))
        #expect(range.contains(end))
        #expect(!range.contains(end.adding(days: 1)))

        let sameDay = try #require(CalendarDateRange(start: start, end: start))
        #expect(sameDay.dayCount == 1)
    }

    @Test("An inverted range cannot be constructed")
    func invertedRangeRejected() throws {
        let start = try #require(CalendarDate(year: 2027, month: 6, day: 10))
        let end = try #require(CalendarDate(year: 2027, month: 6, day: 1))
        #expect(CalendarDateRange(start: start, end: end) == nil)
    }
}

enum TestTag: Sendable {}
enum OtherTestTag: Sendable {}

@Suite("TTID")
struct TTIDTests {

    @Test("Generated identifiers carry version 7 and the correct variant")
    func layoutIsUUIDv7() {
        var rng = SplitMix64(seed: 42)
        let id = TTID<TestTag>.generate(millisecondsSinceEpoch: 1_700_000_000_000, using: &rng)

        #expect(id.version == 7)
        #expect((id.low >> 62) == 0b10)
        #expect(id.timestampMilliseconds == 1_700_000_000_000)
    }

    @Test("Identifiers sort by creation time")
    func sortsByTime() {
        var rng = SplitMix64(seed: 1)
        let earlier = TTID<TestTag>.generate(millisecondsSinceEpoch: 1_000, using: &rng)
        let later = TTID<TestTag>.generate(millisecondsSinceEpoch: 2_000, using: &rng)

        #expect(earlier < later)
        #expect(!(later < earlier))
    }

    @Test("Distinct identifiers are produced from the same millisecond")
    func uniqueWithinAMillisecond() {
        var rng = SplitMix64(seed: 7)
        var seen = Set<TTID<TestTag>>()
        for _ in 0..<5_000 {
            seen.insert(TTID<TestTag>.generate(millisecondsSinceEpoch: 1_700_000_000_000, using: &rng))
        }
        #expect(seen.count == 5_000)
    }

    @Test("String form round-trips")
    func stringRoundTrip() throws {
        var rng = SplitMix64(seed: 3)
        let id = TTID<TestTag>.generate(millisecondsSinceEpoch: 1_700_000_000_000, using: &rng)

        #expect(id.uuidString.count == 36)
        #expect(id.uuidString.filter { $0 == "-" }.count == 4)

        let parsed = try #require(TTID<TestTag>(uuidString: id.uuidString))
        #expect(parsed == id)
    }

    @Test("Malformed identifier strings are rejected")
    func rejectsMalformedStrings() {
        #expect(TTID<TestTag>(uuidString: "not-a-uuid") == nil)
        #expect(TTID<TestTag>(uuidString: "") == nil)
        #expect(TTID<TestTag>(uuidString: String(repeating: "z", count: 32)) == nil)
    }

    @Test("Codable round-trips through the readable string form")
    func codableRoundTrip() throws {
        var rng = SplitMix64(seed: 11)
        let id = TTID<TestTag>.generate(millisecondsSinceEpoch: 1_700_000_000_000, using: &rng)

        let encoded = try JSONEncoder().encode(id)
        #expect(String(data: encoded, encoding: .utf8) == "\"\(id.uuidString)\"")

        let decoded = try JSONDecoder().decode(TTID<TestTag>.self, from: encoded)
        #expect(decoded == id)
    }

    @Test("Identifiers generated from the system clock are well-formed")
    func systemGenerationWorks() {
        let id = TTID<TestTag>.generate()
        #expect(id.version == 7)
        #expect(id.timestampMilliseconds > 1_600_000_000_000)
    }
}

@Suite("ExchangeRate")
struct ExchangeRateTests {

    private let asOf = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("Conversion folds in a change of minor-unit scale")
    func convertsAcrossScales() throws {
        // $10.00 at 150 JPY/USD is ¥1500 — and USD has two decimals while JPY has none.
        let rate = try #require(
            ExchangeRate(from: .usd, to: .jpy, numerator: 150, denominator: 1,
                         asOf: asOf, source: .provider("test"))
        )
        let converted = try rate.convert(Money(minorUnits: 1_000, currency: .usd), to: .jpy)

        #expect(converted.minorUnits == 1_500)
        #expect(converted.currency == Currency.jpy)
        #expect(converted.decimalString == "1500")
    }

    @Test("Conversion back the other way restores the original")
    func convertsBack() throws {
        let rate = try #require(
            ExchangeRate(from: .jpy, to: .usd, numerator: 1, denominator: 150,
                         asOf: asOf, source: .provider("test"))
        )
        let converted = try rate.convert(Money(minorUnits: 1_500, currency: .jpy), to: .usd)
        #expect(converted.minorUnits == 1_000)
    }

    @Test("Rational rates avoid the drift a Double rate would accumulate")
    func rationalRateIsExact() throws {
        // 1/3 has no exact binary representation. As a rational it is exact.
        let rate = try #require(
            ExchangeRate(from: .usd, to: .eur, numerator: 1, denominator: 3,
                         asOf: asOf, source: .manualEntry)
        )
        let converted = try rate.convert(Money(minorUnits: 300, currency: .usd), to: .eur)
        #expect(converted.minorUnits == 100)
    }

    @Test("Identity rate leaves the amount untouched")
    func identityRate() throws {
        let rate = ExchangeRate.identity(for: .usd, asOf: asOf)
        #expect(rate.isIdentity)

        let amount = Money(minorUnits: 12_345, currency: .usd)
        #expect(try rate.convert(amount, to: .usd) == amount)
    }

    @Test("Inverting swaps the currencies and the ratio")
    func inversion() throws {
        let rate = try #require(
            ExchangeRate(from: .usd, to: .jpy, numerator: 150, denominator: 1,
                         asOf: asOf, source: .provider("test"))
        )
        let inverted = try #require(rate.inverted)

        #expect(inverted.from == .jpy)
        #expect(inverted.to == .usd)
        #expect(inverted.numerator == 1)
        #expect(inverted.denominator == 150)
    }

    @Test("Applying a rate to the wrong currency throws")
    func rejectsWrongCurrency() throws {
        let rate = try #require(
            ExchangeRate(from: .usd, to: .jpy, numerator: 150, denominator: 1,
                         asOf: asOf, source: .provider("test"))
        )
        #expect(throws: MoneyError.currencyMismatch(.eur, .usd)) {
            try rate.convert(Money(minorUnits: 100, currency: .eur), to: .jpy)
        }
        #expect(throws: MoneyError.currencyMismatch(.eur, .jpy)) {
            try rate.convert(Money(minorUnits: 100, currency: .usd), to: .eur)
        }
    }

    @Test("Non-positive ratios cannot be constructed")
    func rejectsNonPositiveRatios() {
        #expect(ExchangeRate(from: .usd, to: .eur, numerator: 0, denominator: 1,
                             asOf: asOf, source: .manualEntry) == nil)
        #expect(ExchangeRate(from: .usd, to: .eur, numerator: 1, denominator: 0,
                             asOf: asOf, source: .manualEntry) == nil)
        #expect(ExchangeRate(from: .usd, to: .eur, numerator: -1, denominator: 1,
                             asOf: asOf, source: .manualEntry) == nil)
    }
}

@Suite("LexoRank")
struct LexoRankTests {

    @Test("Initial ranks are strictly increasing")
    func initialRanksAreOrdered() {
        for count in [1, 2, 3, 5, 20, 61, 100] {
            let ranks = LexoRank.initialRanks(count: count)
            #expect(ranks.count == count)
            #expect(zip(ranks, ranks.dropFirst()).allSatisfy { $0 < $1 })
        }
    }

    @Test("A rank generated between two others sorts strictly between them")
    func betweenIsStrictlyBetween() {
        let ranks = LexoRank.initialRanks(count: 2)
        let middle = LexoRank.between(ranks[0], ranks[1])

        #expect(ranks[0] < middle)
        #expect(middle < ranks[1])
    }

    @Test("Repeated insertion between the same pair never breaks ordering")
    func repeatedInsertionStaysOrdered() {
        // The precision-exhaustion path: dragging into the same gap over and over.
        let ranks = LexoRank.initialRanks(count: 2)
        var lower = ranks[0]
        let upper = ranks[1]

        for _ in 0..<200 {
            let middle = LexoRank.between(lower, upper)
            #expect(lower < middle)
            #expect(middle < upper)
            lower = middle
        }
    }

    @Test("Keys eventually flag themselves for rebalancing rather than growing forever")
    func flagsRebalance() {
        let ranks = LexoRank.initialRanks(count: 2)
        var lower = ranks[0]
        let upper = ranks[1]
        var flagged = false

        for _ in 0..<200 {
            lower = LexoRank.between(lower, upper)
            if lower.needsRebalancing { flagged = true; break }
        }
        #expect(flagged)
    }

    @Test("Inserting before the first item always has room")
    func insertBeforeFirst() {
        var first = LexoRank.initialRanks(count: 1)[0]
        for _ in 0..<100 {
            let earlier = LexoRank.between(nil, first)
            #expect(earlier < first)
            first = earlier
        }
    }

    @Test("Inserting after the last item always has room")
    func insertAfterLast() {
        var last = LexoRank.initialRanks(count: 1)[0]
        for _ in 0..<100 {
            let later = LexoRank.between(last, nil)
            #expect(last < later)
            last = later
        }
    }

    @Test("Generated ranks never end in the lowest digit")
    func neverEndsInZero() {
        // This invariant is what guarantees there is always space below any rank, so
        // inserting at the top of a list can never run out of room.
        var ranks = LexoRank.initialRanks(count: 10)
        for index in 0..<9 {
            ranks.append(LexoRank.between(ranks[index], ranks[index + 1]))
        }
        ranks.append(LexoRank.between(nil, ranks[0]))
        ranks.append(LexoRank.between(ranks[9], nil))

        #expect(ranks.allSatisfy { $0.value.last != "0" })
    }

    @Test("Unbounded on both sides still yields a valid rank")
    func unboundedBothSides() {
        let rank = LexoRank.between(nil, nil)
        #expect(!rank.value.isEmpty)
        #expect(LexoRank(value: rank.value) != nil)
    }

    @Test("Reversed bounds degrade safely instead of hanging")
    func reversedBoundsAreSafe() {
        let ranks = LexoRank.initialRanks(count: 2)
        // Deliberately inverted — must terminate and stay above the lower bound.
        let result = LexoRank.between(ranks[1], ranks[0])
        #expect(ranks[1] < result)
    }

    @Test("Ranks outside the alphabet are rejected")
    func rejectsInvalidCharacters() {
        #expect(LexoRank(value: "abc!") == nil)
        #expect(LexoRank(value: "") == nil)
        #expect(LexoRank(value: "aZ9") != nil)
    }
}
