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
        var changed = context
        changed.memoryItems = edited
        let second = CatalogService(context: changed, configuration: TestSupport.configuration(locale: "it"))

        await assertHits(second, "omega", ["t0"], "a keyword edit must not be served from the stale file")
        await assertHits(second, "special", ["t0"], "a same-length text edit must not be served from the stale file")
        await assertHits(second, "martello", ["t0"], "a localization added by an update must be indexed")
        await assertHits(second, "alpha", [], "the removed keyword must not match")
        var mac = CatalogQuery(text: "tool", filters: [.platform(.mac)])
        mac.limit = 50
        await assertHits(second, mac, ["t0"], "a filter edit must not be served from the stale file")
        var ios = CatalogQuery(text: "tool", filters: [.platform(.ios)])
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
        XCTAssertEqual(impostazioni?.localizedAlt, ["Settings"], "the shadowed base surface stays reachable")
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
}

// MARK: - Test doubles

/// A strings catalog that records the languages it is asked to resolve. The resolver boundary is
/// synchronous, so the record is guarded by a lock, as `RelevanceBlindSignals` does.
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
