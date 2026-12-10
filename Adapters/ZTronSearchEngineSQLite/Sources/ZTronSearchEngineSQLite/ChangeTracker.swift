import Foundation
import ZTronSearchEngine

/// Turns SQLite's update, commit and rollback hooks into the boundary's change stream
/// (specification section 9.2, rules 5 and 8).
///
/// The update hook reports one row at a time; the tracker collects the rowids of the running
/// transaction per source. The commit hook seals them into one batch, the rollback hook throws
/// them away, and the connection publishes the sealed batches once the statement that committed
/// has returned. Every subscriber then receives, per commit, one `SearchDatabaseChange` for
/// each of its sources the commit touched.
///
/// A source a subscriber names is not always the table SQLite reports (``Schema``):
///
/// - A **view** is never reported. Its changes are the changes of the tables it reads, so a
///   commit that touched one of them yields a change without rowids for the view: a view has
///   no rowid, and the source is read again as a whole.
/// - A **virtual table** is never reported either: SQLite reports its shadow tables,
///   `<name>_content` and the like. A commit that touched a shadow table yields a change for
///   the virtual table, with the rowids the document shadow tables of FTS3/4/5 (`_content`,
///   `_docsize`) and R*Tree (`_rowid`) reported, which are the virtual table's rowids, or
///   without rowids when only other shadow tables were written.
/// - An **UPDATE that changes a row's rowid** is reported under the new rowid only. The
///   connection learns at compile time which statements may do that (the authorizer sees an
///   update of the rowid or of its INTEGER PRIMARY KEY alias) and tells the tracker; an update
///   reported for such a table in that transaction makes its change a whole-table refresh, so
///   the row under the old rowid leaves the index.
///
/// The rowids of a batch may include rows whose change was undone inside the transaction (a
/// statement that failed half way, `ROLLBACK TO` a savepoint). That is harmless: a subscriber
/// re-reads the rows it is told about.
///
/// The tracker is not thread-safe, on purpose. It is part of the state
/// ``SQLiteSearchConnection`` confines to its queue, which is also where SQLite calls the hooks
/// and the authorizer.
final class ChangeTracker {
    /// What the connection learned about the subscribed names from the schema, with every name
    /// folded like ``fold(_:)`` folds it.
    struct Schema: Equatable {
        /// Each subscribed view and the tables it reads.
        var views: [String: Set<String>] = [:]
        /// The subscribed virtual tables.
        var virtualTables: Set<String> = []
        /// The lowercased INTEGER PRIMARY KEY column of each subscribed table that has one: an
        /// update of it renumbers rows.
        var rowIDAliases: [String: String] = [:]
    }

    private struct Subscriber {
        /// Folded source name to the spellings the subscriber asked for.
        let tables: [String: [String]]
        let continuation: AsyncStream<SearchDatabaseChange>.Continuation
    }

    /// How a table SQLite reports reaches a subscribed source.
    private struct Route {
        enum Kind {
            /// The reported rowid is a rowid of the source.
            case rows
            /// The source has to be read again as a whole.
            case whole
            /// The source was written, but the reported rowid is not one of its own.
            case touched
        }

        let source: String
        let kind: Kind
    }

    /// What one commit did to one source.
    private struct Pending {
        var rows: Set<Int64> = []
        var whole = false
        var touched = false

        /// The rowids a change carries, or `nil` for a whole-table refresh.
        var rowIDs: Set<Int64>? {
            whole || (rows.isEmpty && touched) ? nil : rows
        }
    }

    private var subscribers: [UUID: Subscriber] = [:]
    /// The folded names of every source some subscriber listens to.
    private var watched: Set<String> = []
    private var schema = Schema()
    /// A table name as SQLite reports it, to the routes it takes. Filled as tables are seen,
    /// emptied when the subscriptions or the schema change.
    private var routes: [String: [Route]] = [:]
    /// The sources the running transaction touched.
    private var pending: [String: Pending] = [:]
    /// One entry per commit that has not been published yet.
    private var committed: [[String: Pending]] = []
    /// Subscribed tables for which a statement that may change rowids was compiled in the
    /// running transaction.
    private var renumbering: Set<String> = []
    /// Folded names of watched tables (directly, or as a view's base table) that a `DROP TABLE`
    /// or `ALTER TABLE` touched in the running transaction. The update hook does not report the
    /// rows a drop removes, so the sources they feed are refreshed as a whole at the commit.
    private var schemaAltered: Set<String> = []

    deinit {
        // A consumer must never wait forever on a stream nobody can feed any more.
        for subscriber in subscribers.values { subscriber.continuation.finish() }
    }

    // MARK: Subscriptions

    var subscriberCount: Int { subscribers.count }

    /// The folded names every subscriber listens to, for the connection to look up in the schema.
    var watchedNames: Set<String> { watched }

    func subscribe(_ id: UUID, to tables: Set<String>, _ continuation: AsyncStream<SearchDatabaseChange>.Continuation) {
        var folded: [String: [String]] = [:]
        for table in tables.sorted() {
            folded[Self.fold(table), default: []].append(table)
        }
        subscribers[id] = Subscriber(tables: folded, continuation: continuation)
        subscriptionsChanged()
    }

    func unsubscribe(_ id: UUID) {
        guard subscribers.removeValue(forKey: id) != nil else { return }
        subscriptionsChanged()
    }

    /// Ends every stream. Used when the connection closes.
    func finish() {
        for subscriber in subscribers.values { subscriber.continuation.finish() }
        subscribers.removeAll()
        pending.removeAll()
        committed.removeAll()
        renumbering.removeAll()
        subscriptionsChanged()
    }

    /// Replaces what is known about the subscribed names.
    func updateSchema(_ schema: Schema) {
        guard schema != self.schema else { return }
        self.schema = schema
        routes.removeAll(keepingCapacity: true)
    }

    private func subscriptionsChanged() {
        watched = Set(subscribers.values.flatMap { $0.tables.keys })
        routes.removeAll(keepingCapacity: true)
    }

    // MARK: Hooks

    /// The update hook: a row of `table` was inserted, updated or deleted.
    func rowChanged(in table: String, rowID: Int64, isUpdate: Bool) {
        guard !watched.isEmpty else { return }
        for route in routes(for: table) {
            var entry = pending[route.source, default: Pending()]
            switch route.kind {
            case .rows:
                entry.rows.insert(rowID)
                if isUpdate, renumbering.contains(route.source) { entry.whole = true }
            case .whole:
                entry.whole = true
            case .touched:
                entry.touched = true
            }
            pending[route.source] = entry
        }
    }

    /// The authorizer: a statement being compiled updates `column` of `table`. An update of the
    /// rowid, or of the INTEGER PRIMARY KEY that aliases it, may renumber rows.
    func statementUpdates(column: String, of table: String) {
        guard !watched.isEmpty else { return }
        let folded = Self.fold(table)
        guard watched.contains(folded) else { return }
        let lowercased = column.lowercased()
        if lowercased == "rowid" || schema.rowIDAliases[folded] == lowercased {
            renumbering.insert(folded)
        }
    }

    /// The authorizer: a `DROP TABLE` or `ALTER TABLE` statement for `table` is being compiled.
    /// If `table` feeds a watched source, that source is refreshed as a whole at the commit, so
    /// the rows the drop removes (which the update hook never reports) leave the index.
    func tableSchemaChanged(_ table: String) {
        guard !watched.isEmpty else { return }
        let folded = Self.fold(table)
        guard !routes(for: folded).isEmpty else { return }
        schemaAltered.insert(folded)
    }

    /// The commit hook: the running transaction is about to commit.
    func transactionWillCommit() {
        renumbering.removeAll()
        for table in schemaAltered {
            for route in routes(for: table) {
                pending[route.source, default: Pending()].whole = true
            }
        }
        schemaAltered.removeAll()
        guard !pending.isEmpty else { return }
        committed.append(pending)
        pending.removeAll(keepingCapacity: true)
    }

    /// The rollback hook: the running transaction was rolled back.
    func transactionDidRollBack() {
        renumbering.removeAll()
        schemaAltered.removeAll()
        pending.removeAll(keepingCapacity: true)
    }

    // MARK: Publishing

    /// Sends the sealed batches to the subscribers, one commit after the other.
    func publishCommitted() {
        guard !committed.isEmpty else { return }
        let batches = committed
        committed.removeAll()
        guard !subscribers.isEmpty else { return }
        for batch in batches {
            let changes = batch.sorted { $0.key < $1.key }
            for subscriber in subscribers.values {
                for (source, entry) in changes {
                    for spelling in subscriber.tables[source] ?? [] {
                        subscriber.continuation.yield(SearchDatabaseChange(table: spelling, rowIDs: entry.rowIDs))
                    }
                }
            }
        }
    }

    /// Forgets what has not been published: the commit it was collected for did not happen.
    func discardUnpublished() {
        pending.removeAll(keepingCapacity: true)
        committed.removeAll()
        renumbering.removeAll()
        schemaAltered.removeAll()
    }

    /// Tells the subscribers of `tables` that they changed in a way SQLite did not report row
    /// by row.
    func publishUnknownChanges(in tables: Set<String>) {
        let folded = Set(tables.map(Self.fold)).sorted()
        for subscriber in subscribers.values {
            for table in folded {
                for spelling in subscriber.tables[table] ?? [] {
                    subscriber.continuation.yield(SearchDatabaseChange(table: spelling, rowIDs: nil))
                }
            }
        }
    }

    /// Tells every subscriber that every one of its sources may have changed: another
    /// connection committed, and the hooks of this one saw nothing of it.
    func publishForeignChanges() {
        for subscriber in subscribers.values {
            for source in subscriber.tables.keys.sorted() {
                for spelling in subscriber.tables[source] ?? [] {
                    subscriber.continuation.yield(SearchDatabaseChange(table: spelling, rowIDs: nil))
                }
            }
        }
    }

    // MARK: Routes

    /// Shadow tables of FTS3/4/5 and R*Tree whose rowid is the virtual table's own.
    private static let documentShadowSuffixes: Set<Substring> = ["content", "docsize", "rowid"]

    private func routes(for table: String) -> [Route] {
        if let known = routes[table] { return known }
        let folded = Self.fold(table)
        var found: [Route] = []
        if watched.contains(folded), schema.views[folded] == nil, !schema.virtualTables.contains(folded) {
            found.append(Route(source: folded, kind: .rows))
        }
        for (view, bases) in schema.views where bases.contains(folded) {
            found.append(Route(source: view, kind: .whole))
        }
        for virtualTable in schema.virtualTables where folded.count > virtualTable.count + 1 && folded.hasPrefix(virtualTable + "_") {
            let suffix = folded.dropFirst(virtualTable.count + 1)
            found.append(Route(source: virtualTable, kind: Self.documentShadowSuffixes.contains(suffix) ? .rows : .touched))
        }
        routes[table] = found
        return found
    }

    // MARK: Names

    /// SQLite compares table names without regard to ASCII case, and the update hook reports a
    /// name as the schema spells it; a subscriber may have spelled it differently.
    static func fold(_ name: String) -> String {
        guard name.utf8.contains(where: { (0x41 ... 0x5A).contains($0) }) else { return name }
        return String(decoding: name.utf8.map { (0x41 ... 0x5A).contains($0) ? $0 | 0x20 : $0 }, as: UTF8.self)
    }
}
