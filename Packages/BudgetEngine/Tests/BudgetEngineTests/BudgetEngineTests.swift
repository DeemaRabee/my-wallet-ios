import XCTest
@testable import BudgetEngine

final class BudgetEngineTests: XCTestCase {

    // MARK: Helpers

    private func d(_ text: String) -> Decimal { .of(text) }

    /// Ledger with the real setup: salary 360 recorded on 29/11/2026 (counts for December).
    private func baseLedger() -> Ledger {
        var ledger = Ledger()
        ledger.transactions.append(Transaction(kind: .income, amount: 360, category: Categories.salary,
                                               day: Day(2026, 11, 29), isSalary: true))
        return ledger
    }

    private func realJamiyya() -> Jamiyya {
        Jamiyya(name: "الجمعية", shareValue: 20, shares: 3, months: 10, startMonth: MonthKey(2026, 12),
                payoutMonths: [MonthKey(2027, 6), MonthKey(2027, 7), MonthKey(2027, 8)])
    }

    // MARK: Required tests (Section 11)

    func testDecember2026Has25WorkdaysAnd87_5Transport() {
        let calendar = WorkCalendar(work: WorkSettings(), salary: SalarySettings())
        let december = MonthKey(2026, 12)
        XCTAssertEqual(calendar.workdays(inCalendarMonth: december), 25)
        XCTAssertEqual(calendar.transport(workdays: 25), d("87.5"))
        let workingSaturdays = Day.range(december.firstDay, december.lastDay)
            .filter { $0.isSaturday && calendar.isWorkday($0) }.map(\.day)
        XCTAssertEqual(workingSaturdays, [5, 19])
        let sundayToThursday = Day.range(december.firstDay, december.lastDay)
            .filter { (1...5).contains($0.weekday) }.count
        XCTAssertEqual(sundayToThursday, 23)
    }

    func testJamiyyaTotals() {
        let jamiyya = realJamiyya()
        XCTAssertEqual(jamiyya.monthlyInstallment, 60)
        XCTAssertEqual(jamiyya.payoutAmount, 200)
        XCTAssertEqual(jamiyya.totalPaid, 600)
        XCTAssertEqual(jamiyya.totalReceived, 600)
        XCTAssertTrue(jamiyya.isActive(in: MonthKey(2027, 9)))
        XCTAssertFalse(jamiyya.isActive(in: MonthKey(2027, 10)))
    }

    func testAllowanceFormulaAndStatusThresholds() {
        let allowance = d("300") / 30
        XCTAssertEqual(allowance, 10)
        XCTAssertEqual(SpendingStatus.of(spent: 7, allowance: allowance), .withinBudget)
        XCTAssertEqual(SpendingStatus.of(spent: 8, allowance: allowance), .nearLimit)
        XCTAssertEqual(SpendingStatus.of(spent: d("7.5"), allowance: allowance), .nearLimit)
        XCTAssertEqual(SpendingStatus.of(spent: 10, allowance: allowance), .nearLimit)
        XCTAssertEqual(SpendingStatus.of(spent: 11, allowance: allowance), .overLimit)
    }

    func testAllowanceFromEngine300Over30Days() {
        // Financial month of Jan 2027: from 30/12/2026 (payday window 29–30 Dec, from = 29)…
        // Build a month where available at start of day = 300 and exactly 30 days are left.
        var ledger = Ledger()
        ledger.work.transportPerWorkday = 0          // isolate the allowance formula
        ledger.transactions.append(Transaction(kind: .income, amount: 300, category: Categories.salary,
                                               day: Day(2026, 11, 29), isSalary: true))
        let engine = BudgetEngine(ledger: ledger)
        // December financial month: 29/11/2026 … 28/12/2026 (payday 29/12). 30 days left on 29/11.
        let day = Day(2026, 11, 29)
        XCTAssertEqual(engine.financialMonth(of: day), MonthKey(2026, 12))
        XCTAssertEqual(engine.endOfFinancialMonth(MonthKey(2026, 12)), Day(2026, 12, 28))
        let today = engine.todayAllowance(on: day)
        XCTAssertEqual(today.daysLeft, 30)
        XCTAssertEqual(today.allowance, 10)
    }

    func testAllowanceDoesNotChangeDuringTheDayButChangesTomorrow() {
        var ledger = baseLedger()
        let day = Day(2026, 12, 1)
        let before = BudgetEngine(ledger: ledger).todayAllowance(on: day)

        ledger.transactions.append(Transaction(kind: .expense, amount: 5, category: "قهوة", day: day))
        let commitment = Commitment(name: "النت", amount: 15, dueDay: 5, startMonth: MonthKey(2026, 12))
        ledger.commitments.append(commitment)
        let withCommitment = BudgetEngine(ledger: ledger).todayAllowance(on: day)
        // Paying the commitment today must not change today's allowance either.
        ledger.transactions.append(Transaction(kind: .expense, amount: 15, category: Categories.commitment,
                                               day: day, link: .commitment(id: commitment.id, month: MonthKey(2026, 12))))
        let after = BudgetEngine(ledger: ledger).todayAllowance(on: day)

        XCTAssertEqual(after.allowance, withCommitment.allowance)
        XCTAssertEqual(after.spentToday, 5)            // the commitment is not optional spending
        XCTAssertNotEqual(before.allowance, withCommitment.allowance) // a NEW commitment does change it

        let tomorrow = BudgetEngine(ledger: ledger).todayAllowance(on: day.adding(days: 1))
        XCTAssertNotEqual(tomorrow.allowance, after.allowance)
    }

    func testRollover() {
        let ledger = baseLedger()
        let day = Day(2026, 12, 1)
        let engine = BudgetEngine(ledger: ledger)
        let rollover = engine.rollover(on: day)
        let today = engine.todayAllowance(on: day)
        XCTAssertEqual(rollover.savedToday, today.allowance)   // nothing spent yet
        XCTAssertNotNil(rollover.tomorrowAllowance)
    }

    func testRoundUpMovesSavingsAndReducesAvailableByTwo() {
        var ledger = baseLedger()
        let goal = Goal(name: "سفرة", kind: .travel, target: 300)
        ledger.goals.append(goal)
        let day = Day(2026, 12, 2)
        let month = MonthKey(2026, 12)
        let before = BudgetEngine(ledger: ledger).summary(for: month, asOf: day).available

        let expense = Transaction(kind: .expense, amount: d("1.3"), category: "قهوة", day: day)
        let difference = BudgetEngine.roundUpDifference(for: expense.amount)
        XCTAssertEqual(difference, d("0.7"))
        ledger.transactions.append(expense)
        ledger.transactions.append(Transaction(kind: .savingsTransfer, amount: difference, category: "ادخار",
                                               day: day, link: .roundUp(goalID: goal.id, sourceTransactionID: expense.id)))
        let engine = BudgetEngine(ledger: ledger)
        XCTAssertEqual(before - engine.summary(for: month, asOf: day).available, 2)
        XCTAssertEqual(engine.saved(goal), d("0.7"))
        XCTAssertEqual(BudgetEngine.roundUpDifference(for: 5), 0)
    }

    func testWhatIfNeverModifiesRealData() {
        var ledger = baseLedger()
        let debt = Debt(direction: .iOwe, person: "خالتي", amount: 100, createdOn: Day(2026, 11, 29),
                        plan: [MonthKey(2026, 12): 40])
        ledger.debts.append(debt)
        let original = ledger
        let engine = BudgetEngine(ledger: ledger)
        let result = engine.simulate([.daysOff([Day(2026, 12, 6)]), .salaryChange(newAmount: 400),
                                      .largeExpense(amount: 100, category: "تسوّق"),
                                      .postponeDebt(debtID: debt.id)], on: Day(2026, 12, 1))
        XCTAssertEqual(engine.ledger, original)
        XCTAssertEqual(ledger, original)
        XCTAssertNotEqual(result.before.available, result.after.available)
    }

    func testUnpaidPlannedDebtReturnsToArrearsNextMonth() {
        var ledger = baseLedger()
        let debt = Debt(direction: .iOwe, person: "خالتي", amount: 100, createdOn: Day(2026, 11, 29),
                        plan: [MonthKey(2026, 12): 40])
        ledger.debts.append(debt)
        let engine = BudgetEngine(ledger: ledger)
        XCTAssertEqual(engine.plannedDue(debt, in: MonthKey(2026, 12)), 40)
        XCTAssertEqual(engine.arrears(debt, in: MonthKey(2026, 12)), 60)
        // Not paid → January: nothing planned, everything back in arrears.
        XCTAssertEqual(engine.plannedDue(debt, in: MonthKey(2027, 1)), 0)
        XCTAssertEqual(engine.arrears(debt, in: MonthKey(2027, 1)), 100)
    }

    func testAusterityMonthRestoresLimitsNextMonth() {
        var ledger = baseLedger()
        ledger.budget.limits = ["أكل وشرب": 60, "قهوة": 20]
        ledger.budget.austerity = [MonthKey(2026, 12): d("0.25")]
        let engine = BudgetEngine(ledger: ledger)
        XCTAssertEqual(engine.effectiveLimit(for: "أكل وشرب", in: MonthKey(2026, 12)), 45)
        XCTAssertEqual(engine.effectiveLimit(for: "أكل وشرب", in: MonthKey(2027, 1)), 60)
        XCTAssertEqual(engine.monthBudget(for: MonthKey(2026, 12)).limit, 60)
        XCTAssertEqual(engine.monthBudget(for: MonthKey(2027, 1)).limit, 80)
    }

    func testSalaryOn27thCountsForNextFinancialMonth() {
        var ledger = Ledger()
        ledger.transactions.append(Transaction(kind: .income, amount: 360, category: Categories.salary,
                                               day: Day(2027, 1, 27), isSalary: true))
        let engine = BudgetEngine(ledger: ledger)
        XCTAssertEqual(engine.financialMonth(of: ledger.transactions[0]), MonthKey(2027, 2))
        // The financial month of February starts on the day that salary arrived.
        XCTAssertEqual(engine.startOfFinancialMonth(MonthKey(2027, 2)), Day(2027, 1, 27))
        XCTAssertEqual(engine.financialMonth(of: Day(2027, 1, 27)), MonthKey(2027, 2))
        XCTAssertEqual(engine.financialMonth(of: Day(2027, 1, 26)), MonthKey(2027, 1))
    }

    // MARK: Edge cases (Section 10.11)

    func testPaydayOnFridayAndSaturdayMovesToThursdayOrSunday() {
        let calendar = WorkCalendar(work: WorkSettings(), salary: SalarySettings())
        // January 2027: 29 = Friday, 30 = Saturday, 31 = Sunday (same month).
        XCTAssertEqual(calendar.expectedPayday(inCalendarMonth: MonthKey(2027, 1)),
                       PaydayWindow(from: Day(2027, 1, 28), to: Day(2027, 1, 31)))
        // September 2028 (30 days): 29 = Friday, 30 = Saturday, the Sunday after is in October.
        XCTAssertEqual(calendar.expectedPayday(inCalendarMonth: MonthKey(2028, 9)),
                       PaydayWindow(from: Day(2028, 9, 28), to: Day(2028, 9, 28)))
        // A normal month: November 2026, 29 = Sunday, 30 = Monday.
        XCTAssertEqual(calendar.expectedPayday(inCalendarMonth: MonthKey(2026, 11)),
                       PaydayWindow(from: Day(2026, 11, 29), to: Day(2026, 11, 30)))
    }

    func testTwentyEightDayMonth() {
        let calendar = WorkCalendar(work: WorkSettings(), salary: SalarySettings())
        // February 2027 has 28 days; 28 = Sunday → payday on the 28th.
        XCTAssertEqual(calendar.expectedPayday(inCalendarMonth: MonthKey(2027, 2)),
                       PaydayWindow(from: Day(2027, 2, 28), to: Day(2027, 2, 28)))
    }

    func testPartialDebtPayment() {
        var ledger = baseLedger()
        let debt = Debt(direction: .iOwe, person: "خالتي", amount: 100, createdOn: Day(2026, 11, 29),
                        plan: [MonthKey(2026, 12): 40])
        ledger.debts.append(debt)
        ledger.transactions.append(Transaction(kind: .expense, amount: 10, category: Categories.debtRepayment,
                                               day: Day(2026, 12, 3), link: .debtPayment(debtID: debt.id)))
        let engine = BudgetEngine(ledger: ledger)
        XCTAssertEqual(engine.paid(debt), 10)
        XCTAssertEqual(engine.remaining(debt), 90)
        XCTAssertEqual(engine.plannedDue(debt, in: MonthKey(2026, 12)), 30)
        XCTAssertEqual(engine.arrears(debt, in: MonthKey(2026, 12)), 60)
    }

    func testDayOffOnPastDayReducesTransportSpent() {
        var ledger = baseLedger()
        let month = MonthKey(2026, 12)
        let asOf = Day(2026, 12, 10)
        let before = BudgetEngine(ledger: ledger).summary(for: month, asOf: asOf)
        ledger.work.overrides[Day(2026, 12, 3)] = .dayOff   // a Thursday in the past
        let after = BudgetEngine(ledger: ledger).summary(for: month, asOf: asOf)
        XCTAssertEqual(before.transportSpent - after.transportSpent, d("3.5"))
        XCTAssertEqual(after.reserved.remainingTransport, before.reserved.remainingTransport)
    }

    func testWorkdayValueAndPriceInWorkdays() {
        let engine = BudgetEngine(ledger: baseLedger())
        let month = MonthKey(2026, 12)
        // Financial December: 29/11 … 28/12/2026 → 24 workdays (Sunday 29/11 counts).
        XCTAssertEqual(engine.workdays(inFinancialMonth: month), 24)
        XCTAssertEqual(engine.workdayValue(inFinancialMonth: month), 15)
        XCTAssertEqual(engine.priceInWorkdays(45, on: Day(2026, 12, 1)), 3)
    }

    func testPendingTransactionsAreIgnored() {
        var ledger = baseLedger()
        let month = MonthKey(2026, 12)
        let day = Day(2026, 12, 2)
        let before = BudgetEngine(ledger: ledger).summary(for: month, asOf: day).available
        ledger.transactions.append(Transaction(kind: .expense, amount: 50, category: "تسوّق", day: day,
                                               isPendingConfirmation: true))
        XCTAssertEqual(BudgetEngine(ledger: ledger).summary(for: month, asOf: day).available, before)
    }

    func testDeletingGoalKeepsMoneyAccounted() {
        // Deposits are transactions, so removing the goal does not make the money "free" again.
        var ledger = baseLedger()
        let goal = Goal(name: "طوارئ", kind: .emergency, target: 100)
        ledger.goals.append(goal)
        ledger.transactions.append(Transaction(kind: .savingsTransfer, amount: 20, category: "ادخار",
                                               day: Day(2026, 12, 2), link: .goalDeposit(goalID: goal.id)))
        let month = MonthKey(2026, 12)
        let day = Day(2026, 12, 3)
        let withGoal = BudgetEngine(ledger: ledger).summary(for: month, asOf: day).available
        ledger.goals.removeAll()
        XCTAssertEqual(BudgetEngine(ledger: ledger).summary(for: month, asOf: day).available, withGoal)
    }

    func testMoneyFormatting() {
        XCTAssertEqual(MoneyFormat.plain(d("87.500")), "87.5")
        XCTAssertEqual(MoneyFormat.plain(360), "360")
        XCTAssertEqual(MoneyFormat.plain(d("12.345")), "12.35")
    }

    func testBackupRoundTrip() throws {
        var ledger = baseLedger()
        ledger.jamiyyas.append(realJamiyya())
        ledger.work.overrides[Day(2026, 12, 25)] = .dayOff
        let data = try JSONEncoder().encode(ledger)
        let decoded = try JSONDecoder().decode(Ledger.self, from: data)
        XCTAssertEqual(decoded, ledger)
    }
}
