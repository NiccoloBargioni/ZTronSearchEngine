# ZTronSearchEngineSQLite

The reference SQLite.swift adapter of ZTronSearchEngine (specification section 9.2, rules 7 and 8).

ZTronSearchEngine can search the rows of a SQLite database, but its core never imports
SQLite.swift: it talks to a database through a small boundary (`SearchDatabase`,
`SearchDatabaseConnection`, `SearchSQL`) that the host implements and injects. This package is
that implementation for hosts that use [SQLite.swift](https://github.com/stephencelis/SQLite.swift).
It is a separate package, so SQLite.swift never reaches the core products.

| Type | What it does |
| --- | --- |
| `SQLiteSearchDatabase` | Opens file, in-memory and URI locations as a SQLite.swift `Connection`. |
| `SQLiteSearchConnection` | Deferred read transactions, write transactions, the change stream from SQLite's update, commit and rollback hooks, and `withConnection` for the host's own statements. |
| `SearchSQL`, `SearchTableSource`, `SearchStringField`, `SearchFilterColumn` extensions | Render `Expression<String>`, any other typed expression and `Table` to the fragments core composes. |
| `BundleLocalizedStringResolver` | Resolves localization keys from the `.lproj` strings tables of the host's bundles. |

## Requirements

- iOS 15 or later. Tests run on macOS with `swift test`.
- SQLite.swift 0.16 or later. The package resolves 0.17.0 today and is tested against 0.16.0
  and 0.17.0; it uses no API that only the newer one has. Both need Swift tools 6.1, and 0.17
  requires macOS 12 when built for the Mac. The manifest says `from: "0.16.0"`, which is what
  "0.16 or later" means: a host that depends on a newer 0.x resolves it, and CI tests the
  version the package resolves and 0.16.0.
- Swift 6 language mode, with a plain `import SQLite`: no `@preconcurrency` is needed with
  either version.

## Wiring a host

The host declares its table once with SQLite.swift and reuses the same typed columns to tell
the engine what to search. With `import SQLite`, `import ZTronSearchEngine` and
`import ZTronSearchEngineSQLite`:

```swift
// 1. The host's schema. `SQLite.Expression` is spelled with its module because Foundation has
//    an `Expression` of its own on recent systems.
let tools = Table("tools")
let id = SQLite.Expression<Int64>("id")
let titleKey = SQLite.Expression<String>("title_key")     // a key of Catalog.strings
let summary = SQLite.Expression<String>("summary")        // the text itself, in English
let tags = SQLite.Expression<String?>("tags")             // "navigation, brass"
let platform = SQLite.Expression<String>("platform")      // "ios,mac"
let isPublished = SQLite.Expression<Bool>("is_published")
let updatedAt = SQLite.Expression<Date?>("updated_at")

// 2. Open the database through the adapter.
let database = SQLiteSearchDatabase(options: .init(enablesWAL: true))
let connection = try await database.connect(.file(databaseURL, readonly: false))

// 3. Say what to search, from the typed columns.
let source = SearchTableSource<AppSchema>(
    table: tools,
    id: id,
    kind: .tool,
    fields: [
        .init(role: .title, expression: titleKey, encoding: .localizedKey(table: "Catalog", bundle: "catalog")),
        .init(role: .text, expression: summary, encoding: .literal(language: "en")),
        .init(role: .keywords, expression: tags, separator: ","),
    ],
    filters: [.init(key: "platform", expression: platform, separator: ",")],
    predicate: isPublished,
    updatedAt: updatedAt
)

// 4. One context and its service. Once the context is indexed (above 500 rows, or with
//    `strategy: .indexed`) its index is kept in the same database, in `zt_search_*` tables
//    the engine writes through the connection.
let context = SearchContext<AppSchema>(
    id: "catalog",
    sources: [.database(connection, [source])],
    localizedStrings: BundleLocalizedStringResolver(bundles: ["catalog": catalogBundle]),
    indexStorage: .database(tablePrefix: "zt_search")
)
let service = SearchService<AppSchema>(context: context, configuration: configuration)
await service.waitUntilReady()

var hits: [SearchableID] = []
for await snapshot in await service.results(for: SearchQuery(text: "sextant"), trigger: .submit) {
    hits = snapshot.hits.map(\.id)                        // ends with [tools#17]
}

// 5. The host writes through the same connection, so the engine hears about it.
try await connection.withConnection { db in
    try db.run(tools.filter(id == 17).update(summary <- "Brass sextant with its case"))
}
```

Four names are the host's: `AppSchema` is its `SearchSchema`, `databaseURL` its database file,
`catalogBundle` the bundle that holds `Catalog.strings` (`Bundle.main` in most apps) and
`configuration` its `SearchEngineConfiguration` (`.default` will do). The sample is the code
`ReadmeSampleTests` compiles and runs, word for word:
`Findings_SQLiteTests.test_C2_m05_adapters_16_theReadmeSampleIsTheCodeTheTestRuns` reads this
file and the test and fails when they differ.

### Declaring a source

- **Fields.** A field is an `Expression<String>` or `Expression<String?>` and an encoding:
  `.literal(language:)` when the column holds the text, `.localizedKey(table:bundle:)` when it
  holds a key of a strings table, `.perRow(isKey:table:bundle:)` when a boolean column says
  which of the two a row holds.
- **Filters.** A filter is a key and any typed expression; its value reaches
  `Schema.Filter.init?(key:value:)` as text.
- **Predicate, not `filter`.** Pass the table without clauses and give the condition as
  `predicate:`. A table that carries clauses of its own (`tools.filter(...)`, a join, a column
  list) is rendered as a sub-select, which has no rowid: the engine then reads the whole source
  again on every change instead of the rows that changed.
- **Views and virtual tables.** A `View` is a source like any other, read again as a whole
  whenever one of the tables it reads changes (SQLite reports the tables, never the view; the
  adapter learns from the schema which tables a view reads). A `VirtualTable` (FTS3/4/5,
  R*Tree) is refreshed whenever its shadow tables change, row by row where the shadow table
  names its rowids (`_content`, `_docsize`, `_rowid`), as a whole otherwise. See "Changes".
- **Rowid.** `rowID:` is `.automatic` by default: `rowid` for a table or a virtual table, none
  for a view or a sub-select. Pass `.unavailable` for a table declared `WITHOUT ROWID`.
- **Other fragments.** `SearchSQL(expression)` renders any typed expression, `SearchSQL(table:)`
  a table, and core's own `SearchSQL(template:bindings:)` takes SQL written by hand. Templates
  and bindings are passed through untouched.

A statement whose bindings do not match its placeholders throws
`SQLiteSearchError.bindingCountMismatch` when it runs. SQLite.swift would trap. A value of a
type SQLite.swift cannot store (a conformance to `Binding` its documentation forbids) is bound
as `NULL`, and `SearchBindingValue(_:)` answers `nil` for it; SQLite.swift would trap on that too.

One thing SQLite.swift does not pass through untouched: a text value, bound or read, is a C
string, so it ends at the first NUL (`\0`). A title `"Brass\0 sextant"` is indexed as `"Brass"`,
and the same string held in a memory item is indexed whole; a bound `.text` that contains a NUL
reaches SQLite cut at the NUL. Put bytes that may contain a NUL in a `.blob`. The adapter's
binding-count check counts the way SQLite does, including stopping at a NUL, so a mismatch
throws instead of trapping.

## Changes

`SQLiteSearchConnection.changes(in:)` is fed by SQLite's update, commit and rollback hooks:

- each commit yields one `SearchDatabaseChange` per subscribed table it touched, with the
  rowids that were inserted, updated or deleted;
- a transaction that is rolled back yields nothing;
- every subscriber has a stream of its own, and a stream that is cancelled or dropped gives up
  its subscription.

The engine subscribes by itself. What the host has to do is make its writes through the
connection the engine reads from, with `withConnection`, and keep three rules:

1. The `Connection` handed to the body must not outlive it, and neither may a `Statement` or a
   row iterator made from it. Return plain values. The compiler enforces this in Swift 6 mode.
2. A transaction begun in a body must end in that body.
3. The update, commit and rollback hooks and the authorizer belong to the adapter. Subscribe to
   `changes(in:)` instead of setting them.

Three kinds of change need more than the update hook, and the adapter supplies it:

- **Views and virtual tables.** The hook reports the tables a view reads, never the view, and
  the shadow tables of a virtual table (`tool_index_content`, …), never the virtual table.
  The adapter looks every subscribed name up in the schema when the subscriptions change and
  after a statement that changed the schema: a view is routed from the tables it reads (found
  with SQLite's authorizer while a SELECT on the view is compiled, SQLite's own way to learn
  what a view depends on) and yields a change without rowids; a virtual table is routed from
  the tables named `<name>_…`, with the rowids the document shadow tables of FTS3/4/5
  (`_content`, `_docsize`) and R*Tree (`_rowid`) reported, which are the virtual table's own,
  and without rowids when only other shadow tables were written.
- **An `UPDATE` that changes the rowid** (`UPDATE tools SET id = 30 WHERE id = 3` on an
  `INTEGER PRIMARY KEY`, or `SET rowid = …`) is reported under the new rowid only, which would
  leave the row under the old rowid in the index. The authorizer sees such a statement when it
  is compiled; an update it then reports for the table makes the commit's change for that table
  one without rowids, so the table is read again as a whole. A statement prepared in an earlier
  transaction and run again is not recognized.
- **A dropped or re-created table.** `DROP TABLE` and `ALTER TABLE` remove rows the update hook
  never reports, so dropping a watched table, or replacing it wholesale (`DROP`, `CREATE`,
  re-insert in one transaction), would leave the old documents behind. The authorizer sees the
  drop or alter of a watched table (or of a table a watched view reads) and refreshes that source
  as a whole at the commit, so the removed rows leave the index.
- **Another connection.** The hook sees nothing of a commit made through another connection or
  by another process. While a stream is subscribed, the adapter reads SQLite's `data_version`
  at the start of every `read`, `write` and `withConnection` block; it changes when another
  connection has committed, never for this connection's own commits, and then every subscribed
  table receives a change without rowids, because nothing says which one changed. The engine
  reads whenever a page or a changed row is read, so the index follows at its next activity;
  between two blocks such a write is not seen.

SQLite does not report everything, and the adapter cannot either. The update hook stays silent
for writes made through another connection or by another process (seen only at the next block,
as above), for `WITHOUT ROWID` tables, for `DELETE FROM table` without a `WHERE` clause on a
table without triggers (use `DELETE FROM table WHERE 1`), for rows that `INSERT OR REPLACE`
removes to make room, for the old rowid of a renumbering `UPDATE` run through a statement
prepared in an earlier transaction, and for the rowids a `VACUUM` renumbers on a table without
an `INTEGER PRIMARY KEY`. After such a change, tell the engine:

```swift
connection.reportUnknownChanges(in: ["tools"])   // the table is read again as a whole
```

## Write-ahead logging

`SQLiteSearchDatabase.Options.enablesWAL` runs `PRAGMA journal_mode = WAL` when a file database
is opened. The specification recommends it when the host writes while the engine reads: with a
write-ahead log a reader on one connection never blocks a writer on another, and each page the
engine reads stays a consistent snapshot. The mode is stored in the database file. In-memory and
read-only databases are left alone, and so is `synchronous`.

`Options.busyTimeout` (5 seconds by default) is how long a statement waits for a lock held by
another connection before it fails with `SQLITE_BUSY`. The wait happens on the connection's own
queue.

A connection opened read-only refuses `write` with `SQLiteSearchError.readOnlyConnection`, so
it cannot hold the index: use `.files` or `.inMemory` index storage with it.

## Localized strings

`BundleLocalizedStringResolver` maps each `SearchBundleID` to a `Bundle` (`.main` is
`Bundle.main` unless the host registers another) and answers from the strings tables of the
bundle's `.lproj` directories:

```swift
let resolver = BundleLocalizedStringResolver(bundles: ["catalog": catalogBundle])
```

- `languages(bundle:table:)` lists the languages that have the table, the bundle's development
  localization first; core takes the first one as the base the others fall back to.
- `string(forKey:table:bundle:language:)` is `Bundle.localizedString(forKey:value:table:)` on
  the bundle of that language. A missing key is `nil`, never the key, also under the
  `NSShowNonLocalizedStrings` user default, which makes Foundation return its fallback value in
  capitals: the fallback the resolver passes has no letters.
- The resolver is immutable, which is what makes it `Sendable` without a lock: it finds every
  language bundle once, when it is created, and keeps them. Foundation keeps a strings table in
  memory once a bundle has read it, so the resolver adds no cache of its own.

## Concurrency

`SQLiteSearchConnection` is the one `@unchecked Sendable` of the adapter, as the specification
allows (section 9.2, rule 7). Its doc comment states the invariant: the SQLite.swift
`Connection`, and everything kept next to it, is only ever touched by a block running on one
private serial `DispatchQueue`. `read`, `write`, `withConnection` and `close` suspend the caller
and resume it with the result; nothing blocks a thread of Swift's cooperative pool. The hooks
and the authorizer run on that queue too, because SQLite calls them on the thread that runs or
compiles the statement.

## Tests

```sh
swift test
```

The tests use real SQLite databases, in memory and in temporary files, and strings bundles
written at test time. They cover connections, transactions, bindings, the change stream
(tables, views, virtual tables, renumbering updates, writes from another connection),
expression and table rendering (including core's composed SELECT), write-ahead logging, core's
index tables, the resolver, and a `SearchService` over a table of 200 rows from the first query
to the results after a change. `Findings_SQLiteTests` holds one test per finding of the
verification, named after its id.

Three tests in `EndToEndTests` commit while the engine pages through a table: during the first
load, during a `refresh()`, and a delete that moves a row across a page boundary. They hold the
engine to applying every change once the read is in.

`DatabaseTargetsTests` asserts the section 15.9 targets against a real database. Its budgets
mean nothing in an unoptimized build, so it skips itself in debug and runs with
`swift test -c release -Xswiftc -enable-testing --filter DatabaseTargetsTests`.

`.github/workflows/adapter-tests.yml` at the root of the repository is the GitHub Actions job
that runs the tests on a macOS runner, with and without Thread Sanitizer, against the
SQLite.swift the package resolves and against 0.16.0.
