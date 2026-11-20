import Foundation
import XCTest
import ZTronSearchFixtures
@testable import ZTronSearchEngine

/// Meta-tests for the test-integrity findings assigned to the tests/gates owner
/// (`Verification/REPORT.md`; detail in `Verification/fixes/tests-gates.md`).
///
/// Each finding has a mutation witness, kept as a passing test: it shows that the property a test
/// claimed to protect could be broken while the test, or the helper the test rested on, passed.
/// Next to it, the strengthened helper or rule is shown to see the same breakage. Tests that need
/// an engine hook that does not exist yet are skipped with the hook they need in their message.
final class Findings_GatesTests: XCTestCase {

    // MARK: - Report #2: the budget check's waiver (C2-m06-tests-gates-01, C1-s06-quality-02)

    /// `PerformanceTests.check` as it was at cee4620, the part that mattered: the unscoped form,
    /// issued only on a miss.
    private func legacyCheck(_ measured: Double, allowed: Double, knownGap: String?) {
        if let knownGap, measured > allowed { XCTExpectFailure(knownGap) }
        XCTAssertLessThanOrEqual(measured, allowed, "budget")
    }

    /// Runs `body` under a non-strict observer and returns every issue that reached the test from
    /// it. An inner waiver that absorbs an issue keeps it from the observer.
    private func issuesReaching(_ body: () -> Void) -> [XCTIssue] {
        var seen: [XCTIssue] = []
        let options = XCTExpectedFailure.Options()
        options.isStrict = false
        options.issueMatcher = { issue in
            seen.append(issue)
            return true
        }
        XCTExpectFailure("observer of what reaches the test", options: options) { body() }
        return seen
    }

    /// Mutation witness: a known-gap miss followed by an unrelated failing assertion. Nothing
    /// reaches the test: the unscoped waiver excused both. (Two-lens report: D5.)
    func test_report02_D5_mutation_theUnscopedWaiverExcusesEveryLaterAssertion() {
        let seen = issuesReaching {
            legacyCheck(2, allowed: 1, knownGap: "a known gap, missed")
            XCTFail("control: an unrelated assertion after the gap")
        }
        XCTAssertEqual(seen.count, 0, "cee4620: the legacy waiver absorbed the miss and the control; \(seen.map(\.compactDescription))")
    }

    /// The fixed helper: the miss is excused, the control is not.
    func test_report02_D5_theScopedWaiverLetsALaterAssertionFail() {
        let seen = issuesReaching {
            BudgetGate.assert(measured: 2, allowed: 1, knownGap: "a known gap, missed", message: "budget")
            XCTFail("control: an unrelated assertion after the gap")
        }
        XCTAssertEqual(seen.map(\.compactDescription), ["failed - control: an unrelated assertion after the gap"])
    }

    /// The fixed helper is strict: a known gap that is met fails the test, which is the signal to
    /// delete the waiver. Before, the waiver was only issued on a miss, so this could never happen.
    ///
    /// XCTest records "expected failure but none recorded" straight to the test case, past any
    /// enclosing expectation, so an observer cannot count it; instead a hidden probe test case runs
    /// the helper and keeps what XCTest recorded against it. (XCTest warns that a test case starts
    /// while another runs: that is this probe, by design.)
    func test_report02_D5_theScopedWaiverIsStrict_aGapThatClosesFailsTheTest() {
        let probe = BudgetGateProbe(selector: #selector(BudgetGateProbe.knownGapThatIsMet))
        probe.run()
        let recorded = probe.recorded
        XCTAssertEqual(recorded.count, 1, "\(recorded.map(\.compactDescription))")
        XCTAssertEqual(recorded.first?.type, .unmatchedExpectedFailure)
        XCTAssertTrue(recorded.first?.compactDescription.contains("a known gap, now met") ?? false, "\(recorded.map(\.compactDescription))")
        // The same probe with the gap missed: the miss is the expected failure, nothing else.
        let missed = BudgetGateProbe(selector: #selector(BudgetGateProbe.knownGapThatIsMissed))
        missed.run()
        XCTAssertEqual(missed.recorded.map(\.type), [.assertionFailure], "\(missed.recorded.map(\.compactDescription))")
        XCTAssertEqual(missed.testRun?.hasSucceeded, true, "a missed known gap is an expected failure, so the probe succeeds")
    }

    func test_report02_withoutAKnownGapAMissIsAPlainFailureAndAPassIsSilent() {
        let miss = issuesReaching { BudgetGate.assert(measured: 2, allowed: 1, knownGap: nil, message: "budget") }
        XCTAssertEqual(miss.count, 1)
        XCTAssertEqual(miss.first?.type, .assertionFailure)
        let pass = issuesReaching { BudgetGate.assert(measured: 0.5, allowed: 1, knownGap: nil, message: "budget") }
        XCTAssertEqual(pass.count, 0)
    }

    /// A test case the normal run never schedules (its default suite is empty); `Findings_GatesTests`
    /// runs it by hand and reads what XCTest recorded against it, expected-failure bookkeeping
    /// included. Issues are kept, and forwarded so the run's own verdict is computed too.
    final class BudgetGateProbe: XCTestCase {
        var recorded: [XCTIssue] = []

        override class var defaultTestSuite: XCTestSuite { XCTestSuite(name: "BudgetGateProbe (driven by Findings_GatesTests)") }

        override func record(_ issue: XCTIssue) {
            recorded.append(issue)
            super.record(issue)
        }

        @objc func knownGapThatIsMet() {
            BudgetGate.assert(measured: 0.5, allowed: 1, knownGap: "a known gap, now met", message: "budget")
        }

        @objc func knownGapThatIsMissed() {
            BudgetGate.assert(measured: 2, allowed: 1, knownGap: "a known gap, missed", message: "budget")
        }
    }

    // MARK: - Report #6: the consumer's exit says nothing about the producer (C2-m06-tests-gates-04)

    private actor WorkRecord {
        var finishedAt: Date?
        func finished() { finishedAt = Date() }
    }

    /// Mutation witness. The shape of `SearchService.results(for:)` with `onTermination` deleted
    /// (`SearchService.swift:293`, the mutation applied in a stand-alone model, not in Sources): the
    /// consumer is cancelled 10 ms into a 150 ms "search". Both of the old tests' checks hold (no
    /// element, prompt exit), and the producer still finishes its work after the cancel.
    func test_report06_mutation_consumerExitTimingPassesForAProducerThatKeepsRunning() async {
        let record = WorkRecord()
        let (stream, continuation) = AsyncStream<Int>.makeStream()
        let producer = Task {
            try? await Task.sleep(nanoseconds: 150_000_000)
            await record.finished()
            continuation.yield(1)
            continuation.finish()
        }
        let consumer = Task { () -> Int in
            var count = 0
            for await _ in stream { count += 1 }
            return count
        }
        try? await Task.sleep(nanoseconds: 10_000_000)
        let cancelledAt = Date()
        consumer.cancel()
        let count = await consumer.value
        let exit = Date().timeIntervalSince(cancelledAt)
        // What the tests at cee4620 asserted: both hold without the producer noticing anything.
        XCTAssertEqual(count, 0, "no element reached the consumer")
        XCTAssertLessThan(exit, 0.1, "the consumer exited \(exit * 1000) ms after the cancel: AsyncStream ends the iteration itself")
        // What they could not see.
        _ = await producer.value
        let finished = await record.finishedAt
        let after = finished.map { $0.timeIntervalSince(cancelledAt) } ?? -1
        XCTAssertGreaterThan(after, 0.1, "the producer finished its work \(after * 1000) ms after the consumer was cancelled: a producer that ignores cancellation passes the exit timing")
    }

    // MARK: - Report #12: the ledger of the stale-snapshot test (C2-m06-tests-gates-05)

    private struct Delivered {
        let streamQuery: String
        let streamGeneration: UInt64
        let snapshotQuery: String
        let snapshotGeneration: UInt64
        /// The latest generation requested at the time of delivery.
        let latestRequested: UInt64
    }

    /// Mutation witness. Stream 7 published its lexical snapshot, query 8 was requested, then
    /// stream 7 published its semantic snapshot: a stale snapshot (the engine mutation: `isCurrent`
    /// returning `true`, so neither the cancellation nor the generation check stops the old
    /// producer). The ledger of the test at cee4620 compared a snapshot with its own stream only and
    /// counted nothing wrong; the rule now also compares with the latest generation requested.
    func test_report12_D30_mutation_aStaleSnapshotPassedTheOldLedger() {
        let delivered = [
            Delivered(streamQuery: "harbor", streamGeneration: 7, snapshotQuery: "harbor", snapshotGeneration: 7, latestRequested: 7),
            Delivered(streamQuery: "temple", streamGeneration: 8, snapshotQuery: "temple", snapshotGeneration: 8, latestRequested: 8),
            Delivered(streamQuery: "harbor", streamGeneration: 7, snapshotQuery: "harbor", snapshotGeneration: 7, latestRequested: 8),
        ]
        let oldMismatched = delivered.filter { $0.snapshotQuery != $0.streamQuery || $0.snapshotGeneration != $0.streamGeneration }.count
        let newStale = delivered.filter {
            $0.snapshotQuery != $0.streamQuery || $0.snapshotGeneration != $0.streamGeneration || $0.snapshotGeneration != $0.latestRequested
        }.count
        XCTAssertEqual(oldMismatched, 0, "cee4620: the late snapshot of generation 7 satisfied the old ledger")
        XCTAssertEqual(newStale, 1, "now: the late snapshot is stale, delivered after generation 8 was requested")
    }

    /// The exact publish-order oracle: a snapshot published after a newer query was accepted is
    /// stale whatever the scheduler does with the tasks. It needs two diagnostics the engine does
    /// not emit yet (see "Needs a hook in Sources" in the report):
    /// `SearchDiagnostic.searchAccepted(generation:)` reported by `results(for:)` after the
    /// generation is bumped, and `SearchDiagnostic.snapshotPublished(generation:phase:isFinal:)`
    /// reported by `run()`'s `publish` right before `emit`, both through `reporter.debug` on the
    /// service actor, so a `DiagnosticsRecorder` sees them in actor order. With them: walk the
    /// recorded events, keep the latest accepted generation, and fail on a publication of any
    /// other generation.
    func test_report12_D30_publishOrderOracle_needsADiagnosticHook() throws {
        throw XCTSkip("needs hooks SearchDiagnostic.searchAccepted(generation:) and SearchDiagnostic.snapshotPublished(generation:phase:isFinal:), emitted via reporter.debug in SearchService.results(for:) and in run()'s publish before emit; see Verification/fixes/tests-gates.md")
    }

    // MARK: - Report #22: precision on an empty list (C2-m06-tests-gates-07, C1-s06-quality-09)

    /// Mutation witness: the class gate as it was (precision alone, 1 for an empty list) against an
    /// engine that returns nothing for every constrained query, next to the gate as it is now.
    func test_report22_D217_mutation_anEmptyResultPassedTheFilterAndKindGate() throws {
        let queries = GoldenSet.queries(of: .filterAndKind)
        let items = GoldenCorpus.items
        let query = try XCTUnwrap(queries.first)
        let allowed = query.allowedIDs(in: items)
        func legacy(_ ranked: [SearchableID]) -> Double {
            guard !ranked.isEmpty else { return 1 }
            return Double(ranked.filter(allowed.contains).count) / Double(ranked.count)
        }
        XCTAssertEqual(legacy([]), 1, "cee4620: a scorer returning no hits scored 1.0 on the filter/kind gate")
        XCTAssertNil(RelevanceMetrics.precision([], allowed: allowed), "precision is undefined on an empty list")
        XCTAssertEqual(query.gatedValue(ranked: [], allowed: allowed), 0, "now: an empty list for a judged query is a miss")
        // The class mean with every list empty, which is what the gate compares with 1.0.
        let before = RelevanceMetrics.mean(queries.map { _ in legacy([]) })
        let after = RelevanceMetrics.mean(queries.map { $0.gatedValue(ranked: [], allowed: $0.allowedIDs(in: items)) })
        XCTAssertEqual(before, 1)
        XCTAssertEqual(after, 0)
        // A list that does answer, within the constraints, still scores 1; one violation scores less.
        XCTAssertEqual(query.gatedValue(ranked: [query.sourceID], allowed: allowed), 1)
        let outsider = try XCTUnwrap(items.map(\.searchID).first { !allowed.contains($0) })
        XCTAssertEqual(query.gatedValue(ranked: [query.sourceID, outsider], allowed: allowed), 0.5)
    }

    // MARK: - C2-m06-tests-gates-08: distractors that compete

    private func title(_ item: AnySearchable<CatalogKind>) -> String {
        (item.base as? any TitledSearchable)?.searchTitle ?? ""
    }

    /// The default corpus, as documented: no title word is a lexicon form, so no distractor is a
    /// near miss of a golden title (the mutation the hard-negative mode is for).
    func test_m06_08_defaultDistractorsCarryNoTitleWordOfTheLexicon() {
        let forms = FixtureLexicon.latinForms
        let corpus = SyntheticCorpus(seed: 2026, count: 2_000)
        var offenders: [String] = []
        for item in corpus.items {
            for word in FixtureText.latinTokens(title(item)) where forms.contains(word) { offenders.append("\(item.searchID): \(word)") }
        }
        XCTAssertEqual(offenders, [])
    }

    func test_m06_08_hardNegativesAreNearMissesOfGoldenTitlesAndStayUnjudged() throws {
        let count = 2_000
        let easy = SyntheticCorpus(seed: 2026, count: count)
        let hard = SyntheticCorpus(seed: 2026, count: count, hardNegatives: true)
        XCTAssertEqual(hard.items.count, count)
        let anchors = SyntheticCorpus.hardNegativeAnchors
        XCTAssertGreaterThan(anchors.lemmas.count, 20, "lemma anchors: \(anchors.lemmas.count)")
        XCTAssertGreaterThan(anchors.typoNeighbours.count, 20, "typo-neighbour anchors: \(anchors.typoNeighbours.count)")
        let forms = FixtureLexicon.latinForms
        let keywordConcepts = Set(GoldenCorpus.entries.flatMap(\.keywordConceptIDs))
        for lemma in anchors.lemmas {
            XCTAssertTrue(forms.contains(lemma), "\(lemma) is a lexicon form")
            let concept = try XCTUnwrap(FixtureLexicon.conceptID(forWord: lemma))
            XCTAssertFalse(keywordConcepts.contains(concept), "\(lemma) is carried by a golden keyword: unfair to the keyword gate")
        }
        for neighbour in anchors.typoNeighbours {
            XCTAssertFalse(forms.contains(neighbour), "\(neighbour) is a lexicon form")
            XCTAssertFalse(forms.contains { $0.hasPrefix(neighbour) }, "\(neighbour) begins a lexicon form")
            XCTAssertTrue(
                anchors.lemmas.contains { FixtureText.editDistance($0, neighbour) == 1 && $0.prefix(3) == neighbour.prefix(3) },
                "\(neighbour) is one edit from a lemma anchor and shares its three-letter prefix"
            )
        }
        let lemmaSet = Set(anchors.lemmas)
        let neighbourSet = Set(anchors.typoNeighbours)
        let goldenTitles = Set(GoldenCorpus.entries.map { $0.title.lowercased() })
        let embedding = FakeEmbeddingProvider(dimensions: 384)
        var anchored = 0
        var lemmaAnchored = 0
        for (index, item) in hard.items.enumerated() {
            let words = FixtureText.latinTokens(title(item))
            if SyntheticCorpus.isHardNegative(index: index) {
                anchored += 1
                XCTAssertTrue(words.dropFirst().contains { lemmaSet.contains($0) || neighbourSet.contains($0) }, "\(item.searchID): «\(title(item))» carries no anchor past its first word")
                XCTAssertFalse(lemmaSet.contains(words[0]) || neighbourSet.contains(words[0]), "\(item.searchID): the first word is never the anchor")
                XCTAssertFalse(goldenTitles.contains(title(item).lowercased()), "\(item.searchID): a golden title")
                // At most one concept reaches its vector: never relevant by the paraphrase rule.
                let composition = embedding.composition(for: item)
                XCTAssertLessThanOrEqual(Set(FixtureLexicon.conceptIDs(in: composition)).count, 1, "\(item.searchID): «\(composition)»")
                if words.contains(where: lemmaSet.contains) { lemmaAnchored += 1 }
                XCTAssertEqual(item.searchText, easy.items[index].searchText, "everything but the title is the default corpus's")
            } else {
                XCTAssertEqual(title(item), title(easy.items[index]), "\(item.searchID): not a hard negative, so the default corpus's item")
                XCTAssertEqual(item.searchText, easy.items[index].searchText)
            }
        }
        XCTAssertEqual(anchored, count / SyntheticCorpus.hardNegativeShare)
        XCTAssertGreaterThan(lemmaAnchored, 20)
        XCTAssertGreaterThan(anchored - lemmaAnchored, 20)
    }

    /// The point of the mode: among hard negatives, golden title-prefix queries meet competitors in
    /// their top ten that the default corpus never produces.
    func test_m06_08_hardNegativesReachTheHeadOfTitlePrefixQueries() async {
        func distractorsInTheHead(hardNegatives: Bool) async -> Int {
            let items = SyntheticCorpus.combined(seed: 2026, count: 2_000, hardNegatives: hardNegatives)
            let service = await TestSupport.indexedService(items)
            var queriesWithOne = 0
            for query in GoldenSet.queries(of: .titlePrefix) where query.locale == "en" {
                let final = await TestSupport.final(service, query.query)
                if (final?.hits.prefix(10).contains { SyntheticCorpus.isSynthetic($0.id) }) ?? false { queriesWithOne += 1 }
            }
            return queriesWithOne
        }
        let easy = await distractorsInTheHead(hardNegatives: false)
        let hard = await distractorsInTheHead(hardNegatives: true)
        print("RELEVANCE title-prefix queries with a distractor in their top 10 among 2,000 distractors: default \(easy), hard negatives \(hard)")
        XCTAssertGreaterThan(hard, easy, "hard negatives compete where the default distractors do not")
    }

    // MARK: - C2-m06-tests-gates-11: an embedding that knows nothing

    func test_m06_11_theHashingEmbeddingKnowsTokensNotMeanings() throws {
        let hashing = HashingEmbeddingProvider()
        let oracle = FakeEmbeddingProvider(dimensions: 384)
        let concept = try XCTUnwrap(FixtureLexicon.concepts.first { !$0.synonyms.isEmpty && !$0.isReserved })
        let lemma = concept.lemma
        let synonym = concept.synonyms[0]
        XCTAssertGreaterThan(FakeEmbeddingProvider.cosine(oracle.vector(for: lemma), oracle.vector(for: synonym)), 0.99, "the oracle puts «\(synonym)» on «\(lemma)»'s vector")
        XCTAssertLessThan(abs(FakeEmbeddingProvider.cosine(hashing.vector(for: lemma), hashing.vector(for: synonym))), 0.5, "the hasher does not")
        XCTAssertLessThan(abs(FakeEmbeddingProvider.cosine(hashing.vector(for: lemma), hashing.vector(for: concept.italian))), 0.5, "nor does it know «\(concept.italian)»")
        XCTAssertEqual(hashing.vector(for: "Frozen Harbor"), hashing.vector(for: "frozen harbor"), "folding: case does not matter")
        XCTAssertGreaterThan(FakeEmbeddingProvider.cosine(hashing.vector(for: "frozen harbor"), hashing.vector(for: "frozen harbor map")), 0.7, "shared tokens are close")
        XCTAssertGreaterThan(FakeEmbeddingProvider.cosine(hashing.vector(for: "神殿の地図"), hashing.vector(for: "神殿")), 0.3, "shared Japanese bigrams are close")
        let vector = hashing.vector(for: lemma)
        XCTAssertEqual(vector.count, 384)
        XCTAssertEqual(vector.reduce(0) { $0 + $1 * $1 }, 1, accuracy: 1e-4, "unit length")
        XCTAssertEqual(FakeSemanticSearcher(embedding: hashing).modelID, hashing.modelID)
    }

    // MARK: - C2-m06-tests-gates-12: the deadlock guard

    /// `ConcurrencyTests.withTimeout` as it was at cee4620: a task group waits for every child.
    private static func legacyWithTimeout<T: Sendable>(_ seconds: TimeInterval, _ operation: @escaping @Sendable () async -> T) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await operation() }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// A continuation nobody resumes until the test does: the lost continuation the guard's
    /// message names. Cancellation does not resume it, as it would not in the engine.
    private actor LostContinuation {
        private var pending: CheckedContinuation<Void, Never>?
        func wait() async { await withCheckedContinuation { pending = $0 } }
        func resume() {
            pending?.resume()
            pending = nil
        }
    }

    private actor Flag {
        private(set) var isSet = false
        func set() { isSet = true }
    }

    /// Mutation witness: 0.5 s after a 0.1 s timeout the old guard is still waiting for the hung
    /// child. Only the CI job timeout would have ended the test.
    func test_m06_12_D216_mutation_theTaskGroupGuardCannotTimeOutOnALostContinuation() async {
        let lost = LostContinuation()
        let returned = Flag()
        let guarded = Task {
            _ = await Self.legacyWithTimeout(0.1) { await lost.wait(); return true }
            await returned.set()
        }
        try? await Task.sleep(nanoseconds: 500_000_000)
        let isSet = await returned.isSet
        XCTAssertFalse(isSet, "cee4620: the guard returned although its operation is hung")
        await lost.resume()
        _ = await guarded.value
    }

    func test_m06_12_theGuardReturnsNilOnALostContinuation() async {
        let lost = LostContinuation()
        let start = Date()
        let result: Bool? = await withTimeout(0.1) { await lost.wait(); return true }
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertNil(result, "the guard gives up on the hung operation")
        XCTAssertLessThan(elapsed, 2, "and does so in about the timeout (\(elapsed) s)")
        await lost.resume()
    }

    /// A synchronous call that blocks its thread until signalled: the shape of a blocking wait
    /// buried in synchronous code, which is how such a hang reaches an async test.
    private static func blockUntilSignalled(_ semaphore: DispatchSemaphore) {
        semaphore.wait()
    }

    func test_m06_12_theGuardReturnsNilOnABlockedThread() async {
        let semaphore = DispatchSemaphore(value: 0)
        let result: Bool? = await withTimeout(0.1) {
            Self.blockUntilSignalled(semaphore)
            return true
        }
        XCTAssertNil(result, "the guard gives up on an operation blocking a thread")
        // Let the abandoned task, and the pool thread it holds, go.
        semaphore.signal()
    }

    func test_m06_12_theGuardReturnsTheValueOfAnOperationThatFinishes() async {
        let result: Int? = await withTimeout(5) { 42 }
        XCTAssertEqual(result, 42)
    }

    // MARK: - D82: the hard caps of section 15.1 are the configuration's defaults

    func test_D82_theHardCapsOfSection15AreTheConfigurationDefaults() {
        let defaults = SearchEngineConfiguration.default
        XCTAssertEqual(defaults.semanticHardCap, PerformanceBudget.queryEmbeddingHardCap, "query embedding: 180 ms, hard cap 300 ms then skip")
        XCTAssertEqual(defaults.rerankHardCap, PerformanceBudget.rerankHardCap, "rerank: 250 ms, hard cap 400 ms then skip")
        XCTAssertEqual(defaults.semanticDebounce, 0.300, "the 300 ms debounce inside the 500 ms semantic snapshot")
        XCTAssertLessThan(PerformanceBudget.queryEmbedding, PerformanceBudget.queryEmbeddingHardCap)
        XCTAssertLessThan(PerformanceBudget.rerank, PerformanceBudget.rerankHardCap)
        XCTAssertEqual(PerformanceBudget.semanticSnapshot, defaults.semanticDebounce + PerformanceBudget.queryEmbedding + 0.020, accuracy: 1e-9)
        XCTAssertEqual(PerformanceBudget.rerankedSnapshot, PerformanceBudget.semanticSnapshot + PerformanceBudget.rerank, accuracy: 1e-9)
    }

    // MARK: - D190: removals reach the semantic channel

    private static let toolColumns = ["id", "title", "body", "tags", "platform", "category", "hidden", "updated"]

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

    private func toolRow(_ id: Int, _ title: String, _ body: String) -> [String: SearchBindingValue] {
        ["id": .int(Int64(id)), "title": .text(title), "body": .text(body), "tags": .text(""), "platform": .text("ios"),
         "category": .text("trackers"), "hidden": .int(0), "updated": .int(1_799_000_000 + Int64(id))]
    }

    /// `StubSemantic` records every id handed to `remove(_:)`, and no test read it: each of the
    /// three call sites (`remove()`, `replace(items:)`, the change stream's `apply()`) could be
    /// deleted with every test passing (two-lens report D190, sandbox mutations
    /// `remove_no_semantic_remove`, `replace_no_semantic_remove`, `apply_no_semantic_remove`).
    func test_D190_removeHandsTheIDToTheSemanticChannel() async {
        let semantic = StubSemantic()
        let service = await TestSupport.indexedService(TestSupport.catalog, semantic: semantic)
        await service.remove(["map-harbor"])
        let removed = await semantic.removed
        XCTAssertEqual(removed, ["map-harbor"], "the semantic channel would keep the vector of a removed item")
    }

    func test_D190_replaceHandsTheDroppedIDsToTheSemanticChannel() async {
        let semantic = StubSemantic()
        let service = CatalogService(
            context: SearchContext(id: "d190-replace", sources: [.memory(TestSupport.catalog)], strategy: .scan),
            semantic: semantic, configuration: TestSupport.configuration()
        )
        await service.waitUntilReady()
        let dropped = TestSupport.catalog[0].searchID
        await service.replace(items: Array(TestSupport.catalog.dropFirst()))
        let removed = await semantic.removed
        XCTAssertEqual(removed, [dropped], "the semantic channel would keep the vector of an item replace(items:) dropped")
    }

    func test_D190_aDeletedRowReachesTheSemanticChannel() async {
        let connection = FakeSearchDatabaseConnection()
        await connection.createTable("tools", columns: Self.toolColumns)
        await connection.insert(into: "tools", rows: [
            toolRow(1, "Mystery Box Tracker", "Track every mystery box location."),
            toolRow(2, "Round Timer", "A timer for high rounds."),
        ])
        await connection.resetLog()
        let semantic = StubSemantic()
        let service = CatalogService(
            context: SearchContext(id: "d190-db", sources: [.database(connection, [toolsSource()])], indexStorage: .inMemory),
            semantic: semantic, configuration: TestSupport.configuration()
        )
        await service.waitUntilReady()
        _ = await eventually { await connection.subscriberCount() == 1 }
        await connection.delete(from: "tools", rowIDs: [1])
        let gone = await eventually { await service.count == 1 }
        XCTAssertTrue(gone, "the deletion was applied to the lexical side")
        let reached = await eventually(timeout: 2) { await semantic.removed.contains("tools#1") }
        XCTAssertTrue(reached, "a row deleted in the database would keep its vector in the semantic channel")
    }

    /// A semantic neighbour whose document was removed does not come back: the stub keeps
    /// answering with the removed id, as a semantic index that has not processed the removal
    /// (or never received it) would (sandbox mutation `resolve_ignores_tombstones`).
    func test_D190_aRemovedNeighbourDoesNotResolve() async {
        let semantic = StubSemantic()
        await semantic.script("layout", ["tip-thirty", "map-harbor", "map-temple", "tool-timer"])
        let service = await TestSupport.indexedService(TestSupport.catalog, semantic: semantic)
        let before = await TestSupport.final(service, "layout")
        XCTAssertTrue(TestSupport.ids(before).contains("map-harbor"))
        await service.remove(["map-harbor"])
        let after = await TestSupport.final(service, "layout")
        XCTAssertNotNil(after)
        XCTAssertFalse(TestSupport.ids(after).contains("map-harbor"), "a removed document came back through its semantic neighbour")
        XCTAssertEqual(Set(TestSupport.ids(after)), ["tip-thirty", "map-temple", "tool-timer"])
    }

    /// `document(for:)` of a removed item is `nil` (sandbox mutation `document_ignores_tombstones`).
    func test_D190_aRemovedDocumentHasNoStoredProjection() async {
        let service = await TestSupport.indexedService(TestSupport.catalog)
        let before = await service.document(for: "map-harbor")
        XCTAssertNotNil(before)
        await service.remove(["map-harbor"])
        let after = await service.document(for: "map-harbor")
        XCTAssertNil(after, "document(for:) still returns the projection of a removed item")
    }

    // MARK: - D268: a query with no hits publishes its final snapshot

    /// `TestSupport.final` returns `nil` for a stream that publishes nothing, and `ids(nil)` is
    /// empty, so every negative assertion ("no hit for X") passes when the engine publishes no
    /// snapshot at all (sandbox mutation `no_final_when_empty`). This pins what that mutation
    /// removes.
    func test_D268_aQueryWithNoHitsPublishesExactlyOneEmptyFinalSnapshot() async {
        let service = await TestSupport.indexedService(TestSupport.catalog)
        let query = CatalogQuery(text: "zzzz nothing matches this")
        let snapshots = await TestSupport.all(service, query)
        XCTAssertEqual(snapshots.count, 1, "one snapshot, the final one")
        XCTAssertEqual(snapshots.first?.isFinal, true)
        XCTAssertEqual(snapshots.first?.hits.isEmpty, true)
        let final = await TestSupport.final(service, query)
        XCTAssertNotNil(final, "a zero-hit query still publishes its final snapshot: a nil here would make every negative assertion vacuous")
        let missing = await service.document(for: "no-such-id")
        XCTAssertNil(missing)
    }

    // MARK: - D222: the fake embedding at odd dimensions

    func test_D222_distinctConceptsNeverCoincideOrOpposeAtAnyDimension() {
        for requested in [48, 100, 384] {
            let provider = FakeEmbeddingProvider(dimensions: requested)
            XCTAssertEqual(provider.dimensions % 16, 0, "\(requested) rounds to a multiple of 16 (\(provider.dimensions))")
            var worst: Float = 0
            var worstPair = ""
            let count = FixtureLexicon.concepts.count
            let vectors = (0..<count).map { provider.conceptVector(for: $0) }
            for a in 0..<count {
                for b in (a + 1)..<count {
                    let cosine = abs(FakeEmbeddingProvider.cosine(vectors[a], vectors[b]))
                    if cosine > worst {
                        worst = cosine
                        worstPair = "\(FixtureLexicon.concept(a).lemma)/\(FixtureLexicon.concept(b).lemma)"
                    }
                }
            }
            print("EMBEDDING d=\(requested) -> \(provider.dimensions): worst |cos| between distinct concepts \(worst) (\(worstPair))")
            XCTAssertLessThan(worst, 0.9, "d=\(requested): \(worstPair) coincide or oppose (|cos| \(worst)); at 100 dimensions two concepts had cosine -1 before D222")
        }
        XCTAssertEqual(FakeEmbeddingProvider(dimensions: 8).dimensions, 8)
        XCTAssertEqual(FakeEmbeddingProvider(dimensions: 100).dimensions, 96)
    }

    // MARK: - D223: canonically equivalent text scans the same

    func test_D223_decomposedAndComposedTextYieldTheSameTokensConceptsAndVectors() {
        let composed = "Brücke"
        let decomposed = composed.decomposedStringWithCanonicalMapping
        XCTAssertNotEqual(Array(composed.unicodeScalars).count, Array(decomposed.unicodeScalars).count, "the two spellings differ in scalars")
        XCTAssertEqual(FixtureText.latinTokens(decomposed), FixtureText.latinTokens(composed))
        XCTAssertEqual(FixtureLexicon.conceptIDs(in: decomposed), FixtureLexicon.conceptIDs(in: composed))
        XCTAssertFalse(FixtureLexicon.conceptIDs(in: composed).isEmpty, "the lexicon knows the bridge")
        let provider = FakeEmbeddingProvider(dimensions: 384)
        XCTAssertEqual(FakeEmbeddingProvider.cosine(provider.vector(for: decomposed), provider.vector(for: composed)), 1, accuracy: 1e-5)
        // A dakuten written as a combining mark composes to the voiced kana.
        let combining = "カ\u{3099}"
        XCTAssertEqual(FixtureText.japaneseRuns(combining), FixtureText.japaneseRuns("ガ"))
    }

    // MARK: - Aging risk G2: the slowdown factor is a constant

    func test_G2_calibrationReportsTheRatioToTheAnchorMachine() {
        let calibration = ReferenceDevice.calibrate()
        print("PERF calibration (debug build; read the release run's line): \(calibration)")
        XCTAssertGreaterThan(calibration.benchmarkSeconds, 0)
        XCTAssertEqual(calibration.slowdown, ReferenceDevice.slowdown)
        XCTAssertEqual(calibration.anchorSeconds, ReferenceDevice.anchorBenchmarkSeconds)
        XCTAssertEqual(calibration.impliedSlowdown, calibration.slowdown * calibration.anchorSeconds / calibration.benchmarkSeconds, accuracy: 1e-9)
        XCTAssertTrue(calibration.description.contains("implied by the anchor"))
    }
}
