import Foundation

// MARK: - Goals: withdraw and delete

public enum GoalMoneyDestination: Hashable, Sendable {
    /// The money goes back to Available.
    case available
    /// The money moves to another goal.
    case goal(UUID)
}

extension BudgetEngine {
    /// A withdrawal from a goal. Returns the transaction to add (the caller stores it,
    /// which keeps Undo simple: delete the transaction).
    public func withdrawal(from goal: Goal, amount: Money, on day: Day) -> Transaction {
        Transaction(kind: .savingsWithdrawal, amount: min(amount, saved(goal)), category: "سحب من هدف",
                    note: goal.name, day: day, link: .goalWithdrawal(goalID: goal.id))
    }

    /// Deleting a goal that holds money: the user chooses where the money goes.
    /// Returns a NEW ledger; the original is untouched.
    public func ledgerRemovingGoal(_ goalID: UUID, moneyTo destination: GoalMoneyDestination, on day: Day) -> Ledger {
        var result = ledger
        guard let goal = ledger.goals.first(where: { $0.id == goalID }) else { return result }
        let amount = saved(goal)
        switch destination {
        case .available:
            if amount > 0 {
                result.transactions.append(Transaction(kind: .savingsWithdrawal, amount: amount,
                                                       category: "سحب من هدف", note: goal.name, day: day,
                                                       link: .goalWithdrawal(goalID: goal.id)))
            }
        case .goal(let targetID):
            guard targetID != goalID, let targetIndex = result.goals.firstIndex(where: { $0.id == targetID }) else {
                return ledger
            }
            result.goals[targetIndex].startingAmount += goal.startingAmount
            for index in result.transactions.indices {
                switch result.transactions[index].link {
                case .goalDeposit(let id)? where id == goalID:
                    result.transactions[index].link = .goalDeposit(goalID: targetID)
                case .roundUp(let id, let source)? where id == goalID:
                    result.transactions[index].link = .roundUp(goalID: targetID, sourceTransactionID: source)
                case .goalWithdrawal(let id)? where id == goalID:
                    result.transactions[index].link = .goalWithdrawal(goalID: targetID)
                default:
                    break
                }
            }
        }
        result.goals.removeAll { $0.id == goalID }
        return result
    }
}

// MARK: - Automatic backup naming and retention

public enum BackupPolicy {
    public static let keepCount = 4
    public static let prefix = "MyWallet-Backup-"

    /// e.g. "MyWallet-Backup-2026-11-29-1130.json" (Amman time). Sorts by date as text.
    public static func fileName(for date: Date) -> String {
        let parts = AmmanCalendar.gregorian.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return prefix + String(format: "%04d-%02d-%02d-%02d%02d", parts.year!, parts.month!, parts.day!,
                               parts.hour!, parts.minute!) + ".json"
    }

    /// Backups to delete so that only the newest `keepCount` remain. Other files are ignored.
    public static func filesToDelete(from names: [String], keep: Int = keepCount) -> [String] {
        let backups = names.filter { $0.hasPrefix(prefix) && $0.hasSuffix(".json") }.sorted(by: >)
        return Array(backups.dropFirst(keep))
    }

    /// Weekly reminder: due when the last backup is 7 days old or more (or there is none).
    public static func isReminderDue(lastBackup: Day?, today: Day) -> Bool {
        guard let lastBackup else { return true }
        return lastBackup.days(to: today) >= 7
    }
}
