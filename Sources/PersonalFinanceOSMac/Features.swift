import SwiftUI
import UniformTypeIdentifiers

struct DashboardView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        Screen("Dashboard", "A local-first control room for accounts, imports, budgets, and forecast decisions.") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 14) {
                MetricCard("Balance", MoneyValue(cents: appState.totalBalanceInCents).asBRL, "From local transactions")
                MetricCard("Accounts", "\(appState.activeAccounts.count)", "Active manual accounts")
                MetricCard("Transactions", "\(appState.snapshot.transactions.count)", "Imported or manual")
                MetricCard("Uncategorized", "\(appState.uncategorizedCount)", "Need review")
            }

            HStack(alignment: .top, spacing: 16) {
                Panel("Recent activity") {
                    if appState.snapshot.transactions.isEmpty {
                        EmptyState("No transactions yet", "Create an account, then import OFX/CSV or add manual entries.")
                    } else {
                        List(appState.snapshot.transactions.sorted(by: { $0.bookedAt > $1.bookedAt }).prefix(8)) { tx in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(tx.description)
                                        .fontWeight(.medium)
                                    Text("\(tx.bookedAt.formatted(date: .abbreviated, time: .omitted)) - \(tx.category ?? "Uncategorized")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(MoneyValue(cents: tx.amountInCents).asBRL)
                                    .foregroundStyle(tx.amountInCents < 0 ? Color.pfoExpense : Color.pfoIncome)
                            }
                        }
                        .frame(minHeight: 280)
                    }
                }

                Panel("Next best actions") {
                    VStack(alignment: .leading, spacing: 12) {
                        ActionHint(done: !appState.activeAccounts.isEmpty, title: "Create at least one account")
                        ActionHint(done: !appState.snapshot.importedFiles.isEmpty, title: "Import OFX or CSV history")
                        ActionHint(done: appState.uncategorizedCount == 0 && !appState.snapshot.transactions.isEmpty, title: "Categorize transactions")
                        ActionHint(done: !appState.snapshot.budgets.isEmpty, title: "Set monthly budgets")
                        ActionHint(done: !appState.projection.isEmpty, title: "Review cash-flow projection")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(width: 320)
            }
        }
    }
}

struct OnboardingView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        Screen("Personal Finance OS", "Offline personal finance for manual accounts, OFX/CSV imports, budgets, categories, and cash-flow projection.") {
            Panel("What this app does") {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Your financial workspace stays local. Start by creating accounts, then import OFX or CSV files, categorize transactions, set budgets, and inspect a projection without network dependency.")
                        .font(.title3)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 12) {
                        FeaturePill("Manual accounts")
                        FeaturePill("OFX and CSV imports")
                        FeaturePill("Local SQLite")
                        FeaturePill("Offline forecast")
                    }

                    Button("Start workspace") {
                        appState.completeOnboarding()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            }
        }
    }
}

struct AccountsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var mergeSourceId = ""
    @State private var mergeTargetId = ""

    var body: some View {
        Screen("Accounts", "Create, edit, archive, and merge user-owned accounts. Imports always attach to one selected account.") {
            HStack(alignment: .top, spacing: 16) {
                Panel("New account") {
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("Account name", text: $appState.newAccountName)
                        TextField("Institution label", text: $appState.newAccountInstitution)
                        Picker("Type", selection: $appState.newAccountType) {
                            Text("Checking").tag("checking")
                            Text("Credit card").tag("credit-card")
                            Text("Savings").tag("savings")
                            Text("Cash").tag("cash")
                            Text("Other").tag("other")
                        }
                        Button("Create account", action: appState.addManualAccount)
                            .buttonStyle(.borderedProminent)
                            .disabled(appState.newAccountName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .frame(width: 300)

                Panel("Selected account") {
                    VStack(alignment: .leading, spacing: 12) {
                        AccountPicker()
                        Text("Current selection controls manual transactions and file imports.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Panel("Active accounts") {
                if appState.activeAccounts.isEmpty {
                    EmptyState("No active accounts", "Create a manual account before importing files.")
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 12) {
                        ForEach(appState.activeAccounts) { account in
                            AccountEditorCard(account: account)
                        }
                    }
                }
            }

            HStack(alignment: .top, spacing: 16) {
                Panel("Merge accounts") {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Source", selection: $mergeSourceId) {
                            Text("Select source").tag("")
                            ForEach(appState.activeAccounts) { Text($0.name).tag($0.id) }
                        }
                        Picker("Target", selection: $mergeTargetId) {
                            Text("Select target").tag("")
                            ForEach(appState.activeAccounts) { Text($0.name).tag($0.id) }
                        }
                        Button("Merge source into target") {
                            appState.mergeAccount(sourceId: mergeSourceId, targetId: mergeTargetId)
                            mergeSourceId = ""
                            mergeTargetId = ""
                        }
                        .disabled(mergeSourceId.isEmpty || mergeTargetId.isEmpty || mergeSourceId == mergeTargetId)
                    }
                }

                Panel("Archived and merged") {
                    let archived = appState.snapshot.accounts.filter { $0.archived }
                    if archived.isEmpty {
                        EmptyState("No archived accounts", "Archived and merged accounts remain visible here for lineage.")
                    } else {
                        List(archived) { account in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(account.name)
                                    .fontWeight(.medium)
                                Text(account.mergedIntoAccountId == nil ? "Archived" : "Merged into \(account.mergedIntoAccountId ?? "")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(minHeight: 140)
                    }
                }
            }
        }
    }
}

struct ImportsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showOFXImporter = false
    @State private var showCSVImporter = false

    private let ofxTypes: [UTType] = [UTType(filenameExtension: "ofx") ?? .data, .xml, .plainText]
    private let csvTypes: [UTType] = [UTType(filenameExtension: "csv") ?? .data, .plainText, .text]

    var body: some View {
        Screen("Imports", "Import historical data from files or pasted content. Duplicates are detected by deterministic fingerprints.") {
            Panel("Import target") {
                HStack {
                    AccountPicker()
                    Spacer()
                    Text("Files imported into: \(appState.selectedActiveAccountName)")
                        .foregroundStyle(.secondary)
                }
            }

            HStack(alignment: .top, spacing: 16) {
                Panel("OFX") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Button("Choose OFX file") {
                                showOFXImporter = true
                            }
                            .buttonStyle(.borderedProminent)

                            Button("Import pasted OFX", action: appState.importOFX)
                                .disabled(appState.ofxInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        TextEditor(text: $appState.ofxInput)
                            .font(.system(.body, design: .monospaced))
                            .frame(minHeight: 260)
                            .scrollContentBackground(.hidden)
                            .background(Color.white.opacity(0.48))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }

                Panel("CSV") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            TextField("Delimiter", text: $appState.csvDelimiter)
                                .frame(width: 80)
                            TextField("Date format", text: $appState.csvDateFormat)
                        }
                        HStack {
                            Stepper("Date \(appState.csvDateColumn)", value: $appState.csvDateColumn, in: 0...24)
                            Stepper("Description \(appState.csvDescriptionColumn)", value: $appState.csvDescriptionColumn, in: 0...24)
                            Stepper("Amount \(appState.csvAmountColumn)", value: $appState.csvAmountColumn, in: 0...24)
                        }
                        HStack {
                            Button("Choose CSV file") {
                                showCSVImporter = true
                            }
                            .buttonStyle(.borderedProminent)

                            Button("Import pasted CSV", action: appState.importCSV)
                                .disabled(appState.csvInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        TextEditor(text: $appState.csvInput)
                            .font(.system(.body, design: .monospaced))
                            .frame(minHeight: 220)
                            .scrollContentBackground(.hidden)
                            .background(Color.white.opacity(0.48))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
            }

            HStack(alignment: .top, spacing: 16) {
                Panel("Import provenance") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(appState.statusMessage)
                            .fontWeight(.medium)
                        Text("Sessions: \(appState.snapshot.sessions.count) - Files: \(appState.snapshot.importedFiles.count) - Duplicates: \(appState.importDuplicates.count)")
                            .foregroundStyle(.secondary)
                        ForEach(appState.snapshot.importedFiles.suffix(6)) { file in
                            Text("\(file.fileName) - \(file.sourceType.uppercased()) - \(file.importedAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Panel("Import issues") {
                    if appState.importErrors.isEmpty && appState.importDuplicates.isEmpty {
                        EmptyState("No import issues", "Duplicate and parsing feedback appears here after import.")
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(appState.importErrors, id: \.self) { error in
                                Label(error, systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(Color.pfoExpense)
                            }
                            ForEach(appState.importDuplicates.prefix(8)) { duplicate in
                                Text("Duplicate: \(duplicate.description) - \(MoneyValue(cents: duplicate.amountInCents).asBRL)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .fileImporter(isPresented: $showOFXImporter, allowedContentTypes: ofxTypes) { result in
            importTextFile(result, kind: .ofx)
        }
        .fileImporter(isPresented: $showCSVImporter, allowedContentTypes: csvTypes) { result in
            importTextFile(result, kind: .csv)
        }
    }

    private func importTextFile(_ result: Result<URL, Error>, kind: ImportKind) {
        do {
            let url = try result.get()
            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            let data = try Data(contentsOf: url)
            guard let content = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                appState.importErrors = ["Could not decode file as UTF-8 or ISO Latin 1 text."]
                appState.statusMessage = "Import failed: unreadable text file"
                return
            }

            switch kind {
            case .ofx:
                appState.ofxInput = content
                appState.importOFX(content: content, fileName: url.lastPathComponent)
            case .csv:
                appState.csvInput = content
                appState.importCSV(content: content, fileName: url.lastPathComponent)
            }
        } catch {
            appState.importErrors = [error.localizedDescription]
            appState.statusMessage = "Import failed"
        }
    }
}

struct TransactionsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        Screen("Transactions", "Manual entries, historical spending, category correction, and provenance inspection.") {
            HStack(alignment: .top, spacing: 16) {
                Panel("Manual transaction") {
                    VStack(alignment: .leading, spacing: 10) {
                        AccountPicker()
                        TextField("Description", text: $appState.manualTransactionDescription)
                        TextField("Amount in cents", value: $appState.manualTransactionAmountInCents, format: .number)
                        DatePicker("Date", selection: $appState.manualTransactionDate, displayedComponents: .date)
                        TextField("Category", text: $appState.manualTransactionCategory)
                        Button("Add manual transaction", action: appState.addManualTransaction)
                            .buttonStyle(.borderedProminent)
                            .disabled(appState.manualTransactionDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .frame(width: 320)

                Panel("Monthly summary") {
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("Month yyyy-MM", text: $appState.selectedMonth)
                        MetricCard(
                            "Historical spend",
                            MoneyValue(cents: FinanceEngine.monthlySpending(transactions: appState.snapshot.transactions, month: appState.selectedMonth)).asBRL,
                            "Expenses in selected month"
                        )
                    }
                }
            }

            Panel("Transaction history") {
                if appState.snapshot.transactions.isEmpty {
                    EmptyState("No transaction history", "Import OFX/CSV files or add manual transactions.")
                } else {
                    List(appState.snapshot.transactions.sorted(by: { $0.bookedAt > $1.bookedAt })) { transaction in
                        TransactionRow(transaction: transaction)
                    }
                    .frame(minHeight: 360)
                }
            }
        }
    }
}

struct BudgetsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var ruleKeyword = ""
    @State private var ruleCategory = ""
    @State private var budgetCategory = ""
    @State private var budgetAmount = 0

    var body: some View {
        Screen("Categories and Budgets", "Use simple rules for repeatable categorization and compare planned versus actual spending.") {
            HStack(alignment: .top, spacing: 16) {
                Panel("Category rule") {
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("Keyword in description", text: $ruleKeyword)
                        TextField("Category", text: $ruleCategory)
                        Button("Add rule") {
                            appState.addCategoryRule(keyword: ruleKeyword, category: ruleCategory)
                            ruleKeyword = ""
                            ruleCategory = ""
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(ruleKeyword.isEmpty || ruleCategory.isEmpty)
                    }
                }

                Panel("Monthly budget") {
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("Month yyyy-MM", text: $appState.selectedMonth)
                        TextField("Budget category", text: $budgetCategory)
                        TextField("Planned cents", value: $budgetAmount, format: .number)
                        Button("Save budget") {
                            appState.setBudget(category: budgetCategory, plannedInCents: budgetAmount)
                            budgetCategory = ""
                            budgetAmount = 0
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(budgetCategory.isEmpty)
                    }
                }
            }

            HStack(alignment: .top, spacing: 16) {
                Panel("Rules") {
                    if appState.snapshot.categoryRules.isEmpty {
                        EmptyState("No rules", "Rules apply to uncategorized transactions when keywords match descriptions.")
                    } else {
                        List(appState.snapshot.categoryRules) { rule in
                            Text("\(rule.keyword) -> \(rule.category)")
                        }
                        .frame(minHeight: 220)
                    }
                }

                Panel("Planned vs actual") {
                    if appState.monthBudgetProgress.isEmpty {
                        EmptyState("No budget lines", "Create a monthly budget to compare planned and actual spending.")
                    } else {
                        List(appState.monthBudgetProgress) { progress in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(progress.category)
                                        .fontWeight(.medium)
                                    Text(appState.selectedMonth)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(MoneyValue(cents: progress.actualInCents).asBRL) / \(MoneyValue(cents: progress.plannedInCents).asBRL)")
                            }
                        }
                        .frame(minHeight: 220)
                    }
                }
            }
        }
    }
}

struct ForecastView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        Screen("Cash Flow Projection", "A lightweight forecast from local transaction history and current account selection.") {
            HStack(alignment: .top, spacing: 16) {
                Panel("Six-month projection") {
                    if appState.projection.isEmpty {
                        EmptyState("No projection", "Add accounts and transactions to generate a projection.")
                    } else {
                        List(appState.projection) { point in
                            HStack {
                                Text(point.month)
                                Spacer()
                                Text(MoneyValue(cents: point.projectedNetInCents).asBRL)
                                    .foregroundStyle(point.projectedNetInCents < 0 ? Color.pfoExpense : Color.pfoIncome)
                            }
                        }
                        .frame(minHeight: 280)
                    }
                }

                Panel("Daily allowance") {
                    if appState.allowance.isEmpty {
                        EmptyState("No allowance", "Allowance appears once a projection exists.")
                    } else {
                        List(appState.allowance.prefix(14)) { point in
                            HStack {
                                Text(point.date)
                                Spacer()
                                Text(MoneyValue(cents: point.allowanceInCents).asBRL)
                            }
                        }
                        .frame(minHeight: 280)
                    }
                }
            }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        Screen("Settings", "Local runtime status and MVP boundaries.") {
            Panel("Runtime") {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Local SQLite store: ~/.pfo/local-store.sqlite", systemImage: "internaldrive")
                    Label("Network is not required for core usage after import.", systemImage: "wifi.slash")
                    Label("Backend and Open Finance integrations are parked outside MVP.", systemImage: "pause.circle")
                    Label("Last updated: \(appState.snapshot.updatedAt.formatted())", systemImage: "clock")
                    Text("Status: \(appState.statusMessage)")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct AccountEditorCard: View {
    @EnvironmentObject private var appState: AppState
    let account: AccountEntity
    @State private var name: String
    @State private var institution: String
    @State private var type: String

    init(account: AccountEntity) {
        self.account = account
        _name = State(initialValue: account.name)
        _institution = State(initialValue: account.institution)
        _type = State(initialValue: account.type)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(account.name)
                    .font(.headline)
                Spacer()
                if account.id == appState.selectedActiveAccountId {
                    Text("Selected")
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.pfoIncome.opacity(0.14))
                        .clipShape(Capsule())
                }
            }
            TextField("Name", text: $name)
            TextField("Institution", text: $institution)
            TextField("Type", text: $type)
            HStack {
                Button("Use") {
                    appState.selectedAccountId = account.id
                }
                Button("Save") {
                    appState.updateAccount(accountId: account.id, name: name, institution: institution, type: type)
                }
                Button("Archive") {
                    appState.archiveAccount(account.id)
                }
                .foregroundStyle(Color.pfoExpense)
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.58))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.black.opacity(0.06))
        )
    }
}

private struct TransactionRow: View {
    @EnvironmentObject private var appState: AppState
    let transaction: TransactionEntity
    @State private var category: String

    init(transaction: TransactionEntity) {
        self.transaction = transaction
        _category = State(initialValue: transaction.category ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(transaction.description)
                        .fontWeight(.medium)
                    Text("\(transaction.bookedAt.formatted(date: .abbreviated, time: .omitted)) - source \(transaction.sourceFileId ?? "manual")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(MoneyValue(cents: transaction.amountInCents).asBRL)
                    .foregroundStyle(transaction.amountInCents < 0 ? Color.pfoExpense : Color.pfoIncome)
            }
            HStack {
                TextField("Category", text: $category)
                    .frame(width: 220)
                Button("Save category") {
                    appState.updateTransactionCategory(transactionId: transaction.id, category: category)
                }
                Text("Fingerprint: \(transaction.fingerprint)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct AccountPicker: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        Picker("Account", selection: $appState.selectedAccountId) {
            if appState.activeAccounts.isEmpty {
                Text("No account").tag("")
            } else {
                ForEach(appState.activeAccounts) { account in
                    Text("\(account.name) - \(account.institution)").tag(account.id)
                }
            }
        }
        .disabled(appState.activeAccounts.isEmpty)
    }
}

private struct Screen<Content: View>: View {
    let title: String
    let subtitle: String
    let content: Content

    init(_ title: String, _ subtitle: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.pfoInk)
                    Text(subtitle)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                content
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct Panel<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Color.pfoInk)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.black.opacity(0.07))
        )
    }
}

private struct MetricCard: View {
    let label: String
    let value: String
    let caption: String

    init(_ label: String, _ value: String, _ caption: String) {
        self.label = label
        self.value = value
        self.caption = caption
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .foregroundStyle(Color.pfoInk)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(caption)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.62))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct EmptyState: View {
    let title: String
    let message: String

    init(_ title: String, _ message: String) {
        self.title = title
        self.message = message
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .fontWeight(.semibold)
            Text(message)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.44))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct ActionHint: View {
    let done: Bool
    let title: String

    var body: some View {
        Label(title, systemImage: done ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(done ? Color.pfoIncome : .secondary)
    }
}

private struct FeaturePill: View {
    let label: String

    init(_ label: String) {
        self.label = label
    }

    var body: some View {
        Text(label)
            .font(.caption)
            .fontWeight(.semibold)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.pfoAccent.opacity(0.12))
            .clipShape(Capsule())
    }
}

private enum ImportKind {
    case ofx
    case csv
}

extension Color {
    static let pfoInk = Color(red: 0.08, green: 0.10, blue: 0.12)
    static let pfoSand = Color(red: 0.94, green: 0.88, blue: 0.74)
    static let pfoAccent = Color(red: 0.13, green: 0.37, blue: 0.36)
    static let pfoIncome = Color(red: 0.10, green: 0.48, blue: 0.30)
    static let pfoExpense = Color(red: 0.70, green: 0.18, blue: 0.14)
}
