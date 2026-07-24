import TTDomain
import TTFoundation

public enum SplitError: Error, Sendable, Hashable {
    case noParticipants
    /// Percentage shares did not total exactly 100%. Carries the shortfall/excess in
    /// basis points so the UI can say "you have allocated 99.99%".
    case percentagesDoNotSumTo100(offByBasisPoints: Int32)
    /// Custom amounts did not total the expense. Carries the remaining amount so the UI
    /// can say "$3.50 left to assign" rather than silently rounding it onto someone.
    case doesNotSumToTotal(remaining: Money)
    case negativeShare
    case emptyLineItem
    case currencyMismatch(CurrencyCode, CurrencyCode)
    case arithmeticOverflow
}

/// Turns a `SplitMethod` into the exact per-person amounts.
///
/// Every method ultimately routes through `Allocator`, so there is one — and only one —
/// place where a fraction of a minor unit is ever rounded. The output always sums to the
/// input exactly; that is the property the whole expense system rests on.
public enum SplitCalculator {

    /// Computes each participant's share of `total` under `method`.
    ///
    /// - Returns: shares sorted by traveller id, summing to exactly `total`.
    public static func shares(
        total: Money,
        method: SplitMethod,
        remainderSeed: UInt64 = 0
    ) throws(SplitError) -> [SplitShare] {
        switch method {
        case .equal(let participants):
            try equalShares(total: total, participants: participants, seed: remainderSeed)
        case .percentage(let shares):
            try percentageShares(total: total, shares: shares, seed: remainderSeed)
        case .custom(let shares):
            try customShares(total: total, shares: shares)
        case .itemized(let lines, let tax, let tip):
            try itemizedShares(total: total, lines: lines, taxMinor: tax, tipMinor: tip, seed: remainderSeed)
        }
    }

    // MARK: - Equal

    private static func equalShares(
        total: Money,
        participants: [TravelerID],
        seed: UInt64
    ) throws(SplitError) -> [SplitShare] {
        let ordered = canonical(participants)
        guard !ordered.isEmpty else { throw .noParticipants }

        let weights = [Int64](repeating: 1, count: ordered.count)
        let amounts = try allocate(total, weights: weights, seed: seed)

        return zip(ordered, amounts).map { traveler, amount in
            SplitShare(traveler: traveler, amount: amount, basis: .equal(weight: 1))
        }
    }

    // MARK: - Percentage

    private static func percentageShares(
        total: Money,
        shares: [PercentageShare],
        seed: UInt64
    ) throws(SplitError) -> [SplitShare] {
        guard !shares.isEmpty else { throw .noParticipants }
        for share in shares where share.basisPoints < 0 { throw .negativeShare }

        // Merge duplicate travellers, then sort — so the weight vector is canonical and
        // the same on every device.
        var byTraveler: [TravelerID: Int32] = [:]
        for share in shares {
            byTraveler[share.traveler, default: 0] += share.basisPoints
        }
        let ordered = byTraveler.keys.sorted()

        let sum = byTraveler.values.reduce(Int32(0), +)
        guard sum == 10_000 else {
            throw .percentagesDoNotSumTo100(offByBasisPoints: sum - 10_000)
        }

        let weights = ordered.map { Int64(byTraveler[$0]!) }
        let amounts = try allocate(total, weights: weights, seed: seed)

        return zip(ordered, amounts).map { traveler, amount in
            SplitShare(
                traveler: traveler,
                amount: amount,
                basis: .percentage(basisPoints: byTraveler[traveler]!)
            )
        }
    }

    // MARK: - Custom

    private static func customShares(
        total: Money,
        shares: [CustomShare]
    ) throws(SplitError) -> [SplitShare] {
        guard !shares.isEmpty else { throw .noParticipants }
        for share in shares where share.minorUnits < 0 { throw .negativeShare }

        var byTraveler: [TravelerID: Int64] = [:]
        for share in shares {
            byTraveler[share.traveler, default: 0] += share.minorUnits
        }
        let ordered = byTraveler.keys.sorted()

        let assigned = byTraveler.values.reduce(Int64(0), +)
        guard assigned == total.minorUnits else {
            let remaining = Money(
                minorUnits: total.minorUnits - assigned, currency: total.currency
            )
            throw .doesNotSumToTotal(remaining: remaining)
        }

        // Custom amounts are exact by definition — the allocator is not involved, because
        // the user has already decided every cent.
        return ordered.map { traveler in
            SplitShare(
                traveler: traveler,
                amount: Money(minorUnits: byTraveler[traveler]!, currency: total.currency),
                basis: .exact
            )
        }
    }

    // MARK: - Itemized

    private static func itemizedShares(
        total: Money,
        lines: [LineItem],
        taxMinor: Int64,
        tipMinor: Int64,
        seed: UInt64
    ) throws(SplitError) -> [SplitShare] {
        guard !lines.isEmpty else { throw .noParticipants }
        guard taxMinor >= 0, tipMinor >= 0 else { throw .negativeShare }

        let currency = total.currency

        // Cross-check: the caller's declared total must equal the sum of the lines plus
        // tax and tip. A mismatch means the bill was mis-entered, and silently trusting
        // one number over the other is how receipts stop reconciling.
        var lineSum: Int64 = 0
        for line in lines {
            guard !line.participants.isEmpty else { throw .emptyLineItem }
            guard line.minorUnits >= 0 else { throw .negativeShare }
            lineSum += line.minorUnits
        }
        let expectedTotal = lineSum + taxMinor + tipMinor
        guard expectedTotal == total.minorUnits else {
            throw .doesNotSumToTotal(
                remaining: Money(minorUnits: total.minorUnits - expectedTotal, currency: currency)
            )
        }

        // Step 1: each line is split equally among its own participants.
        var subtotals: [TravelerID: Int64] = [:]
        for line in lines {
            let people = canonical(line.participants)
            let weights = [Int64](repeating: 1, count: people.count)
            let portions = try allocate(
                Money(minorUnits: line.minorUnits, currency: currency), weights: weights, seed: seed
            )
            for (person, portion) in zip(people, portions) {
                subtotals[person, default: 0] += portion.minorUnits
            }
        }

        let ordered = subtotals.keys.sorted()
        let subtotalWeights = ordered.map { subtotals[$0]! }

        // Step 2: tax and tip are allocated in proportion to each person's pre-tax
        // subtotal — so the person who ordered the $80 steak carries more tax than the
        // person who had the $6 salad. Splitting them equally would be quietly unfair.
        let taxPortions = try allocateOrZero(
            taxMinor, weights: subtotalWeights, currency: currency, seed: seed
        )
        let tipPortions = try allocateOrZero(
            tipMinor, weights: subtotalWeights, currency: currency, seed: seed
        )

        var result: [SplitShare] = []
        for (index, traveler) in ordered.enumerated() {
            let subtotal = subtotals[traveler]!
            let tax = taxPortions[index]
            let tip = tipPortions[index]
            let combined = subtotal + tax + tip
            result.append(
                SplitShare(
                    traveler: traveler,
                    amount: Money(minorUnits: combined, currency: currency),
                    basis: .itemized(subtotalMinorUnits: subtotal, taxMinorUnits: tax, tipMinorUnits: tip)
                )
            )
        }
        return result
    }

    // MARK: - Helpers

    private static func canonical(_ travelers: [TravelerID]) -> [TravelerID] {
        Array(Set(travelers)).sorted()
    }

    private static func allocate(
        _ total: Money,
        weights: [Int64],
        seed: UInt64
    ) throws(SplitError) -> [Money] {
        do {
            return try Allocator.allocate(
                total, weights: weights, policy: .stableRoundRobin(seed: seed)
            )
        } catch {
            throw SplitError.arithmeticOverflow
        }
    }

    /// Allocates a possibly-zero amount (tax or tip) across weights, returning all zeros
    /// when there is nothing to distribute or nothing to distribute it over.
    private static func allocateOrZero(
        _ amount: Int64,
        weights: [Int64],
        currency: Currency,
        seed: UInt64
    ) throws(SplitError) -> [Int64] {
        guard amount != 0 else { return [Int64](repeating: 0, count: weights.count) }
        // If every subtotal is zero (e.g. a bill of pure tip), fall back to an equal
        // spread so the money still lands somewhere deterministic.
        let effectiveWeights = weights.allSatisfy { $0 == 0 }
            ? [Int64](repeating: 1, count: weights.count)
            : weights
        do {
            return try Allocator.allocate(
                total: amount, weights: effectiveWeights, policy: .stableRoundRobin(seed: seed)
            )
        } catch {
            throw SplitError.arithmeticOverflow
        }
    }
}
