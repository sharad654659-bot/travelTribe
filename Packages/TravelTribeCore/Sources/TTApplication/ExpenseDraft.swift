import Foundation
import TTDomain
import TTExpenseEngine
import TTFoundation

/// The unsaved form of an expense, as the user is entering it.
///
/// Building an `Expense` from a draft is where the split is computed and materialised, and
/// where the exchange-rate snapshot is taken. Keeping that in one place means every code
/// path that creates an expense — the UI, tests, an importer — snapshots the rate and
/// stores the shares the same way, so none of them can forget.
public struct ExpenseDraft: Sendable {
    public var id: ExpenseID
    public var tripID: TripID
    public var title: String
    public var originalAmount: Money
    public var paidBy: TravelerID
    public var method: SplitMethod
    public var incurredOn: CalendarDate
    public var category: ExpenseCategory
    public var notes: String
    /// The trip's base currency, used to decide whether a conversion is needed.
    public var tripCurrency: Currency
    /// A snapshotted rate from the expense currency to the trip currency. Required when
    /// the expense is in a different currency; ignored otherwise.
    public var rateToTripCurrency: ExchangeRate?
    public var author: TravelerID
    public var remainderSeed: UInt64

    public init(
        id: ExpenseID,
        tripID: TripID,
        title: String,
        originalAmount: Money,
        paidBy: TravelerID,
        method: SplitMethod,
        incurredOn: CalendarDate,
        category: ExpenseCategory = .other,
        notes: String = "",
        tripCurrency: Currency,
        rateToTripCurrency: ExchangeRate? = nil,
        author: TravelerID,
        remainderSeed: UInt64? = nil
    ) {
        self.id = id
        self.tripID = tripID
        self.title = title
        self.originalAmount = originalAmount
        self.paidBy = paidBy
        self.method = method
        self.incurredOn = incurredOn
        self.category = category
        self.notes = notes
        self.tripCurrency = tripCurrency
        self.rateToTripCurrency = rateToTripCurrency
        self.author = author
        // Seeding the remainder policy from the expense id spreads the leftover minor
        // unit fairly across many expenses while staying reproducible.
        self.remainderSeed = remainderSeed ?? id.low
    }

    public enum DraftError: Error, Sendable, Equatable {
        case missingExchangeRate
    }

    /// Materialises the expense: computes and stores the split, and snapshots the
    /// converted trip-currency amount.
    public func build(now: Date) throws -> Expense {
        let rate: ExchangeRate?
        let tripAmount: Money?
        if originalAmount.currency.code == tripCurrency.code {
            rate = nil
            tripAmount = originalAmount
        } else {
            guard let providedRate = rateToTripCurrency else {
                throw DraftError.missingExchangeRate
            }
            rate = providedRate
            tripAmount = try providedRate.convert(originalAmount, to: tripCurrency)
        }

        // Split the LEDGER amount (the trip-currency figure the balance runs on), not the
        // original. If a $90 expense converts to €81, the shares must sum to €81 — splitting
        // the original $90 leaves them summing to €90, and the €9 gap makes every balance
        // fail to reconcile. This is the amount that participates in who-owes-whom, so it is
        // the amount that must be divided.
        let ledgerAmount = tripAmount ?? originalAmount
        let shares = try SplitCalculator.shares(
            total: ledgerAmount, method: method, remainderSeed: remainderSeed
        )

        return Expense(
            id: id,
            tripID: tripID,
            title: title,
            originalAmount: originalAmount,
            rateToTripCurrency: rate,
            tripCurrencyAmount: tripAmount,
            paidBy: paidBy,
            method: method,
            shares: shares,
            incurredOn: incurredOn,
            category: category,
            notes: notes,
            metadata: RecordMetadata.created(by: author, at: now)
        )
    }
}
