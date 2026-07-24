import TTDomain
import TTFoundation

/// A proposed payment to move the group toward settled.
public struct Transfer: Sendable, Equatable {
    public let from: TravelerID
    public let to: TravelerID
    public let amount: Money

    public init(from: TravelerID, to: TravelerID, amount: Money) {
        self.from = from
        self.to = to
        self.amount = amount
    }
}

/// Works out who should pay whom to clear the balances.
public enum SettlementPlanner {

    /// The fewest-transfers plan, computed per currency from net balances.
    ///
    /// Determinism matters as much as correctness here: if two people open the settle-up
    /// screen and see different plans, both start paying and the trip ends up
    /// double-settled. Every ordering below breaks ties on traveller id so the plan is
    /// identical on every device.
    public static func minimizingPlan(balances: [NetBalance]) -> [Transfer] {
        // Gather every currency in play, in sorted order.
        var currencies = Set<CurrencyCode>()
        for balance in balances {
            for code in balance.activeCurrencies { currencies.insert(code) }
        }

        var transfers: [Transfer] = []
        for code in currencies.sorted() {
            let perCurrency = balances.compactMap { balance -> (TravelerID, Money)? in
                guard let amount = balance.amount(in: code), !amount.isZero else { return nil }
                return (balance.traveler, amount)
            }
            transfers += minimizeTransfers(perCurrency)
        }
        return transfers
    }

    /// A plan that nets each *pair* of people directly, from the underlying expenses.
    ///
    /// Produces more transfers than `minimizingPlan`, but every transfer is one the payer
    /// recognises — "you pay Bob €12" because you and Bob actually transacted, never "you
    /// pay Carol" whom you never dealt with. Many groups strongly prefer this social
    /// legibility, so it is offered alongside the minimal plan rather than instead of it.
    public static func pairwisePlan(
        expenses: [Expense],
        settlements: [Settlement]
    ) -> [Transfer] {
        // (payer, ower, currency) → minor units the ower owes the payer.
        var pairDebt: [PairKey: Int64] = [:]
        var scales: [CurrencyCode: UInt8] = [:]

        func addDebt(from ower: TravelerID, to payer: TravelerID, _ amount: Money) {
            guard ower != payer else { return }
            let code = amount.currency.code
            scales[code] = amount.currency.minorUnitScale
            pairDebt[PairKey(a: ower, b: payer, currency: code), default: 0] += amount.minorUnits
        }

        for expense in expenses where !expense.metadata.isDeleted {
            for share in expense.shares where share.traveler != expense.paidBy {
                let owed = Money(minorUnits: share.amount.minorUnits, currency: expense.ledgerAmount.currency)
                addDebt(from: share.traveler, to: expense.paidBy, owed)
            }
        }
        for settlement in settlements where !settlement.metadata.isDeleted {
            // A payment from X to Y reduces what X owes Y.
            addDebt(from: settlement.to, to: settlement.from, settlement.ledgerAmount)
        }

        // Net each unordered pair: combine "A owes B" with "B owes A".
        var netted: [PairKey: Int64] = [:]
        for (key, amount) in pairDebt {
            let canonicalKey = key.canonicalOrder
            let signed = key.isCanonical ? amount : -amount
            netted[canonicalKey, default: 0] += signed
        }

        // Emit deterministically: sort by the pair, then direct the transfer by sign.
        return netted.keys.sorted().compactMap { key -> Transfer? in
            let net = netted[key]!
            guard net != 0 else { return nil }
            let currency = Currency(code: key.currency, minorUnitScale: scales[key.currency] ?? 2)
            let amount = Money(minorUnits: abs(net), currency: currency)
            // Positive net means `a` owes `b`.
            return net > 0
                ? Transfer(from: key.a, to: key.b, amount: amount)
                : Transfer(from: key.b, to: key.a, amount: amount)
        }
    }

    /// Greedy largest-debtor / largest-creditor matching.
    ///
    /// This does *not* find the provably minimum number of transfers — that problem is
    /// NP-hard (it reduces to multi-way number partitioning). Greedy is the honest
    /// engineering choice: it produces at most n−1 transfers and always settles exactly,
    /// which is what actually matters to a group splitting a holiday.
    private static func minimizeTransfers(_ positions: [(TravelerID, Money)]) -> [Transfer] {
        guard let currency = positions.first?.1.currency else { return [] }

        // Debtors owe (negative); creditors are owed (positive).
        var debtors = positions
            .filter { $0.1.minorUnits < 0 }
            .map { ($0.0, -$0.1.minorUnits) }        // store magnitude
        var creditors = positions
            .filter { $0.1.minorUnits > 0 }
            .map { ($0.0, $0.1.minorUnits) }

        // Largest first, ties broken on id — the source of cross-device reproducibility.
        debtors.sort { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
        creditors.sort { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }

        var transfers: [Transfer] = []
        var d = 0
        var c = 0
        while d < debtors.count, c < creditors.count {
            let owe = debtors[d].1
            let owed = creditors[c].1
            let pay = min(owe, owed)

            if pay > 0 {
                transfers.append(
                    Transfer(
                        from: debtors[d].0,
                        to: creditors[c].0,
                        amount: Money(minorUnits: pay, currency: currency)
                    )
                )
            }

            debtors[d].1 -= pay
            creditors[c].1 -= pay
            if debtors[d].1 == 0 { d += 1 }
            if creditors[c].1 == 0 { c += 1 }
        }
        return transfers
    }
}

/// An unordered pair of travellers plus a currency, used to net pairwise debts.
private struct PairKey: Hashable, Comparable {
    let a: TravelerID
    let b: TravelerID
    let currency: CurrencyCode

    /// True when the pair is already in canonical (a < b) order.
    var isCanonical: Bool { a < b }

    /// The same pair with `a`/`b` sorted, so both directions map to one key.
    var canonicalOrder: PairKey {
        isCanonical ? self : PairKey(a: b, b: a, currency: currency)
    }

    static func < (lhs: PairKey, rhs: PairKey) -> Bool {
        if lhs.a != rhs.a { return lhs.a < rhs.a }
        if lhs.b != rhs.b { return lhs.b < rhs.b }
        return lhs.currency < rhs.currency
    }
}
