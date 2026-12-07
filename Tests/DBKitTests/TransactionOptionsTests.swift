import DBKit
import Testing

@Suite struct TransactionOptionsTests {
    /// Without an isolation level the transaction keeps the server default, read committed.
    @Test(
        arguments: [
            (nil, false, "read committed", "off"),
            (.readCommitted, true, "read committed", "on"),
            (.repeatableRead, false, "repeatable read", "off"),
            (.serializable, true, "serializable", "on"),
        ] as [(Transaction.IsolationLevel?, Bool, String, String)])
    func transactionBeginsWithTheRequestedIsolationLevelAndAccessMode(
        isolationLevel: Transaction.IsolationLevel?, readOnly: Bool, shownIsolation: String, shownReadOnly: String
    ) async throws {
        try await testDatabase().transaction(isolationLevel: isolationLevel, readOnly: readOnly) { tx in
            let isolationSetting = try await tx.query("SHOW transaction_isolation").collect().first?.decode(String.self)
            let readOnlySetting = try await tx.query("SHOW transaction_read_only").collect().first?.decode(String.self)
            #expect(isolationSetting == shownIsolation)
            #expect(readOnlySetting == shownReadOnly)
        }
    }

    /// PostgreSQL takes a repeatable read snapshot at the first statement, so each transaction counts once before
    /// another connection commits a row. A default transaction sees that row, a repeatable read one doesn't.
    @Test func repeatableReadTransactionReadsOneSnapshot() async throws {
        try await withRealTable("repeatable_read_snapshot_rows", columns: "id BIGSERIAL PRIMARY KEY") { db in
            let count: PostgresQuery = "SELECT count(*) FROM repeatable_read_snapshot_rows"
            let insert: PostgresQuery = "INSERT INTO repeatable_read_snapshot_rows DEFAULT VALUES"

            try await db.transaction(isolationLevel: .repeatableRead, readOnly: true) { tx in
                #expect(try await integer(count, on: tx) == 0)
                try await db.query(insert)
                #expect(try await integer(count, on: tx) == 0)
            }

            try await db.transaction { tx in
                #expect(try await integer(count, on: tx) == 1)
                try await db.query(insert)
                #expect(try await integer(count, on: tx) == 2)
            }
        }
    }
}
