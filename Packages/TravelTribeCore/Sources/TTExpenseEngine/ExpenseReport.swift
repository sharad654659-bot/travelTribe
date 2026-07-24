import TTDomain
import TTFoundation

/// A per-traveller line in the trip expense report.
public struct ReportLine: Sendable, Equatable {
    public let traveler: TravelerID
    public let paid: [CurrencyCode: Money]
    public let owed: [CurrencyCode: Money]
    public let net: [CurrencyCode: Money]

    public init(
        traveler: TravelerID,
        paid: [CurrencyCode: Money],
        owed: [CurrencyCode: Money],
        net: [CurrencyCode: Money]
    ) {
        self.traveler = traveler
        self.paid = paid
        self.owed = owed
        self.net = net
    }
}

/// A complete expense summary for a trip.
public struct ExpenseReport: Sendable, Equatable {
    /// Total spend per currency.
    public let totals: [CurrencyCode: Money]
    /// Spend per category per currency.
    public let byCategory: [ExpenseCategory: [CurrencyCode: Money]]
    public let lines: [ReportLine]
    public let balances: [NetBalance]
    public let suggestedTransfers: [Transfer]
    public let expenseCount: Int

    public init(
        totals: [CurrencyCode: Money],
        byCategory: [ExpenseCategory: [CurrencyCode: Money]],
        lines: [ReportLine],
        balances: [NetBalance],
        suggestedTransfers: [Transfer],
        expenseCount: Int
    ) {
        self.totals = totals
        self.byCategory = byCategory
        self.lines = lines
        self.balances = balances
        self.suggestedTransfers = suggestedTransfers
        self.expenseCount = expenseCount
    }
}

/// Builds the trip's expense report.
///
/// Reads the *stored* shares on each expense — it never recomputes a split. A report
/// exported today and re-exported in six months must show identical numbers, which only
/// holds if the arithmetic is read back as data rather than recalculated against whatever
/// the code does by then.
public enum ExpenseReportBuilder {

    public static func build(
        expenses: [Expense],
        settlements: [Settlement],
        members: [TravelerID],
        strategy: SettlementStrategy = .minimizeTransfers
    ) throws(BalanceError) -> ExpenseReport {
        let live = expenses.filter { !$0.metadata.isDeleted }

        var totals = MoneyBag()
        var categoryBags: [ExpenseCategory: MoneyBag] = [:]
        var paidByTraveler: [TravelerID: MoneyBag] = [:]
        var owedByTraveler: [TravelerID: MoneyBag] = [:]

        for expense in live {
            let amount = expense.ledgerAmount
            totals.add(amount)
            categoryBags[expense.category, default: MoneyBag()].add(amount)
            paidByTraveler[expense.paidBy, default: MoneyBag()].add(amount)
            for share in expense.shares {
                let owed = Money(minorUnits: share.amount.minorUnits, currency: amount.currency)
                owedByTraveler[share.traveler, default: MoneyBag()].add(owed)
            }
        }

        let balances = try BalanceCalculator.balances(
            expenses: live, settlements: settlements, members: members
        )
        let transfers: [Transfer]
        switch strategy {
        case .minimizeTransfers:
            transfers = SettlementPlanner.minimizingPlan(balances: balances)
        case .pairwiseNet:
            transfers = SettlementPlanner.pairwisePlan(expenses: live, settlements: settlements)
        }

        let allMembers = Set(members)
            .union(paidByTraveler.keys)
            .union(owedByTraveler.keys)
        let lines = allMembers.sorted().map { traveler -> ReportLine in
            let paid = paidByTraveler[traveler]?.asDictionary ?? [:]
            let owed = owedByTraveler[traveler]?.asDictionary ?? [:]
            let net = balances.first { $0.traveler == traveler }?.byCurrency ?? [:]
            return ReportLine(traveler: traveler, paid: paid, owed: owed, net: net)
        }

        return ExpenseReport(
            totals: totals.asDictionary,
            byCategory: categoryBags.mapValues(\.asDictionary),
            lines: lines,
            balances: balances,
            suggestedTransfers: transfers,
            expenseCount: live.count
        )
    }
}

/// Re-uses `SettlementStrategy` (declared in SettlementPlanner) for report output.
public enum SettlementStrategy: Sendable, Hashable {
    case minimizeTransfers
    case pairwiseNet
}

extension MoneyBag {
    /// A plain currency→amount dictionary of the non-zero totals.
    var asDictionary: [CurrencyCode: Money] {
        var result: [CurrencyCode: Money] = [:]
        for amount in amounts { result[amount.currency.code] = amount }
        return result
    }
}
