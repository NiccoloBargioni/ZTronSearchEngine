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
}
