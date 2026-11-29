import Foundation

/// The single calendar used everywhere: Gregorian, Asia/Amman, week starts on Sunday.
public enum AmmanCalendar {
    public static let timeZone = TimeZone(identifier: "Asia/Amman")!

    public static let gregorian: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = 1 // Sunday
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }()
}

/// A calendar day in Amman (no time, no time-zone drift). A "day" starts at 00:00 Amman time.
public struct Day: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(_ year: Int, _ month: Int, _ day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(date: Date) {
        let parts = AmmanCalendar.gregorian.dateComponents([.year, .month, .day], from: date)
        self.init(parts.year!, parts.month!, parts.day!)
    }

    /// Today in Amman.
    public static func today(now: Date = Date()) -> Day { Day(date: now) }

    /// 00:00 of this day, Amman time.
    public var startDate: Date {
        AmmanCalendar.gregorian.date(from: DateComponents(year: year, month: month, day: day))!
    }

    public var monthKey: MonthKey { MonthKey(year, month) }

    /// 1 = Sunday, 2 = Monday, 3 = Tuesday, 4 = Wednesday, 5 = Thursday, 6 = Friday, 7 = Saturday.
    public var weekday: Int { AmmanCalendar.gregorian.component(.weekday, from: startDate) }

    public var isFriday: Bool { weekday == 6 }
    public var isSaturday: Bool { weekday == 7 }
    public var isWeekend: Bool { isFriday || isSaturday }

    public func adding(days: Int) -> Day {
        // Use noon to stay clear of any DST edge (Jordan no longer uses DST, but be safe).
        let noon = AmmanCalendar.gregorian.date(byAdding: .hour, value: 12, to: startDate)!
        let moved = AmmanCalendar.gregorian.date(byAdding: .day, value: days, to: noon)!
        return Day(date: moved)
    }

    /// Whole days from self to `other` (positive when `other` is later).
    public func days(to other: Day) -> Int {
        let from = AmmanCalendar.gregorian.date(byAdding: .hour, value: 12, to: startDate)!
        let to = AmmanCalendar.gregorian.date(byAdding: .hour, value: 12, to: other.startDate)!
        return AmmanCalendar.gregorian.dateComponents([.day], from: from, to: to).day!
    }

    public static func < (lhs: Day, rhs: Day) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    public var description: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// Every day from `from` to `to`, both included. Empty when `to < from`.
    public static func range(_ from: Day, _ to: Day) -> [Day] {
        guard from <= to else { return [] }
        var result: [Day] = []
        var cursor = from
        while cursor <= to {
            result.append(cursor)
            cursor = cursor.adding(days: 1)
        }
        return result
    }
}

/// A calendar month, e.g. 2026-12. Also used as the key of a FINANCIAL month
/// (financial month "December" = the month whose salary arrives at the end of November).
public struct MonthKey: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int

    public init(_ year: Int, _ month: Int) {
        precondition((1...12).contains(month), "month must be 1...12")
        self.year = year
        self.month = month
    }

    public func adding(months: Int) -> MonthKey {
        let index = year * 12 + (month - 1) + months
        let newYear = index >= 0 ? index / 12 : (index - 11) / 12
        return MonthKey(newYear, index - newYear * 12 + 1)
    }

    /// Number of months from self to `other`.
    public func months(to other: MonthKey) -> Int {
        (other.year * 12 + other.month) - (year * 12 + month)
    }

    public var numberOfDays: Int {
        AmmanCalendar.gregorian.range(of: .day, in: .month, for: firstDay.startDate)!.count
    }

    public var firstDay: Day { Day(year, month, 1) }
    public var lastDay: Day { Day(year, month, numberOfDays) }
    public var previous: MonthKey { adding(months: -1) }
    public var next: MonthKey { adding(months: 1) }

    public static func < (lhs: MonthKey, rhs: MonthKey) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }

    public var description: String { String(format: "%04d-%02d", year, month) }
}
