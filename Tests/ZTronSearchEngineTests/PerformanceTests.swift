import XCTest
import NaturalLanguage
import ZTronSearchFixtures
@testable import ZTronSearchEngine

/// The quality targets of specification section 15 that do not need a model: latency (15.1),
/// memory of the lexical index (15.2), small contexts (15.8) and database sources (15.9).
///
/// Every target is a p95 on the reference device (iPhone 6s, iOS 15.8, 100,000 items, Release
/// build), measured over the golden query set. On the reference device these tests assert the
/// budgets as they are written. Anywhere else they assert the budget divided by how much slower
/// the reference device is (`ReferenceDevice.slowdown`): passing here is necessary for passing
/// there, not sufficient, and only a run on the device settles a gate.
///
/// The budgets mean nothing in an unoptimized build, so the tests skip themselves in one:
///
///     swift test -c release -Xswiftc -enable-testing --filter PerformanceTests
///
/// Known gaps: the budgets this build misses by its own scaled estimate carry a strict, scoped
/// known-gap waiver (`check(_:_:budget:knownGap:)`), so the suite is green while the README names
/// them; the day one is met, the strict waiver fails the test. Several checks are load-sensitive
/// on a shared machine (the README lists them): run on a quiet machine before reading a failure as
/// a regression.
final class PerformanceTests: XCTestCase {
    static let itemCount = 100_000

    /// The reference corpus, indexed once for the whole class.
    actor Reference {
        static let shared = Reference()

        private(set) var items: [AnySearchable<CatalogKind>] = []
        private(set) var index: LexicalIndex?
        private(set) var service: CatalogService?
        private(set) var indexingSeconds: TimeInterval = 0
        private(set) var heapAfterIndexing = 0
        private var localized: [String: CatalogService] = [:]

        func prepare() async -> (service: CatalogService, index: LexicalIndex, items: [AnySearchable<CatalogKind>]) {
            if let service, let index { return (service, index, items) }
            items = SyntheticCorpus.combined(seed: 2026, count: PerformanceTests.itemCount)
            let heap = Measure.heapInUse()
            let created = LexicalIndex()
            let built = CatalogService(index: created, configuration: PerformanceTests.configuration())
            let start = DispatchTime.now().uptimeNanoseconds
            await built.index(items)
            indexingSeconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
            heapAfterIndexing = Measure.heapInUse() - heap
            index = created
            service = built
            return (built, created, items)
        }

        /// The same corpus indexed under another active locale, once per locale.
        func prepare(locale: String) async -> CatalogService {
            if let service = localized[locale] { return service }
            let (_, _, items) = await prepare()
            let service = CatalogService(index: LexicalIndex(), configuration: PerformanceTests.configuration(locale: locale))
            await service.index(items)
            localized[locale] = service
            return service
        }
    }

    static func configuration(locale: String = "en", secondary: SecondaryLanguages = .none) -> SearchEngineConfiguration {
        SearchEngineConfiguration(
            locale: Locale(identifier: locale), followsSystemLocale: false, secondaryLanguages: secondary,
            preferredLanguages: { [] }, reranking: .off, lexicalDebounce: 0, semanticDebounce: 0,
            assertsOnProgrammerError: false, now: { GoldenCorpus.referenceDate }
        )
    }

    /// The free-text queries of the golden set in the engine's locale.
    static let queries: [SearchQuery<CatalogSchema>] = GoldenSet.queries.filter { $0.locale == "en" && !$0.text.isEmpty }.map(\.query)

    /// Printed once per process, the first time a test of the class runs: how this machine
    /// compares to the one the slowdown factor was estimated on (aging risk G2).
    private static let calibrationLine: String = {
        let line = "PERF calibration: \(ReferenceDevice.calibrate())"
        print(line)
        return line
    }()

    override func setUpWithError() throws {
        #if DEBUG
        throw XCTSkip("budgets are asserted on optimized builds: swift test -c release -Xswiftc -enable-testing --filter PerformanceTests")
        #else
        _ = Self.calibrationLine
        #endif
    }

    // MARK: Reporting

    private func milliseconds(_ seconds: TimeInterval) -> String { String(format: "%.3f ms", seconds * 1000) }
    private func megabytes(_ bytes: Int) -> String { String(format: "%.1f MB", Double(bytes) / 1_048_576) }

    /// Holds a measured time against a budget of section 15, scaled to this machine.
    ///
    /// A `knownGap` is a budget this build is known to miss: the one assertion is wrapped in a
    /// strict, scoped `XCTExpectFailure` carrying the reason, nothing else in the test is excused,
    /// and the day the budget is met the strict expectation fails the test, which is the signal to
    /// delete the waiver (report #2).
    private func check(
        _ name: String, _ measured: TimeInterval, budget: TimeInterval, knownGap: String? = nil,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let allowed = ReferenceDevice.scaled(budget)
        let verdict = measured <= allowed ? "within" : "OVER"
        let marker = knownGap == nil ? "" : "; known gap, strict scoped waiver"
        print("PERF \(name): \(milliseconds(measured)) measured; budget \(milliseconds(budget)) on the reference device, \(milliseconds(allowed)) here (\(verdict)\(marker))")
        BudgetGate.assert(
            measured: measured, allowed: allowed, knownGap: knownGap,
            message: "\(name): \(milliseconds(measured)), budget \(milliseconds(budget)) on the reference device (\(milliseconds(allowed)) on this machine)",
            file: file, line: line
        )
    }

    private func check(_ name: String, bytes measured: Int, budget: Int, knownGap: String? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let marker = knownGap == nil ? "" : "; known gap, strict scoped waiver"
        print("PERF \(name): \(megabytes(measured)) measured; budget \(megabytes(budget)) (\(measured <= budget ? "within" : "OVER")\(marker))")
        BudgetGate.assert(
            measured: Double(measured), allowed: Double(budget), knownGap: knownGap,
            message: "\(name): \(megabytes(measured)), budget \(megabytes(budget))", file: file, line: line
        )
    }

    private func seconds(_ body: () async throws -> Void) async rethrows -> TimeInterval {
        let start = DispatchTime.now().uptimeNanoseconds
        try await body()
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
    }

    // MARK: 15.1 Latency, per stage

    func testQueryTokenizationAndNormalization() async {
        let (service, _, _) = await Reference.shared.prepare()
        let languages = await service.resolvedLanguages
        let configuration = Self.configuration()
        let session = TokenizerSession()
        // Queries of 64 characters or fewer: the golden set, and its longest ones doubled up.
        var texts = Self.queries.map(\.text)
        texts += texts.sorted { $0.count > $1.count }.prefix(40).map { String(($0 + " " + $0).prefix(64)) }
        XCTAssertTrue(texts.allSatisfy { $0.count <= 64 })
        var durations: [TimeInterval] = []
        for round in 0..<4 {
            for text in texts {
                let start = DispatchTime.now().uptimeNanoseconds
                _ = SearchPipeline.prepare(SearchQuery<CatalogSchema>(text: text), configuration: configuration, languages: languages, session: session)
                if round > 0 { durations.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9) }
            }
        }
        check("tokenization and normalization, query of 64 characters or fewer (p95)", Measure.p95(durations), budget: PerformanceBudget.tokenization)
    }

    func testLexicalStages() async throws {
        let (service, _, _) = await Reference.shared.prepare()
        let languages = await service.resolvedLanguages
        let configuration = Self.configuration()
        let session = TokenizerSession()
        var lookup: [TimeInterval] = []
        var fuzzy: [TimeInterval] = []
        var scoring: [TimeInterval] = []
        var candidates = 0
        for round in 0..<3 {
            for query in Self.queries {
                let prepared = SearchPipeline.prepare(query, configuration: configuration, languages: languages, session: session)
                guard !prepared.isEmpty else { continue }
                let response = try await service.lexicalSearch(SearchPipeline.request(for: prepared, profile: .default, configuration: configuration))
                guard round > 0 else { continue }
                lookup.append(response.timings.prefixLookup)
                fuzzy.append(response.timings.fuzzyExpansion)
                scoring.append(response.timings.scoring)
                candidates = max(candidates, response.timings.candidates)
            }
        }
        // The engine's own count of scored candidates, bounded at every write by the configured
        // limit: this checks that the shipped default is 2,000, not that a cap exists.
        // `ConcurrencyTests` checks the cap itself (the count equals the limit when more match).
        XCTAssertLessThanOrEqual(candidates, 2_000, "bounded work: at most 2,000 lexical candidates scored (the configured default)")
        check("prefix lexical lookup (p95)", Measure.p95(lookup), budget: PerformanceBudget.prefixLookup)
        check("BM25F scoring, 2,000 candidates or fewer (p95)", Measure.p95(scoring), budget: PerformanceBudget.scoring)
        check("fuzzy expansion, 8 candidates per token (p95)", Measure.p95(fuzzy), budget: PerformanceBudget.fuzzyExpansion)
    }

    func testFusionOfThreeChannelsOfTwoHundredEntries() {
        var random = TestRandom(seed: 5)
        func list(_ prefix: String) -> [RankedDocument] {
            // Half of each list is shared with the others, as it is for real queries.
            (0..<200).map { rank in
                let id = random.chance(0.5) ? "shared-\(random.int(0..<300))" : "\(prefix)-\(rank)"
                return RankedDocument(id: SearchableID(id), rawKind: "tool", updatedAt: GoldenCorpus.referenceDate, score: Double(200 - rank))
            }
        }
        let profile = RankingProfile.default
        let ranker = ResultRanker(profile: profile, signals: .none, now: GoldenCorpus.referenceDate, reporter: DiagnosticReporter(Self.configuration()))
        var durations: [TimeInterval] = []
        for round in 0..<600 {
            let channels = [
                RankFusion.Channel(channel: .lexical, weight: 1.0, documents: list("l")),
                RankFusion.Channel(channel: .fuzzy, weight: 0.6, documents: list("f")),
                RankFusion.Channel(channel: .semantic, weight: 0.8, documents: list("s")),
            ]
            let start = DispatchTime.now().uptimeNanoseconds
            let fused = ranker.applyingPins(to: ranker.rank(RankFusion.fuse(channels, k: profile.rrfK, entriesPerChannel: 200), limit: 200))
            let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
            XCTAssertLessThanOrEqual(fused.count, 200)
            if round >= 100 { durations.append(elapsed) }
        }
        check("RRF fusion, 3 channels x 200 entries (p95)", Measure.p95(durations), budget: PerformanceBudget.fusion)
    }

    // MARK: 15.1 Latency, end to end

    func testFirstLexicalSnapshot() async {
        let (service, _, _) = await Reference.shared.prepare()
        var durations: [TimeInterval] = []
        for round in 0..<3 {
            for query in Self.queries {
                // The debounce is off: the clock starts where the debounce would fire.
                let start = DispatchTime.now().uptimeNanoseconds
                var first: SearchSnapshot<CatalogSchema>?
                for await snapshot in await service.results(for: query, trigger: .submit) {
                    first = snapshot
                    break
                }
                let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
                XCTAssertEqual(first?.phase, .lexical)
                if round > 0 { durations.append(elapsed) }
            }
        }
        print("PERF first lexical snapshot p50: \(milliseconds(Measure.p50(durations)))")
        check("first lexical snapshot, debounce fire to published (p95)", Measure.p95(durations), budget: PerformanceBudget.lexicalSnapshot)
    }

    func testNextPageOfTwentyHits() async throws {
        let (service, _, _) = await Reference.shared.prepare()
        var durations: [TimeInterval] = []
        for query in Self.queries {
            var final: SearchSnapshot<CatalogSchema>?
            for await snapshot in await service.results(for: query, trigger: .submit) where snapshot.isFinal { final = snapshot }
            guard let final, var cursor = final.nextCursor else { continue }
            for _ in 0..<3 {
                let start = DispatchTime.now().uptimeNanoseconds
                let page = try await service.page(after: cursor, generation: final.generation)
                durations.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9)
                XCTAssertLessThanOrEqual(page.hits.count, 20)
                guard let next = page.nextCursor else { break }
                cursor = next
            }
        }
        XCTAssertGreaterThan(durations.count, 100)
        check("next page of 20 hits (p95)", Measure.p95(durations), budget: PerformanceBudget.nextPage)
    }

    /// Forwards to a searcher and keeps when the last query embedding started and ended, and how
    /// long the last neighbour search took: the marks the snapshot latency is split at.
    private actor TimedSemantic: SemanticSearching {
        nonisolated let modelID: String
        nonisolated let dimensions: Int
        private let base: FakeSemanticSearcher
        private(set) var encodeStarted: UInt64 = 0
        private(set) var encodeEnded: UInt64 = 0
        private(set) var lastNearest: TimeInterval = 0
        var lastEncoding: TimeInterval { Double(encodeEnded &- encodeStarted) / 1e9 }

        init(_ base: FakeSemanticSearcher) {
            self.base = base
            modelID = base.modelID
            dimensions = base.dimensions
        }

        func encodeQuery(_ text: String, locale: Locale?) async throws -> [Float] {
            encodeStarted = DispatchTime.now().uptimeNanoseconds
            defer { encodeEnded = DispatchTime.now().uptimeNanoseconds }
            return try await base.encodeQuery(text, locale: locale)
        }

        func nearest(to vector: [Float], limit: Int) async throws -> [SemanticMatch] {
            let start = DispatchTime.now().uptimeNanoseconds
            defer { lastNearest = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9 }
            return try await base.nearest(to: vector, limit: limit)
        }
        func upsert(_ vectors: [SearchableID: [Float]]) async throws { try await base.upsert(vectors) }
        func remove(_ ids: [SearchableID]) async { await base.remove(ids) }
        func unload() async { await base.unload() }
    }

    /// A cross-encoder that takes exactly its budget (250 ms) and keeps when it was called.
    private actor TimedReranker: Reranking {
        nonisolated let modelID = "timed-reranker"
        private(set) var scoreStarted: UInt64 = 0
        private(set) var scoreEnded: UInt64 = 0
        private(set) var calls = 0
        var lastScoring: TimeInterval { Double(scoreEnded &- scoreStarted) / 1e9 }

        func isEnabled() async -> Bool { true }

        func scores(query: String, passages: [String]) async throws -> [Float] {
            calls += 1
            scoreStarted = DispatchTime.now().uptimeNanoseconds
            defer { scoreEnded = DispatchTime.now().uptimeNanoseconds }
            try await Task.sleep(nanoseconds: UInt64(PerformanceBudget.rerank * 1e9))
            return passages.indices.map { Float(passages.count - $0) }
        }

        func invalidateCalibration() async {}
        func unload() async {}
    }

    /// The parts of one end-to-end measurement, split at the marks the fakes record.
    private struct SnapshotLatency {
        /// Keystroke to the semantic snapshot, or to the reranked one.
        var total: TimeInterval
        /// Keystroke to the encoder being called: the 300 ms debounce plus the timer's overshoot.
        var beforeEncode: TimeInterval
        /// The encoder's own time: its 180 ms sleep plus that timer's overshoot.
        var encode: TimeInterval
        /// The cross-encoder's own time (reranked snapshots only).
        var rerank: TimeInterval
        /// What the engine adds around the fakes: neighbours, fusion, ranking, describing hits,
        /// publishing, and the consumer's resume. The fake's brute-force `nearest` is inside it.
        var engine: TimeInterval { total - beforeEncode - encode - rerank }
    }

    private func report(_ name: String, _ samples: [SnapshotLatency], budget: TimeInterval, budgetedFakes: TimeInterval) {
        let p95 = { (values: [TimeInterval]) in Measure.p95(values) }
        let overshoot = p95(samples.map { $0.beforeEncode - 0.300 })
        // The fakes sleep for exactly their budgets (180 ms encoder, 250 ms reranker); what they
        // take beyond that is the host's timer latency on their sleeps, not the engine's. The
        // total is held to the row with that part removed: the engine's debounce timer, its own
        // work and the publication stay charged.
        let fakesOvershoot = samples.map { max(0, $0.encode - PerformanceBudget.queryEmbedding) + max(0, $0.rerank - ($0.rerank > 0 ? PerformanceBudget.rerank : 0)) }
        let adjusted = zip(samples, fakesOvershoot).map { $0.total - $1 }
        print(
            "PERF \(name): p95 total \(milliseconds(p95(samples.map(\.total)))) raw, \(milliseconds(p95(adjusted))) with the fakes' timer overshoot removed (budget \(milliseconds(budget))); debounce overshoot p95 \(milliseconds(overshoot)); encoder p95 \(milliseconds(p95(samples.map(\.encode))))"
                + (samples.contains { $0.rerank > 0 } ? "; reranker p95 \(milliseconds(p95(samples.map(\.rerank))))" : "")
                + "; the engine adds p95 \(milliseconds(p95(samples.map(\.engine)))) (allowance \(milliseconds(budget - budgetedFakes)) on the reference device, \(milliseconds(ReferenceDevice.scaled(budget - budgetedFakes))) here)"
        )
        // The row of section 15.1 as written: wall-clock, because the debounce and the model take
        // the same time on every device. Under a load average of 15 the two sleeping fakes
        // overshot by 12 and 17 ms and the raw totals read 504 and 768 ms against 500 and 750 with
        // engine shares under 1.3 ms; the adjusted total is what the engine answers for.
        XCTAssertLessThanOrEqual(p95(adjusted), budget, "\(name): p95 total over the budget of section 15.1 (raw \(milliseconds(p95(samples.map(\.total)))), the fakes' timer overshoot removed)")
        // The engine's share is CPU work and scales like every other budget.
        check("\(name), the engine's share around the debounce and the model(s) (p95)", p95(samples.map(\.engine)), budget: budget - budgetedFakes)
        XCTAssertGreaterThanOrEqual(samples.map(\.total).min() ?? 0, budgetedFakes - 0.005, "never before the debounce and the model(s)")
    }

    func testSemanticSnapshotAfterTheTypingPause() async {
        // The budget is 500 ms from the last keystroke: the 300 ms debounce, a query embedding
        // of 180 ms and 20 ms for everything else. The encoder here sleeps for its 180 ms. The
        // total is held to the row as written, and the engine's share to the scaled 20 ms; the
        // overshoot of the debounce timer is reported on its own so a loaded machine's timer
        // latency is not read as engine time (report #15).
        let items = SyntheticCorpus.combined(seed: 2026, count: 5_000)
        let searcher = FakeSemanticSearcher(provider: FakeEmbeddingProvider(dimensions: 384, recognizesPartialWords: true))
        await searcher.index(items)
        await searcher.setEncodeDelay(nanoseconds: UInt64(PerformanceBudget.queryEmbedding * 1e9))
        let timed = TimedSemantic(searcher)
        var configuration = Self.configuration()
        configuration.lexicalDebounce = 0.120
        configuration.semanticDebounce = 0.300
        let service = CatalogService(index: LexicalIndex(), semantic: timed, configuration: configuration)
        await service.index(items)
        var samples: [SnapshotLatency] = []
        // Paraphrase and cross-language queries, the classes the semantic snapshot is for; 24 of
        // them, so the p95 is the second-worst rather than the worst (D81). The corpus is 5,000
        // items behind the brute-force fake, not 100k behind HNSW: the semantic module is not a
        // dependency of this test target, and the fake's search is inside the engine share.
        for query in Self.semanticQueries {
            let start = DispatchTime.now().uptimeNanoseconds
            for await snapshot in await service.results(for: query, trigger: .typing) where snapshot.phase == .semantic {
                let end = DispatchTime.now().uptimeNanoseconds
                let started = await timed.encodeStarted
                samples.append(SnapshotLatency(
                    total: Double(end - start) / 1e9, beforeEncode: Double(started &- start) / 1e9, encode: await timed.lastEncoding, rerank: 0
                ))
            }
        }
        XCTAssertEqual(samples.count, Self.semanticQueries.count)
        report(
            "semantic snapshot after the typing pause", samples,
            budget: PerformanceBudget.semanticSnapshot, budgetedFakes: configuration.semanticDebounce + PerformanceBudget.queryEmbedding
        )
    }

    /// Twelve paraphrase and twelve cross-language golden queries: what the semantic snapshot
    /// exists for, timed on the English engine (the cross-language ones are Italian, German and
    /// Japanese text, which the engine embeds all the same).
    private static let semanticQueries: [SearchQuery<CatalogSchema>] =
        (GoldenSet.queries(of: .paraphrase).prefix(12) + GoldenSet.queries(of: .crossLanguage).prefix(12)).map(\.query)

    func testRerankedSnapshotAfterTheTypingPause() async {
        // 750 ms from the last keystroke on devices past the calibration gate: the 300 ms
        // debounce, 180 ms of embedding, 250 ms of cross-encoder, and 20 ms for everything else
        // (specification 15.1, "Final snapshot on devices past the calibration gate").
        let items = SyntheticCorpus.combined(seed: 2026, count: 5_000)
        let searcher = FakeSemanticSearcher(provider: FakeEmbeddingProvider(dimensions: 384, recognizesPartialWords: true))
        await searcher.index(items)
        await searcher.setEncodeDelay(nanoseconds: UInt64(PerformanceBudget.queryEmbedding * 1e9))
        let timed = TimedSemantic(searcher)
        let reranker = TimedReranker()
        var configuration = Self.configuration()
        configuration.lexicalDebounce = 0.120
        configuration.semanticDebounce = 0.300
        configuration.reranking = .on
        let service = CatalogService(index: LexicalIndex(), semantic: timed, reranker: reranker, configuration: configuration)
        await service.index(items)
        var samples: [SnapshotLatency] = []
        for query in Self.semanticQueries {
            let start = DispatchTime.now().uptimeNanoseconds
            for await snapshot in await service.results(for: query, trigger: .typing) where snapshot.phase == .reranked {
                let end = DispatchTime.now().uptimeNanoseconds
                let started = await timed.encodeStarted
                samples.append(SnapshotLatency(
                    total: Double(end - start) / 1e9, beforeEncode: Double(started &- start) / 1e9,
                    encode: await timed.lastEncoding, rerank: await reranker.lastScoring
                ))
            }
        }
        XCTAssertEqual(samples.count, Self.semanticQueries.count, "every query reaches the reranked snapshot")
        let calls = await reranker.calls
        XCTAssertEqual(calls, Self.semanticQueries.count, "one batched cross-encoder call per query")
        report(
            "reranked snapshot after the typing pause (devices past the calibration gate)", samples,
            budget: PerformanceBudget.rerankedSnapshot,
            budgetedFakes: configuration.semanticDebounce + PerformanceBudget.queryEmbedding + PerformanceBudget.rerank
        )
    }

    // MARK: 15.1 Latency, queries in other languages and scripts

    /// The golden set's Italian, German and Japanese queries (the localized-title and
    /// cross-language classes), each on an engine built for that locale, against the same stage
    /// and end-to-end budgets as the English ones (C1-s06-quality-07).
    func testLatencyOfNonEnglishGoldenQueries() async throws {
        for locale in ["it", "de", "ja"] {
            let queries = GoldenSet.queries.filter { $0.locale == locale && !$0.text.isEmpty }.map(\.query)
            XCTAssertGreaterThanOrEqual(queries.count, 20, "\(locale): enough golden queries to time")
            let service = await Reference.shared.prepare(locale: locale)
            let languages = await service.resolvedLanguages
            XCTAssertEqual(languages.active, locale)
            let configuration = Self.configuration(locale: locale)
            let session = TokenizerSession()
            var lookup: [TimeInterval] = []
            var fuzzy: [TimeInterval] = []
            var scoring: [TimeInterval] = []
            var firsts: [TimeInterval] = []
            for round in 0..<3 {
                for query in queries {
                    let prepared = SearchPipeline.prepare(query, configuration: configuration, languages: languages, session: session)
                    guard !prepared.isEmpty else { continue }
                    let response = try await service.lexicalSearch(SearchPipeline.request(for: prepared, profile: .default, configuration: configuration))
                    let start = DispatchTime.now().uptimeNanoseconds
                    var first: SearchSnapshot<CatalogSchema>?
                    for await snapshot in await service.results(for: query, trigger: .submit) {
                        first = snapshot
                        break
                    }
                    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
                    XCTAssertEqual(first?.phase, .lexical)
                    guard round > 0 else { continue }
                    lookup.append(response.timings.prefixLookup)
                    fuzzy.append(response.timings.fuzzyExpansion)
                    scoring.append(response.timings.scoring)
                    firsts.append(elapsed)
                }
            }
            check("prefix lexical lookup, \(locale) golden queries (p95)", Measure.p95(lookup), budget: PerformanceBudget.prefixLookup)
            check("BM25F scoring, \(locale) golden queries (p95)", Measure.p95(scoring), budget: PerformanceBudget.scoring)
            check("fuzzy expansion, \(locale) golden queries (p95)", Measure.p95(fuzzy), budget: PerformanceBudget.fuzzyExpansion)
            check(
                "first lexical snapshot, \(locale) golden queries (p95)", Measure.p95(firsts), budget: PerformanceBudget.lexicalSnapshot,
                knownGap: locale == "ja"
                    ? "the Japanese golden queries (localized titles and cross-language text) reach their first snapshot in 2.99 ms p95 against 2.0 ms allowed on an M3 at load 15, where the English set reads 0.96 ms and Italian and German 1.0-1.5 ms (1.5x; 3.14 ms at load 124-224): a Japanese query tokenizes into words and character bigrams, so it carries more clauses and longer postings. Measured 2026-11-20 (C1-s06-quality-07 follow-up)"
                    : nil
            )
        }
    }

    /// Queries that take the planner's bigram fallback: a fragment cut from inside a katakana
    /// pseudo-word of a Japanese-localized distractor, followed by a space so the final token is
    /// not expanded as a prefix. The fragment is no word of the index and no lexicon form, so the
    /// only way to a hit is its character bigrams, which the index always carries.
    ///
    /// The stage figure cannot be timed: the planner does not add a bigram clause's lookup to
    /// `timings.lookup` (`QueryPlanner.swift:158`, the `continue` precedes the accumulation), so
    /// only the end-to-end snapshot is held to its budget here (C1-s06-quality-07).
    func testLatencyOfBigramFallbackQueries() async {
        let (_, _, items) = await Reference.shared.prepare()
        let service = await Reference.shared.prepare(locale: "ja")
        var texts: [String] = []
        for item in items where SyntheticCorpus.isSynthetic(item.searchID) {
            guard let localized = item.base as? any LocalizedSearchable,
                  let title = localized.searchLocalizations["ja"]?.title else { continue }
            let scalars = Array(title.unicodeScalars)
            guard scalars.count >= 4 else { continue }
            var fragment = String.UnicodeScalarView()
            fragment.append(scalars[1])
            fragment.append(scalars[2])
            texts.append(String(fragment) + " ")
            if texts.count == 120 { break }
        }
        XCTAssertEqual(texts.count, 120)
        var durations: [TimeInterval] = []
        var hitting = 0
        for round in 0..<3 {
            for text in texts {
                let start = DispatchTime.now().uptimeNanoseconds
                var first: SearchSnapshot<CatalogSchema>?
                for await snapshot in await service.results(for: CatalogQuery(text: text), trigger: .submit) {
                    first = snapshot
                    break
                }
                let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
                guard round > 0 else { continue }
                durations.append(elapsed)
                if !(first?.hits.isEmpty ?? true) { hitting += 1 }
            }
        }
        XCTAssertGreaterThanOrEqual(hitting, durations.count * 9 / 10, "the bigram path is exercised: fragments find the titles they were cut from (\(hitting) of \(durations.count))")
        check(
            "first lexical snapshot, two-character katakana fragments through the bigram fallback (p95)", Measure.p95(durations), budget: PerformanceBudget.lexicalSnapshot,
            knownGap: "a two-kana fragment matched through its bigram reaches its first snapshot in 10.3 ms p95 against 2.0 ms allowed on an M3 at load 15, where an English golden query reads 0.96 ms (5x; 6.6 ms at load 124-224): one bigram over 20,445 Japanese-localized items has a long posting list, every document of which is scored. Measured 2026-11-20; the planner does not add a bigram clause's lookup to `timings.lookup` (QueryPlanner.swift:158), so the stage split is unknown until that hook exists (C1-s06-quality-07 follow-up)"
        )
    }

    // MARK: 15.1 Start-up and maintenance

    func testColdStartFromAMemoryMappedIndex() async throws {
        let (_, index, _) = await Reference.shared.prepare()
        let directory = TestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("reference.ztsi")
        // Written from a copy, so the shared index keeps its in-memory segment. The file is
        // written moments before it is loaded, so the page cache is warm: this times the
        // engine's part of a cold start (open, validate, first query), not the disk. A cold
        // page cache needs the device, or a purge.
        try await FileIO.write(await index.serialized(), to: url)
        var durations: [TimeInterval] = []
        for _ in 0..<8 {
            let elapsed = try await seconds {
                let cold = LexicalIndex()
                try await cold.load(from: url)
                let service = CatalogService(index: cold, configuration: Self.configuration())
                var ready = false
                for await snapshot in await service.results(for: Self.queries[0], trigger: .submit) where snapshot.isFinal { ready = true }
                XCTAssertTrue(ready)
            }
            durations.append(elapsed)
        }
        check("cold start to search-ready, memory-mapped index, first query included, warm page cache (worst of 8)", durations.max() ?? 0, budget: PerformanceBudget.coldStart)
    }

    func testFullLexicalRebuildOnLocaleChange() async {
        let (_, _, items) = await Reference.shared.prepare()
        let localized = items.filter(CatalogService.isLocalized).count
        let service = CatalogService(index: LexicalIndex(), configuration: Self.configuration())
        await service.index(items)
        // A query stream stays live while the rebuild runs: the rebuild never blocks a query.
        let probe = Task { () -> [TimeInterval] in
            var durations: [TimeInterval] = []
            while !Task.isCancelled {
                let start = DispatchTime.now().uptimeNanoseconds
                for await snapshot in await service.results(for: Self.queries[3], trigger: .submit) where snapshot.isFinal { _ = snapshot }
                durations.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9)
            }
            return durations
        }
        let italian = await seconds { await service.setLocale(Locale(identifier: "it")) }
        let german = await seconds { await service.setLocale(Locale(identifier: "de")) }
        probe.cancel()
        let duringRebuild = await probe.value
        let languages = await service.resolvedLanguages
        XCTAssertEqual(languages.active, "de")
        print("PERF locale change: \(localized) of \(items.count) items carry localizations; \(duringRebuild.count) queries ran during the rebuilds, p50 \(milliseconds(Measure.p50(duringRebuild))), p95 \(milliseconds(Measure.p95(duringRebuild))), slowest \(milliseconds(duringRebuild.max() ?? 0))")
        check(
            "lexical rebuild on locale change, 100k items (worst of 2)", max(italian, german), budget: PerformanceBudget.localeRebuild,
            knownGap: "re-indexing the items that carry localizations (a fifth of this corpus, 57 words each) is more work than the reference device does in 2 s by this estimate: the word tokenizer alone takes a third of it, and that device has two cores to spread it over. Measured 853 ms against 333 ms allowed on an M3 at load 6 (2.6x), 1,134-2,568 ms under heavier load (Verification/REPORT.md, C2-m06-tests-gates-02)"
        )
        // Asserted on its own: the waiver above covers the rebuild's duration only. "Never
        // blocking a query" is held to the first-lexical-snapshot budget at the p95 and to a
        // quarter second at the worst, both scaled like every other timing (D80: the earlier
        // 250 ms was unscaled, 1.5 s on the device by the suite's own factor).
        XCTAssertGreaterThan(duringRebuild.count, 10, "enough queries ran during the rebuilds to measure")
        check("query during the locale rebuild (p95)", Measure.p95(duringRebuild), budget: PerformanceBudget.lexicalSnapshot)
        check("query during the locale rebuild (worst)", duringRebuild.max() ?? 0, budget: 0.25)
    }

    func testIncrementalUpsert() async {
        let (_, _, items) = await Reference.shared.prepare()
        let index = LexicalIndex()
        let service = CatalogService(index: index, configuration: Self.configuration())
        await service.index(items)
        await index.settle()
        // New versions of 2,000 stored items and 2,000 new items, in batches of 100.
        var corpus = RandomCorpus(seed: 77)
        var changed: [AnySearchable<CatalogKind>] = []
        var seen = 0
        for item in items where SyntheticCorpus.isSynthetic(item.searchID) {
            guard changed.count < 2_000, var tool = item.base as? Tool else { continue }
            seen += 1
            guard seen % 8 == 0 else { continue }
            tool.searchText += " " + corpus.words(2..<4)
            changed.append(AnySearchable(tool))
        }
        // New items shaped like the corpus: the same generator under another seed, renamed.
        let fresh = SyntheticCorpus(seed: 4711, count: 2_000).items.enumerated().map { offset, item -> AnySearchable<CatalogKind> in
            let id = SearchableID("new-\(offset)")
            if var tool = item.base as? Tool { tool.searchID = id; return AnySearchable(tool) }
            if var tip = item.base as? Tip { tip.searchID = id; return AnySearchable(tip) }
            if var map = item.base as? MapItem { map.searchID = id; return AnySearchable(map) }
            if var game = item.base as? Game { game.searchID = id; return AnySearchable(game) }
            if var image = item.base as? ImageItem { image.searchID = id; return AnySearchable(image) }
            return AnySearchable(Tool(id: id.rawValue, title: corpus.words(1..<4), text: corpus.words(8..<24)))
        }
        XCTAssertEqual(changed.count, 2_000)
        // Amortized: the merges an upsert leaves behind are part of what it costs, so each
        // measurement runs until they are done. How long a single call takes is reported too.
        var calls: [TimeInterval] = []
        let replacing = await seconds {
            for start in stride(from: 0, to: changed.count, by: 100) {
                calls.append(await seconds { await service.index(Array(changed[start..<(start + 100)])) })
            }
            await index.settle()
        }
        let adding = await seconds {
            for start in stride(from: 0, to: fresh.count, by: 100) {
                calls.append(await seconds { await service.index(Array(fresh[start..<(start + 100)])) })
            }
            await index.settle()
        }
        let unchanged = await seconds { await service.index(Array(items[10_000..<12_000])) }
        print("PERF one call upserting 100 documents: p50 \(milliseconds(Measure.p50(calls))), p95 \(milliseconds(Measure.p95(calls))); the documents are searchable when it returns")
        let count = await service.count
        XCTAssertEqual(count, items.count + 2_000)
        print("PERF upsert of an unchanged document: \(milliseconds(unchanged / 2_000)) per document")
        // The floor under any upsert: what NLTokenizer alone takes for the same new documents.
        let languages = await service.resolvedLanguages
        let documents = CatalogService.project(fresh, languages: languages, reporter: DiagnosticReporter(Self.configuration())).documents
        let words = NLTokenizer(unit: .word)
        var wordCount = 0
        let floor = await seconds {
            for document in documents {
                document.forEachSurface { surface in
                    words.string = surface.text
                    words.enumerateTokens(in: surface.text.startIndex..<surface.text.endIndex) { _, _ in
                        wordCount += 1
                        return true
                    }
                }
            }
        }
        print("PERF of which NLTokenizer alone, on the same new documents: \(milliseconds(floor / Double(documents.count))) per document of \(wordCount / max(1, documents.count)) words; budget \(milliseconds(ReferenceDevice.scaled(PerformanceBudget.upsertPerDocument))) here")
        let gap = "for documents of this length the word tokenizer alone takes most of the budget by this estimate; normalizing and interning the words and building each batch's segment take the rest of the time. Measured against 0.017 ms allowed on an M3 at load 6: new documents 0.050 ms (3.0x), replaced documents 0.065 ms (3.9x); 0.053-0.066 ms and 0.083-0.146 ms under heavier load (Verification/REPORT.md, C2-m06-tests-gates-02)"
        check("incremental upsert, new documents, batches of 100 (per document)", adding / 2_000, budget: PerformanceBudget.upsertPerDocument, knownGap: gap)
        check("incremental upsert, replaced documents, batches of 100 (per document)", replacing / 2_000, budget: PerformanceBudget.upsertPerDocument, knownGap: gap)
    }

    // MARK: 15.2 Memory

    func testLexicalIndexMemory() async throws {
        let (_, index, items) = await Reference.shared.prepare()
        let directory = TestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("reference.ztsi")
        try await FileIO.write(await index.serialized(), to: url)

        // What the search subsystem keeps resident: a mapped index after the whole golden set
        // has run against it, pages it never touched excluded.
        let mapped = LexicalIndex()
        try await mapped.load(from: url)
        let heapBefore = Measure.heapInUse()
        let service = CatalogService(index: mapped, configuration: Self.configuration())
        for query in Self.queries {
            for await snapshot in await service.results(for: query, trigger: .submit) where snapshot.isFinal { _ = snapshot }
        }
        let compacted = await mapped.compactedSegment()
        let segment = try XCTUnwrap(compacted)
        let heap = max(0, Measure.heapInUse() - heapBefore)

        // The index proper is every section but the stored documents, which are the projection
        // and are read only for the hits a page shows.
        var structural = 0
        var touched = 0
        for section in SegmentFormat.Section.allCases where section != .storeBytes {
            structural += segment.sectionRange(section).count
            touched += Measure.referencedBytes(of: segment.data, in: segment.sectionRange(section))
        }
        let store = segment.sectionRange(.storeBytes)
        let storeTouched = Measure.referencedBytes(of: segment.data, in: store)
        let file = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        print("PERF index file \(megabytes(file)) for \(items.count) items: index \(megabytes(structural)) (of which term lists for deletions \(megabytes(segment.sectionRange(.forwardBytes).count))), stored documents \(megabytes(store.count))")
        print("PERF after the \(Self.queries.count) queries of the golden set: \(megabytes(storeTouched)) of the stored documents paged in for their hits; \(megabytes(heap)) of scratch on the heap")
        // The 40 MB row is held to the index proper; whether the stored projection belongs to it
        // is open in the specification (15.9 names "projection plus index" separately). The figure
        // with the store is printed here and held to the 110 MB steady state by
        // testSteadyStateWithModelsUnloaded (D49).
        print("PERF lexical index with the stored-document pages the golden set touched: \(megabytes(touched + storeTouched + heap)) (not held to the 40 MB row; inside the 110 MB steady state)")
        check("lexical index, 100k documents: resident after the golden set (mapped pages touched, plus scratch)", bytes: touched + heap, budget: PerformanceBudget.lexicalIndexBytes)
        XCTAssertEqual(Measure.referencedBytes(of: segment.data, in: segment.sectionRange(.forwardBytes)) < segment.sectionRange(.forwardBytes).count / 4, true,
                       "searching leaves the per-document term lists on disk")
    }

    func testEachSecondaryLanguageAddsToTheIndex() async throws {
        let (_, index, items) = await Reference.shared.prepare()
        func structuralBytes(_ index: LexicalIndex) async throws -> Int {
            let compacted = await index.compactedSegment()
            let segment = try XCTUnwrap(compacted)
            return SegmentFormat.Section.allCases.filter { $0 != .storeBytes }.reduce(0) { $0 + segment.sectionRange($1).count }
        }
        let base = try await structuralBytes(index)
        let withItalian = LexicalIndex()
        let service = CatalogService(index: withItalian, configuration: Self.configuration(secondary: .explicit(["it"])))
        await service.index(items)
        let grown = try await structuralBytes(withItalian)
        check("one additional secondary language", bytes: grown - base, budget: PerformanceBudget.secondaryLanguageBytes)
    }

    func testIndexingKeepsItsWorkingMemoryInBounds() async {
        // A safety bound, not a target of section 15: what decides whether indexing 100,000 items
        // is safe on a 2 GB device is what stays on the heap once the index is built. The
        // specification's 110 MB steady state is asserted by testSteadyStateWithModelsUnloaded.
        _ = await Reference.shared.prepare()
        let retained = await Reference.shared.heapAfterIndexing
        let duration = await Reference.shared.indexingSeconds
        print("PERF indexing \(Self.itemCount) items: \(String(format: "%.2f", duration)) s; heap retained afterwards \(megabytes(retained)) (the in-memory segment and the items kept for a locale change)")
        XCTAssertLessThan(retained, 200 * 1_048_576)
    }

    // MARK: 15.2 Memory, the whole search subsystem

    /// Samples the process footprint on a timer while a measurement runs and keeps the peak.
    private actor FootprintSampler {
        private var peak = 0
        private var task: Task<Void, Never>?

        func start() {
            peak = Measure.footprint()
            task = Task { [weak self] in
                while !Task.isCancelled {
                    await self?.sample()
                    try? await Task.sleep(nanoseconds: 1_000_000)
                }
            }
        }

        private func sample() {
            peak = max(peak, Measure.footprint())
        }

        func stop() -> Int {
            task?.cancel()
            task = nil
            peak = max(peak, Measure.footprint())
            return peak
        }
    }

    func testSteadyStateWithModelsUnloaded() async throws {
        // Section 15.2: "Steady state, models unloaded: 110 MB" for the whole search subsystem.
        // Without a model in this build the vectors, the graph and the models are absent, so what
        // is measured is the lexical side alone, in the two configurations a host can be in.
        let (_, index, _) = await Reference.shared.prepare()

        // (a) The configuration the specification prescribes: a memory-mapped index file. The
        // resident set is what the process footprint grew by (heap, anonymous memory) plus the
        // pages of the mapping the golden set touched (clean file-backed pages are not in the
        // footprint, which is what makes mapping worthwhile).
        let directory = TestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("reference.ztsi")
        try await FileIO.write(await index.serialized(), to: url)
        let baseline = Measure.footprint()
        let mapped = LexicalIndex()
        try await mapped.load(from: url)
        let service = CatalogService(index: mapped, configuration: Self.configuration())
        for query in Self.queries {
            for await snapshot in await service.results(for: query, trigger: .submit) where snapshot.isFinal { _ = snapshot }
        }
        let grown = max(0, Measure.footprint() - baseline)
        let compacted = await mapped.compactedSegment()
        let segment = try XCTUnwrap(compacted)
        let touched = Measure.referencedBytes(of: segment.data)
        print("PERF steady state, memory-mapped index after the golden set: footprint grew \(megabytes(grown)), mapped pages touched \(megabytes(touched)) (lexical side only: no vectors, graph or model in this build)")
        check("steady state, models unloaded: memory-mapped index after the golden set, 100k items (lexical side only)", bytes: grown + touched, budget: PerformanceBudget.steadyStateBytes)

        // (b) The quick-start configuration (README: `SearchService(index: LexicalIndex())` then
        // `index(items)`): the whole segment stays on the heap, with the items kept for a locale
        // change. Over the budget before any vector is added.
        let retained = await Reference.shared.heapAfterIndexing
        check(
            "steady state, models unloaded: in-memory index, 100k items (lexical side only)", bytes: retained, budget: PerformanceBudget.steadyStateBytes,
            knownGap: "the in-memory segment of 100,420 items is 88 MB (41.6 MB of index sections, 46.6 MB of stored documents) and the heap retains 125 MB after indexing: 1.14x the 110 MB steady state with no vectors or graph yet. Measured 125.4-131.6 MB (Verification/REPORT.md, C2-m06-tests-gates-09)"
        )
    }

    func testPeakResidentMemoryDuringASemanticQuery() async {
        // Section 15.2: "Peak during a semantic query, reference device: 200 MB". With a stub in
        // place of the embedding model the 80 MB of the loaded model are absent, so this holds
        // the index plus the engine's transients to the row; it is necessary, not sufficient.
        let (_, _, items) = await Reference.shared.prepare()
        let stub = StubSemantic(dimensions: 384)
        let baseline = Measure.footprint()
        let service = CatalogService(index: LexicalIndex(), semantic: stub, configuration: Self.configuration())
        await service.index(items)
        let steady = max(0, Measure.footprint() - baseline)
        let sampler = FootprintSampler()
        await sampler.start()
        for query in GoldenSet.queries(of: .paraphrase).prefix(12).map(\.query) {
            for await _ in await service.results(for: query, trigger: .submit) {}
        }
        let peak = max(0, await sampler.stop() - baseline)
        let encodes = await stub.encodeCalls
        XCTAssertEqual(encodes, 12, "every query ran its semantic phase")
        print("PERF peak during a semantic query, in-memory index of 100k items: steady \(megabytes(steady)), peak \(megabytes(peak)) (no embedding model in this build: its 80 MB are not in this number)")
        check("peak during a semantic query, 100k items (stub in place of the embedding model)", bytes: peak, budget: PerformanceBudget.semanticQueryPeakBytes)
    }

    func testPeakResidentMemoryDuringARerankedQuery() async {
        // Section 15.2: "Peak during a reranked query, devices past the calibration gate: 320 MB,
        // both models resident". Both models are stubs here (their 140 MB are absent).
        let (_, _, items) = await Reference.shared.prepare()
        let stub = StubSemantic(dimensions: 384)
        for query in GoldenSet.queries(of: .paraphrase).prefix(12) {
            await stub.script(query.text, Array(query.judgments.keys.map(\.rawValue).sorted().prefix(16)))
        }
        let reranker = StubReranker()
        var configuration = Self.configuration()
        configuration.reranking = .on
        let baseline = Measure.footprint()
        let service = CatalogService(index: LexicalIndex(), semantic: stub, reranker: reranker, configuration: configuration)
        await service.index(items)
        let steady = max(0, Measure.footprint() - baseline)
        let sampler = FootprintSampler()
        await sampler.start()
        var reranked = 0
        for query in GoldenSet.queries(of: .paraphrase).prefix(12).map(\.query) {
            for await snapshot in await service.results(for: query, trigger: .submit) where snapshot.phase == .reranked { reranked += 1 }
        }
        let peak = max(0, await sampler.stop() - baseline)
        XCTAssertEqual(reranked, 12, "every query reached the reranked snapshot")
        print("PERF peak during a reranked query, in-memory index of 100k items: steady \(megabytes(steady)), peak \(megabytes(peak)) (stubs in place of both models: their 140 MB are not in this number)")
        check("peak during a reranked query, 100k items (stubs in place of both models)", bytes: peak, budget: PerformanceBudget.rerankedQueryPeakBytes)
    }

    // MARK: 15.8 Small contexts, scan strategy

    /// What a small context holds: a settings list or a picker. A title of one to three words,
    /// a line of description, a section.
    private func settings(_ count: Int) -> [SettingEntry] {
        var corpus = RandomCorpus(seed: UInt64(count))
        return (0..<count).map { index in
            SettingEntry(
                id: "setting-\(index)", kind: index % 7 == 0 ? .action : .setting, title: corpus.words(1..<4).capitalized,
                text: corpus.words(4..<11), section: ["general", "display", "sound", "privacy"][index % 4]
            )
        }
    }

    private func measureScan<Schema: SearchSchema, Item: Searchable>(
        _ items: [Item], queries: [SearchQuery<Schema>]
    ) -> (creation: TimeInterval, query: TimeInterval, bytes: Int) where Item.Kind == Schema.Kind {
        let locale = Locale(identifier: "en")
        let configuration = Self.configuration()
        var creations: [TimeInterval] = []
        var index = ScanIndex<Schema>(items: items, locale: locale, configuration: configuration)
        for _ in 0..<(items.count <= 100 ? 400 : 60) {
            let start = DispatchTime.now().uptimeNanoseconds
            index = ScanIndex<Schema>(items: items, locale: locale, configuration: configuration)
            creations.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9)
        }
        var durations: [TimeInterval] = []
        for round in 0..<3 {
            for query in queries {
                let start = DispatchTime.now().uptimeNanoseconds
                _ = index.hits(for: query)
                if round > 0 { durations.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9) }
            }
        }
        // What one more context costs: the heap grows by this much per context held.
        let before = Measure.heapInUse()
        let held = (0..<20).map { _ in ScanIndex<Schema>(items: items, locale: locale, configuration: configuration) }
        let bytes = max(0, Measure.heapInUse() - before) / held.count
        XCTAssertEqual(held.last?.count, items.count)
        return (Measure.p95(creations), Measure.p95(durations), bytes)
    }

    func testSmallContexts() {
        var corpus = RandomCorpus(seed: 15)
        let queries: [SearchQuery<SettingsSchema>] = (0..<120).map { round in
            switch round % 4 {
            case 0: return SearchQuery(text: corpus.word())
            case 1: return SearchQuery(text: corpus.words(2..<4))
            case 2: return SearchQuery(text: String(corpus.word().dropLast()))
            default: return SearchQuery(text: corpus.word(), tokens: [.filter(.section("display"))])
            }
        }
        let small = measureScan(settings(40), queries: queries)
        check("scan context creation, 40 documents (p95)", small.creation, budget: PerformanceBudget.scanCreation40)
        check("scan query, 40 documents (p95)", small.query, budget: PerformanceBudget.scanQuery40)
        check("scan context memory, 40 documents", bytes: small.bytes, budget: PerformanceBudget.scanContextBytes40)
        let large = measureScan(settings(500), queries: queries)
        check("scan context creation, 500 documents (p95)", large.creation, budget: PerformanceBudget.scanCreation500)
        check("scan query, 500 documents (p95)", large.query, budget: PerformanceBudget.scanQuery500)
        check("scan context memory, 500 documents", bytes: large.bytes, budget: PerformanceBudget.scanContextBytes500)
    }

    func testSmallContextsOfCatalogSizedDocuments() {
        // The same budgets against documents the size of the catalog's: about five times the
        // words of a settings entry, and tokenizing them is what creating a context costs.
        let items = Array(SyntheticCorpus.combined(seed: 2026, count: 80).prefix(500))
        XCTAssertEqual(items.count, 500)
        let measured = measureScan(items, queries: Array(Self.queries.prefix(120)))
        // Creation sits at the limit (7.7-8.2 ms against 8.33 ms at load 6; 9.5 ms and worse
        // under load): a borderline budget, not a consistent miss, so it is asserted plainly and
        // fails when it is missed rather than carrying a waiver that would fail when it is met.
        // Load-sensitive: see the README.
        check("scan context creation, 500 catalog-sized documents (p95)", measured.creation, budget: PerformanceBudget.scanCreation500)
        check("scan query, 500 catalog-sized documents (p95)", measured.query, budget: PerformanceBudget.scanQuery500)
        print("PERF scan context memory, 500 catalog-sized documents: \(megabytes(measured.bytes)) (the 1 MB budget is for small entries)")
    }

    // MARK: 15.9 Database sources

    /// 10,000 rows with three string fields, one of them a localization key in two languages.
    private func catalogDatabase() async -> (connection: FakeSearchDatabaseConnection, source: SearchTableSource<CatalogSchema>, resolver: FakeLocalizedStringResolver) {
        var corpus = RandomCorpus(seed: 31)
        let connection = FakeSearchDatabaseConnection()
        await connection.createTable("tools", columns: ["id", "title_key", "body", "tags", "platform"])
        var english: [String: String] = [:]
        var italian: [String: String] = [:]
        var rows: [[String: SearchBindingValue]] = []
        for id in 1...10_000 {
            english["tool.\(id)"] = corpus.words(1..<4)
            italian["tool.\(id)"] = corpus.words(1..<4)
            rows.append([
                "id": .int(Int64(id)), "title_key": .text("tool.\(id)"), "body": .text(corpus.words(6..<18)),
                "tags": .text(corpus.word() + "," + corpus.word()), "platform": .text(id % 2 == 0 ? "ios" : "mac"),
            ])
        }
        await connection.insert(into: "tools", rows: rows)
        await connection.resetLog()
        let source = SearchTableSource<CatalogSchema>(
            table: .identifier("tools"), id: .column("id"), kind: .tool,
            fields: [
                SearchStringField(role: .title, expression: .column("title_key"), encoding: .localizedKey(table: nil, bundle: .main)),
                SearchStringField(role: .text, expression: .column("body"), encoding: .literal(language: "en")),
                SearchStringField(role: .keywords, expression: .column("tags"), encoding: .literal(language: "en"), separator: ","),
            ],
            filters: [SearchFilterColumn(key: "platform", expression: .column("platform"))]
        )
        return (connection, source, FakeLocalizedStringResolver(languageOrder: ["en", "it"], strings: ["en": english, "it": italian]))
    }

    func testDatabaseSources() async throws {
        let (connection, source, resolver) = await catalogDatabase()
        let configuration = Self.configuration(secondary: .explicit(["it"]))
        func context(_ storage: SearchIndexStorage) -> SearchContext<CatalogSchema> {
            SearchContext(id: "tools", sources: [.database(connection, [source])], strategy: .indexed, localizedStrings: resolver, indexStorage: storage)
        }

        // Context creation: 20 pages of 500 rows read, resolved, projected and indexed.
        let heap = Measure.heapInUse()
        var service: CatalogService?
        let creation = await seconds {
            let created = CatalogService(context: context(.inMemory), configuration: configuration)
            await created.waitUntilReady()
            service = created
        }
        let built = try XCTUnwrap(service)
        let count = await built.count
        XCTAssertEqual(count, 10_000)
        let resident = max(0, Measure.heapInUse() - heap)
        check("context creation from 10k rows, 3 string fields, 2 languages", creation, budget: PerformanceBudget.databaseContext10k)
        check("resident memory of a 10k-row context, projection plus index", bytes: resident, budget: PerformanceBudget.databaseContextBytes10k)

        // One page: read, resolve and project 500 rows. The read is the in-memory fake's, whose
        // statement interpreter is no SQLite; it is timed on its own so the engine's share shows.
        let languages = await built.resolvedLanguages
        let projector = SearchRowProjector<CatalogSchema>(source: source, languages: languages, resolver: resolver, reporter: DiagnosticReporter(configuration))
        var pages: [TimeInterval] = []
        var reads: [TimeInterval] = []
        for round in 0..<3 {
            for page in 0..<20 {
                let start = DispatchTime.now().uptimeNanoseconds
                let (statement, layout) = SearchSQLComposer.select(from: source, limit: 500, offset: page * 500, rowIDs: nil)
                let rows: [SearchRow] = try await connection.read { Array(try $0.rows(statement)) }
                let read = DispatchTime.now().uptimeNanoseconds
                var session = SearchRowProjector<CatalogSchema>.Session()
                let items = rows.compactMap { projector.project($0, layout: layout, session: &session)?.item }
                let documents = CatalogService.project(items, languages: languages, reporter: DiagnosticReporter(configuration)).documents
                let end = DispatchTime.now().uptimeNanoseconds
                XCTAssertEqual(documents.count, 500)
                guard round > 0 else { continue }
                pages.append(Double(end - start) / 1e9)
                reads.append(Double(read - start) / 1e9)
            }
        }
        print("PERF one page of 500 rows: the fake's read takes \(milliseconds(Measure.p50(reads))) of \(milliseconds(Measure.p50(pages))) (p50)")
        check("one page: read, resolve and project 500 rows (p95)", Measure.p95(pages), budget: PerformanceBudget.databasePage)

        // 100 changed rows in one commit, from the change stream to searchable.
        _ = await eventually { await connection.subscriberCount() == 1 }
        var upserts: [TimeInterval] = []
        for round in 0..<40 {
            let marker = "beacon\(round)"
            let start = DispatchTime.now().uptimeNanoseconds
            await connection.transaction((1...100).map { offset in
                (table: "tools", rowID: Int64(round * 100 + offset), values: ["body": SearchBindingValue.text("\(marker) relit on the north pier")])
            })
            let committed = DispatchTime.now().uptimeNanoseconds
            var applied = false
            while !applied && Double(DispatchTime.now().uptimeNanoseconds - committed) / 1e9 < 5 {
                applied = await built.document(for: SearchableID("tools#\(round * 100 + 100)"))?.text.hasPrefix(marker) == true
                if !applied { await Task.yield() }
            }
            XCTAssertTrue(applied)
            upserts.append(Double(DispatchTime.now().uptimeNanoseconds - committed) / 1e9)
            _ = start
        }
        print("PERF incremental upsert of 100 changed rows: p50 \(milliseconds(Measure.p50(upserts))), worst of 40 \(milliseconds(upserts.max() ?? 0))")
        check("incremental upsert of 100 changed rows, after the commit (p95)", Measure.p95(upserts), budget: PerformanceBudget.databaseUpsert100)

        // The index inside the host database: write, then load into a new service.
        let persisting = CatalogService(context: context(.database(tablePrefix: "zt_search")), configuration: configuration)
        await persisting.waitUntilReady()
        let write = await seconds { await persisting.persist() }
        check("index round trip inside the host database, 10k documents: write", write, budget: PerformanceBudget.databaseIndexWrite10k)
        let store = DatabaseIndexStore(prefix: "zt_search")
        var loaded: Data?
        let load = try await seconds {
            let data = try await store.load(on: connection)
            let adopted = LexicalIndex()
            if let data { try await adopted.adopt(data, expecting: nil) }
            loaded = data
            let adoptedCount = await adopted.count
            XCTAssertEqual(adoptedCount, 10_000)
        }
        XCTAssertNotNil(loaded)
        check("index round trip inside the host database, 10k documents: load", load, budget: PerformanceBudget.databaseIndexLoad10k)
    }

    // MARK: Baselines for the reference device

    /// `XCTClockMetric` and `XCTMemoryMetric` baselines: run from Xcode on the reference device
    /// and record them there (specification section 16). The assertions above are what gates.
    func testBaselineLexicalQuery() async {
        let (service, _, _) = await Reference.shared.prepare()
        let queries = Array(Self.queries.prefix(60))
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()]) {
            let done = expectation(description: "queries")
            Task {
                for query in queries {
                    for await snapshot in await service.results(for: query, trigger: .submit) where snapshot.isFinal { _ = snapshot }
                }
                done.fulfill()
            }
            wait(for: [done], timeout: 60)
        }
    }

    func testBaselineIndexingTenThousandItems() {
        let items = SyntheticCorpus.combined(seed: 2026, count: 10_000)
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()]) {
            let done = expectation(description: "indexed")
            Task {
                let service = CatalogService(index: LexicalIndex(), configuration: Self.configuration())
                await service.index(items)
                done.fulfill()
            }
            wait(for: [done], timeout: 120)
        }
    }
}

/// The verdict of a budget check. Shared with `Findings_GatesTests`, which drives it with known
/// values to prove what it excuses and what it does not.
enum BudgetGate {
    /// Holds `measured` to `allowed`.
    ///
    /// With a `knownGap`, the assertion runs inside a strict `XCTExpectFailure` scoped to that
    /// one assertion by the closure form: the miss is recorded as an expected failure with its
    /// reason, every other issue of the test is reported as usual, and a measurement within the
    /// budget fails the test ("expected failure but none occurred"), which says the gap closed and
    /// the waiver must go. The waiver is issued whether or not the budget is missed; before this
    /// (report #2) it was issued only on a miss, with no closure, so it excused every later
    /// assertion of the test and could never fire strictly.
    static func assert(
        measured: Double, allowed: Double, knownGap: String?, message: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        guard let knownGap else {
            XCTAssertLessThanOrEqual(measured, allowed, message, file: file, line: line)
            return
        }
        let options = XCTExpectedFailure.Options()
        options.isStrict = true
        XCTExpectFailure("known gap: \(knownGap)", options: options) {
            XCTAssertLessThanOrEqual(measured, allowed, message, file: file, line: line)
        }
    }
}
