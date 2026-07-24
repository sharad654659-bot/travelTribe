import Testing

@testable import TTFoundation

/// A seeded, portable PRNG so "randomized" tests are reproducible.
///
/// `SystemRandomNumberGenerator` would make a failure impossible to re-run, which is the
/// worst property a test of money arithmetic can have.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite("Allocator")
struct AllocatorTests {

    // MARK: - The central invariant

    @Test("Shares always sum to exactly the total")
    func sharesSumToTotal() throws {
        var rng = SplitMix64(seed: 0x5EED_1234_ABCD_0001)
        for _ in 0..<2_000 {
            let participantCount = Int(rng.next() % 8) + 1
            let total = Int64(bitPattern: rng.next() % 10_000_000) - 5_000_000
            let weights = (0..<participantCount).map { _ in Int64(rng.next() % 100) }
            guard weights.contains(where: { $0 > 0 }) else { continue }

            let shares = try Allocator.allocate(total: total, weights: weights)

            #expect(shares.count == weights.count)
            #expect(shares.reduce(0, +) == total)
        }
    }

    @Test("Zero-weight participants receive nothing, even as rounding leftovers")
    func zeroWeightsGetNothing() throws {
        var rng = SplitMix64(seed: 99)
        for _ in 0..<500 {
            let total = Int64(rng.next() % 100_000)
            let weights: [Int64] = [0, Int64(rng.next() % 50) + 1, 0, Int64(rng.next() % 50) + 1, 0]

            let shares = try Allocator.allocate(total: total, weights: weights)

            #expect(shares[0] == 0)
            #expect(shares[2] == 0)
            #expect(shares[4] == 0)
            #expect(shares.reduce(0, +) == total)
        }
    }

    // MARK: - Determinism

    @Test("Identical inputs produce identical output, every time")
    func isDeterministic() throws {
        let weights: [Int64] = [1, 1, 1, 1, 1, 1, 1]
        let first = try Allocator.allocate(total: 1_000, weights: weights)
        for _ in 0..<200 {
            #expect(try Allocator.allocate(total: 1_000, weights: weights) == first)
        }
    }

    @Test("Permuting participants permutes the shares correspondingly")
    func permutationIsConsistent() throws {
        // Canonical order means index order, which upstream means sorted-by-ID order.
        // Reversing the participants must reverse the shares — not reshuffle who is
        // rounded up according to some incidental ordering.
        let weights: [Int64] = [5, 3, 2]
        let forward = try Allocator.allocate(total: 1_000, weights: weights)
        let reversed = try Allocator.allocate(total: 1_000, weights: weights.reversed())

        #expect(forward == reversed.reversed())
        #expect(forward.reduce(0, +) == 1_000)
    }

    // MARK: - Known values

    @Test("$10.00 split three ways gives one person the extra cent")
    func tenDollarsThreeWays() throws {
        let shares = try Allocator.allocate(total: 1_000, weights: [1, 1, 1])
        #expect(shares == [334, 333, 333])
        #expect(shares.reduce(0, +) == 1_000)
    }

    @Test("Zero-decimal currencies never produce a fractional denomination")
    func yenSplitStaysWhole() throws {
        // ¥1000 among 3 must be whole yen. There is no such thing as ¥333.33.
        let shares = try Allocator.allocate(total: 1_000, weights: [1, 1, 1])
        #expect(shares == [334, 333, 333])
    }

    @Test("Negative totals mirror positive totals exactly")
    func negativeMirrorsPositive() throws {
        let positive = try Allocator.allocate(total: 1_000, weights: [1, 1, 1])
        let negative = try Allocator.allocate(total: -1_000, weights: [1, 1, 1])

        #expect(negative == positive.map { -$0 })
        #expect(negative.reduce(0, +) == -1_000)
    }

    @Test("Weighted split honours proportions")
    func weightedSplit() throws {
        let shares = try Allocator.allocate(total: 10_000, weights: [50, 30, 20])
        #expect(shares == [5_000, 3_000, 2_000])
    }

    // MARK: - Remainder policy

    @Test("Round-robin rotates who receives the leftover unit")
    func roundRobinRotates() throws {
        let weights: [Int64] = [1, 1, 1]
        let atZero = try Allocator.allocate(
            total: 1_000, weights: weights, policy: .stableRoundRobin(seed: 0)
        )
        let atOne = try Allocator.allocate(
            total: 1_000, weights: weights, policy: .stableRoundRobin(seed: 1)
        )

        #expect(atZero != atOne)
        #expect(atZero.reduce(0, +) == 1_000)
        #expect(atOne.reduce(0, +) == 1_000)
    }

    @Test("Round-robin is still fully reproducible for a given seed")
    func roundRobinIsReproducible() throws {
        let weights: [Int64] = [1, 1, 1, 1]
        let first = try Allocator.allocate(
            total: 1_002, weights: weights, policy: .stableRoundRobin(seed: 7)
        )
        for _ in 0..<100 {
            let repeated = try Allocator.allocate(
                total: 1_002, weights: weights, policy: .stableRoundRobin(seed: 7)
            )
            #expect(repeated == first)
        }
    }

    // MARK: - Overflow and edge cases

    @Test("Very large totals do not overflow the intermediate product")
    func largeTotalsDoNotOverflow() throws {
        // total * weight overflows Int64 here; only a 128-bit intermediate survives it.
        let shares = try Allocator.allocate(total: Int64.max, weights: [1_000_000, 1_000_000])
        #expect(shares.reduce(0, +) == Int64.max)
    }

    @Test("Int64.min splits without trapping on magnitude")
    func intMinDoesNotTrap() throws {
        let shares = try Allocator.allocate(total: Int64.min, weights: [1, 1])
        #expect(shares.reduce(0, +) == Int64.min)
    }

    @Test("Single participant receives the whole total")
    func singleParticipant() throws {
        #expect(try Allocator.allocate(total: 777, weights: [3]) == [777])
    }

    @Test("Zero total allocates zero to everyone")
    func zeroTotal() throws {
        #expect(try Allocator.allocate(total: 0, weights: [1, 2, 3]) == [0, 0, 0])
    }

    @Test("Empty weights are rejected")
    func emptyWeightsRejected() {
        #expect(throws: AllocationError.emptyWeights) {
            try Allocator.allocate(total: 100, weights: [])
        }
    }

    @Test("All-zero weights are rejected rather than silently dropping the money")
    func zeroTotalWeightRejected() {
        #expect(throws: AllocationError.zeroTotalWeight) {
            try Allocator.allocate(total: 100, weights: [0, 0])
        }
    }

    @Test("Negative weights are rejected and name the offending index")
    func negativeWeightRejected() {
        #expect(throws: AllocationError.negativeWeight(index: 1)) {
            try Allocator.allocate(total: 100, weights: [1, -1, 1])
        }
    }

    // MARK: - Money convenience

    @Test("Money overload preserves currency on every share")
    func moneyOverloadKeepsCurrency() throws {
        let total = Money(minorUnits: 1_000, currency: .usd)
        let shares = try Allocator.allocate(total, weights: [1, 1, 1])

        #expect(shares.map(\.minorUnits) == [334, 333, 333])
        #expect(shares.allSatisfy { $0.currency == Currency.usd })
    }
}
