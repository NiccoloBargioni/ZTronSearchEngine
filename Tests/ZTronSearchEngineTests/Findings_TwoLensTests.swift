import XCTest
import ZTronSearchFixtures
@testable import ZTronSearchEngine

/// Regression tests for the entries of `Verification/TWO_LENS_VERIFICATION_2026-11-20.md` whose
/// primary file belongs to the service, context, projection and contract module. One method per
/// entry, named after its id; an entry a fix of `Findings_ServiceContextTests` already covers gets
/// the test that asserts that entry's own scenario.
final class Findings_TwoLensTests: XCTestCase {
    // MARK: Fixtures

    private static let toolColumns = ["id", "title", "body", "tags", "platform", "category", "updated"]

    private func toolsSource(table: String = "tools", kind: CatalogKind = .tool, predicate: SearchSQL? = nil) -> SearchTableSource<CatalogSchema> {
        SearchTableSource(
            table: .identifier(table),
            id: .column("id"),
            kind: kind,
            fields: [
                SearchStringField(role: .title, expression: .column("title"), encoding: .literal(language: "en")),
                SearchStringField(role: .text, expression: .column("body"), encoding: .literal(language: "en")),
                SearchStringField(role: .keywords, expression: .column("tags"), encoding: .literal(language: "en"), separator: ","),
            ],
            filters: [
                SearchFilterColumn(key: "platform", expression: .column("platform"), separator: ","),
                SearchFilterColumn(key: "category", expression: .column("category")),
            ],
            predicate: predicate,
            updatedAt: .column("updated")
        )
    }

    private func toolRow(_ id: Int, _ title: String? = nil, _ body: String? = nil, platform: String = "ios") -> [String: SearchBindingValue] {
        ["id": .int(Int64(id)), "title": .text(title ?? "Tool \(id)"), "body": .text(body ?? "Body of tool number word\(id)x."),
         "tags": .text("tag\(id)"), "platform": .text(platform), "category": .text("trackers"), "updated": .int(1_799_000_000 + Int64(id))]
    }

    private func connection(rows: Int, table: String = "tools") async -> FakeSearchDatabaseConnection {
        let connection = FakeSearchDatabaseConnection()
        await connection.createTable(table, columns: Self.toolColumns)
        await connection.insert(into: table, rows: (1...rows).map { toolRow($0) })
        await connection.resetLog()
        return connection
    }

    private func tools(_ count: Int) -> [AnySearchable<CatalogKind>] {
        (0..<count).map { index in
            AnySearchable(Tool(id: "t\(index)", title: "Tool \(index)", text: "generic text \(index)", keywords: index == 0 ? ["alpha"] : ["beta"]))
        }
    }

    private func assertHits(
        _ service: CatalogService, _ query: CatalogQuery, _ expected: [String], _ message: String = "",
        file: StaticString = #filePath, line: UInt = #line
    ) async {
        let actual = TestSupport.ids(await TestSupport.final(service, query))
        XCTAssertEqual(actual, expected, message, file: file, line: line)
    }

    private func assertHits(
        _ service: CatalogService, _ text: String, _ expected: [String], _ message: String = "",
        file: StaticString = #filePath, line: UInt = #line
    ) async {
        await assertHits(service, CatalogQuery(text: text), expected, message, file: file, line: line)
    }

    private func has(_ diagnostics: [SearchDiagnostic], _ marker: String) -> Bool {
        diagnostics.contains { String(describing: $0).contains(marker) }
    }

    // MARK: High

    /// D2 (covered by C1-s03-engine-api-01): the narrow locale-change rebuild of an indexed mixed
    /// context, held inside its database read, must not undo an upsert of a localized item made
    /// meanwhile; the item is projected under the new locale.
    func test_D2_anUpsertDuringALocaleRebuildIsProjectedUnderTheNewLocale() async {
        let base = await connection(rows: 3)
        let gated = GatedConnection(base: base)
        let harbor = MapItem(id: "harbor", title: "Frozen Harbor", text: "x", localizations: ["it": SearchLocalization(title: "Porto Ghiacciato")])
        let service = CatalogService(
            context: SearchContext(id: "mixed", sources: [.memory([AnySearchable(harbor)]), .database(gated, [toolsSource()])], strategy: .indexed, indexStorage: .inMemory),
            configuration: TestSupport.configuration()
        )
        await service.waitUntilReady()
        await gated.closeGate()
        let reads = await gated.reads
        async let locale: Void = service.setLocale(Locale(identifier: "it"))
        await gated.waitForRead(after: reads)
        await service.index([MapItem(id: "harbor", title: "Frozen Harbor", text: "x", localizations: ["it": SearchLocalization(title: "Porto Nuovo")])])
        await gated.openGate()
        await locale
        let document = await service.document(for: "harbor")
        XCTAssertEqual(document?.title, "Porto Nuovo", "the upsert made during the rebuild stands, projected under Italian")
        await assertHits(service, "nuovo", ["harbor"])
        await assertHits(service, "ghiacciato", [])
    }

    /// D3 (covered by C2-m02-query-service-01): rows deleted and updated while no service was
    /// subscribed are reconciled after a persisted `.database` index is adopted.
    func test_D3_rowsChangedWhileNobodyListenedAreReconciledAfterAdoption() async {
        let connection = await connection(rows: 700)
        let context = SearchContext<CatalogSchema>(id: "db", sources: [.database(connection, [toolsSource()])], indexStorage: .database(tablePrefix: "zts"))
        do {
            let first = CatalogService(context: context, configuration: TestSupport.configuration())
            await first.waitUntilReady()
            await first.persist()
        }
        await connection.delete(from: "tools", rowIDs: Set(1...100))
        await connection.update("tools", rowID: 101, ["title": .text("Lighthouse Keeper")])
        let second = CatalogService(context: context, configuration: TestSupport.configuration())
        await second.waitUntilReady()
        let count = await second.count
        XCTAssertEqual(count, 600)
        let gone = await second.document(for: "tools#50")
        XCTAssertNil(gone)
        await assertHits(second, "lighthouse", ["tools#101"])
    }

    /// D4 (covered by C1-s01-contracts-02): genstrings-style identity entries are resolved strings.
    func test_D4_sourceTextKeyedCatalogKeepsItsDevelopmentLanguageSurface() async {
        let resolver = FakeLocalizedStringResolver(languageOrder: ["en", "de"], strings: ["en": ["Settings": "Settings", "Untranslated term": "Untranslated term"], "de": ["Settings": "Einstellungen"]], table: "Screens")
        let connection = FakeSearchDatabaseConnection()
        await connection.createTable("screens", columns: ["id", "title_key"])
        await connection.insert(into: "screens", rows: [["id": .int(1), "title_key": .text("Settings")], ["id": .int(2), "title_key": .text("Untranslated term")]])
        let source = SearchTableSource<CatalogSchema>(
            table: .identifier("screens"), id: .column("id"), kind: .tool,
            fields: [SearchStringField(role: .title, expression: .column("title_key"), encoding: .localizedKey(table: "Screens", bundle: .main))]
        )
        let service = CatalogService(
            context: SearchContext(id: "screens", sources: [.database(connection, [source])], localizedStrings: resolver, indexStorage: .inMemory),
            configuration: TestSupport.configuration()
        )
        await service.waitUntilReady()
        let settings = await service.document(for: "screens#1")
        XCTAssertEqual(settings?.title, "Settings")
        XCTAssertEqual(settings?.languages.title, "en")
        await assertHits(service, "settings", ["screens#1"])
        await assertHits(service, "untranslated", ["screens#2"])
    }

    /// D39 (covered by Report #3): keyword and filter edits that keep every length are indexed by
    /// the time the context is ready.
    func test_D39_keywordAndFilterEditsThatKeepEveryLengthAreIndexed() async {
        let directory = TestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let base = (0..<600).map { AnySearchable(Tool(id: "tool-\($0)", title: "Tool \($0)", text: "A plain tool.", keywords: [$0 == 0 ? "lantern" : "beacon"], filters: [.platform($0 == 0 ? .ios : .tv)])) }
        let context = SearchContext<CatalogSchema>(id: "catalog", sources: [.memory(base)], indexStorage: .files(directory))
        let first = CatalogService(context: context, configuration: TestSupport.configuration())
        await first.persist()
        var edited = base
        edited[0] = AnySearchable(Tool(id: "tool-0", title: "Tool 0", text: "A plain tool.", keywords: ["zeppelin"], filters: [.platform(.mac)]))
        var changed = context
        changed.memoryItems = edited
        let second = CatalogService(context: changed, configuration: TestSupport.configuration())
        await second.waitUntilReady()
        await assertHits(second, "zeppelin", ["tool-0"])
        await assertHits(second, "lantern", [])
        var mac = CatalogQuery(text: "tool", filters: [.platform(.mac)])
        mac.limit = 50
        await assertHits(second, mac, ["tool-0"])
    }

    /// D137 (covered by C1-s03-engine-api-04): a removal and an addition that keep the count during
    /// the scan-to-index promotion both survive it.
    func test_D137_aRemovalAndAnAdditionDuringThePromotionBothSurvive() async {
        let filler = (0..<300).map { "filler\($0)" }.joined(separator: " ")
        let items = (0..<500).map { AnySearchable(Tool(id: "t\($0)", title: "Tool \($0)", text: "Item \($0) " + filler)) }
        let service = CatalogService(context: SearchContext(id: "growing", sources: [.memory(items)], indexStorage: .inMemory), configuration: TestSupport.configuration())
        let promotion = Task { await service.index([Tool(id: "new-a", title: "Alpha hangar", text: "Item new-a " + filler)]) }
        let promoting = await eventually {
            let scanning = await service.usesScanStrategy
            let count = await service.count
            return scanning && count == 501
        }
        XCTAssertTrue(promoting)
        await service.remove(["t5"])
        await service.index([Tool(id: "new-b", title: "Bravo hangar", text: "Item new-b " + filler)])
        await promotion.value
        let removed = await service.document(for: "t5")
        XCTAssertNil(removed, "a removal during the promotion stands")
        await assertHits(service, "bravo", ["new-b"])
        await assertHits(service, "alpha", ["new-a"])
        let count = await service.count
        XCTAssertEqual(count, 501)
    }

    /// D6: a persisted `.database(tablePrefix:)` index carries the identity of the context that
    /// wrote it (context id and source declarations); a context with another identity does not
    /// adopt it and says so, and a context whose source declarations changed rebuilds.
    func test_D6_aPersistedDatabaseIndexIsAdoptedOnlyByTheContextThatWroteIt() async {
        let connection = await connection(rows: 600)
        await connection.createTable("tips", columns: Self.toolColumns)
        await connection.insert(into: "tips", rows: (1...600).map { toolRow($0, "Tip \($0)", "Hold the instrument level, step \($0).") })
        let tools = SearchContext<CatalogSchema>(id: "tools", sources: [.database(connection, [toolsSource()])], strategy: .indexed, indexStorage: .database(tablePrefix: "zt_search"))
        do {
            let service = CatalogService(context: tools, configuration: TestSupport.configuration())
            await service.waitUntilReady()
            await service.persist()
        }
        // Another context, same prefix: it must not serve the tools, and the refusal is reported.
        let recorder = DiagnosticsRecorder()
        let tips = SearchContext<CatalogSchema>(id: "tips", sources: [.database(connection, [toolsSource(table: "tips", kind: .tip)])], strategy: .indexed, indexStorage: .database(tablePrefix: "zt_search"))
        let service = CatalogService(context: tips, configuration: TestSupport.configuration(diagnostics: recorder.sink))
        let early = await service.document(for: "tools#1")
        XCTAssertNil(early, "the other context's documents are never served, not even before readiness")
        await service.waitUntilReady()
        let count = await service.count
        XCTAssertEqual(count, 600)
        let tipHits = TestSupport.ids(await TestSupport.final(service, "level"))
        XCTAssertFalse(tipHits.isEmpty)
        XCTAssertTrue(tipHits.allSatisfy { $0.hasPrefix("tips#") })
        let diagnostics = await recorder.finish()
        XCTAssertTrue(has(diagnostics, "indexDiscarded"), "adoption of another context's index is refused and reported: \(diagnostics)")

        // The same context with a changed source declaration (a field added) rebuilds too.
        var widened = toolsSource()
        widened.fields.append(SearchStringField(role: .caption, expression: .column("category"), encoding: .literal(language: "en")))
        let quiet = DiagnosticsRecorder()
        let changed = CatalogService(
            context: SearchContext(id: "tools", sources: [.database(connection, [widened])], strategy: .indexed, indexStorage: .database(tablePrefix: "zt_search")),
            configuration: TestSupport.configuration(diagnostics: quiet.sink)
        )
        await changed.waitUntilReady()
        let caption = await changed.document(for: "tools#1")
        XCTAssertEqual(caption?.caption, "trackers", "the added field is indexed")
        let reported = await quiet.finish()
        XCTAssertTrue(has(reported, "indexDiscarded"), "a changed source declaration is not adopted: \(reported)")
    }

    /// D8: a cold embedding model load that exceeds the semantic hard cap is not a breach of the
    /// channel: the first timeout after a launch or an unload is reported but not counted, so three
    /// cold starts never disable the channel, and the boundary is asked to prepare the model ahead
    /// of the first query.
    func test_D8_aColdModelLoadInsideTheCapIsNotCountedAsABreach() async {
        let semantic = StubSemantic()
        await semantic.script("harbor", ["map-harbor"])
        var configuration = TestSupport.configuration()
        configuration.semanticHardCap = 0.05
        configuration.modelIdleUnload = 0.05
        let service = await TestSupport.indexedService(TestSupport.catalog, configuration: configuration, semantic: semantic)
        // An occasional searcher: three searches in a row, each after an idle unload, each with a
        // load slower than the cap. None may count against the channel.
        await semantic.setDelay(seconds: 0.3)
        var unloads = 0
        for _ in 0..<3 {
            let cold = await TestSupport.final(service, "harbor")
            XCTAssertEqual(cold?.degraded.contains(.semantic), true, "the cold query itself is skipped")
            let seen = unloads
            let unloaded = await eventually { await semantic.unloadCalls > seen }
            XCTAssertTrue(unloaded, "the idle unload makes the next query cold again")
            unloads = await semantic.unloadCalls
        }
        await semantic.setDelay(seconds: 0)
        let warm = await TestSupport.final(service, "harbor")
        XCTAssertEqual(warm?.phase, .semantic, "three cold starts never disable the channel")
        let prepared = await semantic.prepareCalls
        XCTAssertGreaterThanOrEqual(prepared, 1, "the service asks the channel to load the model ahead of the first query")

        // Warm breaches still count: three in a row disable the channel (15.5).
        var warmConfiguration = TestSupport.configuration()
        warmConfiguration.semanticHardCap = 0.05
        let slow = StubSemantic()
        await slow.script("harbor", ["map-harbor"])
        let steady = await TestSupport.indexedService(TestSupport.catalog, configuration: warmConfiguration, semantic: slow)
        _ = await TestSupport.final(steady, "harbor")   // warm
        await slow.setDelay(seconds: 0.3)
        for _ in 0..<3 { _ = await TestSupport.final(steady, "harbor") }
        await slow.setDelay(seconds: 0)
        let disabled = await TestSupport.final(steady, "harbor")
        XCTAssertEqual(disabled?.degraded.contains(.semantic), true, "three warm breaches disable the channel for the session")
    }

    /// D179: a cold cross-encoder load that exceeds the rerank cap is reported, not counted, and
    /// never invalidates the stored calibration verdict; the reranker is asked to prepare once the
    /// gate is enabled.
    func test_D179_aColdRerankerLoadInsideTheCapIsNotCountedAndKeepsTheVerdict() async {
        let semantic = StubSemantic()
        await semantic.script("harbor", ["map-harbor", "image-harbor", "tip-doors"])
        let reranker = StubReranker(enabled: true)
        var configuration = TestSupport.configuration()
        configuration.reranking = .on
        configuration.rerankHardCap = 0.05
        configuration.modelIdleUnload = 0.05
        let service = await TestSupport.indexedService(TestSupport.catalog, configuration: configuration, semantic: semantic, reranker: reranker)
        // Three reranks in a row, each after an idle unload, each with a load slower than the cap.
        await reranker.setDelay(seconds: 0.3)
        var unloads = 0
        for _ in 0..<3 {
            let cold = await TestSupport.final(service, "harbor")
            XCTAssertEqual(cold?.degraded.contains(.rerank), true)
            let seen = unloads
            let unloaded = await eventually { await reranker.unloadCalls > seen }
            XCTAssertTrue(unloaded)
            unloads = await reranker.unloadCalls
        }
        await reranker.setDelay(seconds: 0)
        let warm = await TestSupport.final(service, "harbor")
        XCTAssertEqual(warm?.phase, .reranked, "three cold starts never disable the stage")
        let invalidations = await reranker.invalidations
        XCTAssertEqual(invalidations, 0, "a cold load never invalidates the calibration")
        let prepared = await reranker.prepareCalls
        XCTAssertGreaterThanOrEqual(prepared, 1, "the reranker is asked to load ahead of its first use")
    }

    // MARK: Medium, first group

    /// D16 (covered by C1-s01-contracts-07): colliding ids among a context's items are reported.
    func test_D16_collidingIDsAmongAContextsItemsAreReported() async {
        let recorder = DiagnosticsRecorder()
        let clash: [AnySearchable<CatalogKind>] = [AnySearchable(Tool(id: "dup", title: "Hammer", text: "x")), AnySearchable(MapItem(id: "dup", title: "Harbor", text: "y"))]
        let service = CatalogService(context: SearchContext(id: "c", sources: [.memory(clash)], strategy: .scan, indexStorage: .inMemory), configuration: TestSupport.configuration(diagnostics: recorder.sink))
        await service.replace(items: clash)
        let diagnostics = await recorder.finish()
        XCTAssertEqual(diagnostics.filter { $0 == .duplicateID(id: "dup") }.count, 2)
    }

    /// D17 (covered by Report #10): a cursor and a limit near `Int.max` page without a trap.
    func test_D17_hugeLimitsPageWithoutATrap() async throws {
        let index = ScanIndex<CatalogSchema>(items: TestSupport.catalog, locale: Locale(identifier: "en"), configuration: TestSupport.configuration())
        var query = CatalogQuery(text: "harbor")
        query.limit = 1
        query.cursor = index.snapshot(for: query).nextCursor
        query.limit = .max
        XCTAssertFalse(index.snapshot(for: query).hits.isEmpty)
        let service = await TestSupport.indexedService(TestSupport.catalog)
        var all = CatalogQuery(text: "harbor")
        all.limit = .max
        let retainedSnapshot = await TestSupport.final(service, all)
        let retained = try XCTUnwrap(retainedSnapshot)
        _ = try await service.page(after: SearchCursor(offset: 1), generation: retained.generation)
        let suggestions = await service.suggestions(for: "har", limit: .max)
        XCTAssertFalse(suggestions.isEmpty)
    }

    /// D25 (covered by Report #11): a page size of 0 set through the setter reads pages of one row.
    func test_D25_zeroPageSizeSetThroughTheSetterStillLoads() async {
        let connection = await connection(rows: 3)
        var configuration = TestSupport.configuration()
        configuration.databasePageSize = 0
        XCTAssertEqual(configuration.databasePageSize, 1)
        let service = CatalogService(context: SearchContext(id: "rows", sources: [.database(connection, [toolsSource()])], indexStorage: .inMemory), configuration: configuration)
        await service.waitUntilReady()
        let count = await service.count
        XCTAssertEqual(count, 3)
    }

    /// D55 (covered by C1-s02-retrieval-01): a selective kind constraint keeps its semantic matches.
    func test_D55_aSelectiveKindConstraintKeepsItsSemanticMatches() async {
        let maps: [AnySearchable<CatalogKind>] = (0..<300).map { AnySearchable(MapItem(id: "m\($0)", title: "Map \($0)", text: "coast \($0)")) }
        let tools: [AnySearchable<CatalogKind>] = (0..<3).map { AnySearchable(Tool(id: "t\($0)", title: "Tool \($0)", text: "wrench \($0)")) }
        let semantic = StubSemantic()
        await semantic.script("ocean sunset", (maps + tools).map(\.searchID.rawValue))
        let service = await TestSupport.indexedService(maps + tools, semantic: semantic)
        let hits = await TestSupport.final(service, CatalogQuery(text: "ocean sunset", kinds: [.tool]))
        XCTAssertEqual(Set(TestSupport.ids(hits)), ["t0", "t1", "t2"], "a 1% share behind 300 maps is still found")
    }

    /// D56 (covered by Report #11): RerankSpec setters clamp.
    func test_D56_rerankSpecSettersClamp() {
        var spec = RerankSpec()
        spec.topN = 64
        spec.blend = -1
        XCTAssertEqual(spec.topN, 32)
        XCTAssertEqual(spec.blend, 0)
        spec.topN = -4
        XCTAssertEqual(spec.topN, 1)
    }

    /// D18: a table read that fails during `refresh()` keeps what was indexed for the table, and the
    /// shrunken index is not persisted.
    func test_D18_aFailedTableReadDuringRefreshKeepsTheTablesDocuments() async {
        let directory = TestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let connection = await connection(rows: 3)
        let recorder = DiagnosticsRecorder()
        let context = SearchContext<CatalogSchema>(id: "fragile", sources: [.database(connection, [toolsSource()])], strategy: .indexed, indexStorage: .files(directory))
        let service = CatalogService(context: context, configuration: TestSupport.configuration(diagnostics: recorder.sink))
        await service.waitUntilReady()
        await service.persist()
        await connection.setFailure("database is locked")
        await service.refresh()
        await connection.setFailure(nil)
        let count = await service.count
        XCTAssertEqual(count, 3, "a failed read leaves what was indexed for the table in place")
        await assertHits(service, "word2x", ["tools#2"])
        let diagnostics = await recorder.finish()
        XCTAssertTrue(has(diagnostics, "databaseFailure"), "the failure is reported: \(diagnostics)")
        // The next launch is not served a shrunken index either.
        let relaunch = CatalogService(context: context, configuration: TestSupport.configuration())
        await relaunch.waitUntilReady()
        let again = await relaunch.count
        XCTAssertEqual(again, 3)
    }

    /// D19: the last requested locale wins, also when the request arrives while a rebuild for
    /// another locale is in flight and goes back to the locale the index already had.
    func test_D19_switchingTheLocaleAndBackKeepsTheLastRequest() async {
        let base = await connection(rows: 3)
        let gated = GatedConnection(base: base)
        let semantic = StubSemantic()
        let harbor = MapItem(id: "harbor", title: "Frozen Harbor", text: "x", localizations: ["it": SearchLocalization(title: "Porto Ghiacciato")])
        let service = CatalogService(
            context: SearchContext(id: "mixed", sources: [.memory([AnySearchable(harbor)]), .database(gated, [toolsSource()])], strategy: .indexed, indexStorage: .inMemory),
            semantic: semantic, configuration: TestSupport.configuration()
        )
        await service.waitUntilReady()
        await gated.closeGate()
        let reads = await gated.reads
        async let italian: Void = service.setLocale(Locale(identifier: "it"))
        await gated.waitForRead(after: reads)
        // Back to English while the Italian rebuild waits in its read.
        async let english: Void = service.setLocale(Locale(identifier: "en"))
        try? await Task.sleep(nanoseconds: 50_000_000)
        await gated.openGate()
        await italian
        await english
        let languages = await service.resolvedLanguages
        XCTAssertEqual(languages.active, "en", "the last requested locale wins")
        let document = await service.document(for: "harbor")
        XCTAssertEqual(document?.title, "Frozen Harbor")
        let tags = await semantic.localeTags
        XCTAssertEqual(tags.last, "en", "the semantic channel ends on the last requested locale")
    }

    /// D20: `persist()` saves the index after the changes committed before the call have been
    /// applied, so a sync-time save holds the synced rows.
    func test_D20_persistWaitsForTheChangesCommittedBeforeIt() async throws {
        let connection = await connection(rows: 600)
        let context = SearchContext<CatalogSchema>(id: "sync", sources: [.database(connection, [toolsSource()])], indexStorage: .database(tablePrefix: "zts"))
        let service = CatalogService(context: context, configuration: TestSupport.configuration())
        await service.waitUntilReady()
        // The re-read of the changed row is slow; the host persists right after its commit.
        await connection.setReadDelay(nanoseconds: 200_000_000)
        await connection.update("tools", rowID: 7, ["title": .text("Pocket heliograph")])
        await service.persist()
        await connection.setReadDelay(nanoseconds: 0)
        // What the tables hold: load the generation into an index of its own.
        let data = try await DatabaseIndexStore(prefix: "zts").load(on: connection)
        let stored = LexicalIndex()
        try await stored.adopt(try XCTUnwrap(data), expecting: nil)
        let document = await stored.document(for: "tools#7")
        XCTAssertEqual(document?.title, "Pocket heliograph", "the persisted generation holds the row as committed before persist()")

        // The other half (B5-06): a change applied inside the debounce is written although the
        // service is released before the debounce ends.
        var released: CatalogService? = CatalogService(context: context, configuration: TestSupport.configuration())
        await released?.waitUntilReady()
        await connection.update("tools", rowID: 8, ["title": .text("Brass sextant")])
        let applied = await eventually { (await released?.document(for: "tools#8"))?.title == "Brass sextant" }
        XCTAssertTrue(applied)
        released = nil
        let written = await eventually(timeout: 5) {
            guard let data = try? await DatabaseIndexStore(prefix: "zts").load(on: connection) else { return false }
            let index = LexicalIndex()
            try? await index.adopt(data, expecting: nil)
            return await index.document(for: "tools#8")?.title == "Brass sextant"
        }
        XCTAssertTrue(written, "the change applied inside the debounce was written after the service was released")
    }

    /// D24: a `CancellationError` thrown by the provider while the search itself is live is a
    /// failed channel, not a cancelled search: the stream still ends with a final snapshot.
    func test_D24_aProviderCancellationWhileTheSearchIsLiveDegradesAndPublishesFinal() async throws {
        let semantic = CancellingSemantic()
        let service = await TestSupport.indexedService(TestSupport.catalog, semantic: semantic)
        let snapshots = await TestSupport.all(service, CatalogQuery(text: "harbor"))
        XCTAssertEqual(snapshots.last?.isFinal, true, "isFinal is true on the last snapshot (section 9)")
        XCTAssertEqual(snapshots.last?.degraded.contains(.semantic), true)
        XCTAssertFalse(snapshots.last?.hits.isEmpty ?? true)
        let retrieved = await service.retrieve(CatalogQuery(text: "harbor"))
        XCTAssertNotNil(retrieved, "retrieve() answers")
        let reranker = StubReranker(enabled: true)
        await reranker.setFailure(CancellationError())
        var configuration = TestSupport.configuration()
        configuration.reranking = .on
        let scripted = StubSemantic()
        await scripted.script("harbor", ["map-harbor"])
        let reranking = await TestSupport.indexedService(TestSupport.catalog, configuration: configuration, semantic: scripted, reranker: reranker)
        let final = await TestSupport.final(reranking, "harbor")
        XCTAssertEqual(final?.isFinal, true)
        XCTAssertEqual(final?.degraded.contains(.rerank), true)
    }

    /// D48 (covered by C2-m02-query-service-01): after a persisted index is adopted and the rows
    /// reconciled, the first commit is applied incrementally, not by re-reading every table.
    func test_D48_theFirstCommitAfterAdoptionIsIncremental() async {
        let connection = await connection(rows: 700)
        let context = SearchContext<CatalogSchema>(id: "db", sources: [.database(connection, [toolsSource()])], indexStorage: .database(tablePrefix: "zts"))
        do {
            let first = CatalogService(context: context, configuration: TestSupport.configuration())
            await first.waitUntilReady()
            await first.persist()
        }
        let second = CatalogService(context: context, configuration: TestSupport.configuration())
        await second.waitUntilReady()
        await connection.resetLog()
        await connection.update("tools", rowID: 5, ["title": .text("Zeppelin Hangar")])
        let applied = await eventually { TestSupport.ids(await TestSupport.final(second, "zeppelin")) == ["tools#5"] }
        XCTAssertTrue(applied)
        let reads = await connection.statements().filter { $0.sql.template.contains("FROM \"tools\"") }
        XCTAssertEqual(reads.count, 1)
        XCTAssertTrue(reads[0].sql.template.contains("rowid IN ("), "one incremental re-read, no whole-table read: \(reads.map(\.sql.template))")
    }

    /// D53: a host-owned index mutated through the service carries the service's languages and
    /// model in its metadata, so a saved file is checked at load.
    func test_D53_aHostOwnedIndexCarriesTheServicesMetadataWhenMutated() async {
        let index = LexicalIndex()
        let semantic = StubSemantic(modelID: "model-A")
        let service = CatalogService(index: index, semantic: semantic, configuration: TestSupport.configuration(locale: "it"))
        await service.index([Tool(id: "t", title: "Tool", text: "x")])
        let metadata = await index.metadata
        XCTAssertEqual(metadata.localeTag, "it")
        XCTAssertEqual(metadata.embeddingModelID, "model-A")
    }

    /// D54: an editorially pinned item ranked past the retained cut is still pinned to the top of
    /// every snapshot.
    func test_D54_aPinnedItemBeyondTheRetainedCutIsPinned() async {
        struct Pins: EditorialProvider {
            func decision(for id: SearchableID) throws -> EditorialDecision? { id == "l-190" ? .pin(rank: 0) : nil }
        }
        let lanterns: [AnySearchable<CatalogKind>] = (0..<200).map { AnySearchable(Tool(id: String(format: "l-%03d", $0), title: "Lantern", text: "A lantern.")) }
        let semanticOnly: [AnySearchable<CatalogKind>] = (0..<50).map { AnySearchable(Tool(id: String(format: "s-%02d", $0), title: "Beacon \($0)", text: "no lantern here")) }
        let semantic = StubSemantic()
        await semantic.script("lantern", semanticOnly.map(\.searchID.rawValue))
        let service = await TestSupport.indexedService(lanterns + semanticOnly, signals: SignalProviders(editorial: Pins()), semantic: semantic)
        let snapshots = await TestSupport.all(service, CatalogQuery(text: "lantern"))
        for snapshot in snapshots {
            XCTAssertEqual(snapshot.hits.first?.id, "l-190", "pinned first in the \(snapshot.phase) snapshot")
        }
    }

    // MARK: Medium, second group

    /// D57: a reranker whose stored verdict is known reranks the first query of a new service.
    func test_D57_aKnownVerdictRerankTheFirstQueryOfANewService() async {
        let semantic = StubSemantic()
        await semantic.script("harbor", ["map-harbor", "image-harbor"])
        let reranker = KnownVerdictReranker()
        var configuration = TestSupport.configuration()
        configuration.reranking = .auto
        let service = await TestSupport.indexedService(TestSupport.catalog, configuration: configuration, semantic: semantic, reranker: reranker)
        let snapshots = await TestSupport.all(service, CatalogQuery(text: "harbor"))
        XCTAssertEqual(snapshots.map(\.phase), [.lexical, .semantic, .reranked], "the stored verdict is known before the first query; no calibration pass runs")
        XCTAssertEqual(snapshots.last?.isFinal, true)
        let measured = await reranker.isEnabledCalls
        XCTAssertEqual(measured, 0, "a known verdict is not measured again")
    }

    /// D58: a scan context keeps its vectors to itself: the injected semantic store is untouched.
    func test_D58_aScanContextLeavesTheInjectedSemanticStoreUntouched() async {
        let semantic = StubSemantic(dimensions: 3)
        let items: [AnySearchable<CatalogKind>] = [
            AnySearchable(Tip(id: "a", title: "A", text: "alpha", embedding: [1, 0, 0])),
            AnySearchable(Tip(id: "b", title: "B", text: "bravo", embedding: [0, 1, 0])),
        ]
        let service = CatalogService(context: SearchContext(id: "picker", sources: [.memory(items)], strategy: .scan, indexStorage: .inMemory), semantic: semantic, configuration: TestSupport.configuration())
        await service.index([Tip(id: "c", title: "C", text: "charlie", embedding: [0, 0, 1])])
        await service.remove(["a"])
        await service.replace(items: [Tip(id: "d", title: "D", text: "delta", embedding: [1, 1, 0])])
        let upserted = await semantic.upserted
        let removed = await semantic.removed
        XCTAssertTrue(upserted.isEmpty, "no vector of a scan context reaches the HNSW store: \(upserted.keys)")
        XCTAssertEqual(Set(removed), ["a", "b", "c"], "removals (and the items a replace drops) still reach the channel: the host's vector of a removed item must not linger")
        // The scan context still searches its vectors by brute force.
        await semantic.setVector([1, 1, 0])
        let snapshots = await TestSupport.all(service, CatalogQuery(text: "unrelated words"))
        XCTAssertEqual(snapshots.last?.phase, .semantic)
        XCTAssertEqual(TestSupport.ids(snapshots.last), ["d"])
    }

    /// D59: a memory warning posted before any query, and one received by a service used only
    /// through `retrieve(_:)`, disable the channel and unload the models.
    func test_D59_notificationsAreObservedFromInit() async {
        let semantic = StubSemantic()
        await semantic.script("harbor", ["map-harbor"])
        let service = CatalogService(context: SearchContext(id: "fresh", sources: [.memory(TestSupport.catalog)], strategy: .indexed, indexStorage: .inMemory), semantic: semantic, configuration: TestSupport.configuration())
        // No query has run. The observers are tasks that init starts, so the post is repeated
        // until one of them has caught it (a scheduling tick, not a query, is the window).
        var caught = false
        for _ in 0..<100 where !caught {
            NotificationCenter.default.post(name: Notification.Name("UIApplicationDidReceiveMemoryWarningNotification"), object: nil)
            try? await Task.sleep(nanoseconds: 20_000_000)
            caught = await semantic.unloadCalls >= 1
        }
        XCTAssertTrue(caught, "a warning posted before the first query is honoured")
        let final = await TestSupport.final(service, "harbor")
        XCTAssertEqual(final?.degraded.contains(.semantic), true, "the channel is disabled for the session")

        let grounding = StubSemantic()
        await grounding.script("harbor", ["map-harbor"])
        let retriever = CatalogService(context: SearchContext(id: "chat", sources: [.memory(TestSupport.catalog)], strategy: .indexed, indexStorage: .inMemory), semantic: grounding, configuration: TestSupport.configuration())
        let grounded = await retriever.retrieve(CatalogQuery(text: "harbor"))
        XCTAssertEqual(grounded?.phase, .semantic)
        NotificationCenter.default.post(name: Notification.Name("UIApplicationDidReceiveMemoryWarningNotification"), object: nil)
        let unloadedToo = await eventually { await grounding.unloadCalls >= 1 }
        XCTAssertTrue(unloadedToo, "a service used only through retrieve(_:) observes the warning too")
    }

    /// D60: after three whole-table reads overtaken by commits, the table is read once more when
    /// it rests, so rows an OFFSET shift skipped are indexed.
    func test_D60_aTableThatRestsAfterOvertakenReadsIsReadOnceMore() async {
        let connection = FakeSearchDatabaseConnection()
        await connection.createTable("tools", columns: Self.toolColumns)
        await connection.insert(into: "tools", rows: (1...40).map { toolRow($0) })
        await connection.resetLog()
        await connection.setReadDelay(nanoseconds: 20_000_000)
        var configuration = TestSupport.configuration()
        configuration.databasePageSize = 4
        let transactions = await connection.transactions()
        let service = CatalogService(context: SearchContext(id: "paged", sources: [.database(connection, [toolsSource()])], indexStorage: .inMemory), configuration: configuration)
        _ = await eventually { await connection.transactions() > transactions }
        // Deletes of the lowest rowids shift every later page while the table is read, page after
        // page (ten pages of 20 ms), for longer than three whole reads take.
        let writer = Task {
            var next: Int64 = 1
            while !Task.isCancelled && next <= 20 {
                await connection.delete(from: "tools", rowIDs: [next])
                next += 1
                try? await Task.sleep(nanoseconds: 45_000_000)
            }
        }
        await service.waitUntilReady()
        _ = await writer.value
        await connection.setReadDelay(nanoseconds: 0)
        let settled = await eventually(timeout: 5) { await service.count == 20 }
        XCTAssertTrue(settled, "every remaining row is indexed once the table rests")
        for id in 21...40 {
            let document = await service.document(for: SearchableID("tools#\(id)"))
            XCTAssertNotNil(document, "row \(id) was never deleted")
        }
    }

    /// D156 / D114: `refresh()` and `setLocale` on a service over a host-loaded index never replace
    /// the host's documents; only the memory items are projected again. A context named "default"
    /// persists like any other.
    func test_D156_refreshOnAHostLoadedIndexKeepsTheHostsDocuments() async {
        let index = LexicalIndex()
        let hosted = (0..<50).map { SearchDocument(id: SearchableID("h\($0)"), kind: "tool", title: "Hosted \($0)", text: "hosted document \($0)") }
        await index.upsert(hosted)
        let recorder = DiagnosticsRecorder()
        let service = CatalogService(index: index, configuration: TestSupport.configuration(diagnostics: recorder.sink))
        await service.index([Tool(id: "lantern", title: "Lantern", text: "A lantern.")])
        await service.refresh()
        let count = await service.count
        XCTAssertEqual(count, 51, "refresh() never deletes documents the service cannot project again")
        await assertHits(service, "lantern", ["lantern"])
        await service.setLocale(Locale(identifier: "de"))
        let after = await service.count
        XCTAssertEqual(after, 51)
        let languages = await service.resolvedLanguages
        XCTAssertEqual(languages.active, "de", "the memory items were projected again under the new locale")

        let directory = TestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let named = CatalogService(context: SearchContext(id: .default, sources: [.memory(tools(600))], indexStorage: .files(directory)), configuration: TestSupport.configuration())
        await named.persist()
        XCTAssertTrue(FileManager.default.fileExists(atPath: CatalogService.indexFileURL(in: directory, contextID: .default).path), "the id \"default\" is not a sentinel: the context persists")
    }

    /// D157: infinite or NaN intervals mean "never", not a trap.
    func test_D157_nonFiniteIntervalsNeverTrap() async {
        let semantic = StubSemantic()
        await semantic.script("harbor", ["map-harbor"])
        var configuration = TestSupport.configuration()
        configuration.modelIdleUnload = .infinity
        configuration.semanticHardCap = .infinity
        configuration.rerankHardCap = .nan
        let service = await TestSupport.indexedService(TestSupport.catalog, configuration: configuration, semantic: semantic)
        let final = await TestSupport.final(service, "harbor")
        XCTAssertEqual(final?.phase, .semantic, "no cap and no idle unload: the query completes")
        try? await Task.sleep(nanoseconds: 50_000_000)
        let unloads = await semantic.unloadCalls
        XCTAssertEqual(unloads, 0, "an infinite idle time never unloads")
    }

    /// D158: `refresh()` queued behind a locale rebuild rebuilds for the requested locale.
    func test_D158_refreshQueuedBehindALocaleRebuildKeepsTheRequestedLocale() async {
        let base = await connection(rows: 3)
        let gated = GatedConnection(base: base)
        let harbor = MapItem(id: "harbor", title: "Frozen Harbor", text: "x", localizations: ["it": SearchLocalization(title: "Porto Ghiacciato")])
        let service = CatalogService(
            context: SearchContext(id: "mixed", sources: [.memory([AnySearchable(harbor)]), .database(gated, [toolsSource()])], strategy: .indexed, indexStorage: .inMemory),
            configuration: TestSupport.configuration()
        )
        await service.waitUntilReady()
        await gated.closeGate()
        let reads = await gated.reads
        async let italian: Void = service.setLocale(Locale(identifier: "it"))
        await gated.waitForRead(after: reads)
        async let refresh: Void = service.refresh()
        try? await Task.sleep(nanoseconds: 50_000_000)
        await gated.openGate()
        await italian
        await refresh
        let languages = await service.resolvedLanguages
        XCTAssertEqual(languages.active, "it", "the refresh rebuilt for the locale requested last")
        let document = await service.document(for: "harbor")
        XCTAssertEqual(document?.title, "Porto Ghiacciato")
    }

    /// D159: an id that moved to another rowid in one commit is still unindexed by a later deletion
    /// reported without rowids.
    func test_D159_anIDThatMovedRowsIsStillRemovedByALaterDeletion() async {
        let connection = await connection(rows: 3)
        let service = CatalogService(context: SearchContext(id: "rows", sources: [.database(connection, [toolsSource()])], indexStorage: .inMemory), configuration: TestSupport.configuration())
        await service.waitUntilReady()
        // One commit: delete rowid 1 (id 1) and insert id 1 again (rowid 4).
        await connection.transaction([
            (table: "tools", rowID: 1, values: nil),
            (table: "tools", rowID: nil, values: toolRow(1, "Tool 1 again", "Moved to another row.")),
        ])
        let moved = await eventually { TestSupport.ids(await TestSupport.final(service, "moved")) == ["tools#1"] }
        XCTAssertTrue(moved)
        // Then the new row goes, silently, and the host reports a change without rowids.
        await connection.setSilent(true)
        await connection.delete(from: "tools", rowIDs: [4])
        await connection.emit(SearchDatabaseChange(table: "tools", rowIDs: nil))
        let gone = await eventually { await service.document(for: "tools#1") == nil }
        XCTAssertTrue(gone, "the deleted row is unindexed although its id had moved rows")
        let count = await service.count
        XCTAssertEqual(count, 2)
    }

    /// D160 (covered by C2-m02-query-service-01): the memory items of a mixed context are
    /// reconciled after a persisted index is adopted.
    func test_D160_memoryItemsOfAMixedContextAreReconciledAfterAdoption() async {
        let directory = TestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let connection = await connection(rows: 600)
        var context = SearchContext<CatalogSchema>(id: "mixed", sources: [.memory([AnySearchable(Tip(id: "old", title: "Old tip", text: "bundled yesterday"))]), .database(connection, [toolsSource()])], indexStorage: .files(directory))
        do {
            let first = CatalogService(context: context, configuration: TestSupport.configuration())
            await first.waitUntilReady()
            await first.persist()
        }
        context.memoryItems = [AnySearchable(Tip(id: "new", title: "New tip", text: "compass bearings"))]
        let second = CatalogService(context: context, configuration: TestSupport.configuration())
        await second.waitUntilReady()
        await assertHits(second, "compass", ["new"])
        await assertHits(second, "bundled", [])
    }

    /// D161 (covered by the finding #3 rework): the persisted file carries the identity of the
    /// items as they are at persist time, so a context that no longer holds a runtime-indexed item
    /// does not adopt the file that still has it.
    func test_D161_aFilePersistedAfterRuntimeMutationsMatchesTheItemsItHolds() async {
        let directory = TestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let items = tools(600)
        let context = SearchContext<CatalogSchema>(id: "catalog", sources: [.memory(items)], indexStorage: .files(directory))
        do {
            let first = CatalogService(context: context, configuration: TestSupport.configuration())
            await first.index([Tip(id: "tip-downloaded", title: "Downloaded tip", text: "a lantern route")])
            await first.remove(["t5"])
            await first.persist()
        }
        let second = CatalogService(context: context, configuration: TestSupport.configuration())
        await second.waitUntilReady()
        let count = await second.count
        XCTAssertEqual(count, 600, "the context holds its 600 items, no ghost and nothing missing")
        await assertHits(second, "lantern", [])
        let restored = await second.document(for: "t5")
        XCTAssertNotNil(restored)
    }

    /// D163: a host fragment ending in a line comment cannot swallow LIMIT and OFFSET, and a page
    /// larger than asked is refused.
    func test_D163_aTrailingLineCommentCannotSwallowThePaging() async {
        let predicate = SearchSQL(template: "\"category\" = 'trackers' -- drafts have no category")
        let composed = SearchSQLComposer.select(from: toolsSource(predicate: predicate), limit: 2, offset: 4)
        XCTAssertTrue(composed.statement.template.contains("\nLIMIT 2 OFFSET 4"), "the paging clause starts a new line: \(composed.statement.template)")
        XCTAssertTrue(composed.statement.template.contains("-- drafts have no category\n"), "a comment ends at its line")
        // A reader that answers more rows than the page asked for is refused instead of looping.
        let generous = OverflowingConnection(rows: (1...5).map { SearchRow(values: [.int(Int64($0)), .int(Int64($0)), .text("t"), .text("b"), .text(""), .text("ios"), .text("trackers"), .int(0)]) })
        do {
            try await SearchRowReader.forEachPage(of: toolsSource(), on: generous, pageSize: 2) { _, _ in }
            XCTFail("a page of 5 rows for LIMIT 2 must be refused")
        } catch {
            XCTAssertTrue(String(describing: error).contains("more rows"), "\(error)")
        }
    }

    // MARK: Medium, fourth group

    /// D177 (core's half): a removal that reached the semantic channel is written to disk with the
    /// lexical index, at the service's own persistence point, not only when the host syncs.
    func test_D177_theSemanticChannelPersistsWithTheIndex() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("twolens-D177-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let semantic = StubSemantic()
        let service = CatalogService(context: SearchContext(id: "vectors", sources: [.memory(TestSupport.catalog)], indexStorage: .files(directory)), semantic: semantic, configuration: TestSupport.configuration())
        await service.waitUntilReady()
        await service.remove(["map-harbor"])
        let removed = await semantic.removed
        XCTAssertEqual(removed, ["map-harbor"], "the removal reaches the channel at once")
        let persisted = await eventually(timeout: 5) { await semantic.persistCalls >= 1 }
        XCTAssertTrue(persisted, "the channel is asked to persist at the service's persistence point")
    }

    /// D180 (core's half): under `.auto` the calibration pass does not start while the user keeps
    /// searching; it runs once the queries rest, and the stage is only held back meanwhile.
    func test_D180_theCalibrationPassWaitsForAQuietMoment() async {
        let semantic = StubSemantic()
        await semantic.script("harbor", ["map-harbor", "image-harbor"])
        let reranker = StubReranker(enabled: true)
        var configuration = TestSupport.configuration()
        configuration.reranking = .auto
        let service = await TestSupport.indexedService(TestSupport.catalog, configuration: configuration, semantic: semantic, reranker: reranker)
        // The first semantic snapshot arms the pass; then a burst of queries, 40 ms apart, for 600 ms.
        _ = await TestSupport.final(service, "harbor")
        let burstEnd = DispatchTime.now().uptimeNanoseconds + 600_000_000
        while DispatchTime.now().uptimeNanoseconds < burstEnd {
            _ = await TestSupport.final(service, "harbor")
            try? await Task.sleep(nanoseconds: 40_000_000)
        }
        let duringBurst = await reranker.enabledCalls
        XCTAssertEqual(duringBurst, 0, "the pass does not start while queries keep coming")
        let measured = await eventually(timeout: 5) { await reranker.enabledCalls == 1 }
        XCTAssertTrue(measured, "it runs once the queries rest")
        let reranked = await eventually(timeout: 5) { (await TestSupport.final(service, "harbor"))?.phase == .reranked }
        XCTAssertTrue(reranked, "the stage comes on afterwards")
    }

    /// D235: the synchronous `ScanIndex` answers a cancelled task too; the empty final snapshot
    /// was the cancellation check meant for the service's async path.
    func test_D235_scanIndexAnswersInACancelledTask() async {
        let index = ScanIndex<CatalogSchema>(items: TestSupport.catalog, locale: Locale(identifier: "en"), configuration: TestSupport.configuration())
        let direct = index.hits(for: CatalogQuery(text: "harbor")).map(\.id.rawValue)
        XCTAssertFalse(direct.isEmpty)
        let task = Task { () -> [String] in
            withUnsafeCurrentTask { $0?.cancel() }
            return index.hits(for: CatalogQuery(text: "harbor")).map(\.id.rawValue)
        }
        let cancelled = await task.value
        XCTAssertEqual(cancelled, direct, "the same hits from a cancelled task")
    }

    /// The accessor the UI needs to run suggestions on the lexical timer (C1-s03-engine-api-09,
    /// D71): the configured lexical debounce, readable without hopping to the actor.
    func test_lexicalDebounceIsExposed() async {
        var configuration = TestSupport.configuration()
        configuration.lexicalDebounce = 0.09
        let service = await TestSupport.indexedService(TestSupport.catalog, configuration: configuration)
        XCTAssertEqual(service.lexicalDebounce, 0.09)
    }

    // MARK: Boundary items from the other owners

    /// D233 (the service's half; the engine's own check is the text-index owner's): an item vector
    /// of another width than the model's is dropped and reported before the scan engine sees it,
    /// so a wrong-width first vector cannot set the width and the others keep their semantic reach.
    func test_D233_aWrongWidthItemVectorIsDroppedBeforeTheScanEngine() async {
        let recorder = DiagnosticsRecorder()
        let semantic = StubSemantic(dimensions: 4)
        await semantic.setVector([1, 0, 0, 0])
        let items: [AnySearchable<CatalogKind>] = [
            AnySearchable(Tip(id: "tip-narrow", title: "Narrow", text: "a narrow vector", embedding: [1, 0, 0])),
            AnySearchable(Tip(id: "tip-wide", title: "Wide", text: "a wide vector", embedding: [1, 0, 0, 0])),
        ]
        let service = TestSupport.scanService(items, configuration: TestSupport.configuration(diagnostics: recorder.sink), semantic: semantic)
        await service.waitUntilReady()
        let final = await TestSupport.final(service, "qzxv wvtq")
        XCTAssertEqual(TestSupport.ids(final), ["tip-wide"], "the vector of the model's width is searched; the narrow one is gone")
        let diagnostics = await recorder.finish()
        XCTAssertTrue(diagnostics.contains { String(describing: $0).contains("tip-narrow") && String(describing: $0).contains("3 dimensions") }, "the dropped vector is reported: \(diagnostics)")
    }

    /// D104: a signal provider that throws is asked once per query and its signal is absent for
    /// the rest of that query, across the lexical and semantic phases and the pins; the next query
    /// asks again.
    func test_D104_aFailingSignalProviderIsAskedOncePerQuery() async {
        let recorder = DiagnosticsRecorder()
        let provider = CountingFailingProvider()
        let semantic = StubSemantic()
        await semantic.script("harbor", ["map-harbor", "image-harbor"])
        var profile = RankingProfile.default
        profile.popularity = SignalSpec(weight: 0.1)
        let service = await TestSupport.indexedService(
            TestSupport.catalog, configuration: TestSupport.configuration(diagnostics: recorder.sink), profile: profile,
            signals: SignalProviders(popularity: provider, editorial: provider), semantic: semantic
        )
        let first = await TestSupport.final(service, "harbor")
        XCTAssertEqual(first?.phase, .semantic)
        XCTAssertEqual(provider.editorialCalls, 1, "asked once for the query, not once per phase and pin pass")
        XCTAssertEqual(provider.popularityCalls, 1)
        _ = await TestSupport.final(service, "harbor")
        XCTAssertEqual(provider.editorialCalls, 2, "asked again by the next query")
        let diagnostics = await recorder.finish()
        XCTAssertEqual(diagnostics.filter { $0 == .signalProviderFailed(signal: "editorial") }.count, 2, "one report per query: \(diagnostics)")
        XCTAssertEqual(diagnostics.filter { $0 == .signalProviderFailed(signal: "popularity") }.count, 2)
    }

    /// D181 (the service's half): one malformed item vector costs that item its semantic reach,
    /// not the whole context: the valid vectors are stored and the refused id is reported. A
    /// channel without `upsertValid` of its own gets the boundary's default, which names every id
    /// of a refused batch.
    func test_D181_oneRefusedVectorDoesNotCostTheContextItsSemanticChannel() async {
        let recorder = DiagnosticsRecorder()
        let semantic = StubSemantic()
        await semantic.setRefusing(["tip-bad"])
        await semantic.script("harbor", ["tip-good"])
        let items: [AnySearchable<CatalogKind>] = [
            AnySearchable(Tip(id: "tip-good", title: "Harbor doors", text: "a good vector", embedding: [1, 0, 0, 0])),
            AnySearchable(Tip(id: "tip-bad", title: "Harbor gate", text: "a bad vector", embedding: [0, 1, 0, 0])),
        ]
        let service = await TestSupport.indexedService(items, configuration: TestSupport.configuration(diagnostics: recorder.sink), semantic: semantic)
        let upserted = await semantic.upserted
        XCTAssertEqual(Set(upserted.keys), ["tip-good"], "the valid vector is stored")
        let final = await TestSupport.final(service, "harbor")
        XCTAssertEqual(final?.phase, .semantic, "the channel still serves the context")
        let diagnostics = await recorder.finish()
        XCTAssertTrue(diagnostics.contains { String(describing: $0).contains("tip-bad") }, "the refused id is reported: \(diagnostics)")
        let refusing = RefusingUpsertSemantic()
        let other = DiagnosticsRecorder()
        _ = await TestSupport.indexedService(items, configuration: TestSupport.configuration(diagnostics: other.sink), semantic: refusing)
        let reports = await other.finish()
        let named = Set(["tip-good", "tip-bad"].filter { id in reports.contains { String(describing: $0).contains(id) } })
        XCTAssertEqual(named, ["tip-good", "tip-bad"], "the default names every id of a refused batch: \(reports)")
    }

    // MARK: Low

    /// D90 (covered by C1-s01-contracts-07): a cross-kind collision in a batch above 512 documents.
    func test_D90_crossKindCollisionsAreCheckedInLargeBatches() async {
        let recorder = DiagnosticsRecorder()
        let service = await TestSupport.indexedService(tools(600), configuration: TestSupport.configuration(diagnostics: recorder.sink))
        await service.index((0..<600).map { MapItem(id: "m\($0)", title: "Map \($0)", text: "coast") } + [MapItem(id: "t3", title: "Impostor", text: "x")])
        let diagnostics = await recorder.finish()
        XCTAssertTrue(diagnostics.contains(.duplicateID(id: "t3")))
    }

    /// D91: a profile swapped while the semantic phase runs does not end the stream on a non-final
    /// snapshot: the query keeps the profile it started with.
    func test_D91_aProfileSwappedMidQueryKeepsTheQueryConsistent() async {
        let semantic = StubSemantic()
        await semantic.script("harbor", ["map-harbor"])
        await semantic.setDelay(seconds: 0.2)
        let reranker = StubReranker(enabled: true)
        var configuration = TestSupport.configuration()
        configuration.reranking = .on
        let service = await TestSupport.indexedService(TestSupport.catalog, configuration: configuration, semantic: semantic, reranker: reranker)
        let stream = await service.results(for: CatalogQuery(text: "harbor"), trigger: .submit)
        var profile = RankingProfile.default
        profile.rerank = nil
        try? await Task.sleep(nanoseconds: 50_000_000)
        await service.setProfile(profile)
        var snapshots: [CatalogSnapshot] = []
        for await snapshot in stream { snapshots.append(snapshot) }
        XCTAssertEqual(snapshots.last?.isFinal, true, "the stream ends with a final snapshot: \(snapshots.map { ($0.phase, $0.isFinal) })")
    }

    /// D92 (covered by C1-s02-retrieval-04): two ideographs skip the semantic phase.
    func test_D92_twoIdeographsSkipTheSemanticPhase() async {
        let semantic = StubSemantic()
        await semantic.script("神殿", ["map-temple"])
        let service = await TestSupport.indexedService(TestSupport.catalog, semantic: semantic)
        let snapshots = await TestSupport.all(service, CatalogQuery(text: "神殿"))
        XCTAssertEqual(snapshots.count, 1)
        XCTAssertEqual(snapshots.first?.degraded.contains(.semantic), true)
    }

    /// D93: a query that is only a quoted phrase still runs the semantic phase.
    func test_D93_aQuotedPhraseAloneRunsTheSemanticPhase() async {
        let semantic = StubSemantic()
        await semantic.script("\"frozen harbor\"", ["map-harbor"])
        let service = await TestSupport.indexedService(TestSupport.catalog, semantic: semantic)
        let snapshots = await TestSupport.all(service, CatalogQuery(text: "\"frozen harbor\""))
        XCTAssertEqual(snapshots.last?.phase, .semantic, "quoted words are words: \(snapshots.map(\.phase))")
        XCTAssertEqual(snapshots.last?.degraded.contains(.semantic), false)
    }

    /// D94: an item whose Filter type differs from the schema's is reported even when its filter
    /// set is empty.
    func test_D94_aForeignFilterTypeIsReportedEvenWhenEmpty() async {
        struct Foreign: Searchable, FilterableSearchable {
            var searchID: SearchableID
            var searchKind: CatalogKind { .tool }
            var searchText: String
            var searchFilters: Set<SettingsFilter> = []
        }
        let recorder = DiagnosticsRecorder()
        let service = TestSupport.scanService([AnySearchable(Foreign(searchID: "f", searchText: "foreign"))], configuration: TestSupport.configuration(diagnostics: recorder.sink))
        _ = await service.count
        let diagnostics = await recorder.finish()
        XCTAssertTrue(has(diagnostics, "filterTypeMismatch"), "a programmer error, whatever the set holds: \(diagnostics)")
    }

    /// D95: `setLocale` cancels the search in flight; the liveness table of section 11 requires it
    /// (see C1-s01-contracts-06 and the refuted A2-01). Conformance, no change.
    func test_D95_localeChangeCancelsTheSearchInFlightAsTheLivenessTableRequires() async {
        let service = await TestSupport.indexedService(TestSupport.catalog, configuration: TestSupport.configuration(lexicalDebounce: 0.2))
        let stream = await service.results(for: CatalogQuery(text: "harbor"))
        await service.setLocale(Locale(identifier: "de"))
        var received = 0
        for await _ in stream { received += 1 }
        XCTAssertEqual(received, 0)
    }

    /// D96: `setLocale` on a service over a host-loaded index that holds no memory items keeps its
    /// languages, since nothing was projected again.
    func test_D96_localeChangeOnAHostLoadedIndexWithoutItemsKeepsItsLanguages() async {
        let index = LexicalIndex()
        await index.upsert([SearchDocument(id: "h", kind: "tool", title: "Hosted", text: "hosted")])
        let recorder = DiagnosticsRecorder()
        let service = CatalogService(index: index, configuration: TestSupport.configuration(diagnostics: recorder.sink))
        await service.setLocale(Locale(identifier: "de"))
        let languages = await service.resolvedLanguages
        XCTAssertEqual(languages.active, "en", "the index keeps the old projection, so the service keeps its languages")
        let diagnostics = await recorder.finish()
        XCTAssertTrue(has(diagnostics, "rebuildSkipped"))
    }

    /// D97 (covered by C2-m02-query-service-12): a literal field keeps its tag next to a key.
    func test_D97_aLiteralFieldKeepsItsTagNextToAKeyedField() async {
        let resolver = FakeLocalizedStringResolver(languageOrder: ["en"], strings: ["en": ["k": "Harbor Hotel"]], table: "P")
        let connection = FakeSearchDatabaseConnection()
        await connection.createTable("p", columns: ["id", "title_key", "body"])
        await connection.insert(into: "p", ["id": .int(1), "title_key": .text("k"), "body": .text("Hôtel du port")])
        let source = SearchTableSource<CatalogSchema>(table: .identifier("p"), id: .column("id"), kind: .map, fields: [
            SearchStringField(role: .title, expression: .column("title_key"), encoding: .localizedKey(table: "P", bundle: .main)),
            SearchStringField(role: .text, expression: .column("body"), encoding: .literal(language: "fr")),
        ])
        let service = CatalogService(context: SearchContext(id: "p", sources: [.database(connection, [source])], localizedStrings: resolver, indexStorage: .inMemory), configuration: TestSupport.configuration())
        await service.waitUntilReady()
        let document = await service.document(for: "p#1")
        XCTAssertEqual(document?.languages.text, "fr")
        XCTAssertEqual(document?.languages.title, "en")
    }

    /// D98: `SearchEngineConfiguration.default` reads `Locale.current` when it is made, so a service
    /// or scan index created after a region change projects for the new locale (section 5.1). The
    /// locale is changed the way the verifier's probe did: through the argument domain and the
    /// framework's cache reset.
    func test_D98_theDefaultConfigurationReadsTheCurrentLocale() throws {
        let frozen = SearchEngineConfiguration.default.locale.identifier   // initialized here at the latest
        let original = Locale.current.identifier
        let target = original.hasPrefix("de") ? "fr_CH" : "de_CH"
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        var changed = saved
        changed["AppleLocale"] = target
        defaults.setVolatileDomain(changed, forName: UserDefaults.argumentDomain)
        _ = (NSLocale.self as AnyObject).perform(NSSelectorFromString("_resetCurrent"))
        defer {
            defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain)
            _ = (NSLocale.self as AnyObject).perform(NSSelectorFromString("_resetCurrent"))
        }
        let now = Locale.current.identifier
        try XCTSkipIf(now == original, "the current locale could not be changed in this process")
        XCTAssertEqual(SearchEngineConfiguration.default.locale.identifier, now, "read when made, not once per process (was \(frozen))")
        let scan = ScanIndex<CatalogSchema>(items: TestSupport.catalog)
        XCTAssertEqual(scan.languages.active, LanguageTag.tag(for: Locale.current), "a scan index made now projects for the current locale")
    }

    /// D105: an editorially suppressed item is not offered as a title suggestion.
    func test_D105_suppressedItemsAreNotSuggested() async {
        struct Suppressing: EditorialProvider {
            func decision(for id: SearchableID) throws -> EditorialDecision? { id == "map-harbor" ? .suppress : nil }
        }
        let service = await TestSupport.indexedService(TestSupport.catalog, signals: SignalProviders(editorial: Suppressing()))
        let suggestions = await service.suggestions(for: "frozen", limit: 5)
        XCTAssertFalse(suggestions.contains { $0.itemID == "map-harbor" }, "\(suggestions)")
        let hits = await TestSupport.final(service, "frozen")
        XCTAssertFalse(TestSupport.ids(hits).contains("map-harbor"))
    }

    /// D107: the semantic channel is told the starting locale before its first use.
    func test_D107_theStartingLocaleReachesTheSemanticChannel() async {
        let semantic = StubSemantic()
        await semantic.script("harbor", ["map-harbor"])
        let service = await TestSupport.indexedService(TestSupport.catalog, configuration: TestSupport.configuration(locale: "it"), semantic: semantic)
        _ = await TestSupport.final(service, "harbor")
        let tags = await semantic.localeTags
        XCTAssertEqual(tags.first, "it", "the vector set of the starting locale is loaded: \(tags)")
    }

    /// D110 (covered by C1-s02-retrieval-05): the passage of unspaced text is cut.
    func test_D110_unspacedPassageIsCut() {
        let text = String(repeating: "神殿の地図と宝箱の出現場所。", count: 100)
        XCTAssertLessThan(SearchPipeline.passage(for: SearchDocument(id: "ja", kind: "tip", text: text, languages: SearchFieldLanguages(uniform: "ja"))).count, text.count)
    }

    /// D112: the embedding model is unloaded before the calibration pass measures, so the two
    /// models never coexist on a device that has not passed the gate.
    func test_D112_theEmbeddingModelIsUnloadedBeforeCalibration() async {
        let semantic = StubSemantic()
        await semantic.script("harbor", ["map-harbor"])
        let reranker = StubReranker(enabled: true)
        var configuration = TestSupport.configuration()
        configuration.reranking = .auto
        let service = await TestSupport.indexedService(TestSupport.catalog, configuration: configuration, semantic: semantic, reranker: reranker)
        _ = await TestSupport.final(service, "harbor")   // starts the calibration
        let measured = await eventually { await reranker.enabledCalls >= 1 }
        XCTAssertTrue(measured)
        let unloaded = await semantic.unloadCalls
        XCTAssertGreaterThanOrEqual(unloaded, 1, "the embedding model made room before the gate measured")
    }

    /// D115: a change-stream row that claims a memory item's id is reported; when the row goes, the
    /// memory item is searchable again.
    func test_D115_aRowCollidingWithAMemoryItemIsReportedAndTheItemComesBack() async {
        let recorder = DiagnosticsRecorder()
        let connection = await connection(rows: 3)
        let memory = [AnySearchable<CatalogKind>(Tool(id: "tools#9", title: "Bundled tool", text: "bundled lantern"))]
        let service = CatalogService(
            context: SearchContext(id: "mixed", sources: [.memory(memory), .database(connection, [toolsSource()])], indexStorage: .inMemory),
            configuration: TestSupport.configuration(diagnostics: recorder.sink)
        )
        await service.waitUntilReady()
        await connection.insert(into: "tools", toolRow(9, "Impostor", "a row with the item's id"))
        let replaced = await eventually { TestSupport.ids(await TestSupport.final(service, "impostor")) == ["tools#9"] }
        XCTAssertTrue(replaced)
        await connection.delete(from: "tools", rowIDs: [4])
        let restored = await eventually { TestSupport.ids(await TestSupport.final(service, "bundled")) == ["tools#9"] }
        XCTAssertTrue(restored, "the memory item is searchable again once the colliding row is gone")
        let diagnostics = await recorder.finish()
        XCTAssertTrue(diagnostics.contains(.duplicateID(id: "tools#9")), "\(diagnostics)")
    }

    /// D117: a commit whose re-read fails is retried once the source is readable again.
    func test_D117_aFailedRowReReadIsRetried() async {
        let recorder = DiagnosticsRecorder()
        let connection = await connection(rows: 3)
        let service = CatalogService(context: SearchContext(id: "rows", sources: [.database(connection, [toolsSource()])], indexStorage: .inMemory), configuration: TestSupport.configuration(diagnostics: recorder.sink))
        await service.waitUntilReady()
        await connection.setFailure("database is locked")
        await connection.update("tools", rowID: 2, ["title": .text("Zeppelin Hangar")])
        try? await Task.sleep(nanoseconds: 100_000_000)   // the failed re-read
        await connection.setFailure(nil)
        let landed = await eventually(timeout: 5) { TestSupport.ids(await TestSupport.final(service, "zeppelin")) == ["tools#2"] }
        XCTAssertTrue(landed, "the change lands once the source is readable again")
        let diagnostics = await recorder.finish()
        XCTAssertTrue(has(diagnostics, "databaseFailure"), "the failed re-read was reported: \(diagnostics)")
    }

    /// D234: a token removed after the query was built stops constraining it.
    func test_D234_aRemovedTokenStopsConstraining() {
        var query = CatalogQuery(text: "harbor", tokens: [.filter(.platform(.ios)), .kind(.map)])
        XCTAssertEqual(query.filters, [.platform(.ios)], ".filter joins filters")
        XCTAssertEqual(query.kinds, [.map], ".kind joins kinds")
        query.tokens.removeAll()
        XCTAssertTrue(query.filters.isEmpty, "the token's constraint went with the token")
        XCTAssertNil(query.kinds)
        XCTAssertEqual(query, CatalogQuery(text: "harbor"), "equal to a freshly built query with the same visible state")
        var both = CatalogQuery(text: "x", tokens: [.filter(.platform(.ios))], filters: [.category(.maps)])
        XCTAssertEqual(both.filters, [.platform(.ios), .category(.maps)])
        XCTAssertEqual(both.resolvedFilters, both.filters)
        both.filters.remove(.platform(.ios))
        XCTAssertEqual(both.filters, [.platform(.ios), .category(.maps)], "a token's constraint is removed by removing the token")
        both.tokens.removeAll()
        XCTAssertEqual(both.filters, [.category(.maps)], "the explicit filter stays")
    }

    /// D237: a numbered or named placeholder in a non-leading fragment is refused with a clear
    /// error instead of binding the wrong values.
    func test_D237_numberedPlaceholdersInFragmentsAreRefused() async {
        let recorder = DiagnosticsRecorder()
        let connection = await connection(rows: 3)
        let predicate = SearchSQL(template: "\"platform\" = ?1", bindings: [.text("ios")])
        let service = CatalogService(context: SearchContext(id: "rows", sources: [.database(connection, [toolsSource(predicate: predicate)])], indexStorage: .inMemory), configuration: TestSupport.configuration(diagnostics: recorder.sink))
        await service.waitUntilReady()
        let diagnostics = await recorder.finish()
        XCTAssertTrue(diagnostics.contains { if case .databaseFailure(_, let message) = $0 { return message.contains("placeholder") } else { return false } }, "\(diagnostics)")
    }

    /// D238: the derived table name of a quoted, qualified or aliased template.
    func test_D238_derivedTableNames() {
        XCTAssertEqual(SearchTableSource<CatalogSchema>.derivedName(from: SearchSQL(template: "\"tools\"")), "tools")
        XCTAssertEqual(SearchTableSource<CatalogSchema>.derivedName(from: SearchSQL(template: "\"main\".\"tools\"")), "tools")
        XCTAssertEqual(SearchTableSource<CatalogSchema>.derivedName(from: SearchSQL(template: "\"tools\" AS \"t\"")), "\"tools\" AS \"t\"", "neither bare nor mangled: the template itself")
        XCTAssertEqual(SearchTableSource<CatalogSchema>.derivedName(from: SearchSQL(template: "(SELECT * FROM \"tools\")")), "(SELECT * FROM \"tools\")")
    }

    /// D263 (partial: the HNSW clamp is the semantic module's): a huge `semanticNeighbours` does
    /// not trap in the service.
    func test_D263_aHugeNeighbourLimitDoesNotTrapTheService() async {
        let semantic = StubSemantic()
        await semantic.script("harbor", ["map-harbor"])
        var configuration = TestSupport.configuration()
        configuration.limits.semanticNeighbours = .max
        let service = await TestSupport.indexedService(TestSupport.catalog, configuration: configuration, semantic: semantic)
        let constrained = await TestSupport.final(service, CatalogQuery(text: "harbor", kinds: [.map]))
        XCTAssertEqual(constrained?.phase, .semantic)
        XCTAssertLessThanOrEqual(SearchLimits(semanticNeighbours: .max).semanticNeighbours, 4_096, "a sentinel is clamped before it reaches the vector index")
        var limits = SearchLimits()
        limits.semanticNeighbours = .max
        XCTAssertLessThanOrEqual(limits.semanticNeighbours, 4_096, "through the setter too")
    }

    /// D264 (covered by C2-m02-query-service-01): a `.database` persist that changes nothing writes
    /// nothing.
    func test_D264_anUnchangedDatabaseIndexIsNotWrittenAgain() async {
        let connection = await connection(rows: 600)
        let service = CatalogService(context: SearchContext(id: "db", sources: [.database(connection, [toolsSource()])], indexStorage: .database(tablePrefix: "zts")), configuration: TestSupport.configuration())
        await service.waitUntilReady()
        await service.persist()
        let before = await connection.statements().filter(\.isWrite).count
        await service.persist()
        let after = await connection.statements().filter(\.isWrite).count
        XCTAssertEqual(before, after, "nothing changed, nothing written")
    }

    /// D265: changes to several tables that queue up behind a slow read are coalesced per table.
    func test_D265_queuedChangesAreCoalescedPerTable() async {
        let connection = await connection(rows: 3)
        await connection.createTable("maps", columns: Self.toolColumns)
        await connection.insert(into: "maps", rows: (1...3).map { toolRow($0, "Map \($0)") })
        let service = CatalogService(context: SearchContext(id: "two", sources: [.database(connection, [toolsSource(), toolsSource(table: "maps", kind: .map)])], indexStorage: .inMemory), configuration: TestSupport.configuration())
        await service.waitUntilReady()
        await connection.resetLog()
        await connection.setReadDelay(nanoseconds: 150_000_000)
        for round in 1...3 {
            await connection.update("tools", rowID: Int64(round), ["title": .text("Renamed tool \(round)")])
            await connection.update("maps", rowID: Int64(round), ["title": .text("Renamed map \(round)")])
        }
        let applied = await eventually(timeout: 5) {
            TestSupport.ids(await TestSupport.final(service, "renamed")).count == 6
        }
        XCTAssertTrue(applied)
        let mapReads = await connection.statements().filter { $0.sql.template.contains("FROM \"maps\"") && $0.sql.template.contains(" IN (") }
        XCTAssertLessThanOrEqual(mapReads.count, 2, "the queued map changes were applied together: \(mapReads.count) reads")
    }

    // MARK: Medium, third group

    /// D176: rows that vanished since the last read lose their vectors too when a rebuild drops them.
    func test_D176_aRebuildRemovesTheVectorsOfVanishedRows() async {
        let connection = await connection(rows: 30)
        let semantic = StubSemantic()
        let service = CatalogService(context: SearchContext(id: "rows", sources: [.database(connection, [toolsSource()])], indexStorage: .inMemory), semantic: semantic, configuration: TestSupport.configuration())
        await service.waitUntilReady()
        // Vectors the host embedded for the rows, under their ids.
        for id in 1...30 { try? await semantic.upsert([SearchableID("tools#\(id)"): [1, 0, 0, 0]]) }
        await connection.setSilent(true)
        await connection.delete(from: "tools", rowIDs: Set(1...10))
        await service.refresh()
        let removed = await semantic.removed
        XCTAssertEqual(Set(removed), Set((1...10).map { SearchableID("tools#\($0)") }), "the vectors of the rows the rebuild dropped are removed: \(removed)")
        // The narrow path too: a locale change after more silent deletions.
        await connection.delete(from: "tools", rowIDs: Set(11...15))
        await service.setLocale(Locale(identifier: "it"))
        let afterLocale = await semantic.removed
        XCTAssertTrue((11...15).allSatisfy { afterLocale.contains(SearchableID("tools#\($0)")) }, "\(afterLocale)")
    }

    /// D178: a row updated through the change stream loses the vector of its old text, so the
    /// host's embedMissing pass re-embeds it; a scan item re-indexed without a vector drops its
    /// stale vector.
    func test_D178_anUpdatedRowOrItemDropsItsStaleVector() async {
        let connection = await connection(rows: 3)
        let semantic = StubSemantic()
        let service = CatalogService(context: SearchContext(id: "rows", sources: [.database(connection, [toolsSource()])], indexStorage: .inMemory), semantic: semantic, configuration: TestSupport.configuration())
        await service.waitUntilReady()
        try? await semantic.upsert(["tools#2": [1, 0, 0, 0]])
        await connection.update("tools", rowID: 2, ["title": .text("Quiet Garden"), "body": .text("Notes about planting.")])
        let removed = await eventually { await semantic.removed.contains("tools#2") }
        XCTAssertTrue(removed, "the updated row's vector is removed so it is embedded again")

        let scan = CatalogService(
            context: SearchContext(id: "picker", sources: [.memory([AnySearchable(Tip(id: "tip", title: "Frozen harbor", text: "ice", embedding: [1, 0, 0]))])], strategy: .scan, indexStorage: .inMemory),
            semantic: StubSemantic(dimensions: 3), configuration: TestSupport.configuration()
        )
        await scan.index([Tip(id: "tip", title: "Quiet Garden", text: "Notes about planting.", embedding: nil)])
        let hasVectors = await scan.usesScanStrategy
        XCTAssertTrue(hasVectors)
        let snapshots = await TestSupport.all(scan, CatalogQuery(text: "unrelated words"))
        XCTAssertEqual(snapshots.count, 1, "no vector is left for the re-indexed item, so no semantic snapshot: \(snapshots.map(\.phase))")
    }

    /// D183 (partial, the ScanEngine's in-place update is the text-index owner's): a scan
    /// context's mutation is still correct and its queries keep answering while it is rebuilt.
    func test_D183_scanMutationsStayCorrect() async {
        let items = (0..<400).map { AnySearchable(Tool(id: "t\($0)", title: "Tool \($0)", text: "generic text \($0)")) }
        let service = CatalogService(context: SearchContext(id: "scan", sources: [.memory(items)], strategy: .scan, indexStorage: .inMemory), configuration: TestSupport.configuration())
        await service.index([Tool(id: "t7", title: "Quokka", text: "A quokka.")])
        await service.remove(["t8"])
        await assertHits(service, "quokka", ["t7"])
        let gone = await service.document(for: "t8")
        XCTAssertNil(gone)
        let count = await service.count
        XCTAssertEqual(count, 399)
    }

    /// D186: a steady stream of changes cannot postpone persistence past the maximum delay.
    func test_D186_aSteadyChangeStreamStillPersistsWithinTheMaximumDelay() async {
        let connection = await connection(rows: 600)
        let service = CatalogService(context: SearchContext(id: "stream", sources: [.database(connection, [toolsSource()])], indexStorage: .database(tablePrefix: "zts")), configuration: TestSupport.configuration())
        await service.waitUntilReady()
        await service.setPersistTiming(debounce: 0.3, deadline: 1.0)
        func generation() async -> Int64? {
            await connection.rows(of: "zts_meta").first { $0["key"] == .text("generation") }?["value"]?.integerValue
        }
        let before = await generation()
        // Changes every 100 ms for 2.5 s: the 300 ms debounce never elapses, the 1 s deadline does.
        let started = Date()
        var persistedAt: TimeInterval?
        var round = 0
        while Date().timeIntervalSince(started) < 2.5 {
            round += 1
            await connection.update("tools", rowID: Int64(round % 600 + 1), ["title": .text("Round \(round)")])
            if persistedAt == nil, await generation() != before { persistedAt = Date().timeIntervalSince(started) }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertNotNil(persistedAt, "the index was persisted although changes never stopped")
        XCTAssertLessThan(persistedAt ?? 99, 2.0, "within the deadline plus one debounce")
    }

    /// D187: idle compaction does not fold a memory-mapped segment into the heap.
    func test_D187_idleCompactionLeavesAMappedSegmentAlone() async throws {
        let directory = TestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("hosted.ztsi")
        let built = LexicalIndex()
        await built.upsert((0..<300).map { SearchDocument(id: SearchableID("h\($0)"), kind: "tool", title: "Hosted \($0)", text: "hosted \($0)") })
        try await built.save(to: file)
        let index = LexicalIndex()
        try await index.load(from: file)
        let service = CatalogService(index: index, configuration: TestSupport.configuration())
        await service.setPersistTiming(debounce: 0.2, deadline: 1.0)
        // Three segments in each of the small merge tiers (fewer than the fan-out of four), so no
        // merge folds them: with the mapped base that is eight entries, more than the comfortable six.
        var next = 0
        for size in [1, 1, 1, 5, 5, 5, 20] {
            await service.index((0..<size).map { _ in
                next += 1
                return Tool(id: "m\(next)", title: "Memory \(next)", text: "small")
            })
        }
        let staged = await index.segmentCount
        XCTAssertGreaterThan(staged, LexicalIndex.comfortableSegments, "enough segments to trigger the idle compaction")
        try? await Task.sleep(nanoseconds: 700_000_000)
        let segments = await index.segmentCount
        XCTAssertGreaterThan(segments, 1, "the mapped base segment was not folded into a heap copy")
        let mapped = await index.hasMappedBase
        XCTAssertTrue(mapped)
    }

    /// D189: deletions, predicate exits and changes without rowids on the indexed path.
    func test_D189_deletionsOnTheIndexedPathAreApplied() async {
        let connection = await connection(rows: 900)
        let predicate = SearchSQL(template: "\"platform\" = ?", bindings: [.text("ios")])
        let service = CatalogService(context: SearchContext(id: "big", sources: [.database(connection, [toolsSource(predicate: predicate)])], indexStorage: .inMemory), configuration: TestSupport.configuration())
        await service.waitUntilReady()
        let scans = await service.usesScanStrategy
        XCTAssertFalse(scans, "above the threshold: the indexed path")
        await connection.delete(from: "tools", rowIDs: [2])
        let deleted = await eventually { await service.count == 899 }
        XCTAssertTrue(deleted)
        let gone = await service.document(for: "tools#2")
        XCTAssertNil(gone)
        await assertHits(service, "word2x", [])
        // A row leaving the predicate.
        await connection.update("tools", rowID: 3, ["platform": .text("mac")])
        let left = await eventually { await service.count == 898 }
        XCTAssertTrue(left)
        await assertHits(service, "word3x", [])
        // A change without rowids after a silent deletion.
        await connection.setSilent(true)
        await connection.delete(from: "tools", rowIDs: [4])
        await connection.emit(SearchDatabaseChange(table: "tools", rowIDs: nil))
        let refreshed = await eventually { await service.count == 897 }
        XCTAssertTrue(refreshed)
        await assertHits(service, "word4x", [])
        // A locale change after more silent deletions.
        await connection.delete(from: "tools", rowIDs: [5])
        await service.setLocale(Locale(identifier: "it"))
        let count = await service.count
        XCTAssertEqual(count, 896)
        let fifth = await service.document(for: "tools#5")
        XCTAssertNil(fifth)
    }
}

// MARK: - Test doubles

/// A cross-encoder whose calibration verdict is stored: it knows it without measuring.
actor KnownVerdictReranker: Reranking {
    nonisolated let modelID = "known-verdict-reranker"
    private(set) var isEnabledCalls = 0

    func knownVerdict() async -> Bool? { true }

    func isEnabled() async -> Bool {
        isEnabledCalls += 1
        return true
    }

    func scores(query: String, passages: [String]) async throws -> [Float] {
        passages.indices.map { Float(passages.count - $0) }
    }

    func unload() async {}
}

/// A semantic channel whose encoder throws `CancellationError` for reasons of its own.
actor CancellingSemantic: SemanticSearching {
    nonisolated let modelID = "cancelling"
    nonisolated let dimensions = 4

    func encodeQuery(_ text: String, locale: Locale?) async throws -> [Float] { throw CancellationError() }
    func nearest(to vector: [Float], limit: Int) async throws -> [SemanticMatch] { [] }
    func upsert(_ vectors: [SearchableID: [Float]]) async throws {}
    func remove(_ ids: [SearchableID]) async {}
    func unload() async {}
}

/// A connection whose reads answer every row whatever the LIMIT says, as a fragment ending in a
/// line comment makes SQLite do.
actor OverflowingConnection: SearchDatabaseConnection {
    let rows: [SearchRow]

    init(rows: [SearchRow]) {
        self.rows = rows
    }

    struct Reader: SearchDatabaseReader {
        let rows: [SearchRow]
        func rows(_ statement: SearchSQL) throws -> AnySequence<SearchRow> { AnySequence(rows) }
        func scalar(_ statement: SearchSQL) throws -> SearchBindingValue? { nil }
    }

    func read<T: Sendable>(_ body: @Sendable (any SearchDatabaseReader) throws -> T) async throws -> T {
        try body(Reader(rows: rows))
    }

    func write<T: Sendable>(_ body: @Sendable (any SearchDatabaseWriter) throws -> T) async throws -> T {
        throw SearchError.unsupported("read-only double")
    }

    nonisolated func changes(in tables: Set<String>) -> AsyncStream<SearchDatabaseChange> {
        AsyncStream { $0.finish() }
    }

    func close() async {}
}

/// A signal provider that always throws and counts how often it is asked.
///
/// Invariant behind `@unchecked Sendable`: the two counters are read and written only under
/// `lock`; the lock is the only other member.
final class CountingFailingProvider: PopularityProvider, EditorialProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var editorialCount = 0
    private var popularityCount = 0

    var editorialCalls: Int {
        lock.lock()
        defer { lock.unlock() }
        return editorialCount
    }

    var popularityCalls: Int {
        lock.lock()
        defer { lock.unlock() }
        return popularityCount
    }

    func popularity(for id: SearchableID) throws -> Double? {
        lock.lock()
        popularityCount += 1
        lock.unlock()
        throw SearchError.unsupported("signals down")
    }

    func decision(for id: SearchableID) throws -> EditorialDecision? {
        lock.lock()
        editorialCount += 1
        lock.unlock()
        throw SearchError.unsupported("signals down")
    }
}

/// A semantic channel whose `upsert` refuses every batch and that has no `upsertValid` of its own:
/// the boundary's default must then name every id.
actor RefusingUpsertSemantic: SemanticSearching {
    nonisolated let modelID = "refusing"
    nonisolated let dimensions = 4

    func encodeQuery(_ text: String, locale: Locale?) async throws -> [Float] { [1, 0, 0, 0] }
    func nearest(to vector: [Float], limit: Int) async throws -> [SemanticMatch] { [] }
    func upsert(_ vectors: [SearchableID: [Float]]) async throws { throw SearchError.unsupported("4 dimensions expected") }
    func remove(_ ids: [SearchableID]) async {}
    func unload() async {}
}
