import XCTest
@testable import BudgetEngine

final class BudgetEngineTests: XCTestCase {

    // MARK: Helpers

    private func d(_ text: String) -> Decimal { .of(text) }

    /// Every engine in the tests gets an explicit "today", so results never depend on the run date.
    private func engine(_ ledger: Ledger, today: Day = Day(2026, 12, 1)) -> BudgetEngine {
        BudgetEngine(ledger: ledger, today: today)
    }

    /// Ledger with the real setup: payday on the 30th, salary 360 recorded on 30/11/2026 (counts for December).
    private func baseLedger() -> Ledger {
        var ledger = Ledger()
        ledger.salary.expectedDay = 30
        ledger.transactions.append(Transaction(kind: .income, amount: 360, category: Categories.salary,
                                               day: Day(2026, 11, 30), isSalary: true))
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
        ledger.salary.expectedDay = 29
        ledger.work.transportPerWorkday = 0          // isolate the allowance formula
        ledger.transactions.append(Transaction(kind: .income, amount: 300, category: Categories.salary,
                                               day: Day(2026, 11, 29), isSalary: true))
        let engine = engine(ledger, today: Day(2026, 11, 29))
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
        let before = engine(ledger).todayAllowance(on: day)

        ledger.transactions.append(Transaction(kind: .expense, amount: 5, category: "قهوة", day: day))
        let commitment = Commitment(name: "النت", amount: 15, dueDay: 5, startMonth: MonthKey(2026, 12))
        ledger.commitments.append(commitment)
        let withCommitment = engine(ledger).todayAllowance(on: day)
        // Paying the commitment today must not change today's allowance either.
        ledger.transactions.append(Transaction(kind: .expense, amount: 15, category: Categories.commitment,
                                               day: day, link: .commitment(id: commitment.id, month: MonthKey(2026, 12))))
        let after = engine(ledger).todayAllowance(on: day)

        XCTAssertEqual(after.allowance, withCommitment.allowance)
        XCTAssertEqual(after.spentToday, 5)            // the commitment is not optional spending
        XCTAssertNotEqual(before.allowance, withCommitment.allowance) // a NEW commitment does change it

        let tomorrow = engine(ledger).todayAllowance(on: day.adding(days: 1))
        XCTAssertNotEqual(tomorrow.allowance, after.allowance)
    }

    func testRollover() {
        let ledger = baseLedger()
        let day = Day(2026, 12, 1)
        let engine = engine(ledger)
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
        let before = engine(ledger).summary(for: month, asOf: day).available

        let expense = Transaction(kind: .expense, amount: d("1.3"), category: "قهوة", day: day)
        let difference = BudgetEngine.roundUpDifference(for: expense.amount)
        XCTAssertEqual(difference, d("0.7"))
        ledger.transactions.append(expense)
        ledger.transactions.append(Transaction(kind: .savingsTransfer, amount: difference, category: "ادخار",
                                               day: day, link: .roundUp(goalID: goal.id, sourceTransactionID: expense.id)))
        let engine = engine(ledger)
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
        let engine = engine(ledger)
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
        let engine = engine(ledger)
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
        let engine = engine(ledger)
        XCTAssertEqual(engine.effectiveLimit(for: "أكل وشرب", in: MonthKey(2026, 12)), 45)
        XCTAssertEqual(engine.effectiveLimit(for: "أكل وشرب", in: MonthKey(2027, 1)), 60)
        XCTAssertEqual(engine.monthBudget(for: MonthKey(2026, 12)).limit, 60)
        XCTAssertEqual(engine.monthBudget(for: MonthKey(2027, 1)).limit, 80)
    }

    func testSalaryOn27thCountsForNextFinancialMonth() {
        var ledger = Ledger()
        ledger.transactions.append(Transaction(kind: .income, amount: 360, category: Categories.salary,
                                               day: Day(2027, 1, 27), isSalary: true))
        let engine = engine(ledger, today: Day(2027, 1, 27))
        XCTAssertEqual(engine.financialMonth(of: ledger.transactions[0]), MonthKey(2027, 2))
        // The financial month of February starts on the day that salary arrived.
        XCTAssertEqual(engine.startOfFinancialMonth(MonthKey(2027, 2)), Day(2027, 1, 27))
        XCTAssertEqual(engine.financialMonth(of: Day(2027, 1, 27)), MonthKey(2027, 2))
        XCTAssertEqual(engine.financialMonth(of: Day(2027, 1, 26)), MonthKey(2027, 1))
    }

    // MARK: Edge cases (Section 10.11)

    func testPaydayOnFridayAndSaturdayMovesToThursdayOrSunday() {
        let calendar = WorkCalendar(work: WorkSettings(), salary: SalarySettings())
        // Payday setting = 30. January 2027: 30 = Saturday → Thursday 28 … Sunday 31 (same month).
        XCTAssertEqual(calendar.expectedPayday(inCalendarMonth: MonthKey(2027, 1)),
                       PaydayWindow(from: Day(2027, 1, 28), to: Day(2027, 1, 31)))
        // September 2028: 30 = Saturday and the Sunday after is in October → Thursday 28 only.
        XCTAssertEqual(calendar.expectedPayday(inCalendarMonth: MonthKey(2028, 9)),
                       PaydayWindow(from: Day(2028, 9, 28), to: Day(2028, 9, 28)))
        // A normal month: November 2026, the 30th is a Monday.
        XCTAssertEqual(calendar.expectedPayday(inCalendarMonth: MonthKey(2026, 11)),
                       PaydayWindow(from: Day(2026, 11, 30), to: Day(2026, 11, 30)))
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
        let engine = engine(ledger)
        XCTAssertEqual(engine.paid(debt), 10)
        XCTAssertEqual(engine.remaining(debt), 90)
        XCTAssertEqual(engine.plannedDue(debt, in: MonthKey(2026, 12)), 30)
        XCTAssertEqual(engine.arrears(debt, in: MonthKey(2026, 12)), 60)
    }

    func testDayOffOnPastDayReducesTransportSpent() {
        var ledger = baseLedger()
        let month = MonthKey(2026, 12)
        let asOf = Day(2026, 12, 10)
        let before = engine(ledger).summary(for: month, asOf: asOf)
        ledger.work.overrides[Day(2026, 12, 3)] = .dayOff   // a Thursday in the past
        let after = engine(ledger).summary(for: month, asOf: asOf)
        XCTAssertEqual(before.transportSpent - after.transportSpent, d("3.5"))
        XCTAssertEqual(after.reserved.remainingTransport, before.reserved.remainingTransport)
    }

    func testWorkdayValueAndPriceInWorkdays() {
        let engine = BudgetEngine(ledger: baseLedger())
        let month = MonthKey(2026, 12)
        // Financial December: 30/11 … 29/12/2026 → 24 workdays.
        XCTAssertEqual(engine.workdays(inFinancialMonth: month), 24)
        XCTAssertEqual(engine.workdayValue(inFinancialMonth: month), 15)
        XCTAssertEqual(engine.priceInWorkdays(45, on: Day(2026, 12, 1)), 3)
    }

    func testPendingTransactionsAreIgnored() {
        var ledger = baseLedger()
        let month = MonthKey(2026, 12)
        let day = Day(2026, 12, 2)
        let before = engine(ledger).summary(for: month, asOf: day).available
        ledger.transactions.append(Transaction(kind: .expense, amount: 50, category: "تسوّق", day: day,
                                               isPendingConfirmation: true))
        XCTAssertEqual(engine(ledger).summary(for: month, asOf: day).available, before)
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
        let withGoal = engine(ledger).summary(for: month, asOf: day).available
        ledger.goals.removeAll()
        XCTAssertEqual(engine(ledger).summary(for: month, asOf: day).available, withGoal)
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
    // MARK: Clarifications A1–A5

    func testFinancialMonthDecemberHas24WorkdaysAnd84Transport() {
        let engine = engine(baseLedger())
        let december = MonthKey(2026, 12)
        XCTAssertEqual(engine.startOfFinancialMonth(december), Day(2026, 11, 30))
        XCTAssertEqual(engine.endOfFinancialMonth(december), Day(2026, 12, 29))   // next payday 30/12
        let workdays = Day.range(Day(2026, 11, 30), Day(2026, 12, 29)).filter(engine.calendar.isWorkday)
        let expected = [Day(2026, 11, 30), Day(2026, 12, 1), Day(2026, 12, 2), Day(2026, 12, 3), Day(2026, 12, 5)]
            + (6...10).map { Day(2026, 12, $0) } + (13...17).map { Day(2026, 12, $0) } + [Day(2026, 12, 19)]
            + (20...24).map { Day(2026, 12, $0) } + (27...29).map { Day(2026, 12, $0) }
        XCTAssertEqual(workdays, expected)
        XCTAssertEqual(engine.workdays(inFinancialMonth: december), 24)
        XCTAssertEqual(engine.calendar.transport(workdays: 24), 84)
        // Payday itself belongs to the new month; "days until payday" stops the day before.
        XCTAssertEqual(engine.financialMonth(of: Day(2026, 11, 30)), december)
        XCTAssertEqual(engine.financialMonth(of: Day(2026, 11, 29)), MonthKey(2026, 11))
        XCTAssertEqual(engine.daysLeft(from: Day(2026, 12, 29)), 1)
        XCTAssertEqual(engine.daysLeft(from: Day(2026, 12, 1)), 29)
    }

    func testSalaryTwoDaysLateKeepsTheMonthGoingWithValidNumbers() {
        var ledger = baseLedger()
        ledger.commitments.append(Commitment(name: "النت", amount: 15, dueDay: 5, startMonth: MonthKey(2026, 12)))
        // January salary expected on 30/12/2026; today is 01/01/2027 and nothing is recorded.
        let late = engine(ledger, today: Day(2027, 1, 1))
        XCTAssertTrue(late.isSalaryLate)
        XCTAssertEqual(late.financialMonth(of: Day(2027, 1, 1)), MonthKey(2026, 12))
        XCTAssertEqual(late.daysLeft(from: Day(2027, 1, 1)), 1)
        let today = late.todayAllowance(on: Day(2027, 1, 1))
        XCTAssertGreaterThanOrEqual(today.allowance, 0)
        XCTAssertEqual(today.daysLeft, 1)
        _ = late.rollover(on: Day(2027, 1, 1))
        _ = late.summary(for: MonthKey(2026, 12), asOf: Day(2027, 1, 1))

        // The salary arrives that day: the new month starts on the real date.
        ledger.transactions.append(Transaction(kind: .income, amount: 360, category: Categories.salary,
                                               day: Day(2027, 1, 1), isSalary: true))
        let arrived = engine(ledger, today: Day(2027, 1, 1))
        XCTAssertFalse(arrived.isSalaryLate)
        XCTAssertEqual(arrived.financialMonth(of: Day(2027, 1, 1)), MonthKey(2027, 1))
        XCTAssertEqual(arrived.endOfFinancialMonth(MonthKey(2026, 12)), Day(2026, 12, 31))
    }

    func testOnlyUnreservedSpendingCountsAgainstToday() {
        var ledger = baseLedger()
        let day = Day(2026, 12, 3)
        let month = MonthKey(2026, 12)
        let commitment = Commitment(name: "النت", amount: 15, dueDay: 3, startMonth: month)
        let debt = Debt(direction: .iOwe, person: "خالتي", amount: 100, createdOn: Day(2026, 11, 30), plan: [month: 40])
        let goal = Goal(name: "سفرة", kind: .travel, target: 300)
        ledger.commitments.append(commitment)
        ledger.debts.append(debt)
        ledger.goals.append(goal)
        let before = engine(ledger).todayAllowance(on: day)

        ledger.transactions += [
            Transaction(kind: .expense, amount: 15, category: Categories.commitment, day: day,
                        link: .commitment(id: commitment.id, month: month)),               // reserved → 0
            Transaction(kind: .expense, amount: 50, category: Categories.debtRepayment, day: day,
                        link: .debtPayment(debtID: debt.id)),                               // 40 planned → 10 counts
            Transaction(kind: .expense, amount: 20, category: Categories.contingency, day: day), // not reserved → 20
            Transaction(kind: .savingsTransfer, amount: 25, category: "ادخار", day: day,
                        link: .goalDeposit(goalID: goal.id))                                // savings → 0 today
        ]
        let after = engine(ledger).todayAllowance(on: day)
        XCTAssertEqual(after.spentToday, 30)
        XCTAssertEqual(after.allowance, before.allowance)
        // From tomorrow the deposit reduces Available.
        let summary = engine(ledger).summary(for: month, asOf: day)
        XCTAssertEqual(summary.savingsTransfers, 25)
    }

    func testGoalDepositIsNotBudgetOrCategorySpending() {
        var ledger = baseLedger()
        let goal = Goal(name: "طوارئ", kind: .emergency, target: 100)
        ledger.goals.append(goal)
        ledger.budget.limits = ["ادخار": 50, "قهوة": 20]
        ledger.transactions.append(Transaction(kind: .savingsTransfer, amount: 30, category: "ادخار",
                                               day: Day(2026, 12, 2), link: .goalDeposit(goalID: goal.id)))
        let engine = engine(ledger)
        XCTAssertEqual(engine.spent(in: "ادخار", month: MonthKey(2026, 12)), 0)
        XCTAssertEqual(engine.monthBudget(for: MonthKey(2026, 12)).spent, 0)
    }

    func testWithdrawingFromAGoalReturnsMoneyToAvailable() {
        var ledger = baseLedger()
        let goal = Goal(name: "سفرة", kind: .travel, target: 300)
        ledger.goals.append(goal)
        let day = Day(2026, 12, 4)
        let month = MonthKey(2026, 12)
        ledger.transactions.append(Transaction(kind: .savingsTransfer, amount: 40, category: "ادخار",
                                               day: Day(2026, 12, 2), link: .goalDeposit(goalID: goal.id)))
        let withDeposit = engine(ledger).summary(for: month, asOf: day).available
        ledger.transactions.append(engine(ledger).withdrawal(from: goal, amount: 15, on: day))
        let afterWithdrawal = engine(ledger)
        XCTAssertEqual(afterWithdrawal.summary(for: month, asOf: day).available - withDeposit, 15)
        XCTAssertEqual(afterWithdrawal.saved(goal), 25)
    }

    func testDeletingAGoalWithMoneyLetsHerChooseWhereItGoes() {
        var ledger = baseLedger()
        let travel = Goal(name: "سفرة", kind: .travel, target: 300)
        let phone = Goal(name: "جوال", kind: .purchase, target: 400, startingAmount: 10)
        ledger.goals = [travel, phone]
        ledger.transactions.append(Transaction(kind: .savingsTransfer, amount: 40, category: "ادخار",
                                               day: Day(2026, 12, 2), link: .goalDeposit(goalID: travel.id)))
        let day = Day(2026, 12, 4)
        let month = MonthKey(2026, 12)
        let base = engine(ledger)
        let availableBefore = base.summary(for: month, asOf: day).available

        let toAvailable = engine(base.ledgerRemovingGoal(travel.id, moneyTo: .available, on: day))
        XCTAssertEqual(toAvailable.summary(for: month, asOf: day).available - availableBefore, 40)
        XCTAssertFalse(toAvailable.ledger.goals.contains { $0.id == travel.id })

        let toPhone = engine(base.ledgerRemovingGoal(travel.id, moneyTo: .goal(phone.id), on: day))
        XCTAssertEqual(toPhone.saved(phone), 50)
        XCTAssertEqual(toPhone.summary(for: month, asOf: day).available, availableBefore)
        XCTAssertEqual(base.ledger, ledger)   // the original is untouched
    }

    func testStreakStartsOnInstallDayAndTodayIsInProgress() {
        var ledger = baseLedger()
        ledger.installedOn = Day(2026, 12, 1)
        ledger.transactions.append(Transaction(kind: .expense, amount: 3, category: "قهوة", day: Day(2026, 11, 30)))
        ledger.transactions.append(Transaction(kind: .expense, amount: 15, category: Categories.commitment,
                                               day: Day(2026, 12, 2)))
        ledger.transactions.append(Transaction(kind: .expense, amount: 4, category: "قهوة", day: Day(2026, 12, 5)))
        let streak = engine(ledger).noSpendStreak(upTo: Day(2026, 12, 5))
        // 1, 2 (commitment does not break it), 3, 4 → 4 days; 30/11 is before install; today is in progress.
        XCTAssertEqual(streak.current, 4)
        XCTAssertEqual(streak.best, 4)
        XCTAssertTrue(streak.todayHasOptionalSpending)
        let tomorrow = engine(ledger).noSpendStreak(upTo: Day(2026, 12, 6))
        XCTAssertEqual(tomorrow.current, 0)
        XCTAssertEqual(tomorrow.best, 4)
    }

    func testBackupKeepsOnlyTheLastFour() {
        let names = ["MyWallet-Backup-2026-11-01-0900.json", "MyWallet-Backup-2026-11-08-0900.json",
                     "MyWallet-Backup-2026-11-15-0900.json", "MyWallet-Backup-2026-11-22-0900.json",
                     "MyWallet-Backup-2026-11-29-0900.json", "notes.txt"]
        XCTAssertEqual(BackupPolicy.filesToDelete(from: names), ["MyWallet-Backup-2026-11-01-0900.json"])
        XCTAssertTrue(BackupPolicy.isReminderDue(lastBackup: Day(2026, 11, 22), today: Day(2026, 11, 29)))
        XCTAssertFalse(BackupPolicy.isReminderDue(lastBackup: Day(2026, 11, 25), today: Day(2026, 11, 29)))
        XCTAssertTrue(BackupPolicy.fileName(for: Day(2026, 11, 29).startDate).hasPrefix("MyWallet-Backup-2026-11-29-0000"))
    }
}
