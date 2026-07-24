/// A fractional index: an ordering key that always has room for a new item between any
/// two existing ones.
///
/// Drag-and-drop itinerary reordering needs to move one item without renumbering the
/// rest. Integer positions force a rewrite of every following row, and when two people
/// reorder the same day offline, those rewrites collide and the merge is arbitrary.
/// With fractional indices only the moved item changes, so concurrent drags on different
/// items merge cleanly with no coordination.
///
/// Ranks are base-62 strings over `0-9A-Za-z`, an alphabet whose ASCII order matches its
/// digit order — so plain string comparison *is* rank comparison, and SQLite can sort on
/// the column directly.
public struct LexoRank: Hashable, Sendable, Codable, Comparable, CustomStringConvertible {
    public let value: String

    /// Beyond this length, repeated insertions between the same two neighbours have
    /// eaten too much precision and the list should be rebalanced.
    public static let rebalanceThreshold = 32

    static let alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")
    static let base = 62
    /// Guards against a pathological input pair sending `between` into an endless
    /// descent. Far beyond any depth real usage reaches.
    static let maximumDepth = 64

    init(digits: [Int]) {
        value = String(digits.map { LexoRank.alphabet[$0] })
    }

    /// Fails for any string containing a character outside the base-62 alphabet.
    public init?(value: String) {
        guard !value.isEmpty else { return nil }
        guard value.allSatisfy({ LexoRank.alphabet.contains($0) }) else { return nil }
        self.value = value
    }

    public var description: String { value }

    public static func < (lhs: LexoRank, rhs: LexoRank) -> Bool {
        lhs.value < rhs.value
    }

    /// True once this key has grown long enough to warrant rebalancing the list.
    public var needsRebalancing: Bool { value.count > Self.rebalanceThreshold }

    private var digits: [Int] {
        value.compactMap { LexoRank.alphabet.firstIndex(of: $0) }
    }
}

extension LexoRank {
    /// Produces a rank strictly between `lower` and `upper`.
    ///
    /// Pass `nil` for either bound to mean "no bound" — `between(nil, first)` yields a
    /// rank that sorts before everything, and `between(last, nil)` one that sorts after.
    ///
    /// Every generated rank ends in a non-zero digit. That invariant is what guarantees
    /// there is always space below any existing rank, so inserting at the top of a list
    /// can never run out of room.
    public static func between(_ lower: LexoRank?, _ upper: LexoRank?) -> LexoRank {
        // Defensive: nonsensical bounds are treated as unbounded above rather than
        // trusted, so bad stored data degrades into a valid rank instead of a hang.
        var effectiveUpper = upper
        if let lower, let upper, lower >= upper {
            effectiveUpper = nil
        }

        let lowerDigits = lower?.digits ?? []
        let upperDigits = effectiveUpper?.digits ?? []
        let isUnbounded = effectiveUpper == nil

        var result: [Int] = []
        var index = 0
        var divergedFromUpper = isUnbounded

        while index < maximumDepth {
            let low = index < lowerDigits.count ? lowerDigits[index] : 0
            let high: Int
            if divergedFromUpper {
                high = base
            } else if index < upperDigits.count {
                high = upperDigits[index]
            } else {
                // Ran past the upper bound while still matching it exactly: anything
                // appended here would sort after it. Only reachable from malformed input.
                break
            }

            if low + 1 < high {
                // Room at this position. The midpoint is strictly greater than `low`,
                // so the final digit is never zero.
                result.append((low + high) / 2)
                return LexoRank(digits: result)
            }

            result.append(low)
            if !divergedFromUpper && low < high {
                divergedFromUpper = true
            }
            index += 1
        }

        // Fallback: append a mid digit. Still ordered correctly relative to `lower`.
        result.append(base / 2)
        return LexoRank(digits: result)
    }

    /// Evenly spaced ranks for a freshly created list.
    ///
    /// Spreading them across the space up front leaves maximum room for later insertions
    /// anywhere, rather than forcing the first few drags to immediately grow long keys.
    public static func initialRanks(count: Int) -> [LexoRank] {
        guard count > 0 else { return [] }

        // Two digits give 3,844 slots — far more than any itinerary needs.
        let slots = base * base
        return (0..<count).map { position in
            let point = slots * (position + 1) / (count + 1)
            var high = point / base
            var lowDigit = point % base
            // Preserve the never-ends-in-zero invariant.
            if lowDigit == 0 {
                lowDigit = 1
            }
            if high >= base {
                high = base - 1
            }
            return LexoRank(digits: [high, lowDigit])
        }
    }

    /// Fresh, evenly spaced ranks for an existing ordering whose keys have grown too long.
    public static func rebalanced(count: Int) -> [LexoRank] {
        initialRanks(count: count)
    }
}
