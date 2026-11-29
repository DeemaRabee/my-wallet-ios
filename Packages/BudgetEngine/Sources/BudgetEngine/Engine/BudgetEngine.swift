import Foundation

/// Status of today's spending against today's allowance.
public enum SpendingStatus: String, Sendable {
    case withinBudget   // below 75%      → "ضمن الميزانية"
    case nearLimit      // 75% … 100%     → "قربتي عالحد"
    case overLimit      // above 100%     → "تجاوزتي"

    public var arabicLabel: String {
        switch self {
        case .withinBudget: return "ضمن الميزانية"
        case .nearLimit: return "قربتي عالحد"
        case .overLimit: return "تجاوزتي"
        }
    }

    /// Section 4 thresholds.
    public static func of(spent: Money, allowance: Money) -> SpendingStatus {
        if allowance <= 0 { return spent > 0 ? .overLimit : .withinBudget }
        let ratio = spent / allowance
        if ratio < .of("0.75") { return .withinBudget }
        if ratio <= 1 { return .nearLimit }
        return .overLimit
    }
}

/// Breakdown of "Reserved" (Section 4).
public struct Reserved: Hashable, Sendable {
    public var unpaidCommitments: Money = 0
    public var unpaidJamiyya: Money = 0
    public var plannedDebts: Money = 0
    public var remainingTransport: Money = 0
    public var occasionsInstallments: Money = 0

    public var total: Money {
        unpaidCommitments + unpaidJamiyya + plannedDebts + remainingTransport + occasionsInstallments
    }
}

/// One financial month, as seen at a moment in time.
public struct MonthSummary: Hashable, Sendable {
    public let month: MonthKey
    public let startDay: Day
    public let endDay: Day
    public let income: Money
    /// Recorded expenses + transportation of the workdays already passed.
    public let expenses: Money
    public let transportSpent: Money
    /// Goal / occasion / round-up deposits made this month.
    public let savingsTransfers: Money
    public let reserved: Reserved

    /// Remaining balance = income − expenses (the money she actually has).
    public var remaining: Money { income - expenses }
    /// Available = remaining − reserved. Savings transfers are also taken out
    /// (see Assumption A1: they are not expenses, but the money is no longer free to spend).
    public var available: Money { remaining - reserved.total - savingsTransfers }
}

public struct TodayAllowance: Hashable, Sendable {
    public let day: Day
    /// Fixed for the whole day: available at 00:00 ÷ days left until payday (today included).
    public let allowance: Money
    public let daysLeft: Int
    public let spentToday: Money
    public var leftToday: Money { allowance - spentToday }
    public var status: SpendingStatus { .of(spent: spentToday, allowance: allowance) }
}

public struct Rollover: Hashable, Sendable {
    /// "وفّرتي X": what is left of today's allowance.
    public let savedToday: Money
    /// "بكرا معك Y": tomorrow's allowance if nothing else is spent today.
    public let tomorrowAllowance: Money?
}

public struct MonthBudget: Hashable, Sendable {
    public let limit: Money
    public let spent: Money
    public let isFromCategoryLimits: Bool
    public var left: Money { limit - spent }
}

/// THE single source of every number in the app. Screens, widgets, notifications and
/// reports must read from here. It never mutates the ledger.
public struct BudgetEngine: Sendable {
    public let ledger: Ledger
    public let calendar: WorkCalendar
    /// "Now" in Amman. Only used to detect a late salary (the month keeps going).
    public let today: Day

    public init(ledger: Ledger, today: Day = .today()) {
        self.ledger = ledger
        self.today = today
        self.calendar = WorkCalendar(work: ledger.work, salary: ledger.salary)
    }

    // MARK: Financial months

    /// The day the salary for financial month M was actually recorded, if it was.
    public func recordedSalaryDay(for month: MonthKey) -> Day? {
        ledger.transactions
            .filter { $0.isSalary && $0.kind == .income && !$0.isPendingConfirmation }
            .filter { salaryMonth(of: $0) == month }
            .map(\.day)
            .min()
    }

    /// Expected payday that opens financial month M (in calendar month M−1).
    public func expectedPayday(opening month: MonthKey) -> Day {
        calendar.expectedPayday(inCalendarMonth: month.previous).to
    }

    /// Financial month M starts on payday, and payday belongs to the new month.
    /// - Salary recorded → its real date.
    /// - Not recorded and the expected payday has not come yet → the expected payday.
    /// - Not recorded and the expected payday has passed (salary late) → the current month
    ///   continues; the new month can start tomorrow at the earliest.
    public func startOfFinancialMonth(_ month: MonthKey) -> Day {
        if let received = recordedSalaryDay(for: month) { return received }
        let expected = expectedPayday(opening: month)
        // Late only while this is the newest month: if a later salary is already recorded,
        // this month simply started on its expected payday.
        if expected <= today && today < expectedPayday(opening: month.next)
            && recordedSalaryDay(for: month.next) == nil {
            return today.adding(days: 1)
        }
        return expected
    }

    /// True when the expected payday has come and no salary is recorded yet
    /// (show the banner "الراتب ما انسجل لسا").
    public var isSalaryLate: Bool {
        let upcoming = financialMonth(of: today).next
        return recordedSalaryDay(for: upcoming) == nil && expectedPayday(opening: upcoming) <= today
    }

    public func endOfFinancialMonth(_ month: MonthKey) -> Day {
        startOfFinancialMonth(month.next).adding(days: -1)
    }

    /// Which financial month a calendar day belongs to.
    public func financialMonth(of day: Day) -> MonthKey {
        let month = day.monthKey
        if day >= startOfFinancialMonth(month.next) { return month.next }
        // A late salary can keep the previous financial month going into this calendar month.
        if day < startOfFinancialMonth(month) { return month.previous }
        return month
    }

    private func salaryMonth(of transaction: Transaction) -> MonthKey {
        transaction.financialMonthOverride ?? calendar.financialMonth(ofSalaryReceivedOn: transaction.day)
    }

    /// Which financial month a transaction counts in.
    public func financialMonth(of transaction: Transaction) -> MonthKey {
        if let override = transaction.financialMonthOverride { return override }
        if transaction.isSalary { return calendar.financialMonth(ofSalaryReceivedOn: transaction.day) }
        if let link = transaction.link {
            switch link {
            case .commitment(_, let month), .jamiyyaInstallment(_, let month), .jamiyyaPayout(_, let month):
                return month
            default:
                break
            }
        }
        return financialMonth(of: transaction.day)
    }

    /// Confirmed transactions of a financial month.
    public func transactions(in month: MonthKey) -> [Transaction] {
        ledger.transactions.filter { !$0.isPendingConfirmation && financialMonth(of: $0) == month }
    }

    // MARK: Workdays & transport

    public func workdays(inFinancialMonth month: MonthKey) -> Int {
        calendar.workdays(from: startOfFinancialMonth(month), to: endOfFinancialMonth(month))
    }

    /// Value of one workday = salary ÷ workdays in the financial month (after days off).
    public func workdayValue(inFinancialMonth month: MonthKey) -> Money? {
        let count = workdays(inFinancialMonth: month)
        guard count > 0 else { return nil }
        return ledger.salary.amount / Decimal(count)
    }

    // MARK: Status derived from links

    public func isCommitmentPaid(_ id: UUID, in month: MonthKey) -> Bool {
        ledger.transactions.contains { !$0.isPendingConfirmation && $0.link == .commitment(id: id, month: month) }
    }

    public func isJamiyyaInstallmentPaid(_ id: UUID, in month: MonthKey) -> Bool {
        ledger.transactions.contains { !$0.isPendingConfirmation && $0.link == .jamiyyaInstallment(id: id, month: month) }
    }

    public func isJamiyyaPayoutReceived(_ id: UUID, in month: MonthKey) -> Bool {
        ledger.transactions.contains { !$0.isPendingConfirmation && $0.link == .jamiyyaPayout(id: id, month: month) }
    }

    // MARK: Debts

    private func paymentTransactions(of debt: Debt) -> [Transaction] {
        ledger.transactions.filter { !$0.isPendingConfirmation && $0.link == .debtPayment(debtID: debt.id) }
    }

    public func paid(_ debt: Debt) -> Money { paymentTransactions(of: debt).map(\.amount).total }

    public func remaining(_ debt: Debt) -> Money { clampedAtZero(debt.amount - paid(debt)) }

    public func paid(_ debt: Debt, in month: MonthKey) -> Money {
        paymentTransactions(of: debt).filter { financialMonth(of: $0) == month }.map(\.amount).total
    }

    /// Planned amount still to pay this month (part of Reserved).
    public func plannedDue(_ debt: Debt, in month: MonthKey) -> Money {
        guard debt.direction == .iOwe else { return 0 }
        let planned = debt.plan[month] ?? 0
        return min(clampedAtZero(planned - paid(debt, in: month)), remaining(debt))
    }

    /// Arrears = what is left of the debt outside this month's plan. A planned amount
    /// that was not paid falls back here automatically when the next month starts.
    public func arrears(_ debt: Debt, in month: MonthKey) -> Money {
        guard debt.direction == .iOwe else { return 0 }
        return clampedAtZero(remaining(debt) - plannedDue(debt, in: month))
    }

    public func totalArrears(in month: MonthKey) -> Money {
        ledger.debts.map { arrears($0, in: month) }.total
    }

    public func totalOwedToMe() -> Money {
        ledger.debts.filter { $0.direction == .owedToMe }.map { remaining($0) }.total
    }

    // MARK: Goals & occasions

    /// Starting amount + deposits + round-ups − withdrawals.
    public func saved(_ goal: Goal) -> Money {
        var total = goal.startingAmount
        for tx in ledger.transactions where !tx.isPendingConfirmation {
            guard let link = tx.link else { continue }
            switch link {
            case .goalDeposit(let id), .roundUp(let id, _):
                if id == goal.id && tx.kind == .savingsTransfer { total += tx.amount }
            case .goalWithdrawal(let id):
                if id == goal.id && tx.kind == .savingsWithdrawal { total -= tx.amount }
            default:
                break
            }
        }
        return total
    }

    /// Monthly amount needed to reach the goal by its deadline (nil without a deadline).
    public func monthlyNeeded(for goal: Goal, from month: MonthKey) -> Money? {
        guard let deadline = goal.deadline else { return nil }
        let monthsLeft = max(1, month.months(to: deadline) + 1)
        return clampedAtZero(goal.target - saved(goal)) / Decimal(monthsLeft)
    }

    public func saved(_ occasion: Occasion) -> Money {
        ledger.transactions.filter {
            !$0.isPendingConfirmation && $0.link == .occasionDeposit(occasionID: occasion.id)
        }.map(\.amount).total
    }

    private func savedBefore(_ occasion: Occasion, month: MonthKey) -> Money {
        ledger.transactions.filter {
            !$0.isPendingConfirmation && $0.link == .occasionDeposit(occasionID: occasion.id)
                && financialMonth(of: $0) < month
        }.map(\.amount).total
    }

    /// Occasions Fund: monthly amount = remaining target ÷ months left until the occasion.
    public func monthlyInstallment(for occasion: Occasion, in month: MonthKey) -> Money {
        let occasionMonth = financialMonth(of: occasion.date)
        guard month <= occasionMonth else { return 0 }
        let monthsLeft = max(1, month.months(to: occasionMonth) + 1)
        return clampedAtZero(occasion.target - savedBefore(occasion, month: month)) / Decimal(monthsLeft)
    }

    // MARK: Month summary

    /// - Parameter asOf: the day the summary is seen from (passed workdays vs remaining workdays).
    public func summary(for month: MonthKey, asOf: Day) -> MonthSummary {
        let start = startOfFinancialMonth(month)
        let end = endOfFinancialMonth(month)
        let txs = transactions(in: month)

        let income = txs.filter { $0.kind == .income }.map(\.amount).total
        let recorded = txs.filter { $0.kind == .expense }.map(\.amount).total
        // Net money moved to savings this month (withdrawals come back to Available).
        let savings = txs.filter { $0.kind == .savingsTransfer }.map(\.amount).total
            - txs.filter { $0.kind == .savingsWithdrawal }.map(\.amount).total

        // Transportation: workdays up to and including `asOf` are spent, the rest is reserved.
        let lastPassed = min(asOf, end)
        let passedDays = lastPassed >= start ? calendar.workdays(from: start, to: lastPassed) : 0
        let firstRemaining = max(asOf.adding(days: 1), start)
        let remainingDays = firstRemaining <= end ? calendar.workdays(from: firstRemaining, to: end) : 0
        let transportSpent = calendar.transport(workdays: passedDays)

        var reserved = Reserved()
        reserved.unpaidCommitments = ledger.commitments
            .filter { $0.isActive(in: month) && !isCommitmentPaid($0.id, in: month) }
            .map(\.amount).total
        reserved.unpaidJamiyya = ledger.jamiyyas
            .filter { $0.isActive(in: month) && !isJamiyyaInstallmentPaid($0.id, in: month) }
            .map(\.monthlyInstallment).total
        reserved.plannedDebts = ledger.debts.map { plannedDue($0, in: month) }.total
        reserved.remainingTransport = calendar.transport(workdays: remainingDays)
        reserved.occasionsInstallments = ledger.occasions.map { occasion in
            let depositedThisMonth = ledger.transactions.filter {
                !$0.isPendingConfirmation && $0.link == .occasionDeposit(occasionID: occasion.id)
                    && financialMonth(of: $0) == month
            }.map(\.amount).total
            return clampedAtZero(monthlyInstallment(for: occasion, in: month) - depositedThisMonth)
        }.total

        return MonthSummary(month: month, startDay: start, endDay: end, income: income,
                            expenses: recorded + transportSpent, transportSpent: transportSpent,
                            savingsTransfers: savings, reserved: reserved)
    }

    // MARK: Today

    /// Days left until payday, today included.
    public func daysLeft(from day: Day) -> Int {
        let month = financialMonth(of: day)
        return max(1, day.days(to: endOfFinancialMonth(month)) + 1)
    }

    public func optionalSpending(on day: Day) -> Money {
        ledger.transactions
            .filter { !$0.isPendingConfirmation && $0.day == day && $0.isOptionalExpense }
            .map(\.amount).total
    }

    /// Today's allowance is computed from the START of the day, so it stays the same all day.
    public func todayAllowance(on day: Day) -> TodayAllowance {
        let month = financialMonth(of: day)
        // Start of day: the ledger WITHOUT today's expenses, savings and payments
        // (so paying a commitment today does not change today's allowance either),
        // and today's workday counts as not yet passed.
        let startOfDay = startOfDayEngine(day).summary(for: month, asOf: day.adding(days: -1))
        let left = daysLeft(from: day)
        let allowance = clampedAtZero(startOfDay.available) / Decimal(left)
        return TodayAllowance(day: day, allowance: allowance, daysLeft: left,
                              spentToday: spentAgainstToday(on: day))
    }

    /// The ledger as it was at 00:00 of `day` (without that day's expenses, savings and payments).
    private func startOfDayEngine(_ day: Day) -> BudgetEngine {
        var startLedger = ledger
        startLedger.transactions.removeAll { $0.day == day && $0.kind != .income }
        return BudgetEngine(ledger: startLedger, today: today)
    }

    /// What counts against today's allowance (A4):
    /// - anything that was RESERVED does not count (commitment, jam'iyya installment,
    ///   the planned part of a debt payment; transport and occasions are never transactions);
    /// - everything else counts, even if it is not optional (a debt payment above the plan,
    ///   a contingency that happened, a transfer to someone);
    /// - transfers to savings never count today (they reduce Available from tomorrow).
    public func spentAgainstToday(on day: Day) -> Money {
        let month = financialMonth(of: day)
        let start = startOfDayEngine(day)
        let expenses = ledger.transactions.filter { !$0.isPendingConfirmation && $0.day == day && $0.kind == .expense }
        var total: Money = 0
        var debtPaymentsToday: [UUID: Money] = [:]
        for tx in expenses {
            switch tx.link {
            case .commitment(let id, let m)?:
                let reserved = ledger.commitments.contains { $0.id == id && $0.isActive(in: m) }
                    && !start.isCommitmentPaid(id, in: m)
                if !reserved { total += tx.amount }
            case .jamiyyaInstallment(let id, let m)?:
                let reserved = ledger.jamiyyas.contains { $0.id == id && $0.isActive(in: m) }
                    && !start.isJamiyyaInstallmentPaid(id, in: m)
                if !reserved { total += tx.amount }
            case .debtPayment(let debtID)?:
                debtPaymentsToday[debtID, default: 0] += tx.amount
            default:
                total += tx.amount
            }
        }
        for (debtID, paidToday) in debtPaymentsToday {
            let planned = ledger.debts.first { $0.id == debtID }.map { start.plannedDue($0, in: month) } ?? 0
            total += clampedAtZero(paidToday - planned)
        }
        return total
    }

    /// Rollover: what's left today stays in Available and rolls into tomorrow.
    public func rollover(on day: Day) -> Rollover {
        let today = todayAllowance(on: day)
        let month = financialMonth(of: day)
        let tomorrow = day.adding(days: 1)
        guard financialMonth(of: tomorrow) == month else {
            return Rollover(savedToday: clampedAtZero(today.leftToday), tomorrowAllowance: nil)
        }
        let availableNow = summary(for: month, asOf: day).available
        let next = clampedAtZero(availableNow) / Decimal(daysLeft(from: tomorrow))
        return Rollover(savedToday: clampedAtZero(today.leftToday), tomorrowAllowance: next)
    }

    // MARK: Budget

    /// Category limit after Austerity Month (only in the month it was set for).
    public func effectiveLimit(for category: String, in month: MonthKey) -> Money? {
        guard let limit = ledger.budget.limits[category] else { return nil }
        guard let cut = ledger.budget.austerity[month] else { return limit }
        return limit * (1 - cut)
    }

    public func spent(in category: String, month: MonthKey) -> Money {
        transactions(in: month).filter { $0.kind == .expense && $0.category == category }.map(\.amount).total
    }

    /// All commitments of a month: commitments, jam'iyya, planned debts, all transport, occasions.
    public func allCommitments(in month: MonthKey) -> Money {
        let commitments = ledger.commitments.filter { $0.isActive(in: month) }.map(\.amount).total
        let jamiyya = ledger.jamiyyas.filter { $0.isActive(in: month) }.map(\.monthlyInstallment).total
        let debts = ledger.debts.filter { $0.direction == .iOwe }.map { $0.plan[month] ?? 0 }.total
        let transport = calendar.transport(workdays: workdays(inFinancialMonth: month))
        let occasions = ledger.occasions.map { monthlyInstallment(for: $0, in: month) }.total
        return commitments + jamiyya + debts + transport + occasions
    }

    /// Budget = sum of category limits; without limits, income − all commitments.
    public func monthBudget(for month: MonthKey) -> MonthBudget {
        let spent = transactions(in: month).filter(\.isOptionalExpense).map(\.amount).total
        let limits = ledger.budget.limits.keys.compactMap { effectiveLimit(for: $0, in: month) }
        if !limits.isEmpty {
            return MonthBudget(limit: limits.total, spent: spent, isFromCategoryLimits: true)
        }
        let income = transactions(in: month).filter { $0.kind == .income }.map(\.amount).total
        return MonthBudget(limit: income - allCommitments(in: month), spent: spent, isFromCategoryLimits: false)
    }

    // MARK: Round-Up Jar

    /// 1.3 → 0.7. Whole amounts → 0.
    public static func roundUpDifference(for amount: Money) -> Money {
        amount.ceilingToWhole - amount
    }
}
