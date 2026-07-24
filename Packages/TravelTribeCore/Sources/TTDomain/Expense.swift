import Foundation
import TTFoundation

public enum ExpenseCategory: String, Sendable, Codable, CaseIterable {
    case lodging, flights, groundTransport, fuel, tolls, meals, groceries
    case activities, shopping, entertainment, fees, other

    public var emoji: String {
        switch self {
        case .lodging: "🏨"
        case .flights: "✈️"
        case .groundTransport: "🚕"
        case .fuel: "⛽"
        case .tolls: "🛣️"
        case .meals: "🍽️"
        case .groceries: "🛒"
        case .activities: "🎟️"
        case .shopping: "🛍️"
        case .entertainment: "🎭"
        case .fees: "🧾"
        case .other: "💳"
        }
    }
}

/// One person's stake in a percentage split, in basis points.
///
/// Basis points as an integer, never a `Double` percentage: three people entering
/// "33.33%" each must be rejected as not summing to 100%, not quietly absorbed. If the
/// app swallows the missing 0.01%, the split no longer reconciles with the receipt and
/// nobody can work out why.
public struct PercentageShare: Hashable, Sendable, Codable {
    public let traveler: TravelerID
    /// 0...10 000, where 10 000 is 100%.
    public let basisPoints: Int32

    public init(traveler: TravelerID, basisPoints: Int32) {
        self.traveler = traveler
        self.basisPoints = basisPoints
    }
}

/// One person's exact assigned amount in a custom split.
public struct CustomShare: Hashable, Sendable, Codable {
    public let traveler: TravelerID
    public let minorUnits: Int64

    public init(traveler: TravelerID, minorUnits: Int64) {
        self.traveler = traveler
        self.minorUnits = minorUnits
    }
}

/// A single line on an itemised bill, with its own set of people.
public struct LineItem: Hashable, Sendable, Codable, Identifiable {
    public let id: UUID
    public var label: String
    public var minorUnits: Int64
    /// Who actually consumed this line. Not everyone on the bill ordered the lobster.
    public var participants: [TravelerID]

    public init(
        id: UUID = UUID(),
        label: String,
        minorUnits: Int64,
        participants: [TravelerID]
    ) {
        self.id = id
        self.label = label
        self.minorUnits = minorUnits
        self.participants = participants
    }
}

/// How an expense is divided.
///
/// Every case carries an **array**, never a dictionary. Dictionary iteration order varies
/// per process because Swift seeds its hasher at launch, and if that order reaches the
/// allocator then two phones computing the same split hand the leftover cent to different
/// people. Their balances then disagree by a cent permanently, with no way to settle up.
/// Arrays make the canonical ordering explicit and storable.
public enum SplitMethod: Hashable, Sendable, Codable {
    case equal(participants: [TravelerID])
    case percentage([PercentageShare])
    case custom([CustomShare])
    case itemized(lines: [LineItem], taxMinorUnits: Int64, tipMinorUnits: Int64)

    /// Everyone involved, de-duplicated and in canonical (sorted) order.
    public var participants: [TravelerID] {
        switch self {
        case .equal(let people):
            Array(Set(people)).sorted()
        case .percentage(let shares):
            Array(Set(shares.map(\.traveler))).sorted()
        case .custom(let shares):
            Array(Set(shares.map(\.traveler))).sorted()
        case .itemized(let lines, _, _):
            Array(Set(lines.flatMap(\.participants))).sorted()
        }
    }

    public var kindLabel: String {
        switch self {
        case .equal: "Equal"
        case .percentage: "Percentage"
        case .custom: "Custom"
        case .itemized: "Itemized"
        }
    }
}

/// Why a person's share is the amount it is — kept for the audit trail so a user can be
/// shown *how* their number was reached, not just what it is.
public enum ShareBasis: Hashable, Sendable, Codable {
    case equal(weight: Int64)
    case percentage(basisPoints: Int32)
    case exact
    case itemized(subtotalMinorUnits: Int64, taxMinorUnits: Int64, tipMinorUnits: Int64)
}

/// One person's computed portion of an expense.
public struct SplitShare: Hashable, Sendable, Codable {
    public let traveler: TravelerID
    public let amount: Money
    public let basis: ShareBasis

    public init(traveler: TravelerID, amount: Money, basis: ShareBasis) {
        self.traveler = traveler
        self.amount = amount
        self.basis = basis
    }
}

/// A shared cost.
public struct Expense: SyncableRecord {
    public let id: ExpenseID
    public let tripID: TripID
    public var title: String

    /// Exactly what the payer paid, in the currency they paid it in. Never overwritten.
    public var originalAmount: Money

    /// The rate captured at the moment the expense was entered.
    ///
    /// Snapshotted rather than applied live, so a debt settled today does not quietly
    /// reappear tomorrow when the rate moves. See `ExchangeRate`.
    public var rateToTripCurrency: ExchangeRate?

    /// `originalAmount` converted once, at entry time, and then left alone.
    public var tripCurrencyAmount: Money?

    public var paidBy: TravelerID
    public var method: SplitMethod

    /// The computed per-person amounts, **stored rather than recalculated on read**.
    ///
    /// Recomputing on every read would mean a future change to the allocator, the
    /// currency table, or the participant list silently rewrites financial history — and
    /// two devices on different app versions would disagree about who owes what. The
    /// rounding decision is made once, by one device, and travels as data.
    public var shares: [SplitShare]

    public var incurredOn: CalendarDate
    public var category: ExpenseCategory
    public var receipts: [MediaRef]
    public var notes: String
    public var metadata: RecordMetadata

    public init(
        id: ExpenseID,
        tripID: TripID,
        title: String,
        originalAmount: Money,
        rateToTripCurrency: ExchangeRate? = nil,
        tripCurrencyAmount: Money? = nil,
        paidBy: TravelerID,
        method: SplitMethod,
        shares: [SplitShare],
        incurredOn: CalendarDate,
        category: ExpenseCategory = .other,
        receipts: [MediaRef] = [],
        notes: String = "",
        metadata: RecordMetadata
    ) {
        self.id = id
        self.tripID = tripID
        self.title = title
        self.originalAmount = originalAmount
        self.rateToTripCurrency = rateToTripCurrency
        self.tripCurrencyAmount = tripCurrencyAmount
        self.paidBy = paidBy
        self.method = method
        self.shares = shares
        self.incurredOn = incurredOn
        self.category = category
        self.receipts = receipts
        self.notes = notes
        self.metadata = metadata
    }

    public static func merge(_ lhs: Expense, _ rhs: Expense) -> Expense {
        mergeLastWriterWins(lhs, rhs)
    }
}

extension Expense {
    /// The amount used for balance arithmetic: the converted figure when one exists,
    /// otherwise the original.
    public var ledgerAmount: Money { tripCurrencyAmount ?? originalAmount }

    public func share(for traveler: TravelerID) -> Money? {
        shares.first { $0.traveler == traveler }?.amount
    }

    /// Net effect of this expense on one person: what they paid, minus what they owe.
    ///
    /// The payer need not be a participant — someone can pick up a bill for a meal they
    /// did not eat — so these two terms are genuinely independent.
    public func netEffect(on traveler: TravelerID) throws(MoneyError) -> Money {
        let currency = originalAmount.currency
        let paid = paidBy == traveler ? originalAmount : Money.zero(in: currency)
        let owed = share(for: traveler) ?? Money.zero(in: currency)
        return try paid.subtracting(owed)
    }
}

public enum SettlementMethod: Hashable, Sendable, Codable {
    case cash
    case bankTransfer
    case app(String)
    case other
}

/// A payment from one traveller to another, recorded to cancel out a debt.
///
/// A first-class record rather than a mutation of the expenses it settles: the ledger
/// stays append-only, so a settlement can be undone without trying to reverse-engineer
/// which expenses it touched.
public struct Settlement: SyncableRecord {
    public let id: SettlementID
    public let tripID: TripID
    public let from: TravelerID
    public let to: TravelerID
    public var amount: Money
    /// The rate in force for the currency actually transferred.
    public var rateToTripCurrency: ExchangeRate?
    public var tripCurrencyAmount: Money?
    public var settledOn: CalendarDate
    public var method: SettlementMethod
    public var note: String
    public var metadata: RecordMetadata

    public init(
        id: SettlementID,
        tripID: TripID,
        from: TravelerID,
        to: TravelerID,
        amount: Money,
        rateToTripCurrency: ExchangeRate? = nil,
        tripCurrencyAmount: Money? = nil,
        settledOn: CalendarDate,
        method: SettlementMethod = .cash,
        note: String = "",
        metadata: RecordMetadata
    ) {
        self.id = id
        self.tripID = tripID
        self.from = from
        self.to = to
        self.amount = amount
        self.rateToTripCurrency = rateToTripCurrency
        self.tripCurrencyAmount = tripCurrencyAmount
        self.settledOn = settledOn
        self.method = method
        self.note = note
        self.metadata = metadata
    }

    public var ledgerAmount: Money { tripCurrencyAmount ?? amount }

    public static func merge(_ lhs: Settlement, _ rhs: Settlement) -> Settlement {
        mergeLastWriterWins(lhs, rhs)
    }
}
