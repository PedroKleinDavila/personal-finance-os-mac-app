import Foundation

struct MoneyValue: Hashable, Codable {
    let cents: Int

    var asBRL: String {
        String(format: "BRL %.2f", Double(cents) / 100.0)
    }
}

struct AccountEntity: Identifiable, Codable, Hashable {
    let id: String
    var name: String
    var institution: String
    var type: String
    var archived: Bool
    var mergedIntoAccountId: String?
    var createdAt: Date
    var updatedAt: Date
}

struct ImportSessionEntity: Identifiable, Codable, Hashable {
    let id: String
    let kind: String
    let createdAt: Date
    var note: String
}

struct ImportedFileEntity: Identifiable, Codable, Hashable {
    let id: String
    let sessionId: String
    let fileName: String
    let sourceType: String
    let importedAt: Date
}

struct TransactionEntity: Identifiable, Codable, Hashable {
    let id: String
    var accountId: String
    var description: String
    var amountInCents: Int
    var bookedAt: Date
    var category: String?
    var fingerprint: String
    var sourceFileId: String?
    var sourceSessionId: String?
}

struct CategoryRuleEntity: Identifiable, Codable, Hashable {
    let id: String
    var keyword: String
    var category: String
}

struct BudgetEntity: Identifiable, Codable, Hashable {
    let id: String
    var month: String
    var category: String
    var plannedInCents: Int
}

struct AppSnapshot: Codable {
    var accounts: [AccountEntity]
    var sessions: [ImportSessionEntity]
    var importedFiles: [ImportedFileEntity]
    var transactions: [TransactionEntity]
    var categoryRules: [CategoryRuleEntity]
    var budgets: [BudgetEntity]
    var updatedAt: Date
}
