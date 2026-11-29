import Foundation

// Plain value types that describe ALL of the user's data.
// The app stores them with SwiftData (see App/Data), converts them to a `Ledger`
// snapshot, and hands that snapshot to `BudgetEngine`. Because `Ledger` is a value
// type, the What-If Simulator can change a copy freely without touching real data.

public enum Categories {
    public static let salary = "راتب"
    public static let extraIncome = "إضافي"
    public static let gift = "حد أعطاني"
    public static let jamiyya = "جمعية"
    public static let debtCollected = "استرداد دين"
    public static let commitment = "التزامات"
    public static let debtRepayment = "سداد دين"
    public static let transfer = "تحويل"
    public static let contingency = "احتياط"
    public static let other = "غير"

    /// Default optional spending categories (budget limits apply to these).
    public static let spending = ["أكل وشرب", "قهوة", "مواصلات زيادة", "تسوّق", "طلعات",
                                  "عناية وجمال", "لبس", "فواتير", "صحة", "هدايا", "بيت",
                                  transfer, contingency, other]

    /// Fixed expenses: already planned, so they never count as "optional" spending,
    /// never break a no-spend day and are not part of the category budget.
    public static let fixed: Set<String> = [commitment, jamiyya, debtRepayment]
}

public enum TransactionKind: String, Codable, Sendable {
    case income
    case expense
    /// Money moved into a goal / occasion / round-up jar. NOT an expense,
    /// not part of the budget, but it is no longer available to spend.
    case savingsTransfer
    /// Money taken back out of a goal: it returns to Available.
    case savingsWithdrawal
}

public enum Mood: String, Codable, Sendable, CaseIterable {
    case bored, happy, tired, stressed, normal
}

/// What a transaction was created for. Status such as "commitment paid this month"
/// is DERIVED from these links, so undoing = deleting the transaction.
public enum TransactionLink: Codable, Hashable, Sendable {
    case commitment(id: UUID, month: MonthKey)
    case jamiyyaInstallment(id: UUID, month: MonthKey)
    case jamiyyaPayout(id: UUID, month: MonthKey)
    case debtPayment(debtID: UUID)
    case loanGiven(debtID: UUID)
    case goalDeposit(goalID: UUID)
    case goalWithdrawal(goalID: UUID)
    case occasionDeposit(occasionID: UUID)
    case roundUp(goalID: UUID, sourceTransactionID: UUID)
    case contingency(id: UUID)
    case wishlist(id: UUID)
}

public struct Transaction: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var kind: TransactionKind
    public var amount: Money
    public var category: String
    public var note: String
    public var day: Day
    public var isSalary: Bool
    /// From bank messages / receipt scans: ignored by every calculation until confirmed.
    public var isPendingConfirmation: Bool
    public var link: TransactionLink?
    public var mood: Mood?
    /// Optional manual override of the financial month.
    public var financialMonthOverride: MonthKey?

    public init(id: UUID = UUID(), kind: TransactionKind, amount: Money, category: String,
                note: String = "", day: Day, isSalary: Bool = false,
                isPendingConfirmation: Bool = false, link: TransactionLink? = nil,
                mood: Mood? = nil, financialMonthOverride: MonthKey? = nil) {
        self.id = id
        self.kind = kind
        self.amount = amount
        self.category = category
        self.note = note
        self.day = day
        self.isSalary = isSalary
        self.isPendingConfirmation = isPendingConfirmation
        self.link = link
        self.mood = mood
        self.financialMonthOverride = financialMonthOverride
    }

    public var isOptionalExpense: Bool {
        kind == .expense && !Categories.fixed.contains(category)
    }
}

/// A monthly commitment (rent, internet, phone, installment). Added once, repeats monthly.
public struct Commitment: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var amount: Money
    /// Day of the calendar month it is due (clamped to the month length).
    public var dueDay: Int
    /// First financial month it applies to, and optional last one.
    public var startMonth: MonthKey
    public var endMonth: MonthKey?

    public init(id: UUID = UUID(), name: String, amount: Money, dueDay: Int,
                startMonth: MonthKey, endMonth: MonthKey? = nil) {
        self.id = id; self.name = name; self.amount = amount; self.dueDay = dueDay
        self.startMonth = startMonth; self.endMonth = endMonth
    }

    public func isActive(in month: MonthKey) -> Bool {
        month >= startMonth && (endMonth.map { month <= $0 } ?? true)
    }
}

/// Savings circle. Installment = share × shares. Each payout = share × months.
public struct Jamiyya: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var shareValue: Money
    public var shares: Int
    public var months: Int
    public var startMonth: MonthKey
    public var payoutMonths: [MonthKey]

    public init(id: UUID = UUID(), name: String, shareValue: Money, shares: Int, months: Int,
                startMonth: MonthKey, payoutMonths: [MonthKey]) {
        self.id = id; self.name = name; self.shareValue = shareValue; self.shares = shares
        self.months = months; self.startMonth = startMonth; self.payoutMonths = payoutMonths
    }

    public var monthlyInstallment: Money { shareValue * Decimal(shares) }
    public var payoutAmount: Money { shareValue * Decimal(months) }
    public var totalPaid: Money { monthlyInstallment * Decimal(months) }
    public var totalReceived: Money { payoutAmount * Decimal(payoutMonths.count) }
    public var allMonths: [MonthKey] { (0..<months).map { startMonth.adding(months: $0) } }

    public func isActive(in month: MonthKey) -> Bool {
        let index = startMonth.months(to: month)
        return index >= 0 && index < months
    }
}

public enum DebtDirection: String, Codable, Sendable { case iOwe, owedToMe }

public struct Debt: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var direction: DebtDirection
    public var person: String
    public var amount: Money
    public var createdOn: Day
    public var note: String
    /// How much she plans to pay in a given financial month (only for `iOwe`).
    public var plan: [MonthKey: Money]

    public init(id: UUID = UUID(), direction: DebtDirection, person: String, amount: Money,
                createdOn: Day, note: String = "", plan: [MonthKey: Money] = [:]) {
        self.id = id; self.direction = direction; self.person = person; self.amount = amount
        self.createdOn = createdOn; self.note = note; self.plan = plan
    }
}

public enum ContingencyStatus: String, Codable, Sendable { case maybe, happened, didNotHappen }

public struct Contingency: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var amount: Money
    public var month: MonthKey?
    public var status: ContingencyStatus

    public init(id: UUID = UUID(), name: String, amount: Money, month: MonthKey? = nil,
                status: ContingencyStatus = .maybe) {
        self.id = id; self.name = name; self.amount = amount; self.month = month; self.status = status
    }
}

public enum GoalKind: String, Codable, Sendable { case travel, purchase, emergency, amount }

public struct Goal: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: GoalKind
    public var target: Money
    /// Money saved before the app was used (deposits are added from transactions).
    public var startingAmount: Money
    public var deadline: MonthKey?

    public init(id: UUID = UUID(), name: String, kind: GoalKind, target: Money,
                startingAmount: Money = 0, deadline: MonthKey? = nil) {
        self.id = id; self.name = name; self.kind = kind; self.target = target
        self.startingAmount = startingAmount; self.deadline = deadline
    }
}

public enum OccasionKind: String, Codable, Sendable {
    case ramadan, eidAlFitr, eidAlAdha, wedding, birthday, custom
}

public struct Occasion: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: OccasionKind
    public var date: Day
    public var target: Money

    public init(id: UUID = UUID(), name: String, kind: OccasionKind, date: Day, target: Money) {
        self.id = id; self.name = name; self.kind = kind; self.date = date; self.target = target
    }
}

public enum WishStatus: String, Codable, Sendable { case waiting, bought, dropped }

public struct WishItem: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var price: Money
    public var addedOn: Day
    public var status: WishStatus

    public init(id: UUID = UUID(), name: String, price: Money, addedOn: Day, status: WishStatus = .waiting) {
        self.id = id; self.name = name; self.price = price; self.addedOn = addedOn; self.status = status
    }

    /// "Bought it" unlocks after 7 full days.
    public func unlockDay() -> Day { addedOn.adding(days: 7) }
}

public enum DayOverride: String, Codable, Sendable { case dayOff, workday }

public struct WorkSettings: Codable, Hashable, Sendable {
    public var countingStarts: Day
    public var firstWorkingSaturday: Day
    public var transportPerWorkday: Money
    public var overrides: [Day: DayOverride]

    public init(countingStarts: Day = Day(2026, 11, 29),
                firstWorkingSaturday: Day = Day(2026, 12, 5),
                transportPerWorkday: Money = .of("3.5"),
                overrides: [Day: DayOverride] = [:]) {
        self.countingStarts = countingStarts
        self.firstWorkingSaturday = firstWorkingSaturday
        self.transportPerWorkday = transportPerWorkday
        self.overrides = overrides
    }
}

public struct SalarySettings: Codable, Hashable, Sendable {
    public var amount: Money
    /// Expected payday of the month, chosen during onboarding (29 or 30).
    /// Once a salary is actually recorded, its real date is used instead.
    public var expectedDay: Int
    /// Salary received on this day of the month or later counts for the NEXT month.
    public var nextMonthFromDay: Int

    public init(amount: Money = 360, expectedDay: Int = 30, nextMonthFromDay: Int = 25) {
        self.amount = amount; self.expectedDay = expectedDay; self.nextMonthFromDay = nextMonthFromDay
    }
}

public struct BudgetSettings: Codable, Hashable, Sendable {
    /// Monthly limit per category.
    public var limits: [String: Money]
    /// Austerity Month: percentage cut (0...1) for ONE financial month only.
    public var austerity: [MonthKey: Decimal]

    public init(limits: [String: Money] = [:], austerity: [MonthKey: Decimal] = [:]) {
        self.limits = limits; self.austerity = austerity
    }
}

/// Everything, in one value. This is also the shape of the JSON backup.
public struct Ledger: Codable, Hashable, Sendable {
    public var schemaVersion: Int = 1
    public var transactions: [Transaction] = []
    public var commitments: [Commitment] = []
    public var jamiyyas: [Jamiyya] = []
    public var debts: [Debt] = []
    public var contingencies: [Contingency] = []
    public var goals: [Goal] = []
    public var occasions: [Occasion] = []
    public var wishlist: [WishItem] = []
    public var work = WorkSettings()
    public var salary = SalarySettings()
    public var budget = BudgetSettings()
    /// First day the app was used. Days before it never count (e.g. in the no-spend streak).
    public var installedOn: Day?

    public init() {}
}
