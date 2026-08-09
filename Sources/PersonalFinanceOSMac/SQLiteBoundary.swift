import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

protocol LocalSQLiteStore {
    func open() throws
    func close() throws
    func load() throws -> AppSnapshot
    func replace(_ snapshot: AppSnapshot) throws
}

enum SQLiteStoreError: Error {
    case openFailed(String)
    case execFailed(String)
    case prepareFailed(String)
    case stepFailed(String)
    case bindFailed(String)
}

private enum SQLiteValue {
    case text(String)
    case optionalText(String?)
    case integer(Int)
}

final class SQLiteStoreBoundary: LocalSQLiteStore {
    private let databasePath: URL
    private var db: OpaquePointer?

    init(databasePath: URL) {
        self.databasePath = databasePath
    }

    deinit {
        try? close()
    }

    func open() throws {
        let directory = databasePath.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        if sqlite3_open(databasePath.path, &db) != SQLITE_OK {
            throw SQLiteStoreError.openFailed(lastErrorMessage)
        }

        try createSchema()

        if try loadOptional() == nil {
            try replace(AppSnapshot(
                accounts: [],
                sessions: [],
                importedFiles: [],
                transactions: [],
                categoryRules: [],
                budgets: [],
                updatedAt: Date()
            ))
        }
    }

    func close() throws {
        if let db {
            sqlite3_close(db)
            self.db = nil
        }
    }

    func load() throws -> AppSnapshot {
        if let snapshot = try loadOptional() {
            return snapshot
        }
        let empty = AppSnapshot(
            accounts: [],
            sessions: [],
            importedFiles: [],
            transactions: [],
            categoryRules: [],
            budgets: [],
            updatedAt: Date()
        )
        try replace(empty)
        return empty
    }

    func replace(_ snapshot: AppSnapshot) throws {
        try exec("BEGIN IMMEDIATE TRANSACTION;")
        do {
            try replaceSnapshot(snapshot)
            try replaceTypedTables(snapshot)
            try exec("COMMIT;")
        } catch {
            try? exec("ROLLBACK;")
            throw error
        }
    }

    private func createSchema() throws {
        try exec("""
        PRAGMA foreign_keys = ON;
        PRAGMA journal_mode = WAL;

        CREATE TABLE IF NOT EXISTS app_snapshot (
          id TEXT PRIMARY KEY,
          payload TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS accounts (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          institution TEXT NOT NULL,
          type TEXT NOT NULL,
          archived INTEGER NOT NULL,
          merged_into_account_id TEXT,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS import_sessions (
          id TEXT PRIMARY KEY,
          kind TEXT NOT NULL,
          created_at TEXT NOT NULL,
          note TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS imported_files (
          id TEXT PRIMARY KEY,
          session_id TEXT NOT NULL,
          file_name TEXT NOT NULL,
          source_type TEXT NOT NULL,
          imported_at TEXT NOT NULL,
          FOREIGN KEY (session_id) REFERENCES import_sessions(id)
        );

        CREATE TABLE IF NOT EXISTS transactions (
          id TEXT PRIMARY KEY,
          account_id TEXT NOT NULL,
          description TEXT NOT NULL,
          amount_cents INTEGER NOT NULL,
          booked_at TEXT NOT NULL,
          category TEXT,
          fingerprint TEXT NOT NULL UNIQUE,
          source_file_id TEXT,
          source_session_id TEXT,
          FOREIGN KEY (account_id) REFERENCES accounts(id)
        );

        CREATE TABLE IF NOT EXISTS category_rules (
          id TEXT PRIMARY KEY,
          keyword TEXT NOT NULL,
          category TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS budgets (
          id TEXT PRIMARY KEY,
          month TEXT NOT NULL,
          category TEXT NOT NULL,
          planned_cents INTEGER NOT NULL,
          UNIQUE(month, category)
        );

        PRAGMA user_version = 1;
        """)
    }

    private func replaceSnapshot(_ snapshot: AppSnapshot) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        let payload = String(decoding: data, as: UTF8.self)
        let updatedAt = ISO8601DateFormatter().string(from: snapshot.updatedAt)

        var statement: OpaquePointer?
        let sql = """
        INSERT INTO app_snapshot (id, payload, updated_at)
        VALUES ('current', ?, ?)
        ON CONFLICT(id) DO UPDATE SET payload = excluded.payload, updated_at = excluded.updated_at;
        """
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw SQLiteStoreError.prepareFailed(lastErrorMessage)
        }
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_text(statement, 1, payload, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 2, updatedAt, -1, SQLITE_TRANSIENT)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw SQLiteStoreError.stepFailed(lastErrorMessage)
        }
    }

    private func replaceTypedTables(_ snapshot: AppSnapshot) throws {
        let formatter = ISO8601DateFormatter()
        try exec("""
        DELETE FROM budgets;
        DELETE FROM category_rules;
        DELETE FROM transactions;
        DELETE FROM imported_files;
        DELETE FROM import_sessions;
        DELETE FROM accounts;
        """)

        for account in snapshot.accounts {
            try runPrepared(
                """
                INSERT INTO accounts (id, name, institution, type, archived, merged_into_account_id, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?);
                """,
                [
                    .text(account.id),
                    .text(account.name),
                    .text(account.institution),
                    .text(account.type),
                    .integer(account.archived ? 1 : 0),
                    .optionalText(account.mergedIntoAccountId),
                    .text(formatter.string(from: account.createdAt)),
                    .text(formatter.string(from: account.updatedAt))
                ]
            )
        }

        for session in snapshot.sessions {
            try runPrepared(
                """
                INSERT INTO import_sessions (id, kind, created_at, note)
                VALUES (?, ?, ?, ?);
                """,
                [
                    .text(session.id),
                    .text(session.kind),
                    .text(formatter.string(from: session.createdAt)),
                    .text(session.note)
                ]
            )
        }

        for file in snapshot.importedFiles {
            try runPrepared(
                """
                INSERT INTO imported_files (id, session_id, file_name, source_type, imported_at)
                VALUES (?, ?, ?, ?, ?);
                """,
                [
                    .text(file.id),
                    .text(file.sessionId),
                    .text(file.fileName),
                    .text(file.sourceType),
                    .text(formatter.string(from: file.importedAt))
                ]
            )
        }

        for transaction in snapshot.transactions {
            try runPrepared(
                """
                INSERT INTO transactions (id, account_id, description, amount_cents, booked_at, category, fingerprint, source_file_id, source_session_id)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?);
                """,
                [
                    .text(transaction.id),
                    .text(transaction.accountId),
                    .text(transaction.description),
                    .integer(transaction.amountInCents),
                    .text(formatter.string(from: transaction.bookedAt)),
                    .optionalText(transaction.category),
                    .text(transaction.fingerprint),
                    .optionalText(transaction.sourceFileId),
                    .optionalText(transaction.sourceSessionId)
                ]
            )
        }

        for rule in snapshot.categoryRules {
            try runPrepared(
                """
                INSERT INTO category_rules (id, keyword, category)
                VALUES (?, ?, ?);
                """,
                [.text(rule.id), .text(rule.keyword), .text(rule.category)]
            )
        }

        for budget in snapshot.budgets {
            try runPrepared(
                """
                INSERT INTO budgets (id, month, category, planned_cents)
                VALUES (?, ?, ?, ?);
                """,
                [.text(budget.id), .text(budget.month), .text(budget.category), .integer(budget.plannedInCents)]
            )
        }
    }

    private func loadOptional() throws -> AppSnapshot? {
        var statement: OpaquePointer?
        let sql = "SELECT payload FROM app_snapshot WHERE id = 'current' LIMIT 1;"
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw SQLiteStoreError.prepareFailed(lastErrorMessage)
        }
        defer { sqlite3_finalize(statement) }

        guard sqlite3_step(statement) == SQLITE_ROW else {
            return nil
        }
        guard let payloadPointer = sqlite3_column_text(statement, 0) else {
            return nil
        }

        let payload = String(cString: payloadPointer)
        let data = Data(payload.utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(AppSnapshot.self, from: data)
    }

    private func exec(_ sql: String) throws {
        var error: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &error) != SQLITE_OK {
            let message = error.map { String(cString: $0) } ?? lastErrorMessage
            sqlite3_free(error)
            throw SQLiteStoreError.execFailed(message)
        }
    }

    private func runPrepared(_ sql: String, _ values: [SQLiteValue]) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw SQLiteStoreError.prepareFailed(lastErrorMessage)
        }
        defer { sqlite3_finalize(statement) }

        for (index, value) in values.enumerated() {
            let position = Int32(index + 1)
            let result: Int32
            switch value {
            case .text(let text):
                result = sqlite3_bind_text(statement, position, text, -1, SQLITE_TRANSIENT)
            case .optionalText(let text):
                if let text {
                    result = sqlite3_bind_text(statement, position, text, -1, SQLITE_TRANSIENT)
                } else {
                    result = sqlite3_bind_null(statement, position)
                }
            case .integer(let integer):
                result = sqlite3_bind_int64(statement, position, sqlite3_int64(integer))
            }

            guard result == SQLITE_OK else {
                throw SQLiteStoreError.bindFailed(lastErrorMessage)
            }
        }

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw SQLiteStoreError.stepFailed(lastErrorMessage)
        }
    }

    private var lastErrorMessage: String {
        if let db, let message = sqlite3_errmsg(db) {
            return String(cString: message)
        }
        return "Unknown SQLite error"
    }
}
