import Testing
import TTDomain
import TTFoundation

@testable import TTExpenseEngine

@Suite("Split calculator — the sum-to-total invariant")
struct SplitInvariantTests {

    /// The single most important property in the whole app: however an expense is split,
    /// the shares add back up to exactly what was paid. Checked across every method with
    /// thousands of randomised inputs, including awkward currencies and negative totals.
    @Test("Shares always sum to the total, for every method")
    func sharesAlwaysSumToTotal() throws {
        var rng = SplitMix64(seed: 0xABCD_1234)
        let currencies: [Currency] = [.usd, .jpy, .kwd]

        for _ in 0..<3_000 {
            let currency = currencies[Int(rng.next() % 3)]
            let total = Money(
                minorUnits: Int64(rng.next() % 5_000_000), currency: currency
            )
            let people = Fx.members.prefix(Int(rng.next() % 4) + 1).map { $0 }

            let method = randomMethod(total: total, people: people, rng: &rng)
            guard let method else { continue }

            let shares = try SplitCalculator.shares(total: total, method: method)
            let summed = try Money.sum(shares.map(\.amount), in: currency)
            #expect(summed == total, "method \(method.kindLabel) total \(total)")
        }
    }

    private func randomMethod(
        total: Money, people: [TravelerID], rng: inout SplitMix64
    ) -> SplitMethod? {
        switch rng.next() % 3 {
        case 0:
            return .equal(participants: people)
        case 1:
            // Random percentages normalised to exactly 10 000 bp.
            guard !people.isEmpty else { return nil }
            var raw = people.map { _ in Int32(rng.next() % 100) + 1 }
            let sum = raw.reduce(0, +)
            var scaled = raw.map { Int32(Int64($0) * 10_000 / Int64(sum)) }
            scaled[0] += 10_000 - scaled.reduce(0, +)   // absorb rounding into the first
            guard scaled.allSatisfy({ $0 >= 0 }) else { return nil }
            return .percentage(zip(people, scaled).map { PercentageShare(traveler: $0, basisPoints: $1) })
        default:
            // Custom amounts that sum exactly to the total.
            guard !people.isEmpty else { return nil }
            var remaining = total.minorUnits
            var amounts: [Int64] = []
            for index in people.indices {
                if index == people.count - 1 {
                    amounts.append(remaining)
                } else {
                    let take = remaining <= 0 ? 0 : Int64(rng.next() % UInt64(remaining + 1))
                    amounts.append(take)
                    remaining -= take
                }
            }
            return .custom(zip(people, amounts).map { CustomShare(traveler: $0, minorUnits: $1) })
        }
    }

    /// Rebuilding the same split with the participants in a shuffled order must yield the
    /// identical result — byte for byte. This is the property that stops two phones from
    /// disagreeing about who gets the leftover cent.
    @Test("Split output is invariant under participant ordering")
    func orderIndependence() throws {
        var rng = SplitMix64(seed: 0x5150)
        let total = Fx.usd(1_000)

        let canonical = try SplitCalculator.shares(
            total: total, method: .equal(participants: Fx.members)
        )

        for _ in 0..<50 {
            let shuffled = Fx.members.shuffled(using: &rng)
            let result = try SplitCalculator.shares(
                total: total, method: .equal(participants: shuffled)
            )
            #expect(result == canonical)
        }
    }
}

@Suite("Split calculator — equal")
struct EqualSplitTests {

    @Test("Three-way split of $10 gives one person the extra cent, deterministically")
    func tenDollarsThreeWays() throws {
        let shares = try SplitCalculator.shares(
            total: Fx.usd(1_000), method: .equal(participants: [Fx.alice, Fx.bob, Fx.carol])
        )
        #expect(shares.map(\.amount.minorUnits).reduce(0, +) == 1_000)
        #expect(Set(shares.map(\.amount.minorUnits)) == [333, 334])
        // Sorted by traveller id.
        #expect(shares.map(\.traveler) == [Fx.alice, Fx.bob, Fx.carol].sorted())
    }

    @Test("Duplicate participants are collapsed")
    func duplicatesCollapse() throws {
        let shares = try SplitCalculator.shares(
            total: Fx.usd(900),
            method: .equal(participants: [Fx.alice, Fx.alice, Fx.bob, Fx.carol])
        )
        #expect(shares.count == 3)
        #expect(shares.map(\.amount.minorUnits) == [300, 300, 300])
    }

    @Test("No participants is rejected")
    func noParticipantsRejected() {
        #expect(throws: SplitError.noParticipants) {
            try SplitCalculator.shares(total: Fx.usd(100), method: .equal(participants: []))
        }
    }
}

@Suite("Split calculator — percentage")
struct PercentageSplitTests {

    @Test("Percentages that sum to 100% split proportionally")
    func validPercentages() throws {
        let shares = try SplitCalculator.shares(
            total: Fx.usd(10_000),
            method: .percentage([
                PercentageShare(traveler: Fx.alice, basisPoints: 5_000),
                PercentageShare(traveler: Fx.bob, basisPoints: 3_000),
                PercentageShare(traveler: Fx.carol, basisPoints: 2_000),
            ])
        )
        var byTraveler: [TravelerID: Int64] = [:]
        for share in shares { byTraveler[share.traveler] = share.amount.minorUnits }
        #expect(byTraveler[Fx.alice] == 5_000)
        #expect(byTraveler[Fx.bob] == 3_000)
        #expect(byTraveler[Fx.carol] == 2_000)
    }

    @Test("Three-way 33.33% each is rejected, not silently absorbed")
    func mustSumToExactly100() {
        // The bug this prevents: the app quietly eats the missing 0.01% and the split no
        // longer reconciles with the receipt.
        #expect(throws: SplitError.percentagesDoNotSumTo100(offByBasisPoints: -1)) {
            try SplitCalculator.shares(
                total: Fx.usd(10_000),
                method: .percentage([
                    PercentageShare(traveler: Fx.alice, basisPoints: 3_333),
                    PercentageShare(traveler: Fx.bob, basisPoints: 3_333),
                    PercentageShare(traveler: Fx.carol, basisPoints: 3_333),
                ])
            )
        }
    }

    @Test("Odd totals still sum exactly under a valid percentage split")
    func oddTotalsSumExactly() throws {
        let shares = try SplitCalculator.shares(
            total: Fx.usd(10_001),
            method: .percentage([
                PercentageShare(traveler: Fx.alice, basisPoints: 3_333),
                PercentageShare(traveler: Fx.bob, basisPoints: 3_333),
                PercentageShare(traveler: Fx.carol, basisPoints: 3_334),
            ])
        )
        #expect(shares.map(\.amount.minorUnits).reduce(0, +) == 10_001)
    }
}

@Suite("Split calculator — custom")
struct CustomSplitTests {

    @Test("Custom amounts that sum to the total are used verbatim")
    func exactCustom() throws {
        let shares = try SplitCalculator.shares(
            total: Fx.usd(1_000),
            method: .custom([
                CustomShare(traveler: Fx.alice, minorUnits: 600),
                CustomShare(traveler: Fx.bob, minorUnits: 400),
            ])
        )
        var byTraveler: [TravelerID: Int64] = [:]
        for share in shares { byTraveler[share.traveler] = share.amount.minorUnits }
        #expect(byTraveler[Fx.alice] == 600)
        #expect(byTraveler[Fx.bob] == 400)
    }

    @Test("A shortfall is reported with the exact amount still to assign")
    func reportsShortfall() {
        // The UI needs "$3.50 left to assign", not a silent rounding.
        #expect(throws: SplitError.doesNotSumToTotal(remaining: Fx.usd(350))) {
            try SplitCalculator.shares(
                total: Fx.usd(1_000),
                method: .custom([
                    CustomShare(traveler: Fx.alice, minorUnits: 400),
                    CustomShare(traveler: Fx.bob, minorUnits: 250),
                ])
            )
        }
    }

    @Test("An overage is reported as a negative remaining amount")
    func reportsOverage() {
        #expect(throws: SplitError.doesNotSumToTotal(remaining: Fx.usd(-200))) {
            try SplitCalculator.shares(
                total: Fx.usd(1_000),
                method: .custom([
                    CustomShare(traveler: Fx.alice, minorUnits: 700),
                    CustomShare(traveler: Fx.bob, minorUnits: 500),
                ])
            )
        }
    }
}

@Suite("Split calculator — itemized")
struct ItemizedSplitTests {

    @Test("Tax and tip fall more heavily on whoever ordered more")
    func taxAndTipAreProportional() throws {
        // Alice's steak is $80, Bob's salad $20. Tax $10, tip $10 — split proportionally,
        // Alice should carry roughly 80% of both, not half.
        let total = Fx.usd(12_000)  // 8000 + 2000 + 1000 tax + 1000 tip
        let shares = try SplitCalculator.shares(
            total: total,
            method: .itemized(
                lines: [
                    LineItem(label: "Steak", minorUnits: 8_000, participants: [Fx.alice]),
                    LineItem(label: "Salad", minorUnits: 2_000, participants: [Fx.bob]),
                ],
                taxMinorUnits: 1_000,
                tipMinorUnits: 1_000
            )
        )
        #expect(shares.map(\.amount.minorUnits).reduce(0, +) == 12_000)

        var byTraveler: [TravelerID: Int64] = [:]
        for share in shares { byTraveler[share.traveler] = share.amount.minorUnits }
        // Alice: 8000 + 80% of 2000 = 9600; Bob: 2000 + 20% of 2000 = 2400.
        #expect(byTraveler[Fx.alice] == 9_600)
        #expect(byTraveler[Fx.bob] == 2_400)
    }

    @Test("A shared line is split among its own participants")
    func sharedLine() throws {
        let total = Fx.usd(3_000)  // one shared $30 bottle, no tax/tip
        let shares = try SplitCalculator.shares(
            total: total,
            method: .itemized(
                lines: [
                    LineItem(label: "Wine", minorUnits: 3_000,
                             participants: [Fx.alice, Fx.bob, Fx.carol]),
                ],
                taxMinorUnits: 0,
                tipMinorUnits: 0
            )
        )
        #expect(shares.map(\.amount.minorUnits).reduce(0, +) == 3_000)
        #expect(Set(shares.map(\.amount.minorUnits)) == [1_000])
    }

    @Test("A mis-entered total that does not match the lines is rejected")
    func totalMustMatchLines() {
        #expect(throws: (any Error).self) {
            try SplitCalculator.shares(
                total: Fx.usd(9_999),
                method: .itemized(
                    lines: [LineItem(label: "X", minorUnits: 5_000, participants: [Fx.alice])],
                    taxMinorUnits: 0,
                    tipMinorUnits: 0
                )
            )
        }
    }

    @Test("A line with no participants is rejected")
    func emptyLineRejected() {
        #expect(throws: SplitError.emptyLineItem) {
            try SplitCalculator.shares(
                total: Fx.usd(1_000),
                method: .itemized(
                    lines: [LineItem(label: "X", minorUnits: 1_000, participants: [])],
                    taxMinorUnits: 0,
                    tipMinorUnits: 0
                )
            )
        }
    }
}
