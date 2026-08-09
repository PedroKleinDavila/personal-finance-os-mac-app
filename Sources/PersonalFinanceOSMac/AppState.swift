import Foundation
import SwiftUI

enum AppDestination: Hashable {
    case dashboard
    case onboarding
    case accounts
    case imports
    case transactions
    case budgets
    case forecast
    case settings
}

@MainActor
final class AppState: ObservableObject {
    @Published var selected: AppDestination = .onboarding
    @Published var hasCompletedOnboarding = false
    @Published var statusMessage = "Ready"

    @Published var snapshot: AppSnapshot
    @Published var selectedMonth = DateFormatter.yearMonth.string(from: Date())
    @Published var selectedAccountId = ""

    @Published var newAccountName = ""
    @Published var newAccountInstitution = ""
    @Published var newAccountType = "checking"
    @Published var ofxInput = ""
    @Published var csvInput = ""
    @Published var csvDelimiter = ","
    @Published var csvDateColumn = 0
    @Published var csvDescriptionColumn = 1
    @Published var csvAmountColumn = 2
    @Published var csvDateFormat = "yyyy-MM-dd"
    @Published var manualTransactionDescription = ""
    @Published var manualTransactionAmountInCents = 0
    @Published var manualTransactionDate = Date()
    @Published var manualTransactionCategory = ""

    @Published var importDuplicates: [TransactionEntity] = []
    @Published var importErrors: [String] = []

    private let localStore: LocalSQLiteStore

    init(
        localStore: LocalSQLiteStore = SQLiteStoreBoundary(
            databasePath: FileManager.default.homeDirectoryForCurrentUser
                .appending(path: ".pfo")
                .appending(path: "local-store.sqlite")
        )
    ) {
        self.localStore = localStore
        try? self.localStore.open()
        self.snapshot = (try? self.localStore.load()) ?? AppSnapshot(
            accounts: [],
            sessions: [],
            importedFiles: [],
            transactions: [],
            categoryRules: [],
            budgets: [],
            updatedAt: Date()
        )
        self.selectedAccountId = self.snapshot.accounts.first(where: { !$0.archived && $0.mergedIntoAccountId == nil })?.id ?? ""
    }

    func completeOnboarding() {
        hasCompletedOnboarding = true
        selected = activeAccounts.isEmpty ? .accounts : .dashboard
    }

    func addManualAccount() {
        guard !newAccountName.isEmpty else { return }
        let now = Date()
        let account = AccountEntity(
            id: UUID().uuidString,
            name: newAccountName,
            institution: newAccountInstitution.isEmpty ? "Manual" : newAccountInstitution,
            type: newAccountType.isEmpty ? "checking" : newAccountType,
            archived: false,
            mergedIntoAccountId: nil,
            createdAt: now,
            updatedAt: now
        )
        snapshot.accounts.append(account)
        selectedAccountId = account.id
        newAccountName = ""
        newAccountInstitution = ""
        newAccountType = "checking"
        persist("Manual account created")
    }

    func updateAccount(accountId: String, name: String, institution: String, type: String) {
        guard let index = snapshot.accounts.firstIndex(where: { $0.id == accountId }) else { return }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        snapshot.accounts[index].name = cleanName
        snapshot.accounts[index].institution = institution.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Manual" : institution
        snapshot.accounts[index].type = type.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "checking" : type
        snapshot.accounts[index].updatedAt = Date()
        persist("Account updated")
    }

    func archiveAccount(_ accountId: String) {
        guard let index = snapshot.accounts.firstIndex(where: { $0.id == accountId }) else { return }
        snapshot.accounts[index].archived = true
        snapshot.accounts[index].updatedAt = Date()
        if selectedAccountId == accountId {
            selectedAccountId = activeAccounts.first(where: { $0.id != accountId })?.id ?? ""
        }
        persist("Account archived")
    }

    func mergeAccount(sourceId: String, targetId: String) {
        guard sourceId != targetId else { return }
        guard
            let sourceIndex = snapshot.accounts.firstIndex(where: { $0.id == sourceId }),
            snapshot.accounts.contains(where: { $0.id == targetId })
        else { return }

        snapshot.accounts[sourceIndex].mergedIntoAccountId = targetId
        snapshot.accounts[sourceIndex].archived = true
        snapshot.accounts[sourceIndex].updatedAt = Date()

        for txIndex in snapshot.transactions.indices where snapshot.transactions[txIndex].accountId == sourceId {
            snapshot.transactions[txIndex].accountId = targetId
        }

        if selectedAccountId == sourceId {
            selectedAccountId = targetId
        }
        persist("Accounts merged")
    }

    func importOFX() {
        importOFX(content: ofxInput, fileName: "pasted.ofx")
    }

    func importOFX(content: String, fileName: String) {
        guard let accountId = selectedActiveAccountId else {
            statusMessage = "Create at least one account first."
            return
        }
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        let session = ImportSessionEntity(id: UUID().uuidString, kind: "OFX", createdAt: Date(), note: "OFX import")
        let file = ImportedFileEntity(
            id: UUID().uuidString,
            sessionId: session.id,
            fileName: fileName,
            sourceType: "ofx",
            importedAt: Date()
        )
        let parsed = ImportEngine.parseOFX(content: content, accountId: accountId)
        guard !parsed.isEmpty else {
            importErrors = ["No OFX transactions were found. Confirm the file contains STMTTRN entries with TRNAMT and DTPOSTED."]
            statusMessage = "OFX import failed: no transactions found"
            return
        }
        let merged = ImportEngine.merge(
            current: snapshot.transactions,
            parsed: parsed,
            sourceFileId: file.id,
            sourceSessionId: session.id
        )

        snapshot.sessions.append(session)
        snapshot.importedFiles.append(file)
        snapshot.transactions.append(contentsOf: merged.inserted)
        importDuplicates = merged.duplicates
        importErrors = merged.errors
        applyCategoryRules()
        persist("OFX import: +\(merged.inserted.count), duplicates \(merged.duplicates.count)")
    }

    func importCSV() {
        importCSV(content: csvInput, fileName: "pasted.csv")
    }

    func importCSV(content: String, fileName: String) {
        guard let accountId = selectedActiveAccountId else {
            statusMessage = "Create at least one account first."
            return
        }
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        let session = ImportSessionEntity(id: UUID().uuidString, kind: "CSV", createdAt: Date(), note: "CSV import")
        let file = ImportedFileEntity(
            id: UUID().uuidString,
            sessionId: session.id,
            fileName: fileName,
            sourceType: "csv",
            importedAt: Date()
        )
        let parsed = ImportEngine.parseCSV(
            content: content,
            accountId: accountId,
            delimiter: csvDelimiter,
            dateColumn: csvDateColumn,
            descriptionColumn: csvDescriptionColumn,
            amountColumn: csvAmountColumn,
            dateFormat: csvDateFormat
        )
        guard !parsed.isEmpty else {
            importErrors = ["No CSV rows were parsed. Check the delimiter, column indexes, date format, and header row."]
            statusMessage = "CSV import failed: no transactions parsed"
            return
        }
        let merged = ImportEngine.merge(
            current: snapshot.transactions,
            parsed: parsed,
            sourceFileId: file.id,
            sourceSessionId: session.id
        )

        snapshot.sessions.append(session)
        snapshot.importedFiles.append(file)
        snapshot.transactions.append(contentsOf: merged.inserted)
        importDuplicates = merged.duplicates
        importErrors = merged.errors
        applyCategoryRules()
        persist("CSV import: +\(merged.inserted.count), duplicates \(merged.duplicates.count)")
    }

    func addManualTransaction() {
        guard let accountId = selectedActiveAccountId else {
            statusMessage = "Create at least one account first."
            return
        }
        let description = manualTransactionDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !description.isEmpty else { return }

        let fingerprint = ImportEngine.fingerprint(
            accountId: accountId,
            description: description,
            amountInCents: manualTransactionAmountInCents,
            bookedAt: manualTransactionDate
        )
        guard !snapshot.transactions.contains(where: { $0.fingerprint == fingerprint }) else {
            statusMessage = "Manual transaction already exists"
            return
        }

        snapshot.transactions.append(TransactionEntity(
            id: UUID().uuidString,
            accountId: accountId,
            description: description,
            amountInCents: manualTransactionAmountInCents,
            bookedAt: manualTransactionDate,
            category: manualTransactionCategory.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            fingerprint: fingerprint,
            sourceFileId: nil,
            sourceSessionId: nil
        ))
        manualTransactionDescription = ""
        manualTransactionAmountInCents = 0
        manualTransactionCategory = ""
        applyCategoryRules()
        persist("Manual transaction added")
    }

    func updateTransactionCategory(transactionId: String, category: String) {
        guard let index = snapshot.transactions.firstIndex(where: { $0.id == transactionId }) else { return }
        snapshot.transactions[index].category = category.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        persist("Transaction category updated")
    }

    func addCategoryRule(keyword: String, category: String) {
        guard !keyword.isEmpty, !category.isEmpty else { return }
        snapshot.categoryRules.append(
            CategoryRuleEntity(id: UUID().uuidString, keyword: keyword, category: category)
        )
        applyCategoryRules()
        persist("Category rule added")
    }

    func setBudget(category: String, plannedInCents: Int) {
        guard !category.isEmpty else { return }
        if let index = snapshot.budgets.firstIndex(where: { $0.month == selectedMonth && $0.category == category }) {
            snapshot.budgets[index].plannedInCents = plannedInCents
        } else {
            snapshot.budgets.append(
                BudgetEntity(id: UUID().uuidString, month: selectedMonth, category: category, plannedInCents: plannedInCents)
            )
        }
        persist("Budget saved")
    }

    var activeAccounts: [AccountEntity] {
        snapshot.accounts.filter { !$0.archived && $0.mergedIntoAccountId == nil }
    }

    var selectedActiveAccountId: String? {
        if activeAccounts.contains(where: { $0.id == selectedAccountId }) {
            return selectedAccountId
        }
        return activeAccounts.first?.id
    }

    var selectedActiveAccountName: String {
        activeAccounts.first(where: { $0.id == selectedActiveAccountId })?.name ?? "No account selected"
    }

    var totalBalanceInCents: Int {
        snapshot.transactions.reduce(0) { $0 + $1.amountInCents }
    }

    var uncategorizedCount: Int {
        snapshot.transactions.filter { $0.category == nil }.count
    }

    var monthBudgetProgress: [BudgetProgress] {
        FinanceEngine.budgetProgress(month: selectedMonth, budgets: snapshot.budgets, transactions: snapshot.transactions)
    }

    var projection: [ForecastPoint] {
        FinanceEngine.cashFlowProjection(accounts: activeAccounts, transactions: snapshot.transactions, months: 6)
    }

    var allowance: [AllowancePoint] {
        FinanceEngine.allowanceSnapshots(projection: projection, days: 30)
    }

    private func applyCategoryRules() {
        snapshot.transactions = FinanceEngine.applyCategoryRules(snapshot.transactions, rules: snapshot.categoryRules)
    }

    private func persist(_ message: String) {
        snapshot.updatedAt = Date()
        try? localStore.replace(snapshot)
        statusMessage = message
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}

private extension DateFormatter {
    static let yearMonth: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM"
        return formatter
    }()
}
