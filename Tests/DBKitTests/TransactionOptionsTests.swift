import DBKit
import Testing

@Suite struct TransactionOptionsTests {
    /// An expected value of `nil` means the database's default: with neither option, `BEGIN` keeps it.
    @Test(
        arguments: [
            (nil, false, nil, nil),
            (.readCommitted, true, "read committed", "on"),
            (.repeatableRead, false, "repeatable read", "off"),
            (.serializable, true, "serializable", "on"),
        ] as [(Transaction.IsolationLevel?, Bool, String?, String?)])
    func transactionBeginsWithTheRequestedIsolationLevelAndAccessMode(
        isolationLevel: Transaction.IsolationLevel?, readOnly: Bool, shownIsolation: String?, shownReadOnly: String?
    ) async throws {
        try await testDatabase().transaction(isolationLevel: isolationLevel, readOnly: readOnly) { tx in
            let isolationSetting = try await show("transaction_isolation", on: tx)
            let readOnlySetting = try await show("transaction_read_only", on: tx)
            let defaultIsolation = try await show("default_transaction_isolation", on: tx)
            let defaultReadOnly = try await show("default_transaction_read_only", on: tx)
            #expect(isolationSetting == shownIsolation ?? defaultIsolation)
            #expect(readOnlySetting == shownReadOnly ?? defaultReadOnly)
        }
    }

    /// PostgreSQL takes a repeatable read snapshot at the first statement, so each transaction counts once before
    /// another connection commits a row. A read committed transaction sees that row, a repeatable read one doesn't.
    @Test func repeatableReadTransactionReadsOneSnapshot() async throws {
        try await withRealTable("repeatable_read_snapshot_rows", columns: "id BIGSERIAL PRIMARY KEY") { db in
            let count: PostgresQuery = "SELECT count(*) FROM repeatable_read_snapshot_rows"
            let insert: PostgresQuery = "INSERT INTO repeatable_read_snapshot_rows DEFAULT VALUES"

            try await db.transaction(isolationLevel: .repeatableRead, readOnly: true) { tx in
                #expect(try await integer(count, on: tx) == 0)
                try await db.query(insert)
                #expect(try await integer(count, on: tx) == 0)
            }

            try await db.transaction(isolationLevel: .readCommitted) { tx in
                #expect(try await integer(count, on: tx) == 1)
                try await db.query(insert)
                #expect(try await integer(count, on: tx) == 2)
            }
        }
    }
}

private func show(_ setting: String, on tx: Transaction) async throws -> String? {
    try await tx.query("SHOW \(unescaped: setting)").collect().first?.decode(String.self)
}
