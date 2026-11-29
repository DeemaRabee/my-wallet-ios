import Foundation

/// The window in which the salary is expected (one day, or "Thursday … Sunday").
public struct PaydayWindow: Hashable, Sendable {
    public let from: Day
    public let to: Day
}

/// Work schedule, transportation and payday rules (Section 4: Salary, Work & Transportation).
public struct WorkCalendar: Sendable {
    public let work: WorkSettings
    public let salary: SalarySettings

    public init(work: WorkSettings, salary: SalarySettings) {
        self.work = work
        self.salary = salary
    }

    // MARK: Workdays

    /// Sunday–Thursday, plus every other Saturday counted from the first working Saturday.
    public func isScheduledWorkday(_ day: Day) -> Bool {
        switch day.weekday {
        case 1...5: return true                       // Sunday ... Thursday
        case 7:                                         // Saturday
            let weeks = work.firstWorkingSaturday.days(to: day) / 7
            return weeks % 2 == 0
        default: return false                          // Friday
        }
    }

    /// A workday after applying the start of counting and the user's overrides (day off / extra workday).
    public func isWorkday(_ day: Day) -> Bool {
        guard day >= work.countingStarts else { return false }
        if let override = work.overrides[day] { return override == .workday }
        return isScheduledWorkday(day)
    }

    /// Number of workdays from `from` to `to`, both included.
    public func workdays(from: Day, to: Day) -> Int {
        Day.range(from, to).filter(isWorkday).count
    }

    public func workdays(inCalendarMonth month: MonthKey) -> Int {
        workdays(from: month.firstDay, to: month.lastDay)
    }

    public func transport(workdays count: Int) -> Money {
        work.transportPerWorkday * Decimal(count)
    }

    // MARK: Payday

    /// Expected payday of a calendar month: the 29th or 30th. If neither is a working
    /// banking day (Friday, Saturday or a marked day off), it moves to the Thursday before
    /// or the Sunday after, but stays in the same month; if that Sunday is in the next
    /// month, only the Thursday before is used.
    public func expectedPayday(inCalendarMonth month: MonthKey) -> PaydayWindow {
        let length = month.numberOfDays
        var candidates = salary.expectedDays.filter { $0 <= length }.map { Day(month.year, month.month, $0) }
        if candidates.isEmpty { candidates = [month.lastDay] }

        let isBankingDay: (Day) -> Bool = { day in
            !day.isWeekend && self.work.overrides[day] != .dayOff
        }
        let open = candidates.filter(isBankingDay)
        if let first = open.first, let last = open.last {
            return PaydayWindow(from: first, to: last)
        }

        var thursday = candidates[0]
        while !(thursday.weekday == 5 && isBankingDay(thursday)) { thursday = thursday.adding(days: -1) }

        var sunday = candidates[0]
        while sunday.monthKey == month && !(sunday.weekday == 1 && isBankingDay(sunday)) {
            sunday = sunday.adding(days: 1)
        }
        if sunday.monthKey == month {
            return PaydayWindow(from: thursday, to: sunday)
        }
        return PaydayWindow(from: thursday, to: thursday)
    }

    /// Salary received on the 25th or later counts for the NEXT financial month.
    public func financialMonth(ofSalaryReceivedOn day: Day) -> MonthKey {
        day.day >= salary.nextMonthFromDay ? day.monthKey.next : day.monthKey
    }
}
