import Foundation
import SQLite
import XCTest
import ZTronSearchEngine
@testable import ZTronSearchEngineSQLite

/// One test per finding of the verification (`Verification/REPORT.md`), named after the finding's
/// id. Each test failed against commit `cee4620` before its fix; see
/// `Verification/fixes/adapters-assetkit-sqlite.md` for the failure output.
final class Findings_SQLiteTests: XCTestCase {
    private func change(_ table: String, _ rowIDs: Set<Int64>?) -> SearchDatabaseChange {
        SearchDatabaseChange(table: table, rowIDs: rowIDs)
    }

    private func makeConfiguration() -> SearchEngineConfiguration {
        SearchEngineConfiguration(locale: Locale(identifier: "en"), secondaryLanguages: .none, lexicalDebounce: 0, semanticDebounce: 0)
    }

    // MARK: C2-m05-adapters-03: view and virtual-table sources

    /// A commit on a view's base table reaches the subscribers of the view, as a change without
    /// rowids: a view has none, so the source is read again as a whole.
    func test_C2_m05_adapters_03_aChangeOnABaseTableReachesTheSubscribersOfTheView() async throws {
        let connection = try await SQLiteSearchDatabase().connect(.inMemory)
        try await connection.execute([
            "CREATE TABLE tools (id INTEGER PRIMARY KEY, title TEXT NOT NULL, is_published INTEGER NOT NULL DEFAULT 1)",
            "CREATE TABLE tips (id INTEGER PRIMARY KEY, body TEXT NOT NULL)",
            "CREATE VIEW published_tools AS SELECT id, title FROM tools WHERE is_published = 1",
            "INSERT INTO tools (title) VALUES ('compass'), ('sextant')",
        ])
        let stream = connection.changes(in: ["published_tools", changeMarker])

        // Through the base table directly, and through an INSTEAD OF trigger on the view.
        try await connection.execute(["UPDATE tools SET title = 'pocket compass' WHERE id = 1"])
        sendMarker(on: connection)
        var received = try await changesBeforeMarker(in: stream)
        XCTAssertEqual(received, [change("published_tools", nil)], "a write to the base table refreshes the view")

        try await connection.execute([
            "CREATE TRIGGER rename_tool INSTEAD OF UPDATE OF title ON published_tools BEGIN UPDATE tools SET title = new.title WHERE id = old.id; END",
        ])
        try await connection.execute(["UPDATE published_tools SET title = 'brass sextant' WHERE id = 2"])
        sendMarker(on: connection)
        received = try await changesBeforeMarker(in: stream)
        XCTAssertEqual(received, [change("published_tools", nil)], "a write through the view's trigger refreshes the view")

        // A table the view does not read leaves it alone.
        try await connection.execute(["INSERT INTO tips (body) VALUES ('hold it level')"])
        sendMarker(on: connection)
        received = try await changesBeforeMarker(in: stream)
        XCTAssertEqual(received, [])
        await connection.close()
    }

    /// A `SearchService` over a view sees a change made to the view's base table.
    func test_C2_m05_adapters_03_aViewBackedContextRefreshesWhenItsBaseTableChanges() async throws {
        let connection = try await SQLiteSearchDatabase().connect(.inMemory)
        try await connection.execute([
            "CREATE TABLE tools (id INTEGER PRIMARY KEY, title TEXT NOT NULL, is_published INTEGER NOT NULL DEFAULT 1)",
            "CREATE VIEW published_tools AS SELECT id, title FROM tools WHERE is_published = 1",
            "INSERT INTO tools (id, title) VALUES (1, 'compass'), (2, 'sextant'), (3, 'astrolabe')",
            "UPDATE tools SET is_published = 0 WHERE id = 3",
        ])
        let view = View("published_tools")
        let id = SQLite.Expression<Int64>("id")
        let title = SQLite.Expression<String>("title")
        let source = SearchTableSource<CatalogSchema>(
            table: view, id: id, kind: .tool,
            fields: [.init(role: .title, expression: title, encoding: .literal(language: "en"))]
        )
        XCTAssertEqual(source.name, "published_tools")
        let service = SearchService<CatalogSchema>(
            context: SearchContext(id: "published", sources: [.database(connection, [source])], indexStorage: .inMemory),
            configuration: makeConfiguration()
        )
        await service.waitUntilReady()
        let count = await service.count
        XCTAssertEqual(count, 2, "the unpublished row is not in the view")
        let compass = await hitIDs(of: service, for: "compass")
        XCTAssertEqual(compass, ["published_tools#1"])

        // The host writes to the base table, as it must: a view cannot be written to directly.
        try await connection.withConnection { db in
            try db.run("UPDATE tools SET title = 'pocket compass' WHERE id = 1")
            try db.run("UPDATE tools SET is_published = 1 WHERE id = 3")
        }

        let renamed = await eventually { await hitIDs(of: service, for: "pocket") == ["published_tools#1"] }
        XCTAssertTrue(renamed, "the view-backed context must pick up the renamed row")
        let published = await eventually { await hitIDs(of: service, for: "astrolabe") == ["published_tools#3"] }
        XCTAssertTrue(published, "a row that entered the view must become searchable")
        await connection.close()
    }

    /// A write to a virtual table reaches the subscribers of the virtual table, although SQLite
    /// reports it under the shadow tables.
    func test_C2_m05_adapters_03_aWriteToAVirtualTableReachesItsSubscribers() async throws {
        let connection = try await SQLiteSearchDatabase().connect(.inMemory)
        do {
            try await connection.execute(["CREATE VIRTUAL TABLE tool_index USING fts5(title)"])
        } catch {
            throw XCTSkip("this SQLite has no FTS5: \(error)")
        }
        let stream = connection.changes(in: ["tool_index", changeMarker])

        try await connection.execute(["INSERT INTO tool_index (rowid, title) VALUES (7, 'compass')"])
        sendMarker(on: connection)
        var received = try await changesBeforeMarker(in: stream)
        XCTAssertEqual(received.count, 1, "one commit, one change: \(received)")
        XCTAssertEqual(received.first?.table, "tool_index")
        XCTAssertTrue(received.first?.rowIDs == nil || received.first?.rowIDs == [7], "the change names the document, or the whole table: \(received)")

        try await connection.execute(["UPDATE tool_index SET title = 'pocket compass' WHERE rowid = 7"])
        sendMarker(on: connection)
        received = try await changesBeforeMarker(in: stream)
        XCTAssertEqual(received.map(\.table), ["tool_index"])
        XCTAssertTrue(received.first?.rowIDs == nil || received.first?.rowIDs == [7], "\(received)")
        await connection.close()
    }

    // MARK: C2-m05-adapters-07: an UPDATE that changes the rowid

    /// The update hook reports the new rowid only. The old row must be removed from the index all
    /// the same, so the change carries the old rowid too, or refreshes the table as a whole.
    func test_C2_m05_adapters_07_anUpdateThatChangesTheRowidDoesNotLeaveAGhost() async throws {
        let connection = try await SQLiteSearchDatabase().connect(.inMemory)
        try await connection.execute([
            "CREATE TABLE tools (id INTEGER PRIMARY KEY, title TEXT NOT NULL)",
            "INSERT INTO tools (id, title) VALUES (1, 'compass'), (2, 'sextant'), (3, 'astrolabe')",
        ])
        let stream = connection.changes(in: ["tools", changeMarker])

        try await connection.execute(["UPDATE tools SET id = 30 WHERE id = 3"])
        sendMarker(on: connection)
        var received = try await changesBeforeMarker(in: stream)
        XCTAssertEqual(received.count, 1, "\(received)")
        let renumbered = try XCTUnwrap(received.first)
        XCTAssertEqual(renumbered.table, "tools")
        XCTAssertTrue(renumbered.rowIDs == nil || renumbered.rowIDs?.isSuperset(of: [3, 30]) == true, "the old rowid must be covered: \(renumbered)")

        // The same through SQLite.swift's typed update, and through the rowid itself.
        let tools = Table("tools")
        let id = SQLite.Expression<Int64>("id")
        try await connection.withConnection { db in
            try db.run(tools.filter(id == 2).update(id <- 20))
        }
        try await connection.execute(["UPDATE tools SET rowid = 10 WHERE rowid = 1"])
        sendMarker(on: connection)
        received = try await changesBeforeMarker(in: stream)
        XCTAssertEqual(received.count, 2, "\(received)")
        for (change, old) in zip(received, [Int64(2), Int64(1)]) {
            XCTAssertTrue(change.rowIDs == nil || change.rowIDs?.contains(old) == true, "the old rowid \(old) must be covered: \(change)")
        }

        // An ordinary update keeps its rowids: nothing above made the table coarse for good.
        try await connection.execute(["UPDATE tools SET title = 'brass sextant' WHERE id = 20"])
        sendMarker(on: connection)
        received = try await changesBeforeMarker(in: stream)
        XCTAssertEqual(received, [change("tools", [20])])
        await connection.close()
    }

    /// Through core: after the renumbering, the index holds the new document and not the old one.
    func test_C2_m05_adapters_07_theIndexFollowsARenumberedRow() async throws {
        let connection = try await SQLiteSearchDatabase().connect(.inMemory)
        try await connection.execute([
            "CREATE TABLE tools (id INTEGER PRIMARY KEY, title TEXT NOT NULL)",
            "INSERT INTO tools (id, title) VALUES (1, 'compass'), (2, 'sextant'), (3, 'astrolabe')",
        ])
        let tools = Table("tools")
        let id = SQLite.Expression<Int64>("id")
        let title = SQLite.Expression<String>("title")
        let source = SearchTableSource<CatalogSchema>(
            table: tools, id: id, kind: .tool, fields: [.init(role: .title, expression: title, encoding: .literal(language: "en"))]
        )
        let service = SearchService<CatalogSchema>(
            context: SearchContext(id: "tools", sources: [.database(connection, [source])], indexStorage: .inMemory),
            configuration: makeConfiguration()
        )
        await service.waitUntilReady()
        let before = await hitIDs(of: service, for: "astrolabe")
        XCTAssertEqual(before, ["tools#3"])

        try await connection.execute(["UPDATE tools SET id = 30 WHERE id = 3"])

        let moved = await eventually { await hitIDs(of: service, for: "astrolabe") == ["tools#30"] }
        XCTAssertTrue(moved, "the renumbered row must be found under its new id only")
        let count = await service.count
        XCTAssertEqual(count, 3, "no ghost document under the old id")
        let ghost = await service.document(for: "tools#3")
        XCTAssertNil(ghost)
        await connection.close()
    }

    // MARK: C2-m05-adapters-09: the sentinel under NSShowNonLocalizedStrings

    /// Under the `NSShowNonLocalizedStrings` user default Foundation returns the `value:` it was
    /// given in capitals (it reads the default at launch, so a test cannot flip it; a probe run
    /// with `-NSShowNonLocalizedStrings YES` is in the fixes report). The sentinel the resolver
    /// recognizes a missing key by must therefore be invariant under uppercasing, and a missing
    /// key must still be `nil`, never the sentinel.
    func test_C2_m05_adapters_09_theMissingSentinelSurvivesNSShowNonLocalizedStrings() throws {
        let sentinel = BundleLocalizedStringResolver.missing
        XCTAssertEqual(sentinel.uppercased(), sentinel, "Foundation returns the value uppercased under NSShowNonLocalizedStrings")
        XCTAssertEqual(sentinel.lowercased(), sentinel)
        XCTAssertFalse(sentinel.isEmpty)
        XCTAssertFalse(sentinel.unicodeScalars.contains { $0.properties.isAlphabetic }, "no letter may be in the sentinel")

        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let bundle = try makeStringsBundle(in: directory.url, developmentRegion: "en", tables: [
            "en": ["Localizable": ["greeting": "Hello", "shout": "HELLO"]],
        ])
        let resolver = BundleLocalizedStringResolver(bundles: ["fixture": bundle])
        XCTAssertEqual(resolver.string(forKey: "greeting", table: nil, bundle: "fixture", language: "en"), "Hello")
        XCTAssertEqual(resolver.string(forKey: "shout", table: nil, bundle: "fixture", language: "en"), "HELLO")
        XCTAssertNil(resolver.string(forKey: "missing", table: nil, bundle: "fixture", language: "en"))
        XCTAssertNil(resolver.string(forKey: sentinel, table: nil, bundle: "fixture", language: "en"), "the sentinel itself is no key")
    }

    // MARK: C2-m05-adapters-10: a public initializer must not trap

    /// A `Binding` conformance SQLite.swift forbids: the adapter answers `nil` instead of taking
    /// the process down.
    func test_C2_m05_adapters_10_aBindingSQLiteSwiftCannotMapDoesNotTrap() {
        struct Rogue: Binding {}

        XCTAssertNil(SearchBindingValue(Rogue()))
        XCTAssertEqual(SearchBindingValue(Int64(1)), .int(1))

        // Inside an expression such a value is bound as NULL: the statement runs and matches
        // nothing, which is the failure a forbidden conformance deserves without a crash.
        let fragment = SearchSQL(SQLite.Expression<Int>("?", [Rogue()]))
        XCTAssertEqual(fragment.template, "?")
        XCTAssertEqual(fragment.bindings, [.null])
    }

    // MARK: C2-m05-adapters-16: the README sample is the code the test runs

    /// The wiring sample of the README and the code `ReadmeSampleTests` runs are the same text:
    /// the README's code block is the concatenation of the marked regions of the test, de-indented.
    func test_C2_m05_adapters_16_theReadmeSampleIsTheCodeTheTestRuns() throws {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let packageRoot = tests.deletingLastPathComponent().deletingLastPathComponent()
        let readme = try String(contentsOf: packageRoot.appendingPathComponent("README.md"), encoding: .utf8)
        let sample = try String(contentsOf: tests.appendingPathComponent("ReadmeSampleTests.swift"), encoding: .utf8)

        // The first Swift code block after the "Wiring a host" heading.
        guard let heading = readme.range(of: "\n## Wiring a host\n"),
              let open = readme.range(of: "```swift\n", range: heading.upperBound..<readme.endIndex),
              let close = readme.range(of: "\n```\n", range: open.upperBound..<readme.endIndex)
        else {
            return XCTFail("the README has no Swift code block under 'Wiring a host'")
        }
        let readmeCode = String(readme[open.upperBound..<close.lowerBound])

        // The regions of the test between `// readme-sample:begin` and `// readme-sample:end`.
        var regions: [String] = []
        var cursor = sample.startIndex
        while let begin = sample.range(of: "// readme-sample:begin\n", range: cursor..<sample.endIndex) {
            guard let end = sample.range(of: "// readme-sample:end", range: begin.upperBound..<sample.endIndex) else {
                return XCTFail("a readme-sample region is not closed")
            }
            let region = sample[begin.upperBound..<end.lowerBound]
            let lines = region.split(separator: "\n", omittingEmptySubsequences: false).dropLast()
            let indentation = lines.filter { !$0.isEmpty }.map { $0.prefix { $0 == " " }.count }.min() ?? 0
            regions.append(lines.map { line in String(line.dropFirst(min(indentation, line.prefix { $0 == " " }.count))) }.joined(separator: "\n"))
            cursor = end.upperBound
        }
        XCTAssertFalse(regions.isEmpty, "ReadmeSampleTests marks no region as the README's code")

        let testCode = regions.joined(separator: "\n\n")
        XCTAssertEqual(readmeCode, testCode, "the README's wiring sample and ReadmeSampleTests differ; change one and the other has to follow")
    }

    // MARK: Aging risk A5: writes through another connection

    /// Documents the limit: SQLite's update hook is silent for a write made through another
    /// connection, so nothing is reported for it by itself.
    func test_A5_aWriteThroughAnotherConnectionIsNotReportedByTheHook() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let database = SQLiteSearchDatabase(options: .init(enablesWAL: true))
        let engine = try await database.connect(.file(directory.file("shared.sqlite"), readonly: false))
        let other = try await database.connect(.file(directory.file("shared.sqlite"), readonly: false))
        try await engine.execute(["CREATE TABLE tools (id INTEGER PRIMARY KEY, title TEXT NOT NULL)"])
        let stream = engine.changes(in: ["tools", changeMarker])

        try await other.execute(["INSERT INTO tools (title) VALUES ('from another connection')"])
        sendMarker(on: engine)
        let received = try await changesBeforeMarker(in: stream)
        XCTAssertEqual(received, [], "the hook of one connection does not see the writes of another")
        await other.close()
        await engine.close()
    }

    /// The adapter notices a foreign write when it next reads: SQLite's `data_version` changes
    /// when another connection commits, and the subscribed tables are then refreshed as a whole.
    func test_A5_aReadAfterAForeignWriteRefreshesTheSubscribedTables() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let database = SQLiteSearchDatabase(options: .init(enablesWAL: true))
        let engine = try await database.connect(.file(directory.file("shared.sqlite"), readonly: false))
        let other = try await database.connect(.file(directory.file("shared.sqlite"), readonly: false))
        try await engine.execute([
            "CREATE TABLE tools (id INTEGER PRIMARY KEY, title TEXT NOT NULL)",
            "CREATE TABLE tips (id INTEGER PRIMARY KEY, body TEXT NOT NULL)",
            "CREATE TABLE unwatched (id INTEGER PRIMARY KEY)",
        ])
        // No marker table here: a foreign write refreshes every subscribed table, the marker's
        // included, so the stream is read change by change instead.
        let stream = engine.changes(in: ["tools", "tips"])
        // A read of its own: the version the adapter compares against is settled.
        _ = try await engine.value("SELECT COUNT(*) FROM tools")

        try await other.execute(["INSERT INTO tools (title) VALUES ('from another connection')"])
        // The engine reads, as it does for a page or a changed row.
        let count = try await engine.value("SELECT COUNT(*) FROM tools")
        XCTAssertEqual(count, .int(1))
        let first = try await nextChange(in: stream)
        let second = try await nextChange(in: stream)
        XCTAssertEqual([first, second], [change("tips", nil), change("tools", nil)], "every subscribed table is read again: the hook cannot say which one changed")

        // Own writes do not count as foreign, and a read without a foreign write reports nothing.
        try await engine.execute(["INSERT INTO tools (title) VALUES ('own')"])
        _ = try await engine.value("SELECT COUNT(*) FROM tools")
        let third = try await nextChange(in: stream)
        XCTAssertEqual(third, change("tools", [2]))
        let more = await firstElement(of: stream, timeout: 0.5)
        XCTAssertNil(more, "an own write is not a foreign one")
        await other.close()
        await engine.close()
    }

    // MARK: Two-lens findings (TWO_LENS_VERIFICATION_2026-11-20.md)

    /// D21 (medium, AG1-07/B5-04): a source over a view hears of a change to a table the view
    /// reads. Covered by C2-m05-adapters-03; this asserts the finding's own scenario end to end.
    func test_D21_aViewSourceHearsOfChangesToItsTable() async throws {
        let connection = try await SQLiteSearchDatabase().connect(.inMemory)
        try await connection.execute([
            "CREATE TABLE tools (id INTEGER PRIMARY KEY, title TEXT NOT NULL)",
            "CREATE VIEW published_tools AS SELECT * FROM tools",
            "INSERT INTO tools (id, title) VALUES (7, 'sextant')",
        ])
        let view = View("published_tools")
        let id = SQLite.Expression<Int64>("id")
        let title = SQLite.Expression<String>("title")
        let source = SearchTableSource<CatalogSchema>(
            table: view, id: id, kind: .tool, fields: [.init(role: .title, expression: title, encoding: .literal(language: "en"))]
        )
        XCTAssertEqual(source.name, "published_tools")
        XCTAssertNil(source.rowID, "a view has no rowid")
        let service = SearchService<CatalogSchema>(
            context: SearchContext(id: "published", sources: [.database(connection, [source])], indexStorage: .inMemory),
            configuration: makeConfiguration()
        )
        await service.waitUntilReady()
        let before = await hitIDs(of: service, for: "sextant")
        XCTAssertEqual(before, ["published_tools#7"])

        try await connection.withConnection { db in try db.execute("UPDATE tools SET title = 'compass' WHERE id = 7") }

        let refreshed = await eventually { await hitIDs(of: service, for: "compass") == ["published_tools#7"] }
        XCTAssertTrue(refreshed, "the view source must hear of the change to the table it reads")
        let gone = await hitIDs(of: service, for: "sextant")
        XCTAssertEqual(gone, [], "the old surface is gone")
        await connection.close()
    }

    /// D162 (medium, B5-03): dropping and re-creating a table in one transaction leaves ghost
    /// documents under the dropped rows. The authorizer now refreshes such a table as a whole.
    func test_D162_dropAndRecreateLeavesNoGhost() async throws {
        let connection = try await SQLiteSearchDatabase().connect(.inMemory)
        try await connection.execute([
            "CREATE TABLE tools (id INTEGER PRIMARY KEY, title TEXT NOT NULL)",
            "INSERT INTO tools (id, title) VALUES (1, 'compass'), (2, 'sextant'), (3, 'barometer')",
        ])
        let tools = Table("tools")
        let id = SQLite.Expression<Int64>("id")
        let title = SQLite.Expression<String>("title")
        let source = SearchTableSource<CatalogSchema>(
            table: tools, id: id, kind: .tool, fields: [.init(role: .title, expression: title, encoding: .literal(language: "en"))]
        )
        let service = SearchService<CatalogSchema>(
            context: SearchContext(id: "tools", sources: [.database(connection, [source])], indexStorage: .inMemory),
            configuration: makeConfiguration()
        )
        await service.waitUntilReady()
        let initial = await service.count
        XCTAssertEqual(initial, 3)

        // The host replaces its table wholesale, a common "replace all data" sync.
        try await connection.withConnection { db in
            try db.execute("BEGIN; DROP TABLE tools; CREATE TABLE tools (id INTEGER PRIMARY KEY, title TEXT NOT NULL); INSERT INTO tools (id, title) VALUES (1, 'heliograph'); COMMIT")
        }

        let arrived = await eventually { await hitIDs(of: service, for: "heliograph") == ["tools#1"] }
        XCTAssertTrue(arrived)
        let ghost = await hitIDs(of: service, for: "sextant")
        XCTAssertEqual(ghost, [], "rows 2 and 3 were dropped with the table")
        let remaining = await service.count
        XCTAssertEqual(remaining, 1, "no ghost documents under the dropped rows")
        await connection.close()
    }

    /// D162 (also the rowid half, covered by C2-m05-adapters-07): a pure `DROP TABLE` of a watched
    /// table empties the index.
    func test_D162_dropLeavesNoRows() async throws {
        let connection = try await SQLiteSearchDatabase().connect(.inMemory)
        try await connection.execute([
            "CREATE TABLE tools (id INTEGER PRIMARY KEY, title TEXT NOT NULL)",
            "CREATE TABLE tips (id INTEGER PRIMARY KEY, body TEXT NOT NULL)",
            "INSERT INTO tools (id, title) VALUES (1, 'compass'), (2, 'sextant')",
        ])
        let stream = connection.changes(in: ["tools", "tips", changeMarker])
        try await connection.withConnection { db in try db.execute("DROP TABLE tools") }
        sendMarker(on: connection)
        let received = try await changesBeforeMarker(in: stream)
        XCTAssertEqual(received, [change("tools", nil)], "a drop of a watched table refreshes it as a whole, and leaves other tables alone")
        await connection.close()
    }

    /// D236 (low, B5-08): a template whose embedded NUL hides a parameter from SQLite, or whose
    /// byte-order mark SQLite tokenizes differently, must have its binding count checked the way
    /// SQLite counts it, so a mismatch throws instead of trapping in SQLite.swift's bind.
    func test_D236_parameterCountAgreesWithSQLiteOnNULAndBOM() async throws {
        let connection = try await SQLiteSearchDatabase().connect(.inMemory)

        // SQLite compiles `SELECT ?\0, ?` as `SELECT ?` (one parameter): two bindings must throw.
        let nulTwo = SearchSQL(template: "SELECT ?\u{0}, ?", bindings: [.int(1), .int(2)])
        await assertBindingMismatch(connection, nulTwo, "a NUL hides the second parameter from SQLite")
        // One binding matches SQLite's single parameter and runs.
        let nulOne = SearchSQL(template: "SELECT ?\u{0}, ?", bindings: [.int(5)])
        let value = try await connection.value(nulOne)
        XCTAssertEqual(value, .int(5), "SQLite sees one parameter before the NUL")

        // A byte-order mark before a `$name` parameter: SQLite counts one parameter, so no binding
        // must throw and one binding runs.
        let bomNone = SearchSQL(template: "SELECT coalesce(\u{FEFF}$a, 'unbound')")
        await assertBindingMismatch(connection, bomNone, "SQLite sees a parameter after the BOM")
        let bomOne = SearchSQL(template: "SELECT coalesce(\u{FEFF}$a, 'unbound')", bindings: [.text("bound")])
        let bomValue = try await connection.value(bomOne)
        XCTAssertEqual(bomValue, .text("bound"))

        // A non-ASCII identifier still counts its one trailing parameter.
        let accented = SearchSQL(template: "SELECT 'città' = ?", bindings: [.text("città")])
        let accentedValue = try await connection.value(accented)
        XCTAssertEqual(accentedValue, .int(1))
        await connection.close()
    }

    private func assertBindingMismatch(_ connection: SQLiteSearchConnection, _ statement: SearchSQL, _ message: String) async {
        do {
            _ = try await connection.read { try $0.scalar(statement) }
            XCTFail("expected a bindingCountMismatch: \(message)")
        } catch {
            guard case SQLiteSearchError.bindingCountMismatch = error else {
                return XCTFail("expected bindingCountMismatch, got \(error): \(message)")
            }
        }
    }
}
