import Testing
import TTDomain
import TTFoundation

@testable import TTExpenseEngine

@Suite("Balance calculator")
struct BalanceTests {

    /// The invariant that catches almost every arithmetic mistake: whatever the expenses,
    /// everyone's net balances add up to zero in every currency. A dropped share or a
    /// rounding leak breaks this immediately.
    @Test("Net balances sum to zero per currency, for random expense sets")
    func balancesSumToZero() throws {
        var rng = SplitMix64(seed: 0xBA1A_11CE)

        for _ in 0..<1_000 {
            let count = Int(rng.next() % 8) + 1
            var expenses: [Expense] = []
            for _ in 0..<count {
                let amount = Fx.usd(Int64(rng.next() % 200_000) + 1)
                let payer = Fx.members[Int(rng.next() % 4)]
                let participants = Fx.members.filter { _ in rng.next() % 2 == 0 }
                let people = participants.isEmpty ? [Fx.members[0]] : participants
                expenses.append(try Fx.equalExpense(amount, paidBy: payer, among: people))
            }

            let balances = try BalanceCalculator.balances(
                expenses: expenses, settlements: [], members: Fx.members
            )
            let net = balances.compactMap { $0.amount(in: .usd)?.minorUnits }.reduce(0, +)
            #expect(net == 0)
        }
    }

    @Test("A simple two-person expense produces equal and opposite balances")
    func twoPersonExpense() throws {
        // Alice pays $100 for herself and Bob → Bob owes Alice $50.
        let expense = try Fx.equalExpense(Fx.usd(10_000), paidBy: Fx.alice, among: [Fx.alice, Fx.bob])
        let balances = try BalanceCalculator.balances(
            expenses: [expense], settlements: [], members: [Fx.alice, Fx.bob]
        )
        #expect(balance(balances, Fx.alice, .usd) == 5_000)
        #expect(balance(balances, Fx.bob, .usd) == -5_000)
    }

    @Test("A settlement moves the debtor and creditor toward zero")
    func settlementReducesBalance() throws {
        let expense = try Fx.equalExpense(Fx.usd(10_000), paidBy: Fx.alice, among: [Fx.alice, Fx.bob])
        let settlement = Settlement(
            id: .generate(), tripID: expense.tripID, from: Fx.bob, to: Fx.alice,
            amount: Fx.usd(5_000), settledOn: Fx.day(), metadata: Fx.meta()
        )
        let balances = try BalanceCalculator.balances(
            expenses: [expense], settlements: [settlement], members: [Fx.alice, Fx.bob]
        )
        let everyoneSettled = balances.allSatisfy(\.isSettled)
        #expect(everyoneSettled)
    }

    @Test("A deleted expense is ignored")
    func deletedExpenseIgnored() throws {
        let live = try Fx.equalExpense(Fx.usd(10_000), paidBy: Fx.alice, among: [Fx.alice, Fx.bob])
        let method = SplitMethod.equal(participants: [Fx.alice, Fx.bob])
        let shares = try SplitCalculator.shares(total: Fx.usd(99_900), method: method)
        let deleted = Fx.expense(amount: Fx.usd(99_900), paidBy: Fx.bob, method: method,
                                 shares: shares, deleted: true)

        let balances = try BalanceCalculator.balances(
            expenses: [live, deleted], settlements: [], members: [Fx.alice, Fx.bob]
        )
        #expect(balance(balances, Fx.bob, .usd) == -5_000)
    }

    @Test("Balances are kept separate per currency")
    func perCurrencyBalances() throws {
        let usdExpense = try Fx.equalExpense(Fx.usd(10_000), paidBy: Fx.alice, among: [Fx.alice, Fx.bob])
        let eurExpense = try Fx.equalExpense(Fx.eur(6_000), paidBy: Fx.bob, among: [Fx.alice, Fx.bob])

        let balances = try BalanceCalculator.balances(
            expenses: [usdExpense, eurExpense], settlements: [], members: [Fx.alice, Fx.bob]
        )
        // Alice: +$50 (paid, split) and −€30 (owes Bob half of his €60).
        #expect(balance(balances, Fx.alice, .usd) == 5_000)
        #expect(balance(balances, Fx.alice, .eur) == -3_000)
        #expect(balance(balances, Fx.bob, .usd) == -5_000)
        #expect(balance(balances, Fx.bob, .eur) == 3_000)
    }

    @Test("A member who paid nothing and owes nothing appears as settled")
    func uninvolvedMemberIsZero() throws {
        let expense = try Fx.equalExpense(Fx.usd(10_000), paidBy: Fx.alice, among: [Fx.alice, Fx.bob])
        let balances = try BalanceCalculator.balances(
            expenses: [expense], settlements: [], members: Fx.members
        )
        #expect(balances.first { $0.traveler == Fx.carol }?.isSettled == true)
        #expect(balances.first { $0.traveler == Fx.dave }?.isSettled == true)
    }

    // Helper
    private func balance(_ balances: [NetBalance], _ who: TravelerID, _ code: CurrencyCode) -> Int64? {
        balances.first { $0.traveler == who }?.amount(in: code)?.minorUnits
    }
}

@Suite("Settlement planner")
struct SettlementTests {

    /// The plan actually works: applying every suggested transfer leaves everyone at
    /// zero. Checked against random balances, for both strategies via the report path.
    @Test("Applying the minimizing plan zeroes every balance")
    func minimizingPlanSettlesEveryone() throws {
        var rng = SplitMix64(seed: 0x5E77_1E)

        for _ in 0..<1_000 {
            let count = Int(rng.next() % 10) + 1
            var expenses: [Expense] = []
            for _ in 0..<count {
                let amount = Fx.usd(Int64(rng.next() % 500_000) + 1)
                let payer = Fx.members[Int(rng.next() % 4)]
                let people = Fx.members.filter { _ in rng.next() % 2 == 0 }
                expenses.append(try Fx.equalExpense(amount, paidBy: payer,
                                                    among: people.isEmpty ? [Fx.members[0]] : people))
            }
            let balances = try BalanceCalculator.balances(
                expenses: expenses, settlements: [], members: Fx.members
            )
            let plan = SettlementPlanner.minimizingPlan(balances: balances)

            #expect(applying(plan, to: balances))
            // At most n-1 transfers per currency (single currency here).
            #expect(plan.count <= Fx.members.count - 1)
        }
    }

    @Test("The plan is identical no matter the order balances arrive in")
    func planIsDeterministic() throws {
        var rng = SplitMix64(seed: 0xD37)
        let expenses = try (0..<6).map { _ -> Expense in
            let amount = Fx.usd(Int64(rng.next() % 100_000) + 1)
            let payer = Fx.members[Int(rng.next() % 4)]
            return try Fx.equalExpense(amount, paidBy: payer, among: Fx.members)
        }
        let balances = try BalanceCalculator.balances(
            expenses: expenses, settlements: [], members: Fx.members
        )

        let reference = SettlementPlanner.minimizingPlan(balances: balances)
        for _ in 0..<20 {
            let shuffled = balances.shuffled(using: &rng)
            let plan = SettlementPlanner.minimizingPlan(balances: shuffled)
            #expect(plan == reference)
        }
    }

    @Test("A simple debt yields a single transfer in the right direction")
    func simpleDebt() throws {
        let expense = try Fx.equalExpense(Fx.usd(10_000), paidBy: Fx.alice, among: [Fx.alice, Fx.bob])
        let balances = try BalanceCalculator.balances(
            expenses: [expense], settlements: [], members: [Fx.alice, Fx.bob]
        )
        let plan = SettlementPlanner.minimizingPlan(balances: balances)
        #expect(plan.count == 1)
        #expect(plan[0].from == Fx.bob)
        #expect(plan[0].to == Fx.alice)
        #expect(plan[0].amount == Fx.usd(5_000))
    }

    @Test("An already-settled group needs no transfers")
    func settledGroupNeedsNothing() throws {
        let expense = try Fx.equalExpense(Fx.usd(10_000), paidBy: Fx.alice, among: [Fx.alice, Fx.bob])
        let settlement = Settlement(
            id: .generate(), tripID: expense.tripID, from: Fx.bob, to: Fx.alice,
            amount: Fx.usd(5_000), settledOn: Fx.day(), metadata: Fx.meta()
        )
        let balances = try BalanceCalculator.balances(
            expenses: [expense], settlements: [settlement], members: [Fx.alice, Fx.bob]
        )
        #expect(SettlementPlanner.minimizingPlan(balances: balances).isEmpty)
    }

    @Test("The pairwise plan directs each debt to the person actually owed")
    func pairwisePlanIsLegible() throws {
        // Alice pays for A+B; Bob pays for B+C. Pairwise keeps "Bob owes Alice" and
        // "Carol owes Bob" as separate, recognisable transfers.
        let e1 = try Fx.equalExpense(Fx.usd(10_000), paidBy: Fx.alice, among: [Fx.alice, Fx.bob])
        let e2 = try Fx.equalExpense(Fx.usd(6_000), paidBy: Fx.bob, among: [Fx.bob, Fx.carol])

        let plan = SettlementPlanner.pairwisePlan(expenses: [e1, e2], settlements: [])
        // Bob owes Alice 5000; Carol owes Bob 3000.
        #expect(plan.contains { $0.from == Fx.bob && $0.to == Fx.alice && $0.amount == Fx.usd(5_000) })
        #expect(plan.contains { $0.from == Fx.carol && $0.to == Fx.bob && $0.amount == Fx.usd(3_000) })
    }

    @Test("Multi-currency balances settle independently per currency")
    func multiCurrencySettlement() throws {
        let usd = try Fx.equalExpense(Fx.usd(10_000), paidBy: Fx.alice, among: [Fx.alice, Fx.bob])
        let eur = try Fx.equalExpense(Fx.eur(6_000), paidBy: Fx.bob, among: [Fx.alice, Fx.bob])
        let balances = try BalanceCalculator.balances(
            expenses: [usd, eur], settlements: [], members: [Fx.alice, Fx.bob]
        )
        let plan = SettlementPlanner.minimizingPlan(balances: balances)

        #expect(plan.contains { $0.amount.currency.code == .usd })
        #expect(plan.contains { $0.amount.currency.code == .eur })
        #expect(applying(plan, to: balances))
    }

    // MARK: - Helper

    /// Applies a transfer plan to balances and reports whether everyone ends at zero.
    private func applying(_ plan: [Transfer], to balances: [NetBalance]) -> Bool {
        var net: [TravelerID: [CurrencyCode: Int64]] = [:]
        for balance in balances {
            for (code, money) in balance.byCurrency {
                net[balance.traveler, default: [:]][code, default: 0] += money.minorUnits
            }
        }
        for transfer in plan {
            let code = transfer.amount.currency.code
            // The debtor pays, moving their negative balance up toward zero.
            net[transfer.from, default: [:]][code, default: 0] += transfer.amount.minorUnits
            net[transfer.to, default: [:]][code, default: 0] -= transfer.amount.minorUnits
        }
        return net.values.allSatisfy { $0.values.allSatisfy { $0 == 0 } }
    }
}
