import XCTest
import NaturalLanguage
import ZTronSearchFixtures
@testable import ZTronSearchEngine

/// Where the time of a locale rebuild and of an incremental upsert goes, phase by phase, on the
/// 100k-item reference corpus. A measurement for the fix report, not a gate: release build only,
/// `ZTRON_MEASURE=1 swift test -c release -Xswiftc -enable-testing --filter TextIndexMeasurements`.
final class TextIndexMeasurements: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ZTRON_MEASURE"] != nil, "a measurement for the report; run in a release build with ZTRON_MEASURE=1")
        #if DEBUG
        throw XCTSkip("measurements mean nothing in an unoptimized build")
        #endif
    }

    private func milliseconds(_ seconds: TimeInterval) -> String { String(format: "%.3f ms", seconds * 1000) }

    private func seconds(_ body: () async throws -> Void) async rethrows -> TimeInterval {
        let start = DispatchTime.now().uptimeNanoseconds
        try await body()
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
    }

    private func seconds(_ body: () throws -> Void) rethrows -> TimeInterval {
        let start = DispatchTime.now().uptimeNanoseconds
        try body()
        return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
    }

    /// The 1, 5 and 15 minute load averages, as `uptime` prints them; `getloadavg` exists on
    /// every Apple platform, so this test target still builds for the iOS Simulator.
    private func uptime() -> String {
        var loads = [Double](repeating: 0, count: 3)
        let count = getloadavg(&loads, 3)
        guard count == 3 else { return "load averages: unavailable" }
        return String(format: "load averages: %.2f %.2f %.2f", loads[0], loads[1], loads[2])
    }

    func test_measure_localeRebuildPhases() async throws {
        print("MEASURE uptime: \(uptime())")
        let items = SyntheticCorpus.combined(seed: 2026, count: PerformanceTests.itemCount)
        let english = PerformanceTests.configuration()
        let service = CatalogService(index: LexicalIndex(), configuration: english)
        await service.index(items)

        // 1. The items a locale change looks at again.
        var localized: [AnySearchable<CatalogKind>] = []
        let filter = seconds { localized = items.filter(CatalogService.isLocalized) }
        print("MEASURE filter localized items: \(milliseconds(filter)) for \(items.count) items, \(localized.count) localized")

        // 2. Projection under the new languages, as the service does it (chunks on the pool).
        let italianConfiguration = PerformanceTests.configuration(locale: "it")
        let italian = ResolvedLanguages(locale: italianConfiguration.locale, configuration: italianConfiguration)
        var documents: [SearchDocument] = []
        let projection = await seconds { documents = await service.project(localized, languages: italian).documents }
        print("MEASURE projection (service, chunked): \(milliseconds(projection)) for \(documents.count) documents")
        let serial = seconds { _ = CatalogService.project(localized, languages: italian, reporter: DiagnosticReporter(english)) }
        print("MEASURE projection (one thread): \(milliseconds(serial))")

        // 3. Tokenization: one thread, then the chunks of the segment builder.
        var words = 0
        let tokenizer = NLTokenizer(unit: .word)
        let floor = seconds {
            for document in documents {
                document.forEachSurface { surface in
                    tokenizer.string = surface.text
                    tokenizer.enumerateTokens(in: surface.text.startIndex..<surface.text.endIndex) { _, _ in words += 1; return true }
                }
            }
        }
        print("MEASURE NLTokenizer alone, one thread: \(milliseconds(floor)) for \(words) words")
        var batch = TokenizedBatch()
        let tokenize = seconds { batch = DocumentTokenizer.tokenize(documents) }
        print("MEASURE DocumentTokenizer.tokenize, one thread: \(milliseconds(tokenize)) (\(batch.terms.count) terms, \(batch.entries.count) entries)")
        let chunkSize = LexicalIndex.chunkRanges(count: documents.count).first?.count ?? documents.count
        var batches: [TokenizedBatch] = []
        let concurrent = await seconds { batches = await DocumentTokenizer.tokenizeConcurrently(documents, chunkSize: chunkSize) }
        print("MEASURE DocumentTokenizer.tokenizeConcurrently: \(milliseconds(concurrent)) in \(batches.count) chunks of \(chunkSize)")

        // 4. Segment building: one segment from every batch, then per chunk and a merge.
        var whole = Data()
        let buildWhole = seconds { whole = SegmentBuilder.build([batch]) }
        print("MEASURE SegmentBuilder.build, one batch: \(milliseconds(buildWhole)) (\(whole.count) bytes)")
        var chunks: [Data] = []
        let buildChunks = seconds { chunks = batches.map { SegmentBuilder.build([$0]) } }
        print("MEASURE SegmentBuilder.build per chunk, one thread: \(milliseconds(buildChunks))")
        let segments = try chunks.map { try IndexSegment(data: $0) }
        var merged = Data()
        let merge = seconds { merged = SegmentMerger.merge(segments.map { SegmentMerger.Input(segment: $0, tombstones: Bitset()) }) }
        print("MEASURE SegmentMerger.merge of \(segments.count) chunks: \(milliseconds(merge)) (\(merged.count) bytes)")
        let open = try seconds { _ = try IndexSegment(data: merged) }
        print("MEASURE IndexSegment open (table validation) of the merged segment: \(milliseconds(open))")

        // 5. The index actor's own path, end to end: what setLocale pays inside the index.
        let index = LexicalIndex()
        await index.upsert(await service.project(items, languages: ResolvedLanguages(locale: english.locale, configuration: english)).documents)
        await index.settle()
        let mutate = await seconds { await index.mutate(upserting: documents, removing: [], metadata: nil) }
        print("MEASURE LexicalIndex.mutate(upserting: \(documents.count) changed documents): \(milliseconds(mutate))")
        let settle = await seconds { await index.settle() }
        print("MEASURE merges after the mutation: \(milliseconds(settle))")

        // 6. The whole thing, as the performance test measures it.
        let rebuildIT = await seconds { await service.setLocale(Locale(identifier: "it")) }
        let rebuildDE = await seconds { await service.setLocale(Locale(identifier: "de")) }
        print("MEASURE setLocale it: \(milliseconds(rebuildIT)); de: \(milliseconds(rebuildDE)); allowed here \(milliseconds(ReferenceDevice.scaled(PerformanceBudget.localeRebuild)))")
        print("MEASURE uptime: \(uptime())")
    }

    func test_measure_incrementalUpsertPhases() async throws {
        print("MEASURE uptime: \(uptime())")
        let items = SyntheticCorpus.combined(seed: 2026, count: PerformanceTests.itemCount)
        let english = PerformanceTests.configuration()
        let languages = ResolvedLanguages(locale: english.locale, configuration: english)
        let index = LexicalIndex()
        let service = CatalogService(index: index, configuration: english)
        await service.index(items)
        await index.settle()

        let fresh = SyntheticCorpus(seed: 4711, count: 2_000).items.enumerated().map { offset, item -> AnySearchable<CatalogKind> in
            let id = SearchableID("new-\(offset)")
            if var tool = item.base as? Tool { tool.searchID = id; return AnySearchable(tool) }
            if var tip = item.base as? Tip { tip.searchID = id; return AnySearchable(tip) }
            if var map = item.base as? MapItem { map.searchID = id; return AnySearchable(map) }
            if var game = item.base as? Game { game.searchID = id; return AnySearchable(game) }
            if var image = item.base as? ImageItem { image.searchID = id; return AnySearchable(image) }
            return item
        }
        let documents = CatalogService.project(fresh, languages: languages, reporter: DiagnosticReporter(english)).documents

        // The pieces of one 100-document batch, one thread.
        var tokenize: TimeInterval = 0
        var build: TimeInterval = 0
        for start in stride(from: 0, to: documents.count, by: 100) {
            let slice = Array(documents[start..<(start + 100)])
            var batch = TokenizedBatch()
            tokenize += seconds { batch = DocumentTokenizer.tokenize(slice) }
            build += seconds { _ = SegmentBuilder.build([batch]) }
        }
        print("MEASURE per document: tokenize \(milliseconds(tokenize / Double(documents.count))), segment build \(milliseconds(build / Double(documents.count)))")

        // The index path: upserts of 100, then the merges they leave behind.
        var calls: [TimeInterval] = []
        let upserts = await seconds {
            for start in stride(from: 0, to: documents.count, by: 100) {
                calls.append(await seconds { await index.upsert(Array(documents[start..<(start + 100)])) })
            }
        }
        let settle = await seconds { await index.settle() }
        print("MEASURE upsert calls: \(milliseconds(upserts)) for \(documents.count) documents (p50 call \(milliseconds(Measure.p50(calls))), p95 \(milliseconds(Measure.p95(calls)))); merges after: \(milliseconds(settle))")
        print("MEASURE amortized per document: \(milliseconds((upserts + settle) / Double(documents.count))); allowed here \(milliseconds(ReferenceDevice.scaled(PerformanceBudget.upsertPerDocument)))")
        let shape = await index.segmentShape
        print("MEASURE segments after settle: \(shape)")
        print("MEASURE uptime: \(uptime())")
    }
}
