import Foundation

// MARK: - What-If Simulator

public enum WhatIfScenario: Hashable, Sendable {
    case daysOff([Day])
    /// New monthly salary amount; the difference is applied to this month's income.
    case salaryChange(newAmount: Money)
    case largeExpense(amount: Money, category: String)
    case postponeDebt(debtID: UUID)
}

public struct WhatIfResult: Hashable, Sendable {
    public let before: MonthSummary
    public let after: MonthSummary
    public let allowanceBefore: Money
    public let allowanceAfter: Money
}

extension BudgetEngine {
    /// Runs on a COPY of the ledger (value semantics). Real data is never modified.
    public func simulate(_ scenarios: [WhatIfScenario], on day: Day) -> WhatIfResult {
        var copy = ledger
        let month = financialMonth(of: day)
        for scenario in scenarios {
            switch scenario {
            case .daysOff(let days):
                for offDay in days { copy.work.overrides[offDay] = .dayOff }
            case .salaryChange(let newAmount):
                let difference = newAmount - copy.salary.amount
                copy.salary.amount = newAmount
                if difference != 0 {
                    copy.transactions.append(Transaction(
                        kind: difference > 0 ? .income : .expense, amount: abs(difference),
                        category: Categories.salary, note: "What-If", day: day,
                        financialMonthOverride: month))
                }
            case .largeExpense(let amount, let category):
                copy.transactions.append(Transaction(kind: .expense, amount: amount, category: category,
                                                     note: "What-If", day: day))
            case .postponeDebt(let id):
                if let index = copy.debts.firstIndex(where: { $0.id == id }) {
                    let planned = copy.debts[index].plan[month] ?? 0
                    copy.debts[index].plan[month] = nil
                    copy.debts[index].plan[month.next, default: 0] += planned
                }
            }
        }
        let simulated = BudgetEngine(ledger: copy)
        return WhatIfResult(
            before: summary(for: month, asOf: day),
            after: simulated.summary(for: month, asOf: day),
            allowanceBefore: todayAllowance(on: day).allowance,
            allowanceAfter: simulated.todayAllowance(on: day).allowance)
    }
}

// MARK: - Before I Buy (hypothetical only, saves nothing)

public struct GoalDelay: Hashable, Sendable {
    public let goalID: UUID
    /// Extra days the goal is delayed, nil when the goal has no deadline/rate.
    public let days: Int?
}

public struct PurchaseCheck: Hashable, Sendable {
    public let price: Money
    public let availableAfter: Money
    public let newDailyAllowance: Money
    public let priceInWorkdays: Money?
    public let goalDelays: [GoalDelay]
}

extension BudgetEngine {
    public func priceInWorkdays(_ price: Money, on day: Day) -> Money? {
        guard let value = workdayValue(inFinancialMonth: financialMonth(of: day)), value > 0 else { return nil }
        return price / value
    }

    public func beforeIBuy(price: Money, on day: Day) -> PurchaseCheck {
        let month = financialMonth(of: day)
        let availableAfter = summary(for: month, asOf: day).available - price
        let newAllowance = clampedAtZero(availableAfter) / Decimal(daysLeft(from: day))
        let delays = ledger.goals.map { goal -> GoalDelay in
            guard let monthly = monthlyNeeded(for: goal, from: month), monthly > 0 else {
                return GoalDelay(goalID: goal.id, days: nil)
            }
            // Daily saving rate of the goal ≈ monthly amount ÷ 30.
            let days = (price / (monthly / 30)).rounded(scale: 0, mode: .up)
            return GoalDelay(goalID: goal.id, days: NSDecimalNumber(decimal: days).intValue)
        }
        return PurchaseCheck(price: price, availableAfter: availableAfter, newDailyAllowance: newAllowance,
                             priceInWorkdays: priceInWorkdays(price, on: day), goalDelays: delays)
    }
}

// MARK: - No-spend streak

public struct Streak: Hashable, Sendable {
    public let current: Int
    public let best: Int
}

extension BudgetEngine {
    /// A day counts when it has no optional expenses (commitments, transport, jam'iyya
    /// and debts do not break it). Today counts only once it has passed with no spending,
    /// but an unbroken today does not reset the current streak.
    public func noSpendStreak(upTo today: Day) -> Streak {
        let start = ledger.work.countingStarts
        guard start <= today else { return Streak(current: 0, best: 0) }
        var best = 0
        var run = 0
        for day in Day.range(start, today.adding(days: -1)) {
            if optionalSpending(on: day) == 0 { run += 1; best = max(best, run) } else { run = 0 }
        }
        var current = run
        if optionalSpending(on: today) > 0 { current = 0 }
        return Streak(current: current, best: best)
    }
}
