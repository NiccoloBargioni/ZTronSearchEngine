import XCTest
import ZTronSearchFixtures
@testable import ZTronSearchEngine

/// Section 16, "Concurrency and liveness", and the liveness table of section 11.
final class ConcurrencyTests: XCTestCase {
    /// A corpus large enough for a query to take measurable time.
    private static let heavyItems: [AnySearchable<CatalogKind>] = {
        var corpus = RandomCorpus(seed: 4242)
        return corpus.items(30_000)
    }()

    private func heavyQuery() -> CatalogQuery {
        // Common words: long posting lists, every clause expanded and corrected.
        CatalogQuery(text: "the map of all rounds and doors with power to best steps")
    }

    // MARK: Cancellation before, during and after index search
    //
    // Cancelling the task that iterates an `AsyncStream` ends the iteration at once, whatever the
    // producer does: how fast the consumer exits says nothing about the producer. Each test here
    // therefore also observes the producer's side, through the stub semantic channel (which records
    // when an encode was cancelled and whether neighbours were asked for) or through the index
    // actor, which the scoring loop holds until its next checkpoint (report #6).

    func testCancellationBeforeTheSearchStarts() async {
        // A stub semantic channel is attached so that a producer whose debounce sleep was not
        // cancelled would show up: it would wake after 300 ms, search, and start to encode.
        let stub = StubSemantic()
        let service = await TestSupport.indexedService(TestSupport.catalog, configuration: TestSupport.configuration(lexicalDebounce: 0.3), semantic: stub)
        let task = Task { () -> Int in
            var count = 0
            for await _ in await service.results(for: CatalogQuery(text: "harbor")) { count += 1 }
            return count
        }
        try? await Task.sleep(nanoseconds: 30_000_000)
        let cancelledAt = Date()
        task.cancel()
        let count = await task.value
        XCTAssertEqual(count, 0, "cancelled during the debounce: no work, no snapshot")
        XCTAssertLessThan(Date().timeIntervalSince(cancelledAt), 0.1, "the consumer exits promptly (AsyncStream gives this whatever the producer does)")
        // The producer's side: wait the debounce out, and then some. A producer whose sleep was not
        // cancelled would have run the lexical search and called the encoder by now.
        try? await Task.sleep(nanoseconds: 450_000_000)
        let encodes = await stub.encodeCalls
        XCTAssertEqual(encodes, 0, "the producer's debounce sleep was cancelled: it never woke up to search and encode")
    }

    /// Cancellation honoured within 10 ms of the next checkpoint (specification 15.4), observed
    /// on the producer's side through the index actor: `LexicalIndex.search` is a synchronous actor
    /// method, so the actor stays busy until a `Task.checkCancellation()` throws, and a hop onto it
    /// after the cancel returns when the producer has stopped. The median of 40 attempts is held to
    /// the 10 ms; the p95 and the worst are printed, because on a shared machine the hop itself
    /// waits for the scheduler. A producer that ignored the cancel would hold the actor for the
    /// rest of the search on every attempt.
    func testCancellationDuringTheIndexSearchIsHonouredAtTheNextCheckpoint() async {
        let index = LexicalIndex()
        let service = CatalogService(index: index, configuration: TestSupport.configuration())
        await service.index(Self.heavyItems)
        let query = heavyQuery()
        // How long the search takes when left alone.
        let clock = Date()
        let complete = await TestSupport.final(service, query)
        let full = Date().timeIntervalSince(clock)
        XCTAssertFalse(TestSupport.ids(complete).isEmpty)

        var consumerWorst: TimeInterval = 0
        var producer: [TimeInterval] = []
        var interrupted = 0
        for attempt in 0..<40 {
            let task = Task { () -> Int in
                var count = 0
                for await _ in await service.results(for: query, trigger: .submit) { count += 1 }
                return count
            }
            // Cancel at a different point inside the search each time.
            try? await Task.sleep(nanoseconds: UInt64(full * 1_000_000_000 * Double(attempt % 10) / 12))
            let cancelledAt = Date()
            task.cancel()
            // The producer's side: the index actor is free again once the scoring loop has thrown
            // at its next checkpoint (or finished, for a producer that ignored the cancel).
            _ = await index.count
            producer.append(Date().timeIntervalSince(cancelledAt))
            let count = await task.value
            consumerWorst = max(consumerWorst, Date().timeIntervalSince(cancelledAt))
            if count == 0 { interrupted += 1 }
        }
        let sorted = producer.sorted()
        let median = sorted[sorted.count / 2]
        // The consumer's exit is printed, not asserted: AsyncStream ends the iteration itself, so
        // it measures the scheduler (87 ms once under a load average of 70), never the producer.
        print("CANCEL during the index search (\(Int(full * 1000)) ms when left alone): index actor free after the cancel, median \(String(format: "%.2f", median * 1000)) ms, p95 \(String(format: "%.2f", Measure.p95(producer) * 1000)) ms, worst \(String(format: "%.2f", (sorted.last ?? 0) * 1000)) ms; consumer exit worst \(String(format: "%.2f", consumerWorst * 1000)) ms")
        XCTAssertGreaterThan(interrupted, 0, "at least some cancellations landed inside the search (it takes \(full * 1000) ms)")
        if TestSupport.isThreadSanitizerActive {
            // Under Thread Sanitizer every hop is many times slower (46 ms median seen); the
            // 10 ms is a release figure, asserted by the plain debug and release runs.
            print("CANCEL under Thread Sanitizer: the 10 ms bound is reported, not asserted")
        } else {
            XCTAssertLessThan(median, 0.010, "the producer stops within 10 ms of the cancel at its next checkpoint (median of 40, \(median * 1000) ms)")
        }

        // The service is unharmed: the next query answers in full.
        let after = await TestSupport.final(service, query)
        XCTAssertEqual(TestSupport.ids(after), TestSupport.ids(complete))
    }

    func testTheScoringLoopChecksCancellation() async throws {
        let index = LexicalIndex()
        var corpus = RandomCorpus(seed: 77)
        let items = corpus.items(4_000)
        let service = CatalogService(index: index, configuration: TestSupport.configuration())
        await service.index(items)
        let prepared = SearchPipeline.prepare(
            heavyQuery(), configuration: TestSupport.configuration(), languages: ResolvedLanguages(active: "en"), session: TokenizerSession()
        )
        let request = SearchPipeline.request(for: prepared, profile: .default, configuration: TestSupport.configuration())
        // A task that is already cancelled cannot get past the first checkpoint.
        let task = Task { () -> Bool in
            await Task.yield()
            do {
                _ = try await index.search(request)
                return false
            } catch is CancellationError {
                return true
            } catch {
                return false
            }
        }
        task.cancel()
        let threw = await task.value
        XCTAssertTrue(threw, "Task.checkCancellation() runs inside the scoring loops")
    }

    func testCancellationAfterTheFinalSnapshotIsHarmless() async {
        let service = await TestSupport.indexedService(TestSupport.catalog)
        let task = Task { await TestSupport.final(service, "harbor") }
        let snapshot = await task.value
        task.cancel()
        XCTAssertEqual(snapshot?.isFinal, true)
        let again = await TestSupport.final(service, "harbor")
        XCTAssertEqual(TestSupport.ids(again), TestSupport.ids(snapshot))
    }

    /// Walking away from the stream cancels the producer: the encode in flight is cancelled (the
    /// stub records the moment its sleep threw), and the producer never goes on to ask for
    /// neighbours. Five attempts; the best producer-side latency is held to the 10 ms of 15.4 and
    /// the others are printed, because on a shared machine two scheduling hops can take longer.
    /// Without `onTermination` the encode sleeps out and `nearest` is called: both checks fail.
    func testCancellingTheConsumerCancelsTheProducerThroughOnTermination() async {
        let stub = StubSemantic()
        await stub.setDelay(seconds: 0.25)
        var configuration = TestSupport.configuration()
        configuration.semanticHardCap = 10
        let service = await TestSupport.indexedService(TestSupport.catalog, configuration: configuration, semantic: stub)
        var latencies: [TimeInterval] = []
        for attempt in 1...5 {
            let task = Task { () -> [SearchPhase] in
                var phases: [SearchPhase] = []
                for await snapshot in await service.results(for: CatalogQuery(text: "harbor"), trigger: .submit) {
                    phases.append(snapshot.phase)
                }
                return phases
            }
            // Wait for the semantic phase to be in flight, then walk away.
            let encoding = await eventually { await stub.encodeCalls == attempt }
            XCTAssertTrue(encoding)
            let cancelledAt = Date()
            task.cancel()
            let phases = await task.value
            XCTAssertEqual(phases, [.lexical])
            XCTAssertLessThan(Date().timeIntervalSince(cancelledAt), 0.5, "the consumer does not wait for the encode")
            // The producer's side, which the consumer's exit says nothing about.
            let cancelled = await eventually(timeout: 1) { await stub.encodeCancellations == attempt }
            XCTAssertTrue(cancelled, "the encode in flight was cancelled, not left to sleep out")
            if let at = await stub.lastCancellationAt { latencies.append(at.timeIntervalSince(cancelledAt)) }
        }
        let sorted = latencies.sorted()
        print("CANCEL consumer cancel to the producer's encode being cancelled: best \(String(format: "%.2f", (sorted.first ?? 0) * 1000)) ms, worst \(String(format: "%.2f", (sorted.last ?? 0) * 1000)) ms over \(sorted.count) attempts")
        XCTAssertEqual(sorted.count, 5)
        XCTAssertLessThan(sorted.first ?? .infinity, 0.010, "cancellation reaches the producer within 10 ms (15.4)")
        // Past the delay every encode would have ended: a producer that went on would have asked
        // for neighbours by now.
        try? await Task.sleep(nanoseconds: 400_000_000)
        let nearest = await stub.nearestCalls
        let encodes = await stub.encodeCalls
        XCTAssertEqual(nearest, 0, "no neighbour search after a cancel")
        XCTAssertEqual(encodes, 5, "no encode beyond the five that were cancelled")
    }

    func testANewerQueryCancelsThePriorOneBeforeAnyWorkStarts() async {
        let service = await TestSupport.indexedService(TestSupport.catalog, configuration: TestSupport.configuration(lexicalDebounce: 0.05))
        let first = await service.results(for: CatalogQuery(text: "harbor"))
        let second = await service.results(for: CatalogQuery(text: "temple"))
        var fromFirst: [CatalogSnapshot] = []
        for await snapshot in first { fromFirst.append(snapshot) }
        var fromSecond: [CatalogSnapshot] = []
        for await snapshot in second { fromSecond.append(snapshot) }
        XCTAssertTrue(fromFirst.isEmpty)
        XCTAssertEqual(fromSecond.count, 1)
        XCTAssertEqual(fromSecond.first?.query.text, "temple")
    }

    // MARK: Stale results

    /// Every snapshot a stream yields belongs to that stream's own query and generation, and once
    /// a newer query has been issued an older stream never yields again (specification 15.4: zero
    /// stale snapshots over 10,000 randomized query changes).
    ///
    /// One task issues the queries and reads every stream, so "the generation last requested" is
    /// a plain variable every delivered snapshot is checked against. The stub semantic channel
    /// parks each producer at its encode until the test releases it, so the interleaving is decided
    /// here, not by the scheduler: when a newer query is issued, the older producer is known to be
    /// parked inside its semantic phase, and releasing it afterwards is the moment a late snapshot
    /// of the superseded query would be produced if the engine let it through. The test before this
    /// one let a separate consumer compare each snapshot with its own stream only, which a stale
    /// snapshot satisfies (report #12).
    func testNoStaleSnapshotsOverRandomizedQuerySequences() async {
        let stub = StubSemantic()
        await stub.setGated(true)
        var corpus = RandomCorpus(seed: 2024)
        var configuration = TestSupport.configuration()
        configuration.semanticHardCap = 60  // The gate, not the cap, decides when an encode ends.
        let service = await TestSupport.indexedService(corpus.items(300), configuration: configuration, semantic: stub)

        let changes = 10_000
        var latest: UInt64 = 0
        var stale = 0
        var published = 0
        var finals = 0
        var superseded = 0
        var completed = 0
        var previousGeneration: UInt64 = 0
        var knownTicket: UInt64 = 0
        var parked: (iterator: AsyncStream<CatalogSnapshot>.Iterator, query: CatalogQuery, generation: UInt64, ticket: UInt64)?

        func receive(_ snapshot: CatalogSnapshot, of query: CatalogQuery, generation: UInt64, step: Int) {
            published += 1
            if snapshot.isFinal { finals += 1 }
            if snapshot.query != query || snapshot.generation != generation {
                stale += 1
                if stale == 1 { XCTFail("step \(step): a snapshot of generation \(snapshot.generation) «\(snapshot.query.text)» on the stream of generation \(generation) «\(query.text)»") }
            }
            if snapshot.generation != latest {
                stale += 1
                if stale == 1 { XCTFail("step \(step): a snapshot of generation \(snapshot.generation) delivered after generation \(latest) was requested") }
            }
        }

        for step in 0..<changes {
            let query = corpus.query()
            let stream = await service.results(for: query, trigger: step % 3 == 0 ? .submit : .typing)
            let generation = await service.generation
            XCTAssertGreaterThan(generation, previousGeneration, "generations only ever grow")
            previousGeneration = generation
            latest = generation

            // The previous producer was parked at its encode and has just been superseded. Let it
            // go (by ticket: its successor may already be parked behind it): a late snapshot of
            // its query would be produced now if the engine let it through.
            if var old = parked {
                parked = nil
                await stub.release(ticket: old.ticket)
                if let late = await old.iterator.next() {
                    stale += 1
                    if stale == 1 { XCTFail("step \(step): the superseded stream of generation \(old.generation) «\(old.query.text)» yielded a \(late.phase) snapshot after generation \(generation) was requested") }
                }
                superseded += 1
            }

            var iterator = stream.makeAsyncIterator()
            guard let lexical = await iterator.next() else {
                XCTFail("step \(step): no lexical snapshot for «\(query.text)»")
                continue
            }
            receive(lexical, of: query, generation: generation, step: step)
            // Queries the semantic phase skips are final at once; the others park at the gate.
            if lexical.isFinal { continue }
            XCTAssertEqual(lexical.phase, .lexical)
            let ticket = await stub.waitForParkedEncode(after: knownTicket)
            knownTicket = ticket
            // Sometimes let the query run to completion, sometimes type over it.
            if corpus.random.int(0..<8) < 3 {
                await stub.release(ticket: ticket)
                guard let semantic = await iterator.next() else {
                    XCTFail("step \(step): no semantic snapshot for «\(query.text)»")
                    continue
                }
                receive(semantic, of: query, generation: generation, step: step)
                XCTAssertEqual(semantic.phase, .semantic)
                XCTAssertTrue(semantic.isFinal)
                let end = await iterator.next()
                XCTAssertNil(end, "the stream ends after its final snapshot")
                completed += 1
            } else {
                parked = (iterator, query, generation, ticket)
            }
        }
        // The last query issued is never superseded: released, it must complete.
        if var last = parked {
            await stub.release(ticket: last.ticket)
            let semantic = await last.iterator.next()
            XCTAssertEqual(semantic?.isFinal, true, "the last query completes")
            if let semantic { receive(semantic, of: last.query, generation: last.generation, step: changes) }
        }

        XCTAssertEqual(stale, 0, "zero stale snapshots over \(changes) query changes")
        XCTAssertGreaterThan(published, changes)
        XCTAssertLessThanOrEqual(finals, changes)
        XCTAssertGreaterThan(superseded, changes / 2, "most queries were typed over while their producer was parked (\(superseded))")
        XCTAssertGreaterThan(completed, changes / 10, "some queries ran to completion (\(completed))")
        // How the engine suppressed the superseded producers is not asserted: the release usually
        // wins the race against the cancellation handler, so most of them leave the gate normally
        // and are stopped by the generation check (`isCurrent`) instead of at the gate.
        let cancellations = await stub.encodeCancellations
        print("STALE \(superseded) superseded producers, \(cancellations) cancelled at the gate, the rest stopped by the generation check; \(completed) completed")
    }

    /// The service-side half of "no stale results": a producer never yields after a newer query
    /// has been accepted. The stream of an older query is finished without another element.
    func testAnObsoleteProducerNeverYields() async {
        let stub = StubSemantic()
        await stub.setDelay(seconds: 0.05)
        var corpus = RandomCorpus(seed: 31)
        let service = await TestSupport.indexedService(corpus.items(200), semantic: stub)
        for _ in 0..<60 {
            let old = await service.results(for: CatalogQuery(text: "map round"), trigger: .submit)
            var iterator = old.makeAsyncIterator()
            // Take the lexical snapshot, so the producer is parked in the semantic phase.
            let lexical = await iterator.next()
            XCTAssertEqual(lexical?.phase, .lexical)
            XCTAssertEqual(lexical?.isFinal, false)
            // A newer query arrives.
            let newer = await service.results(for: CatalogQuery(text: "door"), trigger: .submit)
            // The old stream must end without the semantic snapshot it was working on.
            let late = await iterator.next()
            XCTAssertNil(late, "a snapshot was published after a newer query started")
            var phases: [SearchPhase] = []
            for await snapshot in newer { phases.append(snapshot.phase) }
            XCTAssertEqual(phases, [.lexical, .semantic])
        }
    }

    // MARK: Reentrancy

    func testNoDeadlockUnderReentrantCallsIntoTheService() async {
        var corpus = RandomCorpus(seed: 808)
        let items = corpus.items(1_500)
        let extra = corpus.items(400, prefix: "extra")
        let stub = StubSemantic()
        let service = await TestSupport.indexedService(items, semantic: stub)
        let queries = (0..<40).map { _ in corpus.query() }

        let finished = await withTimeout(60) {
            await withTaskGroup(of: Void.self) { group in
                for worker in 0..<12 {
                    group.addTask {
                        for step in 0..<40 {
                            switch (worker + step) % 9 {
                            case 0:
                                await service.index(Array(extra[(step * 7 % 380)..<(step * 7 % 380 + 20)]))
                            case 1:
                                await service.remove((0..<5).map { SearchableID("extra-\(($0 + step) % 400)") })
                            case 2:
                                _ = await service.suggestions(for: "ma", limit: 5)
                            case 3:
                                if let snapshot = await TestSupport.final(service, queries[step % queries.count]), let cursor = snapshot.nextCursor {
                                    _ = try? await service.page(after: cursor, generation: snapshot.generation)
                                }
                            case 4:
                                _ = await service.count
                                _ = await service.document(for: SearchableID("doc-\(step)"))
                            case 5:
                                await service.cancel()
                            case 6 where step % 20 == 0:
                                await service.setLocale(Locale(identifier: step % 40 == 0 ? "it" : "en"))
                            default:
                                for await _ in await service.results(for: queries[(worker * 3 + step) % queries.count], trigger: .submit) {}
                            }
                        }
                    }
                }
                await group.waitForAll()
            }
            return true
        }
        XCTAssertEqual(finished, true, "the mixed workload must finish: no deadlock, no lost continuation")

        // The service still answers, and its index is consistent.
        let snapshot = await TestSupport.final(service, "map")
        XCTAssertEqual(snapshot?.isFinal, true)
        let count = await service.count
        XCTAssertGreaterThanOrEqual(count, 1_500)
    }

    func testConcurrentUpsertsAndRemovalsLeaveAConsistentIndex() async {
        var corpus = RandomCorpus(seed: 55)
        let batches = (0..<16).map { corpus.items(60, prefix: "batch\($0)") }
        let service = CatalogService(index: LexicalIndex(), configuration: TestSupport.configuration())
        await withTaskGroup(of: Void.self) { group in
            for batch in batches {
                group.addTask { await service.index(batch) }
            }
            await group.waitForAll()
        }
        await withTaskGroup(of: Void.self) { group in
            for batch in 0..<8 {
                group.addTask { await service.remove((0..<60).map { SearchableID("batch\(batch)-\($0)") }) }
            }
            await group.waitForAll()
        }
        let count = await service.count
        XCTAssertEqual(count, 8 * 60)
        // Whatever order the mutations ran in, the result is the index of the surviving documents.
        let fresh = await TestSupport.indexedService(batches[8...].flatMap { $0 })
        for _ in 0..<30 {
            let query = corpus.query()
            let lhs = RankingFingerprint(await TestSupport.final(service, query))
            let rhs = RankingFingerprint(await TestSupport.final(fresh, query))
            XCTAssertEqual(lhs, rhs, query.text)
        }
    }

    // MARK: Bounded work

    /// The candidate cap, checked by the engine's own count of scored candidates: with 6,000
    /// matching documents exactly the limit is scored (2,000 by default, 50 when configured so).
    /// Without a cap the count would be 6,000; the fusion cap of 200 entries and the title-first
    /// admission, which the earlier version of this test relied on, hold with or without a
    /// candidate cap (C2-m06-tests-gates-13).
    func testTheCandidateCapAdmitsExactlyTheLimitWhenMoreDocumentsMatch() async throws {
        // 6,000 documents all contain "lantern": the candidate cap binds.
        let items: [AnySearchable<CatalogKind>] = (0..<6_000).map {
            Tool(id: String(format: "tool-%05d", $0), title: $0 % 3 == 0 ? "Lantern \($0)" : "Planner \($0)", text: "a lantern for the road")
        }.erased()
        let index = LexicalIndex()
        let service = CatalogService(index: index, configuration: TestSupport.configuration())
        await service.index(items)
        let prepared = SearchPipeline.prepare(
            CatalogQuery(text: "lantern"), configuration: TestSupport.configuration(), languages: ResolvedLanguages(active: "en"), session: TokenizerSession()
        )
        let response = try await index.search(SearchPipeline.request(for: prepared, profile: .default, configuration: TestSupport.configuration()))
        XCTAssertEqual(response.timings.candidates, 2_000, "exactly the default cap of 2,000 candidates is scored out of 6,000 that match")
        XCTAssertEqual(response.lexical.count, 200, "each channel brings at most 200 entries into fusion")
        // Candidates are admitted heaviest field first, so the capped set is the title matches.
        XCTAssertTrue(response.lexical.allSatisfy { Int($0.id.rawValue.dropFirst(5))! % 3 == 0 })

        var tight = TestSupport.configuration()
        tight.limits = SearchLimits(lexicalCandidates: 50, fusionEntriesPerChannel: 200)
        let capped = try await index.search(SearchPipeline.request(for: prepared, profile: .default, configuration: tight))
        XCTAssertEqual(capped.timings.candidates, 50, "exactly the configured cap is scored")
        XCTAssertEqual(capped.lexical.count, 50, "never more candidates than the limit")
    }

    func testPrefixExpansionIsCappedAtThirtyTwoTermsAndFuzzyAtEightPerToken() async {
        // 100 distinct terms share the prefix "lan"; 20 sit one edit from "lantxrn".
        var titles: [String] = (0..<100).map { "lan" + String(repeating: "a", count: $0 % 5) + "q\(Character(UnicodeScalar(97 + $0 % 26)!))" + String($0 / 26 == 0 ? "" : String(repeating: "z", count: $0 / 26)) }
        titles += (0..<20).map { "lant\(Character(UnicodeScalar(97 + $0)!))rn" }
        let items: [AnySearchable<CatalogKind>] = titles.enumerated().map { Tool(id: "t\($0)", title: $1, text: "x") }.erased()
        let service = await TestSupport.indexedService(items)
        var query = CatalogQuery(text: "lan")
        query.limit = 200
        let prefix = await TestSupport.final(service, query)
        XCTAssertEqual(prefix?.hits.count, 32, "prefix expansion of the final token is capped at 32 terms")

        var typo = CatalogQuery(text: "lantxrn ")
        typo.limit = 200
        let fuzzy = await TestSupport.final(service, typo)
        XCTAssertEqual(fuzzy?.hits.count, 8, "at most 8 candidates per token")
        XCTAssertTrue(fuzzy?.hits.allSatisfy { $0.channels == [.fuzzy] } ?? false)
    }
}

// MARK: - Deadlock guard

/// The race behind ``withTimeout(_:_:)``: whichever of the operation and the timer finishes first
/// resumes the one continuation and cancels the other. A hung operation is abandoned, not awaited.
actor TimeoutRace<T: Sendable> {
    private var continuation: CheckedContinuation<T?, Never>?
    private var work: Task<Void, Never>?
    private var timer: Task<Void, Never>?

    func start(_ continuation: CheckedContinuation<T?, Never>, seconds: TimeInterval, operation: @escaping @Sendable () async -> T) {
        self.continuation = continuation
        work = Task.detached { [self] in
            let value = await operation()
            await self.finish(value)
        }
        timer = Task.detached { [self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
            await self.finish(nil)
        }
    }

    private func finish(_ value: T?) {
        guard let continuation else { return }
        self.continuation = nil
        work?.cancel()
        timer?.cancel()
        continuation.resume(returning: value)
    }
}

/// Runs `operation` and gives up on it when it does not finish in time: a deadlock guard that
/// returns `nil` instead of hanging. The earlier guard raced the operation against a timer inside
/// a task group, which waits for every child: a lost continuation or a blocked thread in the
/// operation hung the test until the CI job timeout, the very hangs the guard was for
/// (C2-m06-tests-gates-12). Here the two race to resume one continuation and the loser is
/// cancelled; a hung operation is left behind, which a test process can afford.
func withTimeout<T: Sendable>(_ seconds: TimeInterval, _ operation: @escaping @Sendable () async -> T) async -> T? {
    let race = TimeoutRace<T>()
    return await withCheckedContinuation { continuation in
        Task { await race.start(continuation, seconds: seconds, operation: operation) }
    }
}
