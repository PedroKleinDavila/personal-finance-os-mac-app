import Foundation

struct BudgetProgress: Identifiable, Hashable {
    let id: String
    let category: String
    let plannedInCents: Int
    let actualInCents: Int
}

struct ForecastPoint: Identifiable, Hashable {
    let id: String
    let month: String
    let projectedNetInCents: Int
}

struct AllowancePoint: Identifiable, Hashable {
    let id: String
    let date: String
    let allowanceInCents: Int
}

enum FinanceEngine {
    static func applyCategoryRules(_ transactions: [TransactionEntity], rules: [CategoryRuleEntity]) -> [TransactionEntity] {
        transactions.map { tx in
            var updated = tx
            if updated.category == nil {
                let lower = updated.description.lowercased()
                if let rule = rules.first(where: { lower.contains($0.keyword.lowercased()) }) {
                    updated.category = rule.category
                }
            }
            return updated
        }
    }

    static func monthlySpending(transactions: [TransactionEntity], month: String) -> Int {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM"
        return transactions
            .filter { formatter.string(from: $0.bookedAt) == month }
            .reduce(0) { $0 + min($1.amountInCents, 0) }
            .magnitude
            .asInt
    }

    static func budgetProgress(
        month: String,
        budgets: [BudgetEntity],
        transactions: [TransactionEntity]
    ) -> [BudgetProgress] {
        let monthTx = transactions.filter { tx in
            let label = DateFormatter.yearMonth.string(from: tx.bookedAt)
            return label == month
        }
        let groupedSpend = Dictionary(grouping: monthTx, by: { $0.category ?? "Uncategorized" })
            .mapValues { txs in txs.reduce(0) { $0 + min($1.amountInCents, 0) }.magnitude.asInt }

        return budgets.filter { $0.month == month }.map { budget in
            BudgetProgress(
                id: "\(budget.month):\(budget.category)",
                category: budget.category,
                plannedInCents: budget.plannedInCents,
                actualInCents: groupedSpend[budget.category] ?? 0
            )
        }
    }

    static func cashFlowProjection(
        accounts: [AccountEntity],
        transactions: [TransactionEntity],
        months: Int
    ) -> [ForecastPoint] {
        let activeAccountIds = Set(accounts.filter { !$0.archived && $0.mergedIntoAccountId == nil }.map(\.id))
        let activeTransactions = transactions.filter { activeAccountIds.contains($0.accountId) }
        let baseBalance = activeTransactions.reduce(0) { $0 + $1.amountInCents }
        let observedMonths = Set(activeTransactions.map { DateFormatter.yearMonth.string(from: $0.bookedAt) }).count
        let averageNet = activeTransactions.reduce(0) { $0 + $1.amountInCents } / max(observedMonths, 1)

        return (0..<months).map { index in
            let date = Calendar.current.date(byAdding: .month, value: index, to: Date()) ?? Date()
            let month = DateFormatter.yearMonth.string(from: date)
            return ForecastPoint(id: month, month: month, projectedNetInCents: baseBalance + averageNet * (index + 1))
        }
    }

    static func allowanceSnapshots(
        projection: [ForecastPoint],
        days: Int
    ) -> [AllowancePoint] {
        guard let first = projection.first else { return [] }
        let daily = first.projectedNetInCents / max(days, 1)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return (0..<days).map { offset in
            let date = Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date()
            return AllowancePoint(id: "\(offset)", date: formatter.string(from: date), allowanceInCents: daily)
        }
    }
}

private extension DateFormatter {
    static let yearMonth: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM"
        return formatter
    }()
}

private extension UInt {
    var asInt: Int { Int(self) }
}
