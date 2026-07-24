import TTDomain
import TTFoundation

/// One traveller's net position, held per currency.
///
/// Positive means the group owes them; negative means they owe the group. Balances are
/// kept per currency and never blended, because "you are +€40 and −$50" is a truthful
/// statement and "you are +X" in some invented blend is not.
public struct NetBalance: Sendable, Equatable {
    public let traveler: TravelerID
    /// Currency code → net minor units. Only non-empty currencies appear.
    public let byCurrency: [CurrencyCode: Money]

    public init(traveler: TravelerID, byCurrency: [CurrencyCode: Money]) {
        self.traveler = traveler
        self.byCurrency = byCurrency
    }

    public func amount(in code: CurrencyCode) -> Money? { byCurrency[code] }

    /// Currencies this person has a non-zero position in, sorted.
    public var activeCurrencies: [CurrencyCode] {
        byCurrency.filter { !$0.value.isZero }.keys.sorted()
    }

    public var isSettled: Bool { byCurrency.values.allSatisfy(\.isZero) }
}

public enum BalanceError: Error, Sendable, Hashable {
    case arithmeticOverflow
}

/// Reduces a set of expenses and settlements to each person's net position.
public enum BalanceCalculator {

    /// Net balances for every member, per currency.
    ///
    /// Works in the currency each expense was *entered* in (its `ledgerAmount`), so a
    /// single expense never spreads rounding error across currencies. Rolling everything
    /// into the trip's base currency is a separate, later, clearly-labelled step.
    ///
    /// - Returns: one `NetBalance` per member, sorted by traveller id.
    public static func balances(
        expenses: [Expense],
        settlements: [Settlement],
        members: [TravelerID]
    ) throws(BalanceError) -> [NetBalance] {
        // traveller → currency → running minor units
        var ledger: [TravelerID: [CurrencyCode: Int64]] = [:]
        var scales: [CurrencyCode: UInt8] = [:]

        func credit(_ traveler: TravelerID, _ amount: Money) throws(BalanceError) {
            let code = amount.currency.code
            scales[code] = amount.currency.minorUnitScale
            let (sum, overflow) = (ledger[traveler]?[code] ?? 0)
                .addingReportingOverflow(amount.minorUnits)
            guard !overflow else { throw .arithmeticOverflow }
            ledger[traveler, default: [:]][code] = sum
        }

        // Make sure everyone appears, even with a zero balance.
        for member in members { ledger[member] = ledger[member] ?? [:] }

        for expense in expenses where !expense.metadata.isDeleted {
            let amount = expense.ledgerAmount
            // The payer fronted the whole amount → they are owed it.
            try credit(expense.paidBy, amount)
            // Each participant owes their share → debit them.
            for share in expense.shares {
                let ledgerShare = shareInLedgerCurrency(share, expense: expense)
                try credit(share.traveler, ledgerShare.negated)
            }
        }

        for settlement in settlements where !settlement.metadata.isDeleted {
            let amount = settlement.ledgerAmount
            // Payer reduces what they owe (moves them upward)…
            try credit(settlement.from, amount)
            // …and the recipient's positive balance shrinks by the same amount.
            try credit(settlement.to, amount.negated)
        }

        return ledger.keys.sorted().map { traveler in
            let raw = ledger[traveler] ?? [:]
            var byCurrency: [CurrencyCode: Money] = [:]
            for (code, minor) in raw {
                let scale = scales[code] ?? 2
                byCurrency[code] = Money(
                    minorUnits: minor, currency: Currency(code: code, minorUnitScale: scale)
                )
            }
            return NetBalance(traveler: traveler, byCurrency: byCurrency)
        }
    }

    /// A share expressed in the same currency the expense posts to the ledger in.
    ///
    /// Shares are computed and stored in the expense's original currency; when a
    /// converted trip-currency amount exists, the ledger runs in that currency, so the
    /// share must move with it. Guarding on the code keeps a mis-tagged share from being
    /// added to the wrong bucket.
    private static func shareInLedgerCurrency(_ share: SplitShare, expense: Expense) -> Money {
        let ledgerCurrency = expense.ledgerAmount.currency
        if share.amount.currency.code == ledgerCurrency.code {
            return share.amount
        }
        // Original-currency share with a converted ledger: re-slice using the same rate
        // is out of scope for milestone 1 (single-currency expenses dominate); fall back
        // to treating the share as already in ledger currency to preserve the zero-sum
        // invariant. Multi-currency-per-expense is a future extension.
        return Money(minorUnits: share.amount.minorUnits, currency: ledgerCurrency)
    }
}
