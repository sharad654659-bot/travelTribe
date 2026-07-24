import Foundation
import TTDomain
import TTExpenseEngine
import TTFoundation

/// Seeded PRNG (each test target needs its own copy).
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

enum Fx {
    static let clock = FixedClock(iso8601: "2027-06-01T12:00:00Z")!

    static func traveler(_ seed: UInt64) -> TravelerID {
        var rng = SplitMix64(seed: seed)
        return TravelerID.generate(millisecondsSinceEpoch: 1_800_000_000_000, using: &rng)
    }

    // A stable roster. Deliberately generated so their ids do NOT sort in name order,
    // which is what makes the "sorted by id" behaviour observable in tests.
    static let alice = traveler(101)
    static let bob = traveler(202)
    static let carol = traveler(303)
    static let dave = traveler(404)
    static let members = [alice, bob, carol, dave]

    static func day() -> CalendarDate { CalendarDate(year: 2027, month: 6, day: 10)! }

    static func meta(lamport: UInt64 = 1, deleted: Bool = false) -> RecordMetadata {
        var m = RecordMetadata.created(by: alice, at: clock.now)
        m.lamport = lamport
        if deleted { m.deletedAt = clock.now }
        return m
    }

    static func expense(
        title: String = "Expense",
        amount: Money,
        paidBy: TravelerID,
        method: SplitMethod,
        shares: [SplitShare],
        category: ExpenseCategory = .other,
        deleted: Bool = false
    ) -> Expense {
        var rng = SplitMix64(seed: UInt64(title.hashValue & 0x7FFF_FFFF) &+ amount.minorUnits.magnitude)
        return Expense(
            id: ExpenseID.generate(millisecondsSinceEpoch: 1_800_000_000_000, using: &rng),
            tripID: {
                var r = SplitMix64(seed: 7); return TripID.generate(millisecondsSinceEpoch: 1, using: &r)
            }(),
            title: title,
            originalAmount: amount,
            paidBy: paidBy,
            method: method,
            shares: shares,
            incurredOn: day(),
            category: category,
            metadata: meta(deleted: deleted)
        )
    }

    /// Builds an expense with an equal split already computed and stored, the common case.
    static func equalExpense(
        _ amount: Money,
        paidBy: TravelerID,
        among participants: [TravelerID],
        category: ExpenseCategory = .other,
        title: String = "Expense"
    ) throws -> Expense {
        let method = SplitMethod.equal(participants: participants)
        let shares = try SplitCalculator.shares(total: amount, method: method)
        return expense(title: title, amount: amount, paidBy: paidBy, method: method,
                       shares: shares, category: category)
    }

    static func usd(_ minor: Int64) -> Money { Money(minorUnits: minor, currency: .usd) }
    static func eur(_ minor: Int64) -> Money { Money(minorUnits: minor, currency: .eur) }
    static func jpy(_ minor: Int64) -> Money { Money(minorUnits: minor, currency: .jpy) }
}
