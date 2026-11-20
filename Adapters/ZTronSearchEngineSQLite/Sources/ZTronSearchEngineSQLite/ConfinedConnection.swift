import Dispatch
import Foundation
import SQLite
import SQLite3
import ZTronSearchEngine

/// Everything ``SQLiteSearchConnection`` confines to its serial queue: the SQLite.swift
/// `Connection`, the transactions run on it and the change tracker its hooks feed.
///
/// Nothing in this type is thread-safe and nothing has to be. Each entry point checks that it
/// runs on the queue, so a call from anywhere else traps instead of racing.
final class ConfinedConnection {
    private let queue: DispatchQueue
    private var connection: Connection?
    private let isReadOnly: Bool
    private let changes = ChangeTracker()

    /// What the authorizer saw since it was last read, on the queue only.
    private var collectingReads = false
    private var readTables: Set<String> = []
    private var schemaChanged = false
    /// SQLite's `data_version` when it was last read: it moves when another connection commits.
    private var lastDataVersion: Int64?

    /// Opens the database. Runs on `queue`, like everything else here.
    init(location: SearchDatabaseLocation, options: SQLiteSearchDatabase.Options, queue: DispatchQueue) throws {
        dispatchPrecondition(condition: .onQueue(queue))
        self.queue = queue

        let connection: Connection
        let canJournal: Bool
        switch location {
        case .file(let url, let readonly):
            guard url.isFileURL else { throw SQLiteSearchError.unsupportedLocation(url.absoluteString) }
            // A path that does not start with `file:` is taken as it is, whatever it contains.
            connection = try Connection(.uri(url.path), readonly: readonly)
            canJournal = true
        case .inMemory:
            connection = try Connection(.inMemory)
            canJournal = false
        case .uri(let uri):
            connection = try Connection(.uri(uri))
            canJournal = !uri.isEmpty && uri != ":memory:"
        }

        // SQLite decides: a `mode=ro` URI or a file without write permission is read-only too.
        isReadOnly = connection.readonly
        // SQLite counts the timeout in milliseconds, in 32 bits.
        connection.busyTimeout = min(max(0, options.busyTimeout), 1_000_000)
        if options.enablesWAL, canJournal, !isReadOnly {
            // SQLite answers with the mode in force. A database that cannot use a write-ahead
            // log (an in-memory database behind a URI, some network volumes) keeps its own.
            _ = try connection.scalar("PRAGMA journal_mode = WAL")
        }

        // SQLite calls the hooks on the thread that runs the statement, which is this queue.
        // The rollback hook is the one exception, and so the one hook that does not check: it
        // also fires when a connection is released with a transaction still open, wherever
        // that happens, at a time when nothing else can touch the tracker.
        connection.updateHook { [changes, queue] operation, _, table, rowID in
            dispatchPrecondition(condition: .onQueue(queue))
            changes.rowChanged(in: table, rowID: rowID, isUpdate: operation == .update)
        }
        connection.commitHook { [changes, queue] in
            dispatchPrecondition(condition: .onQueue(queue))
            changes.transactionWillCommit()
        }
        connection.rollbackHook { [changes] in
            changes.transactionDidRollBack()
        }
        self.connection = connection
        // The authorizer runs while a statement is compiled, on this queue too. It refuses
        // nothing; it is how the adapter learns what a view reads, that the schema changed, and
        // that a statement updates a table's rowid (`ChangeTracker`).
        sqlite3_set_authorizer(connection.handle, { context, action, first, second, _, _ in
            guard let context else { return SQLITE_OK }
            let confined = Unmanaged<ConfinedConnection>.fromOpaque(context).takeUnretainedValue()
            confined.authorize(action, first.map { String(cString: $0) }, second.map { String(cString: $0) })
            return SQLITE_OK
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    deinit {
        if let connection {
            sqlite3_set_authorizer(connection.handle, nil, nil)
        }
    }

    // MARK: Transactions

    /// Runs `body` inside a deferred transaction: every statement of the body reads the same
    /// snapshot.
    func read<T>(_ body: (any SearchDatabaseReader) throws -> T) throws -> T {
        try transaction(.deferred) { try body($0) }
    }

    /// Runs `body` inside a transaction that takes the write lock up front. Commits when the
    /// body returns, rolls back when it throws.
    func write<T>(_ body: (any SearchDatabaseWriter) throws -> T) throws -> T {
        dispatchPrecondition(condition: .onQueue(queue))
        guard connection != nil else { throw SQLiteSearchError.connectionClosed }
        guard !isReadOnly else { throw SQLiteSearchError.readOnlyConnection }
        do {
            return try transaction(.immediate) { try body($0) }
        } catch {
            // Nothing was committed, so nothing this transaction touched may be announced.
            changes.discardUnpublished()
            throw error
        }
    }

    /// Runs the host's own statements on the connection.
    func withConnection<T>(_ body: (Connection) throws -> T) throws -> T {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let connection else { throw SQLiteSearchError.connectionClosed }
        noteDataVersion(connection)
        return try body(connection)
    }

    /// Spelled out instead of `Connection.transaction(_:block:)` for two reasons: the body's
    /// value comes back without a detour, and a `ROLLBACK` that fails because SQLite already
    /// rolled back on its own never replaces the error that caused it.
    private func transaction<T>(_ mode: Connection.TransactionMode, _ body: (SQLiteSearchSession) throws -> T) throws -> T {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let connection else { throw SQLiteSearchError.connectionClosed }
        try connection.execute("BEGIN \(mode.rawValue) TRANSACTION")
        let session = SQLiteSearchSession(connection)
        defer { session.end() }
        do {
            noteDataVersion(connection)
            let value = try body(session)
            try connection.execute("COMMIT TRANSACTION")
            return value
        } catch {
            try? connection.execute("ROLLBACK TRANSACTION")
            throw error
        }
    }

    // MARK: Changes

    func subscribe(_ id: UUID, to tables: Set<String>, _ continuation: AsyncStream<SearchDatabaseChange>.Continuation) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard let connection else {
            continuation.finish()
            return
        }
        changes.subscribe(id, to: tables, continuation)
        resolveSchema(connection)
        // From here on a foreign commit is told apart from what this connection commits itself.
        lastDataVersion = dataVersion(connection)
    }

    func unsubscribe(_ id: UUID) {
        dispatchPrecondition(condition: .onQueue(queue))
        changes.unsubscribe(id)
        if let connection { resolveSchema(connection) }
    }

    var subscriberCount: Int {
        dispatchPrecondition(condition: .onQueue(queue))
        return changes.subscriberCount
    }

    func publishUnknownChanges(in tables: Set<String>) {
        dispatchPrecondition(condition: .onQueue(queue))
        changes.publishUnknownChanges(in: tables)
    }

    /// Publishes the commits of the block that just ran. Called at the end of every block, when
    /// the statements that committed have returned.
    func publishCommittedChanges() {
        dispatchPrecondition(condition: .onQueue(queue))
        changes.publishCommitted()
        if schemaChanged, let connection {
            // A view or a virtual table may have appeared, gone or changed what it reads.
            schemaChanged = false
            resolveSchema(connection)
        }
    }

    // MARK: Closing

    func close() {
        dispatchPrecondition(condition: .onQueue(queue))
        changes.finish()
        guard let connection else { return }
        connection.updateHook(nil)
        connection.commitHook(nil)
        connection.rollbackHook(nil)
        sqlite3_set_authorizer(connection.handle, nil, nil)
        // A SQLite.swift `Connection` closes its database when it is released, and this was the
        // last reference to it: every reader and writer gave theirs up when its body returned.
        self.connection = nil
    }

    // MARK: The authorizer

    private func authorize(_ action: Int32, _ first: String?, _ second: String?) {
        switch action {
        case SQLITE_READ:
            if collectingReads, let table = first { readTables.insert(table) }
        case SQLITE_UPDATE:
            if let table = first, let column = second { changes.statementUpdates(column: column, of: table) }
        case SQLITE_DROP_TABLE, SQLITE_DROP_TEMP_TABLE, SQLITE_ALTER_TABLE:
            // The rows a drop or a rebuild removes are not reported by the update hook: the
            // source refreshes as a whole so they leave the index.
            if let table = first { changes.tableSchemaChanged(table) }
            schemaChanged = true
        case SQLITE_CREATE_TABLE, SQLITE_CREATE_TEMP_TABLE,
             SQLITE_CREATE_VIEW, SQLITE_CREATE_TEMP_VIEW, SQLITE_DROP_VIEW, SQLITE_DROP_TEMP_VIEW,
             SQLITE_CREATE_VTABLE, SQLITE_DROP_VTABLE:
            schemaChanged = true
        default:
            break
        }
    }

    // MARK: The schema behind the subscribed names

    /// Looks every subscribed name up in the schema: a view is routed from the tables it reads,
    /// a virtual table from its shadow tables, and a table remembers its INTEGER PRIMARY KEY.
    /// Runs between blocks, never inside a hook.
    private func resolveSchema(_ connection: Connection) {
        var schema = ChangeTracker.Schema()
        let names = changes.watchedNames
        guard !names.isEmpty else {
            changes.updateSchema(schema)
            return
        }
        for name in names.sorted() {
            guard let object = schemaObject(named: name, on: connection) else { continue }
            switch object.type {
            case "view":
                let read = tablesRead(by: object.name, on: connection).subtracting([name])
                schema.views[name] = read.filter { base in
                    // The hook reports tables; a nested view is not one of them.
                    schemaObject(named: base, on: connection)?.type == "table"
                }
            case "table" where object.sql.uppercased().hasPrefix("CREATE VIRTUAL TABLE"):
                schema.virtualTables.insert(name)
            case "table":
                if let alias = rowIDAlias(of: object.name, on: connection) { schema.rowIDAliases[name] = alias }
            default:
                break
            }
        }
        changes.updateSchema(schema)
    }

    private struct SchemaObject {
        let type: String
        /// The name as the schema spells it.
        let name: String
        let sql: String
    }

    /// The table or view called `name`, compared the way SQLite compares names.
    private func schemaObject(named name: String, on connection: Connection) -> SchemaObject? {
        guard let statement = try? connection.prepare(
            "SELECT type, name, sql FROM sqlite_master WHERE name = ? COLLATE NOCASE AND type IN ('table', 'view') LIMIT 1", name
        ), (try? statement.step()) == true else { return nil }
        let type: (any Binding)? = statement.row[0]
        let spelled: (any Binding)? = statement.row[1]
        let sql: (any Binding)? = statement.row[2]
        guard let type = type as? String, let spelled = spelled as? String else { return nil }
        return SchemaObject(type: type, name: spelled, sql: (sql as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// The tables a view reads, from the authorizer's `SQLITE_READ` callbacks while a SELECT on
    /// the view is compiled: SQLite's own way to learn what a view depends on. The statement is
    /// compiled only, never run.
    private func tablesRead(by view: String, on connection: Connection) -> Set<String> {
        collectingReads = true
        readTables.removeAll()
        defer {
            collectingReads = false
            readTables.removeAll()
        }
        _ = try? connection.prepare("SELECT * FROM \(SearchSQL.quote(view)) LIMIT 0")
        return Set(readTables.map(ChangeTracker.fold))
    }

    /// The lowercased name of the table's INTEGER PRIMARY KEY, which aliases its rowid, or `nil`.
    private func rowIDAlias(of table: String, on connection: Connection) -> String? {
        guard let statement = try? connection.prepare("PRAGMA table_info(\(SearchSQL.quote(table)))") else { return nil }
        var keys: [(name: String, type: String)] = []
        while (try? statement.step()) == true {
            let primaryKey: (any Binding)? = statement.row[5]
            guard let position = primaryKey as? Int64, position > 0 else { continue }
            let name: (any Binding)? = statement.row[1]
            let type: (any Binding)? = statement.row[2]
            keys.append((name: (name as? String) ?? "", type: (type as? String) ?? ""))
        }
        guard keys.count == 1, keys[0].type.uppercased() == "INTEGER" else { return nil }
        return keys[0].name.lowercased()
    }

    // MARK: Foreign writes

    /// Compares SQLite's `data_version` with the one seen last: it changes when another
    /// connection commits, never for this connection's own commits. A change makes every
    /// subscribed source refresh, because the hooks saw none of what changed.
    private func noteDataVersion(_ connection: Connection) {
        guard changes.subscriberCount > 0, let version = dataVersion(connection) else { return }
        defer { lastDataVersion = version }
        if let last = lastDataVersion, last != version {
            changes.publishForeignChanges()
        }
    }

    private func dataVersion(_ connection: Connection) -> Int64? {
        (try? connection.scalar("PRAGMA data_version")) as? Int64
    }
}

/// The reader and writer handed to the body of a transaction.
///
/// It lives exactly as long as its transaction: once the body returned it refuses every call,
/// so a session that leaked out of its body cannot reach the connection.
final class SQLiteSearchSession: SearchDatabaseWriter {
    private var connection: Connection?

    init(_ connection: Connection) {
        self.connection = connection
    }

    func end() {
        connection = nil
    }

    /// Every row of the statement, read before this method returns, so the sequence holds
    /// plain values and outlives the transaction safely.
    func rows(_ statement: SearchSQL) throws -> AnySequence<SearchRow> {
        let prepared = try prepare(statement)
        let columns = prepared.columnCount
        var rows: [SearchRow] = []
        while try prepared.step() {
            // The cursor is only asked for once there is a row: SQLite.swift builds it from
            // the compiled statement, and a text without a statement in it has none.
            let cursor = prepared.row
            var values: [SearchBindingValue?] = []
            values.reserveCapacity(columns)
            for column in 0..<columns {
                let value: (any Binding)? = cursor[column]
                // A value read from SQLite is always one of the five storage classes.
                values.append(SearchBindingValue(value) ?? .null)
            }
            rows.append(SearchRow(values: values))
        }
        return AnySequence(rows)
    }

    /// The first value of the first row: `nil` when the statement returns no row, `.null` when
    /// the value is SQL `NULL`.
    func scalar(_ statement: SearchSQL) throws -> SearchBindingValue? {
        let prepared = try prepare(statement)
        guard try prepared.step(), prepared.columnCount > 0 else { return nil }
        let value: (any Binding)? = prepared.row[0]
        return SearchBindingValue(value) ?? .null
    }

    /// Runs the statement to its end and returns the rows it changed itself: `sqlite3_changes`,
    /// and zero for a statement that changes none (SQLite leaves the previous count in place
    /// after a `CREATE TABLE`, for one).
    func run(_ statement: SearchSQL) throws -> Int {
        let connection = try live()
        let before = connection.totalChanges
        let prepared = try prepare(statement)
        while try prepared.step() {}
        return connection.totalChanges == before ? 0 : connection.changes
    }

    private func live() throws -> Connection {
        guard let connection else { throw SQLiteSearchError.transactionEnded }
        return connection
    }

    /// Compiles the template and binds the values, untouched and in order.
    private func prepare(_ statement: SearchSQL) throws -> Statement {
        let connection = try live()
        let prepared = try connection.prepare(statement.template)
        let expected = try parameterCount(of: statement.template, on: connection)
        guard expected == statement.bindings.count else {
            throw SQLiteSearchError.bindingCountMismatch(
                expected: expected, provided: statement.bindings.count, statement: statement.template
            )
        }
        guard !statement.bindings.isEmpty else { return prepared }
        return prepared.bind(statement.bindings.map(\.sqliteBinding))
    }

    /// How many parameters the statement has, the way SQLite counts them.
    ///
    /// `SQLParameterCounter` matches SQLite exactly for ASCII templates without an embedded NUL,
    /// which is every statement the engine composes and every well-formed host template. A
    /// template that carries a byte outside ASCII (a byte-order mark, say, which SQLite's
    /// tokenizer treats unlike `SQLParameterCounter` does) is counted by SQLite itself: it is
    /// compiled once more only to read `sqlite3_bind_parameter_count`, so a mismatched binding
    /// count throws here instead of trapping in SQLite.swift's `bind`.
    private func parameterCount(of template: String, on connection: Connection) throws -> Int {
        guard template.utf8.contains(where: { $0 >= 0x80 }) else {
            return SQLParameterCounter.parameterCount(in: template)
        }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        // SQLite stops at the first NUL, like SQLite.swift's own prepare above; the statement it
        // compiled above proves the template is valid, so this compiles too.
        guard sqlite3_prepare_v2(connection.handle, template, -1, &statement, nil) == SQLITE_OK else {
            return SQLParameterCounter.parameterCount(in: template)
        }
        return Int(sqlite3_bind_parameter_count(statement))
    }
}
