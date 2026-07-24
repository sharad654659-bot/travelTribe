public enum AllocationError: Error, Sendable, Hashable {
    case emptyWeights
    case negativeWeight(index: Int)
    /// Every weight was zero, so there is no basis on which to divide anything.
    case zeroTotalWeight
    case overflow
}

/// Decides who receives the leftover minor units when a total does not divide evenly.
public enum RemainderPolicy: Sendable, Hashable {
    /// Leftover units go to the earliest participants in canonical (sorted) order.
    /// Fully reproducible, but always favours the same people.
    case canonicalOrder
    /// Rotates the starting position by `seed`. Still completely deterministic — the
    /// same seed always produces the same result — but seeding from the expense ID
    /// spreads the extra cent fairly across many expenses instead of always landing
    /// on whoever sorts first.
    case stableRoundRobin(seed: UInt64)
}

/// The one place in the entire codebase where rounding is decided.
///
/// Every split method reduces to `allocate`, so there is exactly one rounding rule to
/// reason about and exactly one place a rounding bug can live.
public enum Allocator {

    /// Divides `total` in proportion to `weights`, exactly.
    ///
    /// Guarantees, all covered by tests:
    /// - `result.count == weights.count`
    /// - `result.reduce(0, +) == total`, exactly, with no residue
    /// - the same inputs always produce the same output, on any device, in any process
    ///
    /// Implements the Largest Remainder Method (Hamilton apportionment): give everyone
    /// their floor share, then hand the leftover units to whoever was rounded down
    /// hardest.
    ///
    /// - Important: `weights` must be built from participants in a canonical order —
    ///   sorted by ID — never from `Dictionary` iteration. Swift seeds its hasher per
    ///   process, so dictionary order differs between two runs of the same app. If that
    ///   order reaches this function, two phones computing the same $10.00 ÷ 3 split put
    ///   the extra cent on different people, and their balances disagree by a cent
    ///   forever with no way to settle.
    public static func allocate(
        total: Int64,
        weights: [Int64],
        policy: RemainderPolicy = .canonicalOrder
    ) throws(AllocationError) -> [Int64] {
        guard !weights.isEmpty else { throw .emptyWeights }

        var totalWeight: UInt64 = 0
        for (index, weight) in weights.enumerated() {
            guard weight >= 0 else { throw .negativeWeight(index: index) }
            let (sum, overflowed) = totalWeight.addingReportingOverflow(UInt64(weight))
            guard !overflowed else { throw .overflow }
            totalWeight = sum
        }
        guard totalWeight > 0 else { throw .zeroTotalWeight }

        // Work on the magnitude and re-apply the sign at the end, so a refund of -$10
        // splits as the exact mirror of a charge of +$10. Swift's `/` truncates toward
        // zero rather than flooring, so signed division here would round negatives in
        // the opposite direction and the two would not reconcile.
        let isNegative = total < 0
        let magnitude = total.magnitude

        var baseShares = [UInt64](repeating: 0, count: weights.count)
        var remainders = [UInt64](repeating: 0, count: weights.count)
        var distributedTotal: UInt64 = 0

        for index in weights.indices {
            let weight = UInt64(weights[index])
            guard weight > 0 else { continue }

            // 128-bit intermediate: `magnitude * weight` would overflow Int64 for large
            // totals, and no realistic guard on the inputs alone can prevent that.
            let product = magnitude.multipliedFullWidth(by: weight)
            guard product.high < totalWeight else { throw .overflow }
            let (share, remainder) = totalWeight.dividingFullWidth(product)

            baseShares[index] = share
            remainders[index] = remainder
            distributedTotal += share
        }

        // Provably in 0..<(number of non-zero weights): only weighted entries have a
        // fractional part, and each contributes strictly less than one whole unit.
        let leftover = magnitude - distributedTotal

        if leftover > 0 {
            let recipients = leftoverRecipients(
                remainders: remainders,
                weights: weights,
                count: Int(leftover),
                policy: policy
            )
            for index in recipients {
                baseShares[index] += 1
            }
        }

        return try baseShares.map { share throws(AllocationError) in
            if isNegative {
                let minMagnitude = UInt64(Int64.max) + 1
                if share == minMagnitude { return Int64.min }
                guard share < minMagnitude else { throw AllocationError.overflow }
                return -Int64(share)
            }
            guard share <= UInt64(Int64.max) else { throw AllocationError.overflow }
            return Int64(share)
        }
    }

    /// Picks which indices receive one extra minor unit.
    ///
    /// Zero-weight participants are excluded outright: someone excluded from an expense
    /// must never be charged a stray cent by a rounding artefact.
    private static func leftoverRecipients(
        remainders: [UInt64],
        weights: [Int64],
        count: Int,
        policy: RemainderPolicy
    ) -> [Int] {
        let participantCount = weights.count

        let tieBreak: (Int) -> Int
        switch policy {
        case .canonicalOrder:
            tieBreak = { $0 }
        case .stableRoundRobin(let seed):
            let offset = Int(seed % UInt64(participantCount))
            // Rotate the priority order without ever consulting unordered state.
            tieBreak = { (($0 - offset) % participantCount + participantCount) % participantCount }
        }

        let candidates = weights.indices.filter { weights[$0] > 0 }
        let ranked = candidates.sorted { lhs, rhs in
            if remainders[lhs] != remainders[rhs] {
                return remainders[lhs] > remainders[rhs]
            }
            return tieBreak(lhs) < tieBreak(rhs)
        }
        return Array(ranked.prefix(count))
    }

    /// Convenience for the common case of dividing a `Money` amount by weights.
    public static func allocate(
        _ amount: Money,
        weights: [Int64],
        policy: RemainderPolicy = .canonicalOrder
    ) throws(AllocationError) -> [Money] {
        let shares = try allocate(total: amount.minorUnits, weights: weights, policy: policy)
        return shares.map { Money(minorUnits: $0, currency: amount.currency) }
    }
}
