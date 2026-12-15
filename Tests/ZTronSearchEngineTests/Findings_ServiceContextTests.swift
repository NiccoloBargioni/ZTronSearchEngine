import XCTest
import ZTronSearchFixtures
@testable import ZTronSearchEngine

/// Regression tests for the verification findings of the service, the search contexts, the
/// database projection and the public contracts (Verification/REPORT.md, cycles 1 and 2).
///
/// One method per finding, named after its id. Each asserts what the specification requires,
/// so it failed on the audited code (`cee4620`) and passes once the finding is fixed.
final class Findings_ServiceContextTests: XCTestCase {
    // MARK: Fixtures

    private static let toolColumns = ["id", "title", "body", "tags", "platform", "category", "updated"]

    private func toolsSource() -> SearchTableSource<CatalogSchema> {
        SearchTableSource(
            table: .identifier("tools"),
            id: .column("id"),
            kind: .tool,
            fields: [
                SearchStringField(role: .title, expression: .column("title"), encoding: .literal(language: "en")),
                SearchStringField(role: .text, expression: .column("body"), encoding: .literal(language: "en")),
                SearchStringField(role: .keywords, expression: .column("tags"), encoding: .literal(language: "en"), separator: ","),
            ],
            filters: [
                SearchFilterColumn(key: "platform", expression: .column("platform"), separator: ","),
                SearchFilterColumn(key: "category", expression: .column("category")),
            ],
            updatedAt: .column("updated")
        )
    }

    /// A row whose body carries a word no other row has (`word<n>x`).
    private func toolRow(_ id: Int, _ title: String? = nil, _ body: String? = nil, platform: String = "ios") -> [String: SearchBindingValue] {
        ["id": .int(Int64(id)), "title": .text(title ?? "Tool \(id)"), "body": .text(body ?? "Body of tool number word\(id)x."),
         "tags": .text("tag\(id)"), "platform": .text(platform), "category": .text("trackers"), "updated": .int(1_799_000_000 + Int64(id))]
    }

    private func connection(rows: Int) async -> FakeSearchDatabaseConnection {
        let connection = FakeSearchDatabaseConnection()
        await connection.createTable("tools", columns: Self.toolColumns)
        await connection.insert(into: "tools", rows: (1...rows).map { toolRow($0) })
        await connection.resetLog()
        return connection
    }

    /// `count` tools whose only shared words are "tool" and "generic"; `t0` alone carries the
    /// keyword "alpha" and the platform filter `ios`.
    private func tools(_ count: Int, text: (Int) -> String = { "generic text \($0)" }) -> [AnySearchable<CatalogKind>] {
        (0..<count).map { index in
            AnySearchable(Tool(
                id: "t\(index)", title: "Tool \(index)", text: text(index),
                keywords: index == 0 ? ["alpha"] : ["beta"],
                filters: index == 0 ? [.platform(.ios)] : [.platform(.tv)]
            ))
        }
    }

    private func ids(_ snapshot: CatalogSnapshot?) -> [String] { TestSupport.ids(snapshot) }

    /// The ids of the final snapshot of `query`, compared with `expected`.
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

    // MARK: Report #3 — the persisted index of a memory context is validated against its content

    /// What `init(context:)` guarantees for an indexed memory context with a persisted file: when
    /// the file's quick fingerprint (count, ids, kinds, text and title lengths, dates) matches the
    /// items, the service answers queries on return from the memory-mapped file, which may still
    /// hold an edit that kept every length; the full content digest is verified in the background,
    /// and once `waitUntilReady()` returns the digest has been checked and any rebuild it called
    /// for has landed, so every result is fresh. A file whose quick fingerprint does not match is
    /// not adopted at all: the items are indexed before `init` returns.
    func test_C2_m02_query_service_02_fingerprintCoversEverythingTheProjectionReads() async throws {
        let directory = TestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let base = tools(600)
        let context = SearchContext<CatalogSchema>(id: "catalog", sources: [.memory(base)], indexStorage: .files(directory))
        let first = CatalogService(context: context, configuration: TestSupport.configuration(locale: "it"))
        await first.persist()
        let omegaBefore = ids(await TestSupport.final(first, "omega"))
        XCTAssertFalse(omegaBefore.contains("t0"))

        // Launch 2, after an app update: t0 keeps its id, kind, text and title lengths and has no
        // updatedAt, but its keyword, filter, text and title changed and an Italian title arrived.
        var edited = base
        edited[0] = AnySearchable(Tool(
            id: "t0", title: "Tool Z", text: "special text 0", keywords: ["omega"], filters: [.platform(.mac)],
            localizations: ["it": SearchLocalization(title: "Martello")]
        ))
        XCTAssertEqual(CatalogService.quickFingerprint(of: base), CatalogService.quickFingerprint(of: edited), "the quick fingerprint cannot see these edits: the digest must")
        var changed = context
        changed.memoryItems = edited
        let second = CatalogService(context: changed, configuration: TestSupport.configuration(locale: "it"))
        await second.waitUntilReady()

        await assertHits(second, "omega", ["t0"], "a keyword edit must not be served from the stale file")
        await assertHits(second, "special", ["t0"], "a same-length text edit must not be served from the stale file")
        await assertHits(second, "martello", ["t0"], "a localization added by an update must be indexed")
        await assertHits(second, "alpha", [], "the removed keyword must not match")
        // Under the Italian engine t0's title is "Martello"; its text still says "special".
        var mac = CatalogQuery(text: "special", filters: [.platform(.mac)])
        mac.limit = 50
        await assertHits(second, mac, ["t0"], "a filter edit must not be served from the stale file")
        var ios = CatalogQuery(text: "special", filters: [.platform(.ios)])
        ios.limit = 50
        await assertHits(second, ios, [], "the stale filter record must be gone")

        // The fingerprint itself: stable across processes (no random seeding) and sensitive to
        // every surface the projection reads; the order of the items does not matter.
        let original = CatalogService.fingerprint(of: base)
        XCTAssertEqual(original, CatalogService.fingerprint(of: base.reversed()), "order-independent")
        XCTAssertNotEqual(original, CatalogService.fingerprint(of: edited))
        func variant(_ item: Tool) -> String { CatalogService.fingerprint(of: [AnySearchable(item)] + base.dropFirst()) }
        let t0 = base[0].base as! Tool
        var captioned = ImageItem(id: "t0", title: "Tool 0", altText: "generic text 0", caption: nil)
        let plainImage = CatalogService.fingerprint(of: [AnySearchable(captioned)] + base.dropFirst())
        captioned.searchCaption = "Lantern festival"
        XCTAssertNotEqual(plainImage, CatalogService.fingerprint(of: [AnySearchable(captioned)] + base.dropFirst()), "caption")
        captioned.searchCaption = nil
        captioned.searchOCRText = "Quokka crossing"
        XCTAssertNotEqual(plainImage, CatalogService.fingerprint(of: [AnySearchable(captioned)] + base.dropFirst()), "OCR text")
        var language = t0
        language.searchLanguage = "it"
        XCTAssertNotEqual(original, variant(language), "language")
        var keywords = t0
        keywords.searchKeywords = ["omega"]
        XCTAssertNotEqual(original, variant(keywords), "keywords")
        var filters = t0
        filters.searchFilters = [.platform(.mac)]
        XCTAssertNotEqual(original, variant(filters), "filters")
        var title = t0
        title.searchTitle = "Tool Z"
        XCTAssertNotEqual(original, variant(title), "same-length title")
        var text = t0
        text.searchText = "special text 0"
        XCTAssertNotEqual(original, variant(text), "same-length text")
        var localized = t0
        localized.searchLocalizations = ["it": SearchLocalization(title: "Martello")]
        XCTAssertNotEqual(original, variant(localized), "localizations")
        XCTAssertEqual(original, CatalogService.fingerprint(of: base), "deterministic within a process")
    }

    /// The stale window of a provisionally adopted file closes at readiness: a query issued right
    /// after `init` may be answered from the file as it was written, but after `waitUntilReady()`
    /// the edit is indexed, the rebuild is reported as a discarded persisted index, and the file is
    /// rewritten so the next launch adopts fresh content. A file whose content did not change is
    /// kept, silently, and not rewritten.
    func test_C2_m02_query_service_02_staleWindowClosesAtReadiness() async throws {
        let directory = TestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let base = tools(600)
        let context = SearchContext<CatalogSchema>(id: "catalog", sources: [.memory(base)], indexStorage: .files(directory))
        let first = CatalogService(context: context, configuration: TestSupport.configuration())
        await first.persist()
        let file = CatalogService.indexFileURL(in: directory, contextID: "catalog")

        // The same-length edit of finding #3.
        var edited = base
        edited[0] = AnySearchable(Tool(id: "t0", title: "Tool Z", text: "special text 0", keywords: ["omega"], filters: [.platform(.mac)]))
        var changed = context
        changed.memoryItems = edited
        let recorder = DiagnosticsRecorder()
        let second = CatalogService(context: changed, configuration: TestSupport.configuration(diagnostics: recorder.sink))
        // Right after init the adopted file answers; the edit may or may not be in yet.
        let early = ids(await TestSupport.final(second, "omega"))
        XCTAssertTrue(early.isEmpty || early == ["t0"], "either the file as written or the fresh index, never anything else: \(early)")
        await second.waitUntilReady()
        await assertHits(second, "omega", ["t0"], "after readiness the digest has been verified and the rebuild has landed")
        await assertHits(second, "alpha", [])
        let document = await second.document(for: "t0")
        XCTAssertEqual(document?.keywords, ["omega"])
        let diagnostics = await recorder.finish()
        XCTAssertTrue(diagnostics.contains { if case .indexDiscarded = $0 { return true } else { return false } }, "the rebuild is reported: \(diagnostics)")

        // The rewritten file carries the fresh content: the next launch adopts it and verifies it
        // without a rebuild.
        let written = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
        let quiet = DiagnosticsRecorder()
        let third = CatalogService(context: changed, configuration: TestSupport.configuration(diagnostics: quiet.sink))
        await third.waitUntilReady()
        await assertHits(third, "omega", ["t0"])
        let unchanged = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
        XCTAssertEqual(written, unchanged, "an unchanged file is not written again")
        let silent = await quiet.finish()
        XCTAssertFalse(silent.contains { if case .indexDiscarded = $0 { return true } else { return false } }, "nothing to rebuild: \(silent)")
    }

    // MARK: C2-m02-query-service-01 — a database context reconciles a persisted index with its rows

    func test_C2_m02_query_service_01_databaseContextReadsItsRowsAfterAdoptingAPersistedIndex() async {
        let directory = TestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        for storage in [SearchIndexStorage.files(directory), .database(tablePrefix: "zts")] {
            let connection = await connection(rows: 900)
            let old = AnySearchable(Tip(id: "tip-old", title: "Bundled tip", text: "A tip that ships bundled with launch one."))
            let new = AnySearchable(Tip(id: "tip-new", title: "Lantern tip", text: "A tip about the lantern, launch two."))
            var context = SearchContext<CatalogSchema>(
                id: "tools-screen", sources: [.memory([old]), .database(connection, [toolsSource()])], indexStorage: storage
            )
            do {
                let first = CatalogService(context: context, configuration: TestSupport.configuration())
                await first.waitUntilReady()
                await first.persist()
                let count = await first.count
                XCTAssertEqual(count, 901, "\(storage)")
            }

            // While no context is subscribed the host inserts, updates and deletes rows, and the
            // next launch hands in another memory item.
            await connection.insert(into: "tools", toolRow(5_000, "Zeppelin Hangar", "Dock the zeppelin."))
            await connection.update("tools", rowID: 1, ["title": .text("Lighthouse Keeper")])
            await connection.delete(from: "tools", rowIDs: [2])
            context.memoryItems = [new]
            await connection.resetLog()

            let second = CatalogService(context: context, configuration: TestSupport.configuration())
            await second.waitUntilReady()
            let count = await second.count
            XCTAssertEqual(count, 901, "900 rows - 1 + 1, plus one memory item (\(storage))")
            await assertHits(second, "zeppelin", ["tools#5000"], "an insert made offline is indexed (\(storage))")
            await assertHits(second, "lighthouse", ["tools#1"], "an update made offline is indexed (\(storage))")
            await assertHits(second, "word2x", [], "a row deleted offline is gone (\(storage))")
            let deleted = await second.document(for: "tools#2")
            XCTAssertNil(deleted, "\(storage)")
            await assertHits(second, "lantern", ["tip-new"], "the memory item handed in is indexed (\(storage))")
            await assertHits(second, "bundled", [], "a persisted memory item that was not handed in is gone (\(storage))")
            // The rows were read: that is what reconciles the index with the sources.
            let statements = await connection.statements()
            XCTAssertTrue(statements.contains { $0.sql.template.contains("FROM \"tools\"") }, "the rows are read again (\(storage))")
        }
    }

    func test_C2_m02_query_service_01_databaseStorageIsRePersistedAfterIncrementalChangesUnderTheDefaultID() async {
        let connection = await connection(rows: 600)
        let service = CatalogService(
            context: SearchContext(id: .default, sources: [.database(connection, [toolsSource()])], indexStorage: .database(tablePrefix: "zts")),
            configuration: TestSupport.configuration()
        )
        await service.waitUntilReady()
        _ = await eventually { await connection.tableNames().contains("zts_meta") }
        func generation() async -> Int64? {
            await connection.rows(of: "zts_meta").first { $0["key"] == .text("generation") }?["value"]?.integerValue
        }
        let before = await generation()
        XCTAssertNotNil(before, "the first load is persisted")
        await connection.insert(into: "tools", toolRow(5_000, "Walrus Hangar", "Dock the walrus."))
        let applied = await eventually { TestSupport.ids(await TestSupport.final(service, "walrus")) == ["tools#5000"] }
        XCTAssertTrue(applied)
        // The service persists on its own after a change, under the default id too.
        let persisted = await eventually(timeout: 5) { await generation() != before }
        XCTAssertTrue(persisted, "an incremental change must be re-persisted to the index tables")
    }

    // MARK: C1-s03-engine-api-01 — mutations that land during a rebuild survive it

    func test_C1_s03_engine_api_01_mutationsDuringARebuildAreReplayedOntoTheNewIndex() async {
        let base = await connection(rows: 3)
        let gated = GatedConnection(base: base)
        let service = CatalogService(
            context: SearchContext(id: "race", sources: [.database(gated, [toolsSource()])], indexStorage: .inMemory),
            configuration: TestSupport.configuration()
        )
        await service.waitUntilReady()
        await service.index([Tool(id: "victim", title: "Obsolete tool", text: "An obsolete tool about walruses.")])
        await service.index([Tool(id: "edited", title: "Old title", text: "Text before the edit, about penguins.")])
        await assertHits(service, "walruses", ["victim"])

        // The rebuild is held inside its database read; the mutations land while it waits.
        await gated.closeGate()
        let reads = await gated.reads
        async let refresh: Void = service.refresh()
        await gated.waitForRead(after: reads)
        await service.index([Tool(id: "mem-new", title: "Zeppelin Hangar", text: "Dock the zeppelin.")])
        await service.index([Tool(id: "edited", title: "New title", text: "Text after the edit, about quokkas.")])
        await service.remove(["victim"])
        await gated.openGate()
        await refresh

        await assertHits(service, "zeppelin", ["mem-new"], "an upsert during the rebuild is kept")
        await assertHits(service, "quokkas", ["edited"], "an edit during the rebuild is kept")
        await assertHits(service, "penguins", [], "the pre-edit version must not come back")
        await assertHits(service, "walruses", [], "a removal during the rebuild is kept")
        let count = await service.count
        XCTAssertEqual(count, 5, "3 rows + mem-new + edited")

        // The same for a wholesale replacement during a rebuild.
        await gated.closeGate()
        let again = await gated.reads
        async let second: Void = service.refresh()
        await gated.waitForRead(after: again)
        await service.replace(items: [Tool(id: "only", title: "Compass", text: "Points north.")])
        await gated.openGate()
        await second
        await assertHits(service, "compass", ["only"], "a replacement during the rebuild is kept")
        await assertHits(service, "zeppelin", [], "the replaced items must not come back")
        let replaced = await service.count
        XCTAssertEqual(replaced, 4, "3 rows + only")
    }

    // MARK: C1-s03-engine-api-04 — an upsert during the promotion of an .automatic context survives

    func test_C1_s03_engine_api_04_upsertDuringScanToIndexPromotionIsKept() async {
        // Long texts make the promotion (tokenizing and building 501 documents off the actor)
        // take long enough for a second call to land inside it, every time.
        let filler = (0..<300).map { "filler\($0)" }.joined(separator: " ")
        let items = tools(500) { "Item \($0) " + filler }
        let service = CatalogService(
            context: SearchContext(id: "growing", sources: [.memory(items)], indexStorage: .inMemory),
            configuration: TestSupport.configuration()
        )
        let scans = await service.usesScanStrategy
        XCTAssertTrue(scans)

        // Call A crosses the threshold and promotes; call B edits an existing item meanwhile.
        let promotion = Task { await service.index([Tool(id: "t500", title: "Tool 500", text: "Item 500 " + filler)]) }
        let promoting = await eventually {
            let scanning = await service.usesScanStrategy
            let count = await service.count
            return scanning && count == 501
        }
        XCTAssertTrue(promoting, "the promotion is in flight")
        await service.index([Tool(id: "t7", title: "Quokka", text: "A quokka crossing the harbor.")])
        await promotion.value

        let indexed = await service.usesScanStrategy
        XCTAssertFalse(indexed, "the context moved to the indexed strategy")
        let document = await service.document(for: "t7")
        XCTAssertEqual(document?.title, "Quokka", "the edit made during the promotion must not be lost")
        await assertHits(service, "quokka", ["t7"])
        let count = await service.count
        XCTAssertEqual(count, 501)
    }

    // MARK: Report #10 — paging arithmetic with a huge limit and a cursor

    func test_C1_s03_engine_api_05_hugeLimitWithACursorDoesNotTrap() async throws {
        // The scan value type: a cursor from a page of two, then "no limit" from that cursor.
        let index = ScanIndex<CatalogSchema>(items: TestSupport.catalog, locale: Locale(identifier: "en"), configuration: TestSupport.configuration())
        var query = CatalogQuery(text: "harbor")
        query.limit = 2
        let page = index.snapshot(for: query)
        XCTAssertEqual(page.hits.count, 2)
        XCTAssertNotNil(page.nextCursor)
        query.limit = .max
        query.cursor = page.nextCursor
        let rest = index.snapshot(for: query)
        XCTAssertFalse(rest.hits.isEmpty, "the rest of the list from the cursor")
        XCTAssertNil(rest.nextCursor)
        XCTAssertEqual(page.hits.count + rest.hits.count, index.hits(for: CatalogQuery(text: "harbor")).count)

        // The service: results(for:) with that cursor, and page(after:) on a retained query.
        let service = await TestSupport.indexedService(TestSupport.catalog)
        let fromCursor = await TestSupport.final(service, query)
        XCTAssertEqual(fromCursor?.hits.count, rest.hits.count)
        var unlimited = CatalogQuery(text: "harbor")
        unlimited.limit = .max
        let retained = await TestSupport.final(service, unlimited)
        let generation = try XCTUnwrap(retained?.generation)
        let paged = try await service.page(after: SearchCursor(offset: 1), generation: generation)
        XCTAssertEqual(paged.hits.count, rest.hits.count + 1, "page(after:) from offset 1 with no limit")
        XCTAssertNil(paged.nextCursor)

        // Suggestions with "no limit".
        let suggestions = await service.suggestions(for: "har", limit: .max)
        XCTAssertFalse(suggestions.isEmpty)
    }

    // MARK: Report #11 — public setters keep the initializers' clamps

    func test_C1_s02_retrieval_02_profileAndLimitSettersClamp() {
        var profile = RankingProfile.default
        profile.editorial.maximumPins = 6
        XCTAssertEqual(profile.editorial.maximumPins, EditorialPolicy.pinCeiling, "at most 3 pins per query (section 8)")
        profile.editorial.maximumPins = -1
        XCTAssertEqual(profile.editorial.maximumPins, 0)
        profile.rerank?.topN = 64
        XCTAssertEqual(profile.rerank?.topN, RerankSpec.topNCeiling, "at most 32 reranked (section 7.4)")
        profile.rerank?.topN = -1
        XCTAssertEqual(profile.rerank?.topN, 1)
        profile.rerank?.blend = 5
        XCTAssertEqual(profile.rerank?.blend, 1)
        profile.rerank?.blend = -0.5
        XCTAssertEqual(profile.rerank?.blend, 0)

        var limits = SearchLimits.default
        limits.lexicalCandidates = 0
        XCTAssertEqual(limits.lexicalCandidates, 1)
        limits.prefixExpansions = 0
        XCTAssertEqual(limits.prefixExpansions, 1)
        limits.fuzzyCandidatesPerToken = -3
        XCTAssertEqual(limits.fuzzyCandidatesPerToken, 0)
        limits.semanticNeighbours = -1
        XCTAssertEqual(limits.semanticNeighbours, 1)
        limits.fusionEntriesPerChannel = 0
        XCTAssertEqual(limits.fusionEntriesPerChannel, 1)
        limits.retainedHits = -1
        XCTAssertEqual(limits.retainedHits, 1)

        var configuration = SearchEngineConfiguration.default
        configuration.databasePageSize = 0
        XCTAssertEqual(configuration.databasePageSize, 1, "LIMIT 0 would page forever")
        configuration.breachesBeforeDisable = 0
        XCTAssertEqual(configuration.breachesBeforeDisable, 1)
        configuration.minimumQueryLength = 0
        XCTAssertEqual(configuration.minimumQueryLength, 1)
        configuration.minimumSemanticQueryLength = -2
        XCTAssertEqual(configuration.minimumSemanticQueryLength, 1)
        configuration.minimumFuzzyTokenLength = 0
        XCTAssertEqual(configuration.minimumFuzzyTokenLength, 1)
        configuration.scanThreshold = -5
        XCTAssertEqual(configuration.scanThreshold, 0)
    }

    func test_C2_m01_text_index_05_zeroLimitsSetAfterInitDoNotTrapTheIndexedStrategy() async {
        // "Switching prefix matching off" and "scoring no candidates" through the setters.
        var configuration = TestSupport.configuration()
        configuration.limits.prefixExpansions = 0
        configuration.limits.lexicalCandidates = 0
        let service = await TestSupport.indexedService(TestSupport.catalog, configuration: configuration)
        let prefix = await TestSupport.final(service, "harb")
        XCTAssertNotNil(prefix)
        let exact = await TestSupport.final(service, "harbor")
        XCTAssertNotNil(exact)
        XCTAssertFalse(ids(exact).isEmpty, "at least one candidate is always scored")
    }

    // MARK: C2-m02-query-service-17 — a zero limit cannot page forever

    func test_C2_m02_query_service_17_zeroLimitYieldsNoCursor() async throws {
        var query = CatalogQuery(text: "harbor")
        query.limit = 0
        let scan = TestSupport.scanService(TestSupport.catalog)
        let scanned = await TestSupport.final(scan, query)
        XCTAssertEqual(scanned?.hits.count, 0)
        XCTAssertNil(scanned?.nextCursor, "a page of zero hits cannot advance: there is no next page")

        let indexed = await TestSupport.indexedService(TestSupport.catalog)
        let final = await TestSupport.final(indexed, query)
        XCTAssertEqual(final?.hits.count, 0)
        XCTAssertNil(final?.nextCursor)
        // A host paging until the cursor is nil terminates; a cursor it still holds does not loop.
        let generation = try XCTUnwrap(final?.generation)
        let page = try await indexed.page(after: SearchCursor(offset: 0), generation: generation)
        XCTAssertNil(page.nextCursor)

        let value = ScanIndex<CatalogSchema>(items: TestSupport.catalog, locale: Locale(identifier: "en"), configuration: TestSupport.configuration())
        XCTAssertNil(value.snapshot(for: query).nextCursor)
    }

    // MARK: Row projection fixtures

    /// A table whose title is a key in a strings catalog and whose body is an English literal.
    private func keyedSource(table: String, kind: CatalogKind = .map, catalog: String) -> SearchTableSource<CatalogSchema> {
        SearchTableSource(
            table: .identifier(table), id: .column("id"), kind: kind,
            fields: [
                SearchStringField(role: .title, expression: .column("title_key"), encoding: .localizedKey(table: catalog, bundle: .main)),
                SearchStringField(role: .text, expression: .column("body"), encoding: .literal(language: "en")),
            ]
        )
    }

    private func databaseService(
        _ connection: FakeSearchDatabaseConnection, _ source: SearchTableSource<CatalogSchema>, resolver: (any LocalizedStringResolving)?,
        configuration: SearchEngineConfiguration = TestSupport.configuration()
    ) async -> CatalogService {
        let service = CatalogService(
            context: SearchContext(id: "rows", sources: [.database(connection, [source])], localizedStrings: resolver, indexStorage: .inMemory),
            configuration: configuration
        )
        await service.waitUntilReady()
        return service
    }

    // MARK: C1-s01-contracts-02 / C1-s03-engine-api-02 — a key whose string equals the key is resolved

    func test_C1_s01_contracts_02_aKeyEqualToItsResolvedValueIsAResolvedString() async {
        // A key-as-source-text catalog: the development language's entries are identity entries.
        let resolver = FakeLocalizedStringResolver(
            languageOrder: ["en", "it"],
            strings: ["en": ["Settings": "Settings", "Bluetooth": "Bluetooth"], "it": ["Settings": "Impostazioni"]],
            table: "Screens"
        )
        let connection = FakeSearchDatabaseConnection()
        await connection.createTable("screens", columns: ["id", "title_key", "body"])
        await connection.insert(into: "screens", rows: [
            ["id": .int(1), "title_key": .text("Settings"), "body": .text("Every switch.")],
            ["id": .int(2), "title_key": .text("Bluetooth"), "body": .text("Pairing.")],
            ["id": .int(3), "title_key": .text("Missing"), "body": .text("Nobody translates this one.")],
        ])
        let source = keyedSource(table: "screens", kind: .tool, catalog: "Screens")

        let english = await databaseService(connection, source, resolver: resolver)
        let settings = await english.document(for: "screens#1")
        XCTAssertEqual(settings?.title, "Settings", "the base language's string stands although it equals the key")
        XCTAssertEqual(settings?.languages.title, "en")
        XCTAssertEqual(settings?.localizedAlt, [], "nothing is shadowed under the base language")
        let bluetooth = await english.document(for: "screens#2")
        XCTAssertEqual(bluetooth?.title, "Bluetooth", "a single-language identity entry is a resolved string, not an unresolved key")
        await assertHits(english, "settings", ["screens#1"])
        await assertHits(english, "bluetooth", ["screens#2"])
        // A key no language resolves still indexes nothing: the raw key never enters the index.
        let missing = await english.document(for: "screens#3")
        XCTAssertNil(missing?.title)
        await assertHits(english, "missing", [])

        let italian = await databaseService(connection, source, resolver: resolver, configuration: TestSupport.configuration(locale: "it"))
        let impostazioni = await italian.document(for: "screens#1")
        XCTAssertEqual(impostazioni?.title, "Impostazioni")
        XCTAssertEqual(impostazioni?.localizedAlt, [], "with no secondary language the shadowed base surface is only a fallback (section 5)")
        await assertHits(italian, "impostazioni", ["screens#1"])
    }

    // MARK: C2-m02-query-service-04 — a literal and a key in the same role

    func test_C2_m02_query_service_04_aLiteralNextToAKeyInTheSameRoleStaysInItsField() async {
        let resolver = FakeLocalizedStringResolver(
            languageOrder: ["en", "it"],
            strings: [
                "en": ["note.harbor": "Frozen Harbor", "note.tags": "harbor, dock"],
                "it": ["note.harbor": "Porto Ghiacciato", "note.tags": "porto, molo"],
            ],
            table: "Notes"
        )
        let connection = FakeSearchDatabaseConnection()
        await connection.createTable("notes", columns: ["id", "body", "body_key", "tags", "tags_key"])
        await connection.insert(into: "notes", ["id": .int(1), "body": .text("Lanterns light the frozen harbor."), "body_key": .text("note.harbor"),
                                                "tags": .text("lantern,festival"), "tags_key": .text("note.tags")])
        let source = SearchTableSource<CatalogSchema>(
            table: .identifier("notes"), id: .column("id"), kind: .tool,
            fields: [
                SearchStringField(role: .text, expression: .column("body"), encoding: .literal(language: "en")),
                SearchStringField(role: .text, expression: .column("body_key"), encoding: .localizedKey(table: "Notes", bundle: .main)),
                SearchStringField(role: .keywords, expression: .column("tags"), encoding: .literal(language: "en"), separator: ","),
                SearchStringField(role: .keywords, expression: .column("tags_key"), encoding: .localizedKey(table: "Notes", bundle: .main), separator: ","),
            ]
        )

        // Under the base language the literals stay in their fields and nothing is demoted.
        let english = await databaseService(connection, source, resolver: resolver)
        let document = await english.document(for: "notes#1")
        XCTAssertEqual(document?.text, "Lanterns light the frozen harbor.\nFrozen Harbor")
        XCTAssertEqual(document?.keywords, ["lantern", "festival", "harbor", "dock"])
        XCTAssertEqual(document?.localizedAlt, [], "no secondary language, base locale: localizedAlt is empty")
        XCTAssertEqual(document?.languages.text, "en")
        // The row ranks like the same item held in memory.
        let twin = Tool(id: "notes#1", title: "", text: "Lanterns light the frozen harbor.\nFrozen Harbor", keywords: ["lantern", "festival", "harbor", "dock"])
        let memory = TestSupport.scanService([AnySearchable(twin)])
        for text in ["lanterns", "harbor", "dock", "frozen harbor"] {
            let rows = RankingFingerprint(await TestSupport.final(english, text))
            let items = RankingFingerprint(await TestSupport.final(memory, text))
            XCTAssertEqual(rows, items, text)
            XCTAssertFalse(rows.ids.isEmpty, text)
        }

        // Under Italian the keyed parts switch language; the literals stay where they are.
        let italian = await databaseService(connection, source, resolver: resolver, configuration: TestSupport.configuration(locale: "it"))
        let localized = await italian.document(for: "notes#1")
        XCTAssertEqual(localized?.text, "Lanterns light the frozen harbor.\nPorto Ghiacciato")
        XCTAssertEqual(localized?.keywords, ["lantern", "festival", "porto", "molo"])
        await assertHits(italian, "lanterns porto", ["notes#1"])
    }

    // MARK: C2-m02-query-service-12 — literal fields keep their declared language

    func test_C2_m02_query_service_12_literalFieldsKeepTheirDeclaredLanguageNextToAKeyedField() async {
        let resolver = FakeLocalizedStringResolver(languageOrder: ["en", "it"], strings: ["en": ["hotel.title": "Harbor Hotel"]], table: "Places")
        let connection = FakeSearchDatabaseConnection()
        await connection.createTable("places", columns: ["id", "title_key", "body"])
        await connection.insert(into: "places", ["id": .int(1), "title_key": .text("hotel.title"), "body": .text("Hôtel du port, près des lanternes.")])
        let source = SearchTableSource<CatalogSchema>(
            table: .identifier("places"), id: .column("id"), kind: .map,
            fields: [
                SearchStringField(role: .title, expression: .column("title_key"), encoding: .localizedKey(table: "Places", bundle: .main)),
                SearchStringField(role: .text, expression: .column("body"), encoding: .literal(language: "fr")),
            ]
        )
        let service = await databaseService(connection, source, resolver: resolver)
        let document = await service.document(for: "places#1")
        XCTAssertEqual(document?.languages.title, "en", "the key resolved in the catalog's base language")
        XCTAssertEqual(document?.languages.text, "fr", "the literal keeps the language tag the host declared (section 9.2, rule 3)")
        // A word only the French body holds ("hôtel" folds to the English title's "hotel", and
        // the title outweighs the body): the hit names the body and its language.
        let hit = await TestSupport.final(service, "lanternes")
        XCTAssertEqual(hit?.hits.first?.id, "places#1")
        XCTAssertEqual(hit?.hits.first?.matchedField, .text)
        XCTAssertEqual(hit?.hits.first?.matchedLanguage, "fr")
    }

    // MARK: C2-m02-query-service-11 — keys are resolved only in the languages the projection uses

    func test_C2_m02_query_service_11_keysAreResolvedOnlyInTheLanguagesTheProjectionUses() async {
        let languages = ["en", "it", "ja", "de", "fr"]
        let strings = Dictionary(uniqueKeysWithValues: languages.map { ($0, ["k.title": "Title in \($0)", "k.body": "Body in \($0)"]) })
        let connection = FakeSearchDatabaseConnection()
        await connection.createTable("rows", columns: ["id", "title_key", "body_key"])
        await connection.insert(into: "rows", ["id": .int(1), "title_key": .text("k.title"), "body_key": .text("k.body")])
        let source = SearchTableSource<CatalogSchema>(
            table: .identifier("rows"), id: .column("id"), kind: .tip,
            fields: [
                SearchStringField(role: .title, expression: .column("title_key"), encoding: .localizedKey(table: "T", bundle: .main)),
                SearchStringField(role: .text, expression: .column("body_key"), encoding: .localizedKey(table: "T", bundle: .main)),
            ]
        )
        for (locale, secondary, expected) in [
            ("en", SecondaryLanguages.none, Set(["en"])),
            ("it", .explicit(["ja"]), Set(["en", "it", "ja"])),
            ("de-CH", .none, Set(["en", "de"])),
            ("fr", .all, Set(languages)),
        ] {
            let resolver = CountingResolver(languageOrder: languages, strings: strings)
            let service = await databaseService(connection, source, resolver: resolver, configuration: TestSupport.configuration(locale: locale, secondary: secondary))
            let document = await service.document(for: "rows#1")
            XCTAssertEqual(document?.title, "Title in \(LanguageTag.language(of: locale))", locale)
            XCTAssertEqual(Set(resolver.requestedLanguages), expected, "\(locale): only the base, active, fallback and secondary languages are resolved")
        }
    }

    // MARK: C2-m02-query-service-09 — text dates parse the same through the cached parser

    func test_C2_m02_query_service_09_textDatesOfEveryShapeParseThroughTheRowProjector() async {
        let connection = FakeSearchDatabaseConnection()
        await connection.createTable("dated", columns: ["id", "title", "updated"])
        let shapes: [(String, TimeInterval)] = [
            ("2026-11-05T10:00:00Z", 1_793_872_800),                 // ISO 8601 with a zone
            ("2026-11-05T10:00:00.250", 1_793_872_800.25),           // SQLite.swift's text date
            ("2026-11-05 10:00:00", 1_793_872_800),                  // CURRENT_TIMESTAMP
            ("2026-11-05", 1_793_836_800),                           // a bare date
            ("1793872800", 1_793_872_800),                           // seconds as text
            ("2026-11-05T11:00:00+01:00", 1_793_872_800),            // an offset with a colon
            ("2026-11-05T04:30:00.5-0530", 1_793_872_800.5),         // an offset without one, fractional seconds
            ("2024-02-29T00:00:00Z", 1_709_164_800),                 // a leap day
        ]
        await connection.insert(into: "dated", rows: shapes.enumerated().map { index, shape in
            ["id": .int(Int64(index + 1)), "title": .text("Row \(index + 1)"), "updated": .text(shape.0)]
        })
        let source = SearchTableSource<CatalogSchema>(
            table: .identifier("dated"), id: .column("id"), kind: .tip,
            fields: [SearchStringField(role: .title, expression: .column("title"), encoding: .literal(language: "en"))],
            updatedAt: .column("updated")
        )
        let service = await databaseService(connection, source, resolver: nil)
        for (index, shape) in shapes.enumerated() {
            let document = await service.document(for: SearchableID("dated#\(index + 1)"))
            XCTAssertEqual(document?.updatedAt, Date(timeIntervalSince1970: shape.1), shape.0)
        }
        XCTAssertNil(SearchBindingValue.text("yesterday").dateValue)
        // The formatter-free path is strict; what it refuses goes to the formatter, whose
        // leniency (a day that does not exist, an hour of 25) is what it always was.
        XCTAssertNil(SearchDateParser.canonicalDate("2026-02-30"))
        XCTAssertNil(SearchDateParser.canonicalDate("2026-11-05T25:00:00Z"))
        XCTAssertNil(SearchDateParser.canonicalDate("2026-11-05T10:00:00 UTC"))
        // The formatter-free path agrees with the formatter on every shape it accepts.
        var parser = SearchDateParser()
        for (text, _) in shapes where Double(text) == nil {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = text.contains(".") ? [.withInternetDateTime, .withFractionalSeconds] : (text.count == 10 ? [.withFullDate] : [.withInternetDateTime])
            let normalized = (text.hasSuffix("Z") || text.dropFirst(10).contains("+") || text.dropFirst(10).contains("-") || text.count == 10 ? text : text + "Z")
                .replacingOccurrences(of: " ", with: "T")
            // The formatter rejects some shapes the parser reads (an offset without a colon);
            // where it answers, both must agree.
            guard let expected = formatter.date(from: normalized) else { continue }
            XCTAssertEqual(SearchDateParser.canonicalDate(text), expected, text)
            XCTAssertEqual(parser.date(from: text), expected, text)
        }
    }

    // MARK: C2-m02-query-service-19 — a missing resolver is a programmer error, reported

    func test_C2_m02_query_service_19_aMissingResolverForAKeyedFieldIsReported() async {
        let recorder = DiagnosticsRecorder()
        let connection = FakeSearchDatabaseConnection()
        await connection.createTable("maps", columns: ["id", "title_key", "body"])
        await connection.insert(into: "maps", ["id": .int(1), "title_key": .text("map.harbor"), "body": .text("Layout of the harbor.")])
        let service = await databaseService(
            connection, keyedSource(table: "maps", catalog: "Maps"), resolver: nil,
            configuration: TestSupport.configuration(diagnostics: recorder.sink)
        )
        // The literal fields are indexed, the keyed field indexes nothing, and the host hears why.
        let document = await service.document(for: "maps#1")
        XCTAssertNil(document?.title)
        XCTAssertEqual(document?.text, "Layout of the harbor.")
        await assertHits(service, "map.harbor", [])
        let diagnostics = await recorder.finish()
        let missing = diagnostics.first { String(describing: $0).contains("missingLocalizedStringResolver") }
        XCTAssertNotNil(missing, "the context violates 'localizedStrings is required when any field is a localized key' (section 9.2): \(diagnostics)")
        XCTAssertEqual(missing?.isProgrammerError, true, "a debug assertion, like the other programmer errors")
    }

    // MARK: C1-s01-contracts-07 — id collisions inside a context are reported

    func test_C1_s01_contracts_07_idCollisionsInAContextAreReported() async {
        let recorder = DiagnosticsRecorder()
        let configuration = TestSupport.configuration(diagnostics: recorder.sink)
        let clash: [AnySearchable<CatalogKind>] = [
            AnySearchable(Tool(id: "dup", title: "Hammer", text: "A hammer for the harbor.")),
            AnySearchable(MapItem(id: "dup", title: "Harbor", text: "The harbor and its hammer.")),
        ]
        // At creation, under both strategies, and on a wholesale replacement.
        let scan = CatalogService(context: SearchContext(id: "scan", sources: [.memory(clash)], strategy: .scan, indexStorage: .inMemory), configuration: configuration)
        let indexed = CatalogService(context: SearchContext(id: "indexed", sources: [.memory(clash)], strategy: .indexed, indexStorage: .inMemory), configuration: configuration)
        let scanCount = await scan.count
        let indexedCount = await indexed.count
        XCTAssertEqual(scanCount, 1)
        XCTAssertEqual(indexedCount, 1)
        await scan.replace(items: clash)

        // A later batch above 512 documents that reuses an id under another kind.
        let big = await TestSupport.indexedService(tools(600), configuration: configuration)
        let maps = (0..<600).map { MapItem(id: "m\($0)", title: "Map \($0)", text: "coast \($0)") } + [MapItem(id: "t7", title: "Impostor", text: "Claims a tool's id.")]
        await big.index(maps)

        let diagnostics = await recorder.finish()
        let dup = diagnostics.filter { $0 == .duplicateID(id: "dup") }
        XCTAssertEqual(dup.count, 3, "scan creation, indexed creation and replace(items:) each report the collision: \(diagnostics)")
        XCTAssertTrue(diagnostics.contains(.duplicateID(id: "t7")), "a cross-kind collision in a batch above 512 documents is reported")
        XCTAssertTrue(dup.allSatisfy(\.isProgrammerError), "a debug assertion (section 4)")
    }

    // MARK: C2-m02-query-service-14 — a non-finite cross-encoder score is a failed rerank

    func test_C2_m02_query_service_14_aNonFiniteRerankScoreDegradesTheRerankInsteadOfPublishingNaN() async {
        let semantic = StubSemantic()
        await semantic.script("harbor", ["map-harbor", "image-harbor", "tip-doors"])
        let reranker = StubReranker(enabled: true) { _, passages in
            passages.indices.map { $0 == 1 ? Float.nan : Float(passages.count - $0) }
        }
        var configuration = TestSupport.configuration()
        configuration.reranking = .on
        let service = await TestSupport.indexedService(TestSupport.catalog, configuration: configuration, semantic: semantic, reranker: reranker)

        let snapshots = await TestSupport.all(service, CatalogQuery(text: "harbor"))
        let final = snapshots.last
        XCTAssertEqual(final?.isFinal, true)
        XCTAssertNotEqual(final?.phase, .reranked, "a reranker that answers NaN has failed; the fused order stands")
        XCTAssertEqual(final?.degraded.contains(.rerank), true)
        for hit in final?.hits ?? [] {
            XCTAssertTrue(hit.score.isFinite, "\(hit.id) was published with score \(hit.score)")
        }
        let semanticSnapshot = snapshots.first { $0.phase == .semantic && !$0.isFinal }
        XCTAssertEqual(final?.hits.map(\.id), semanticSnapshot?.hits.map(\.id), "the semantic order stands")

        await reranker.setScorer { _, passages in passages.indices.map { $0 == 0 ? Float.infinity : 1 } }
        let infinite = await TestSupport.final(service, "harbor")
        XCTAssertEqual(infinite?.degraded.contains(.rerank), true)
        XCTAssertTrue(infinite?.hits.allSatisfy { $0.score.isFinite } ?? false)
    }

    // MARK: C1-s02-retrieval-01 / C2-m03-semantic-13 — constrained semantic queries keep their matches

    func test_C1_s02_retrieval_01_constrainedSemanticQueriesKeepTheirMatchesWithinTheBound() async {
        // In the embedding space 230 maps outrank 30 tools; the words match nothing lexically.
        let maps: [AnySearchable<CatalogKind>] = (0..<230).map { AnySearchable(MapItem(id: "m\($0)", title: "Map \($0)", text: "coast line \($0)")) }
        let tools: [AnySearchable<CatalogKind>] = (0..<30).map { AnySearchable(Tool(id: "t\($0)", title: "Tool \($0)", text: "wrench \($0)")) }
        let semantic = StubSemantic()
        await semantic.script("ocean sunset", (maps + tools).map(\.searchID.rawValue))
        let service = await TestSupport.indexedService(maps + tools, semantic: semantic)

        var filtered = CatalogQuery(text: "ocean sunset", kinds: [.tool])
        filtered.limit = 50
        let hits = await TestSupport.final(service, filtered)
        XCTAssertEqual(hits?.phase, .semantic)
        XCTAssertEqual(Set(TestSupport.ids(hits)), Set(tools.map(\.searchID.rawValue)), "every semantic match that satisfies the hard constraint is kept (section 8)")
        XCTAssertTrue(hits?.hits.allSatisfy { $0.kind == .tool } ?? false, "no hit violates the constraint")

        // An unconstrained query asks the channel for the specification's 50 neighbours, once.
        let before = await semantic.requestedLimits.count
        var plain = CatalogQuery(text: "ocean sunset")
        plain.limit = 50
        let unconstrained = await TestSupport.final(service, plain)
        XCTAssertEqual(unconstrained?.hits.count, 50)
        let limits = await semantic.requestedLimits
        XCTAssertEqual(Array(limits[before...]), [50], "section 10: 50 HNSW neighbours, no over-fetch without constraints")
    }

    // MARK: C1-s02-retrieval-04 — short unspaced-script queries skip the semantic phase

    func test_C1_s02_retrieval_04_shortUnspacedQueriesSkipTheSemanticPhase() async {
        let semantic = StubSemantic()
        for text in ["港", "神殿", "沈んだ神殿"] { await semantic.script(text, ["map-harbor"]) }
        let service = await TestSupport.indexedService(TestSupport.catalog, semantic: semantic)
        for text in ["港", "神殿"] {
            let snapshots = await TestSupport.all(service, CatalogQuery(text: text))
            XCTAssertEqual(snapshots.count, 1, text)
            XCTAssertEqual(snapshots.first?.phase, .lexical, text)
            XCTAssertEqual(snapshots.first?.isFinal, true, text)
            XCTAssertEqual(snapshots.first?.degraded.contains(.semantic), true, "\(text): shorter than 3 characters, the semantic phase is skipped with degraded set (section 9, rule 2)")
        }
        let encodes = await semantic.encodeCalls
        XCTAssertEqual(encodes, 0, "a query shorter than 3 characters is never encoded (section 10)")
        let long = await TestSupport.all(service, CatalogQuery(text: "沈んだ神殿"))
        XCTAssertEqual(long.last?.phase, .semantic, "three characters or more: the semantic phase runs")
        XCTAssertEqual(long.last?.degraded.contains(.semantic), false)
    }

    // MARK: C1-s02-retrieval-05 — the rerank passage of unspaced text is bounded

    func test_C1_s02_retrieval_05_rerankPassageOfUnspacedTextIsTheFirstSixtyFourTokens() {
        let sentence = "神殿の地図と宝箱の出現場所。"
        let japanese = String(repeating: sentence, count: 180)
        let document = SearchDocument(id: "ja", kind: "tip", text: japanese, languages: SearchFieldLanguages(uniform: "ja"))
        let passage = SearchPipeline.passage(for: document)
        XCTAssertLessThan(passage.count, japanese.count, "the passage is the first 64 tokens, not the whole text (section 7.4)")
        XCTAssertLessThanOrEqual(passage.count, 64 * 4, "a token of Japanese is a few characters")
        XCTAssertGreaterThan(passage.count, 32)
        XCTAssertTrue(japanese.hasPrefix(passage))

        let thai = String(repeating: "ตลาดน้ำริมคลองยามเช้า", count: 120)
        let thaiPassage = SearchPipeline.passage(for: SearchDocument(id: "th", kind: "tip", text: thai, languages: SearchFieldLanguages(uniform: "th")))
        XCTAssertLessThan(thaiPassage.count, thai.count)

        // Latin text: still the first 64 words, and a short text is left whole.
        let words = (0..<200).map { "w\($0)" }
        let latin = SearchDocument(id: "la", kind: "tip", text: words.joined(separator: " "))
        XCTAssertEqual(SearchPipeline.passage(for: latin), words.prefix(64).joined(separator: " "))
        XCTAssertEqual(SearchPipeline.passage(for: SearchDocument(id: "s", kind: "tip", text: "a short text")), "a short text")
    }

    // MARK: C1-s01-contracts-06 — a locale change and the search in flight

    func test_C1_s01_contracts_06_localeChangeCancelsTheSearchInFlightWhileNewSearchesUseTheOldIndex() async {
        // Section 5.7 ("in-flight and new searches keep using the old index until the swap") and
        // the liveness table of section 11 ("search tasks are cancelled on dismissal, reset and
        // locale change") disagree about the search in flight; the liveness table decides. The
        // stream in flight ends without a final snapshot, every search started during the rebuild
        // is answered from the old index, and the rebuild is a new generation.
        var items = TestSupport.catalog
        items.append(AnySearchable(Tool(id: "probe", title: "Zyxquartz beacon", text: "The same in every language.")))
        let service = await TestSupport.indexedService(items, configuration: TestSupport.configuration(lexicalDebounce: 0.2))
        let inFlight = await service.results(for: CatalogQuery(text: "harbor"))
        async let rebuild: Void = service.setLocale(Locale(identifier: "de"))
        var received = 0
        for await _ in inFlight { received += 1 }
        XCTAssertEqual(received, 0, "the search in flight is cancelled and ends without a final snapshot")
        let during = await TestSupport.final(service, "zyxquartz")
        XCTAssertEqual(TestSupport.ids(during), ["probe"], "a search started while the rebuild runs is answered")
        await rebuild
        let after = await TestSupport.final(service, "zyxquartz")
        XCTAssertEqual(TestSupport.ids(after), ["probe"])
        let languages = await service.resolvedLanguages
        XCTAssertEqual(languages.active, "de")
    }

    // MARK: C1-s01-contracts-10 — unknown filter records of an adopted index are logged

    func test_C1_s01_contracts_10_unknownFilterRecordsOfAnAdoptedIndexAreLogged() async throws {
        let directory = TestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = DiagnosticsRecorder()
        let configuration = TestSupport.configuration(diagnostics: recorder.sink)
        let languages = ResolvedLanguages(locale: configuration.locale, configuration: configuration)
        let unknown = FilterRecord(key: "platform", value: "vr")
        func withUnknownRecord(_ documents: [SearchDocument], on id: SearchableID) -> [SearchDocument] {
            documents.map { document in
                guard document.id == id else { return document }
                return SearchDocument(
                    id: document.id, kind: document.kind, language: document.language, title: document.title, text: document.text,
                    keywords: document.keywords, filters: document.filters + [unknown], languages: document.languages
                )
            }
        }

        // A memory context whose file was written by a build that knew another platform.
        let items = tools(600)
        let documents = withUnknownRecord(CatalogService.project(items, languages: languages, reporter: DiagnosticReporter(configuration)).documents, on: "t5")
        let index = LexicalIndex()
        await index.upsert(documents)
        await index.setMetadata(CatalogService.indexMetadata(languages: languages, semantic: nil, fingerprint: CatalogService.fingerprint(of: items)))
        try await index.save(to: CatalogService.indexFileURL(in: directory, contextID: "catalog"))
        let memory = CatalogService(context: SearchContext(id: "catalog", sources: [.memory(items)], indexStorage: .files(directory)), configuration: configuration)
        let stored = await memory.document(for: "t5")
        XCTAssertEqual(stored?.filters.contains(unknown), true, "the file was adopted")

        // A database context whose persisted index holds the same record.
        let connection = await connection(rows: 600)
        let rows = withUnknownRecord(
            (1...600).map { SearchDocument(id: SearchableID("tools#\($0)"), kind: "tool", language: "en", title: "Tool \($0)", text: "Body of tool number word\($0)x.", filters: [FilterRecord(key: "platform", value: "ios")]) },
            on: "tools#9"
        )
        let persisted = LexicalIndex()
        await persisted.upsert(rows)
        // Written by this context for these sources (D6: a database index carries the identity
        // of the context and source declarations that wrote it, and only that context adopts it).
        let identity = CatalogService.sourcesIdentity(contextID: "tools-screen", sources: [.init(connection: connection, tables: [toolsSource()])])
        await persisted.setMetadata(CatalogService.indexMetadata(languages: languages, semantic: nil, fingerprint: identity))
        try await persisted.save(to: CatalogService.indexFileURL(in: directory, contextID: "tools-screen"))
        let database = CatalogService(
            context: SearchContext(id: "tools-screen", sources: [.database(connection, [toolsSource()])], indexStorage: .files(directory)),
            configuration: configuration
        )
        await database.waitUntilReady()

        let diagnostics = await recorder.finish()
        let logged = diagnostics.filter { if case .unknownFilter(_, let record) = $0 { return record == unknown } else { return false } }
        XCTAssertEqual(logged.count, 2, "section 4.1: an unknown filter record in a loaded index is logged, once per adoption: \(diagnostics)")
    }

    // MARK: Measurements (release build, ZTRON_MEASURE=1)

    func test_measure_fingerprintCostOn100kSyntheticItems() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ZTRON_MEASURE"] != nil, "a measurement for the report; run in a release build with ZTRON_MEASURE=1")
        let items = SyntheticCorpus.combined(seed: 7, count: 100_000)
        let languages = ResolvedLanguages(locale: Locale(identifier: "en"), configuration: TestSupport.configuration())
        func seconds(_ work: () -> Void) -> Double {
            let start = DispatchTime.now().uptimeNanoseconds
            work()
            return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
        }
        var fingerprint = Double.infinity
        for _ in 0..<5 { fingerprint = min(fingerprint, seconds { _ = CatalogService.fingerprint(of: items) }) }
        // What a stale file costs instead: the projection, tokenization and segment build of
        // `prepare` without a file to adopt.
        var documents: [SearchDocument] = []
        let projection = seconds { documents = CatalogService.project(items, languages: languages, reporter: DiagnosticReporter(TestSupport.configuration())).documents }
        let build = seconds { _ = SegmentBuilder.build([DocumentTokenizer.tokenize(documents)]) }
        print(String(
            format: "MEASURE fingerprint of %d items: %.1f ms (best of 5, %d cores); rebuild instead: projection %.1f ms + tokenize and build %.1f ms = %.1f ms",
            items.count, fingerprint * 1000, ProcessInfo.processInfo.activeProcessorCount, projection * 1000, build * 1000, (projection + build) * 1000
        ))
    }

    func test_measure_coldStartOfA100kMemoryContextWithAMatchingFile() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ZTRON_MEASURE"] != nil, "a measurement for the report; run in a release build with ZTRON_MEASURE=1")
        let items = SyntheticCorpus.combined(seed: 7, count: 100_000)
        let directory = TestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let context = SearchContext<CatalogSchema>(id: "cold-start", sources: [.memory(items)], indexStorage: .files(directory))
        do {
            // The first launch builds and persists the index.
            let first = CatalogService(context: context, configuration: TestSupport.configuration())
            await first.waitUntilReady()
            await first.persist()
        }
        // The next launches find a file that matches: how long until `init(context:)` returns,
        // and how long until `waitUntilReady()` returns (the same instant when nothing is
        // verified in the background).
        var bestInit = Double.infinity
        var bestReady = Double.infinity
        for _ in 0..<3 {
            let start = DispatchTime.now().uptimeNanoseconds
            let service = CatalogService(context: context, configuration: TestSupport.configuration())
            let returned = DispatchTime.now().uptimeNanoseconds
            await service.waitUntilReady()
            let ready = DispatchTime.now().uptimeNanoseconds
            let count = await service.count
            XCTAssertEqual(count, items.count, "the file was adopted")
            bestInit = min(bestInit, Double(returned - start) / 1e9)
            bestReady = min(bestReady, Double(ready - start) / 1e9)
        }
        print(String(format: "MEASURE cold start of %d items with a matching file: init(context:) returns after %.1f ms; waitUntilReady() after %.1f ms (best of 3)", items.count, bestInit * 1000, bestReady * 1000))
    }

    func test_measure_rowProjectionOf10kRowsWith5Languages() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ZTRON_MEASURE"] != nil, "a measurement for the report; run in a release build with ZTRON_MEASURE=1")
        let languages = ["en", "it", "ja", "de", "fr"]
        var strings: [String: [String: String]] = [:]
        for language in languages {
            var table: [String: String] = [:]
            for id in 1...10_000 {
                table["t.\(id)"] = "Title \(id) in \(language)"
                table["b.\(id)"] = "Body of row \(id) in \(language), a few more words to tokenize."
                table["k.\(id)"] = "alpha\(id % 50), beta\(id % 70), \(language)"
            }
            strings[language] = table
        }
        let connection = FakeSearchDatabaseConnection()
        await connection.createTable("rows", columns: ["id", "title_key", "body_key", "tags_key", "updated"])
        await connection.insert(into: "rows", rows: (1...10_000).map {
            ["id": .int(Int64($0)), "title_key": .text("t.\($0)"), "body_key": .text("b.\($0)"), "tags_key": .text("k.\($0)"),
             "updated": .text("2026-11-05T10:00:00.250")]
        })
        let source = SearchTableSource<CatalogSchema>(
            table: .identifier("rows"), id: .column("id"), kind: .tool,
            fields: [
                SearchStringField(role: .title, expression: .column("title_key"), encoding: .localizedKey(table: "T", bundle: .main)),
                SearchStringField(role: .text, expression: .column("body_key"), encoding: .localizedKey(table: "T", bundle: .main)),
                SearchStringField(role: .keywords, expression: .column("tags_key"), encoding: .localizedKey(table: "T", bundle: .main), separator: ","),
            ],
            updatedAt: .column("updated")
        )
        // `.all` resolves every catalog language, which is what the projector did for every
        // configuration before the fix; `.none` resolves the base language only.
        for (label, secondary) in [("all 5 languages (the former cost)", SecondaryLanguages.all), ("needed languages only", .none)] {
            var best = Double.infinity
            for _ in 0..<3 {
                let resolver = CountingResolver(languageOrder: languages, strings: strings)
                let start = DispatchTime.now().uptimeNanoseconds
                let service = CatalogService(
                    context: SearchContext(id: "rows", sources: [.database(connection, [source])], localizedStrings: resolver, indexStorage: .inMemory),
                    configuration: TestSupport.configuration(secondary: secondary)
                )
                await service.waitUntilReady()
                best = min(best, Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9)
                let count = await service.count
                XCTAssertEqual(count, 10_000)
                print(String(format: "MEASURE 10k rows, 3 keyed fields, %@: %.0f ms (resolver calls %d)", label, best * 1000, resolver.requestedLanguages.count))
            }
        }
    }

    func test_measure_textDateParsingOf10kValues() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ZTRON_MEASURE"] != nil, "a measurement for the report; run in a release build with ZTRON_MEASURE=1")
        let values = (0..<10_000).map { SearchBindingValue.text($0 % 2 == 0 ? "2026-11-05T10:00:00.250" : "2026-11-05 10:00:00") }
        func seconds(_ work: () -> Void) -> Double {
            let start = DispatchTime.now().uptimeNanoseconds
            work()
            return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
        }
        // The former code: a formatter built per option set tried, per value.
        let former = seconds {
            for value in values {
                guard case .text(let text) = value else { continue }
                let candidate = text.replacingOccurrences(of: " ", with: "T") + (text.hasSuffix("Z") ? "" : "Z")
                for options: ISO8601DateFormatter.Options in [[.withInternetDateTime, .withFractionalSeconds], [.withInternetDateTime]] {
                    let formatter = ISO8601DateFormatter()
                    formatter.formatOptions = options
                    if formatter.date(from: candidate) != nil { break }
                }
            }
        }
        let cachedFormatter = ISO8601DateFormatter()
        cachedFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let cached = seconds { for value in values { if case .text(let text) = value { _ = cachedFormatter.date(from: text.replacingOccurrences(of: " ", with: "T") + "Z") } } }
        var parser = SearchDateParser()
        let parsed = seconds { for value in values { _ = value.dateValue(using: &parser) } }
        // Per value: seconds / 10,000 values, in microseconds.
        let perValue = 1e6 / Double(values.count)
        print(String(
            format: "MEASURE 10k text dates: formatter per value %.0f ms (%.1f us/value); one cached formatter %.0f ms (%.1f us/value); the parser %.1f ms (%.2f us/value)",
            former * 1000, former * perValue, cached * 1000, cached * perValue, parsed * 1000, parsed * perValue
        ))
    }
}

// MARK: - Test doubles

/// A strings catalog that records the languages it is asked to resolve. The resolver boundary is
/// synchronous, so the record is guarded by a lock, as `RelevanceBlindSignals` does.
///
/// Invariant behind `@unchecked Sendable`: `requested` is read and written only under `lock`;
/// every other member is immutable.
final class CountingResolver: LocalizedStringResolving, @unchecked Sendable {
    private let lock = NSLock()
    private let languageOrder: [String]
    private let strings: [String: [String: String]]
    private var requested: [String] = []

    init(languageOrder: [String], strings: [String: [String: String]]) {
        self.languageOrder = languageOrder
        self.strings = strings
    }

    /// Every language a key was resolved in, in call order.
    var requestedLanguages: [String] {
        lock.lock()
        defer { lock.unlock() }
        return requested
    }

    func string(forKey key: String, table: String?, bundle: SearchBundleID, language: String) -> String? {
        lock.lock()
        requested.append(language)
        lock.unlock()
        return strings[language]?[key]
    }

    func languages(bundle: SearchBundleID, table: String?) -> [String] {
        languageOrder
    }
}

/// Forwards to a fake connection but can hold every read until the test lets it through, so a
/// mutation can be placed deterministically inside a rebuild's database read: no sleeping.
actor GatedConnection: SearchDatabaseConnection {
    let base: FakeSearchDatabaseConnection
    private var isOpen = true
    private var gateWaiters: [CheckedContinuation<Void, Never>] = []
    private var readWaiters: [(after: Int, continuation: CheckedContinuation<Void, Never>)] = []
    /// Reads that have started, held or not.
    private(set) var reads = 0

    init(base: FakeSearchDatabaseConnection) {
        self.base = base
    }

    /// Holds every later read until ``openGate()``.
    func closeGate() { isOpen = false }

    func openGate() {
        isOpen = true
        let waiters = gateWaiters
        gateWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    /// Returns once more than `count` reads have started.
    func waitForRead(after count: Int) async {
        if reads > count { return }
        await withCheckedContinuation { readWaiters.append((count, $0)) }
    }

    func read<T: Sendable>(_ body: @Sendable (any SearchDatabaseReader) throws -> T) async throws -> T {
        reads += 1
        let ready = readWaiters.filter { reads > $0.after }
        readWaiters.removeAll { reads > $0.after }
        for waiter in ready { waiter.continuation.resume() }
        if !isOpen {
            await withCheckedContinuation { gateWaiters.append($0) }
        }
        return try await base.read(body)
    }

    func write<T: Sendable>(_ body: @Sendable (any SearchDatabaseWriter) throws -> T) async throws -> T {
        try await base.write(body)
    }

    nonisolated func changes(in tables: Set<String>) -> AsyncStream<SearchDatabaseChange> {
        base.changes(in: tables)
    }

    func close() async {
        await base.close()
    }
}

/// A signal provider that always throws and counts how often it is asked (D104 in
/// `Findings_TwoLensTests`). It lives here, next to `CountingResolver`, because this file is the
/// service owner's allowed home for lock-guarded recorders of synchronous boundaries (see the
/// lint `testNoUncheckedSendableInTestCodeBeyondTheOneDocumentedHelper`).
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
