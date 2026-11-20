import XCTest
import ZTronSearchFixtures
@testable import ZTronSearchEngine

/// A gate a paused party waits at until the test opens it; the test can wait for the arrival.
actor PauseGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var arrivals: [CheckedContinuation<Void, Never>] = []
    private var unseenArrivals = 0

    func close() { isOpen = false }

    func open() {
        isOpen = true
        let resumed = waiters
        waiters = []
        for waiter in resumed { waiter.resume() }
    }

    /// The paused party: announces its arrival, then waits for the gate to open.
    func wait() async {
        unseenArrivals += 1
        let resumed = arrivals
        arrivals = []
        for arrival in resumed { arrival.resume() }
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    /// Returns once a party has arrived at the gate since the last call.
    func waitForArrival() async {
        if unseenArrivals == 0 {
            await withCheckedContinuation { arrivals.append($0) }
        }
        unseenArrivals -= 1
    }
}

/// Regression tests for the verification findings of the text pipeline, the lexical index, the
/// query planner and the scan engine (Verification/REPORT.md, cycles 1 and 2).
///
/// One method per finding, named after its id. Each asserts what the specification requires,
/// so it failed (or trapped) on the audited code (`cee4620`) and passes once the finding is fixed.
final class Findings_TextIndexTests: XCTestCase {
    // MARK: Fixtures

    /// A handful of documents with every kind of section content: filters, keywords, dates,
    /// Latin and CJK terms (words, bigrams, trigrams).
    private static let sample: [SearchDocument] = [
        SearchDocument(
            id: "apple", kind: "tool", language: "en", title: "Apple harbor tracker", text: "Track every apple in the frozen harbor.",
            keywords: ["apple", "harbor"], filters: [FilterRecord(key: "platform", value: "ios"), FilterRecord(key: "category", value: "trackers")],
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
        ),
        SearchDocument(
            id: "banana", kind: "map", language: "en", title: "Banana temple", text: "The temple layout with the mystery box.",
            filters: [FilterRecord(key: "platform", value: "mac")]
        ),
        SearchDocument(
            id: "cherry", kind: "tip", language: "en", title: "Cherry round", text: "Stay near the mystery box round thirty.",
            updatedAt: Date(timeIntervalSince1970: 1_799_000_000)
        ),
        SearchDocument(id: "tower", kind: "map", language: "ja", title: "東京タワーの地図", text: "東京タワーの入口と出口。"),
        SearchDocument(
            id: "image", kind: "image", language: "en", title: "Harbor at dawn", text: "A screenshot of the harbor.",
            keywords: ["harbor", "screenshot"], caption: "The lighthouse", ocrText: "DOCK 7 EXIT", localizedAlt: ["Porto all'alba"],
            filters: [FilterRecord(key: "platform", value: "ios")]
        ),
    ]

    private func request(_ text: String, phrases: [String] = [], constraints: HardConstraints = HardConstraints(), fuzzy: Bool = true) -> LexicalRequest {
        LexicalRequest(
            parsed: QueryParser.parse(text: text, phrases: phrases, language: "en", minimumFuzzyLength: 3, session: TokenizerSession()),
            constraints: constraints, profile: .default, limits: .default, fuzzyEnabled: fuzzy, minimumFuzzyLength: 3
        )
    }

    /// Overwrites one little-endian word of a fixed-width section.
    private func patch(_ data: inout Data, _ segment: IndexSegment, _ section: SegmentFormat.Section, word: Int, width: Int, value: UInt64) {
        let start = segment.sectionRange(section).lowerBound + word * width
        for byte in 0..<width {
            data[data.startIndex + start + byte] = UInt8(truncatingIfNeeded: value >> (8 * UInt64(byte)))
        }
    }

    /// Overwrites one entry of the section table in the header.
    private func patchSectionTable(_ data: inout Data, section: SegmentFormat.Section, offset: UInt64, length: UInt64) {
        let start = SegmentFormat.headerSize + section.rawValue * SegmentFormat.sectionEntrySize
        for byte in 0..<8 {
            data[data.startIndex + start + byte] = UInt8(truncatingIfNeeded: offset >> (8 * UInt64(byte)))
            data[data.startIndex + start + 8 + byte] = UInt8(truncatingIfNeeded: length >> (8 * UInt64(byte)))
        }
    }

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

    private func serialized(_ documents: [SearchDocument]) async -> Data {
        let index = LexicalIndex()
        await index.upsert(documents)
        return await index.serialized()
    }

    // MARK: C2-m01-text-index-03 — corrupt inner tables throw instead of trapping or misleading

    func test_C2_m01_text_index_03_corruptInnerTablesAreRejectedWhenTheSegmentOpens() async throws {
        let data = await serialized(Self.sample)
        let segment = try IndexSegment(data: data)
        XCTAssertEqual(segment.documentCount, Self.sample.count)
        let termBytes = segment.sectionRange(.termBytes).count
        let postingBytes = segment.sectionRange(.postings).count
        let storeBytes = segment.sectionRange(.storeBytes).count
        let filterRefs = segment.sectionRange(.documentFilters).count / 4
        let forwardBytes = segment.sectionRange(.forwardBytes).count

        // Every case passed the header check on the audited code: the first two trapped inside
        // `IndexSegment.init`, the others were accepted and crashed, hung or misled later.
        let cases: [(name: String, mutate: (inout Data) -> Void)] = [
            ("section offset UInt64.max", { self.patchSectionTable(&$0, section: .metadata, offset: .max, length: 0) }),
            ("section offset and length 2^62", { self.patchSectionTable(&$0, section: .metadata, offset: 1 << 62, length: 1 << 62) }),
            ("term offsets out of order", { self.patch(&$0, segment, .termOffsets, word: 0, width: 4, value: 5); self.patch(&$0, segment, .termOffsets, word: 1, width: 4, value: 0) }),
            ("term offsets past the term bytes", { self.patch(&$0, segment, .termOffsets, word: segment.termCount, width: 4, value: UInt64(termBytes + 1)) }),
            ("posting offsets out of order", { self.patch(&$0, segment, .postingOffsets, word: 1, width: 4, value: UInt64(postingBytes)); self.patch(&$0, segment, .postingOffsets, word: 2, width: 4, value: 0) }),
            ("posting offsets past the postings", { self.patch(&$0, segment, .postingOffsets, word: segment.termCount, width: 4, value: UInt64(postingBytes + 7)) }),
            ("store offset far past the store", { self.patch(&$0, segment, .storeOffsets, word: 0, width: 4, value: 0x7FFF_FFF0) }),
            ("store offsets out of order", { self.patch(&$0, segment, .storeOffsets, word: 1, width: 4, value: UInt64(storeBytes)); self.patch(&$0, segment, .storeOffsets, word: 2, width: 4, value: 1) }),
            ("id offsets out of order", { self.patch(&$0, segment, .idOffsets, word: 1, width: 4, value: 40); self.patch(&$0, segment, .idOffsets, word: 2, width: 4, value: 2) }),
            ("kind ordinal out of range", { self.patch(&$0, segment, .documentKinds, word: 0, width: 2, value: 0xFFFF) }),
            ("filter ordinal out of range", { self.patch(&$0, segment, .documentFilters, word: 0, width: 4, value: 0xFFFF_FFFF) }),
            ("filter offsets past the filter list", { self.patch(&$0, segment, .documentFilterOffsets, word: segment.documentCount, width: 4, value: UInt64(filterRefs + 1)) }),
            ("id hash entry past the documents", { self.patch(&$0, segment, .idHash, word: 0, width: 4, value: UInt64(segment.documentCount + 5)) }),
            ("id hash with no empty slot", { for slot in 0..<segment.idHashSlots { self.patch(&$0, segment, .idHash, word: slot, width: 4, value: 1) } }),
            ("trigram keys out of order", { self.patch(&$0, segment, .trigramKeys, word: 0, width: 8, value: .max) }),
            ("trigram offsets past the trigram postings", { self.patch(&$0, segment, .trigramOffsets, word: segment.trigramCount, width: 4, value: 1 << 31) }),
            ("forward offsets past the term lists", { self.patch(&$0, segment, .forwardOffsets, word: segment.documentCount, width: 4, value: UInt64(forwardBytes + 1)) }),
            ("forward offsets out of order", { self.patch(&$0, segment, .forwardOffsets, word: 1, width: 4, value: UInt64(forwardBytes)); self.patch(&$0, segment, .forwardOffsets, word: 2, width: 4, value: 0) }),
            ("total field length below the stored lengths", { for byte in 0..<8 { $0[$0.startIndex + 4 + 4 + 4 * 8 + byte] = 0 } }),
        ]
        for (name, mutate) in cases {
            var copy = data
            mutate(&copy)
            XCTAssertThrowsError(try IndexSegment(data: copy), name) { error in
                XCTAssertTrue(error is SearchError, "\(name): \(error)")
            }
        }
    }

    func test_C2_m01_text_index_03_aCorruptCachedFileIsDiscardedAtLoad() async throws {
        let data = await serialized(Self.sample)
        let segment = try IndexSegment(data: data)
        var copy = data
        patch(&copy, segment, .documentKinds, word: 0, width: 2, value: 0xFFFF)
        let directory = TestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("corrupt.ztsi")
        try copy.write(to: url)
        let index = LexicalIndex()
        do {
            try await index.load(from: url)
            XCTFail("a segment whose kind table is overrun must not load")
        } catch let error as SearchError {
            if case .corruptIndex = error {} else { XCTFail("expected corruptIndex, got \(error)") }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "the loader discards a file that fails to load")
        let count = await index.count
        XCTAssertEqual(count, 0)
    }

    /// Byte flips anywhere in a segment: whatever passes the open check must be readable without
    /// a trap or a hang, through every path that reads postings, term lists, ids and stores.
    func test_C2_m01_text_index_03_anAcceptedCorruptSegmentNeverTraps() async throws {
        let data = await serialized(Self.sample)
        let ids = Self.sample.map(\.id)
        let requests = [
            request("harbor"), request("mystery bo"), request("harbr tempel"), request("東京タ"),
            request("harbor", phrases: ["mystery box"]),
            request("", constraints: HardConstraints(kinds: ["map", "tool"], filters: ["platform": ["ios"]])),
            request("apple", constraints: HardConstraints(filters: ["platform": ["ios", "mac"]]), fuzzy: false),
        ]
        var generator = SeededGenerator(seed: 0x2026_1119)
        var accepted = 0
        for round in 0..<600 {
            var copy = data
            let position = data.startIndex + generator.index(below: data.count)
            switch round % 3 {
            case 0: copy[position] ^= UInt8(1 << generator.index(below: 8))
            case 1: copy[position] = 0xFF
            default: copy[position] = 0
            }
            guard let segment = try? IndexSegment(data: copy) else { continue }
            accepted += 1
            let index = LexicalIndex(segment: segment, metadata: IndexMetadata())
            for request in requests {
                _ = try? await index.search(request)
            }
            for id in ids {
                _ = await index.document(for: id)
                _ = await index.contains(id)
            }
            _ = await index.completions(of: "ha", limit: 4)
            _ = await index.allDocuments()
            await index.remove([ids[0]])
            await index.upsert([Self.sample[1]])
            await index.compact()
            _ = await index.serialized()
        }
        XCTAssertGreaterThan(accepted, 0, "payload corruption is not visible to the open check; those segments must still be safe to read")
    }

    // MARK: Report #21 (C1-s01-contracts-11, C2-m01-text-index-06) — canonically equivalent ids are one id

    func test_report_21_canonicallyEquivalentIDsAreOneIDToTheIndexAndToComparable() async {
        let composed = SearchableID("caf\u{00E9}")
        let decomposed = SearchableID("cafe\u{0301}")
        XCTAssertEqual(composed, decomposed)
        XCTAssertEqual(composed.hashValue, decomposed.hashValue)
        XCTAssertFalse(composed < decomposed, "Comparable must agree with ==")
        XCTAssertFalse(decomposed < composed, "Comparable must agree with ==")
        XCTAssertEqual(Array(composed.rawValue.utf8), Array(decomposed.rawValue.utf8), "one spelling, so byte-exact lookups find both")

        let index = LexicalIndex()
        await index.upsert([SearchDocument(id: decomposed, kind: "tool", title: "Espresso", text: "A ghost in the machine.")])
        let containsComposed = await index.contains(composed)
        XCTAssertTrue(containsComposed, "the index must find the id in its other spelling")
        let stored = await index.document(for: composed)
        XCTAssertNotNil(stored)
        await index.upsert([SearchDocument(id: composed, kind: "tool", title: "Espresso", text: "The same item, spelled in NFC.")])
        let count = await index.count
        XCTAssertEqual(count, 1, "the two spellings are one document")
        let hits = try? await index.search(request("espresso"))
        XCTAssertEqual(hits?.lexical.count, 1)
        await index.remove([decomposed])
        let afterRemoval = await index.count
        XCTAssertEqual(afterRemoval, 0, "a removal by the other spelling removes the document")

        // Both strategies agree, as section 9.1 rule 3 requires.
        let items: [AnySearchable<CatalogKind>] = [Tool(id: "cafe\u{0301}", title: "Espresso", text: "ghost")].erased()
        let indexed = await TestSupport.indexedService(items)
        await indexed.remove([composed])
        let scan = TestSupport.scanService(items)
        await scan.remove([composed])
        let indexedCount = await indexed.count
        let scanCount = await scan.count
        XCTAssertEqual(indexedCount, 0)
        XCTAssertEqual(scanCount, 0)
    }

    // MARK: C2-m01-text-index-09 — plans with more than 64 clauses keep their match bits

    func test_C2_m01_text_index_09_moreThan64ClausesKeepTheirMatchBits() async {
        // 86 distinct katakana in one run: the segmenter cuts it into a few long "words", none of
        // which is in any vocabulary, so every one falls back to its bigrams: far more than 64 clauses.
        let scalars = (0x30A1...0x30F6).map { Character(Unicode.Scalar($0)!) }
        let query = String(scalars)
        let bigrams = (0..<(scalars.count - 1)).map { String([scalars[$0], scalars[$0 + 1]]) }
        let parsed = QueryParser.parse(text: query, phrases: [], language: "ja", minimumFuzzyLength: 3, session: TokenizerSession())
        XCTAssertGreaterThan(parsed.clauses.flatMap(\.bigramFallback).count, 64, "the query must plan past 64 clauses")

        let items: [AnySearchable<CatalogKind>] = [
            MapItem(id: "head", title: bigrams.prefix(70).joined(separator: " "), text: "head", language: "ja"),
            MapItem(id: "tail", title: bigrams.suffix(2).joined(separator: " "), text: "tail", language: "ja"),
        ].erased()
        for service in [
            await TestSupport.indexedService(items, configuration: TestSupport.configuration(locale: "ja")),
            TestSupport.scanService(items, configuration: TestSupport.configuration(locale: "ja")),
        ] {
            let found = Set(TestSupport.ids(await TestSupport.final(service, query)))
            XCTAssertEqual(found, ["head", "tail"], "a document that matches only the clauses past the 64th must not be dropped")
        }
    }

    // MARK: C2-m01-text-index-08 — filter-only queries do not depend on merge history

    func test_C2_m01_text_index_08_filterOnlyPagesAreTheSameWhateverTheMergeHistory() async {
        var configuration = TestSupport.configuration()
        configuration.limits.lexicalCandidates = 50
        func tools(_ prefix: String, _ count: Int, platform: Platform) -> [AnySearchable<CatalogKind>] {
            (0..<count).map { AnySearchable(Tool(id: "\(prefix)\(String(format: "%03d", $0))", title: "\(prefix) tool", text: "x", filters: [.platform(platform)])) }
        }
        let early = tools("a", 20, platform: .ios)     // tier 2 (16...63 documents)
        let bulk = tools("m", 70, platform: .ios)      // tier 3 (64...255)
        var query = CatalogQuery(text: "", tokens: [.filter(.platform(.ios))])
        query.limit = 5
        let expected = ["a000", "a001", "a002", "a003", "a004"]

        let index = LexicalIndex()
        let service = CatalogService(index: index, configuration: configuration)
        await service.index(early)
        await service.index(bulk)
        await index.settle()
        let before = TestSupport.ids(await TestSupport.final(service, query))
        XCTAssertEqual(before, expected)

        // Three more tier-2 segments of documents the query does not match: the tier merges, the
        // merged segment sorts after the bulk one, and the admitted set must not change.
        for batch in 0..<3 {
            await service.index(tools("mac\(batch)-", 16, platform: .mac))
        }
        await index.settle()
        let after = TestSupport.ids(await TestSupport.final(service, query))
        XCTAssertEqual(after, expected, "the first page of a filter-only query must not depend on the segment order")

        let scan = TestSupport.scanService(early + bulk, configuration: configuration)
        await assertHits(scan, query, expected, "both strategies rank identically (section 9.1, rule 3)")
    }

    // MARK: C2-m01-text-index-12 — candidate admission visits the heaviest field first

    func test_C2_m01_text_index_12_heavierFieldsAreAdmittedFirstWhenTheCandidateCapIsReached() async {
        var configuration = TestSupport.configuration()
        configuration.limits.lexicalCandidates = 50
        var profile = RankingProfile.default
        profile.fieldWeights[.ocrText] = 50
        profile.fieldWeights[.title] = 0.01
        let titles: [AnySearchable<CatalogKind>] = (0..<100).map { AnySearchable(Tool(id: "t\(String(format: "%03d", $0))", title: "zeta tool", text: "plain")) }
        let ocr: [AnySearchable<CatalogKind>] = (0..<5).map {
            AnySearchable(ImageItem(id: "o\($0)", title: "picture", altText: "a picture", ocrText: "zeta"))
        }
        let expected = ["o0", "o1", "o2", "o3", "o4"]
        var query = CatalogQuery(text: "zeta ")
        query.limit = 5
        let indexed = await TestSupport.indexedService(titles + ocr, configuration: configuration, profile: profile)
        await assertHits(indexed, query, expected, "the matches of the heaviest field are admitted before the cap is reached")
        let scan = TestSupport.scanService(titles + ocr, configuration: configuration, profile: profile)
        await assertHits(scan, query, expected)
    }

    // MARK: C1-s03-engine-api-07 — the scan checks cancellation every 1,000 postings

    func test_C1_s03_engine_api_07_scanScoringChecksCancellationEveryThousandPostings() throws {
        let documents = (0..<3).map { document in
            SearchDocument(id: SearchableID("d\(document)"), kind: "tool", text: "alpha " + (0..<1_500).map { "w\($0)" }.joined(separator: " "))
        }
        let engine = ScanEngine(documents: documents, session: TokenizerSession())
        XCTAssertGreaterThan(engine.postingCount, 4_000)
        var checks = 0
        let response = try engine.search(request("alpha", fuzzy: false), session: TokenizerSession()) { checks += 1 }
        XCTAssertEqual(response.lexical.count, 3)
        XCTAssertGreaterThanOrEqual(checks, engine.postingCount / 1_000, "section 11 rule 4: a checkpoint at least every 1,000 postings")
    }

    // MARK: C1-s01-contracts-10 (remainder) — a record the schema cannot decode never matches

    func test_C1_s01_contracts_10_aFilterRecordUnknownToTheSchemaNeverMatches() async throws {
        // Section 4.1: typed cases are rebuilt with `Filter.init?(key:value:)`; a record this
        // build cannot rebuild is ignored. `platform=watch` is one: `Platform` has no such case.
        let unknown = FilterRecord(key: "platform", value: "watch")
        let adHoc = FilterRecord(key: "tier", value: "pro")
        let documents = [
            SearchDocument(id: "watch", kind: "tool", language: "en", title: "Watch tool", text: "x", filters: [unknown]),
            SearchDocument(id: "phone", kind: "tool", language: "en", title: "Phone tool", text: "y", filters: [FilterRecord(key: "platform", value: "ios"), adHoc]),
        ]
        let watchQuery = CatalogQuery(text: "", tokens: [.filter(.string(key: "platform", value: "watch"))])
        let tierQuery = CatalogQuery(text: "", tokens: [.filter(.string(key: "tier", value: "pro"))])
        XCTAssertFalse(HardConstraints(watchQuery).allows(kind: "tool", filters: [unknown]), "an unknown stored record is ignored, so nothing satisfies the key")
        XCTAssertTrue(HardConstraints(tierQuery).allows(kind: "tool", filters: [adHoc]), "an ad-hoc record the schema does decode still matches")

        let index = LexicalIndex()
        await index.upsert(documents)
        let indexed = CatalogService(index: index, configuration: TestSupport.configuration())
        await assertHits(indexed, watchQuery, [], "indexed: the stored record is unknown to this build")
        await assertHits(indexed, tierQuery, ["phone"])

        let engine = ScanEngine(documents: documents, session: TokenizerSession())
        let scanned = try engine.search(request("", constraints: HardConstraints(watchQuery)), session: TokenizerSession())
        XCTAssertEqual(scanned.lexical.map(\.id.rawValue), [], "scan: the same")
    }

    // MARK: C1-s01-contracts-03 — two-character CJK words across segmenters

    func test_C1_s01_contracts_03_twoCharacterCJKTitlesAreFoundUnderAnotherCJKSegmenter() async {
        // A Japanese title in a Chinese engine, and a Chinese title in a Japanese engine: the
        // query is segmented into single characters, the field was indexed as one word.
        let japanese: [AnySearchable<CatalogKind>] = [
            MapItem(id: "ja-map", title: "地図", text: "x", language: "ja"),
            MapItem(id: "ja-chest", title: "宝箱", text: "y", language: "ja"),
        ].erased()
        for service in [
            await TestSupport.indexedService(japanese, configuration: TestSupport.configuration(locale: "zh_CN")),
            TestSupport.scanService(japanese, configuration: TestSupport.configuration(locale: "zh_CN")),
        ] {
            await assertHits(service, "地図", ["ja-map"], "Japanese title under a Simplified Chinese engine")
            await assertHits(service, "宝箱", ["ja-chest"])
        }
        let chinese: [AnySearchable<CatalogKind>] = [
            MapItem(id: "zh-map", title: "地图", text: "x", language: "zh-Hans"),
            MapItem(id: "tw-map", title: "地圖", text: "y", language: "zh-Hant"),
        ].erased()
        for service in [
            await TestSupport.indexedService(chinese, configuration: TestSupport.configuration(locale: "ja")),
            TestSupport.scanService(chinese, configuration: TestSupport.configuration(locale: "ja")),
        ] {
            await assertHits(service, "地图", ["zh-map"], "Simplified title under a Japanese engine")
            await assertHits(service, "地圖", ["tw-map"], "Traditional title under a Japanese engine")
        }
        let simplified = await TestSupport.indexedService(chinese, configuration: TestSupport.configuration(locale: "zh_CN"))
        await assertHits(simplified, "地圖", ["tw-map"], "Traditional title under a Simplified engine")
        await assertHits(simplified, "地图", ["zh-map"], "same-language queries keep working")
    }

    // MARK: C1-s01-contracts-05 — script and regional variants reach localizedAlt

    func test_C1_s01_contracts_05_variantsOfTheActiveLanguageAreSecondaryLanguages() async {
        XCTAssertEqual(ResolvedLanguages(active: "pt-PT", secondary: ["pt-PT", "pt-BR"]).secondary, ["pt-BR"])
        XCTAssertEqual(ResolvedLanguages(active: "sr-Cyrl-RS", secondary: ["sr-Cyrl-RS", "sr-Latn-RS"]).secondary, ["sr-Latn-RS"])
        XCTAssertEqual(ResolvedLanguages(active: "zh-Hans-CN", secondary: ["zh-Hans-CN", "zh-Hant-TW"]).secondary, ["zh-Hant-TW"])
        XCTAssertEqual(ResolvedLanguages(active: "it-IT", secondary: ["it-IT", "ja-JP", "en-GB", "ja-JP"]).secondary, ["ja-JP", "en-GB"], "repeats are still dropped")

        let stop = MapItem(
            id: "stop", title: "Bus stop", text: "Where the bus halts.",
            localizations: [
                "pt-PT": SearchLocalization(title: "Paragem de autocarro"),
                "pt-BR": SearchLocalization(title: "Ponto de ônibus"),
            ]
        )
        let configuration = TestSupport.configuration(locale: "pt_PT", secondary: .explicit(["pt-BR"]))
        let document = SearchProjector(languages: ResolvedLanguages(locale: configuration.locale, configuration: configuration)).project(stop)
        XCTAssertEqual(document.title, "Paragem de autocarro")
        XCTAssertTrue(document.localizedAlt.contains("Ponto de ônibus"), "the other variant's surface feeds localizedAlt: \(document.localizedAlt)")
        XCTAssertEqual(document.languages.localizedAlt[document.localizedAlt.firstIndex(of: "Ponto de ônibus") ?? 0], "pt-BR")
        for service in [
            await TestSupport.indexedService([stop].erased(), configuration: configuration),
            TestSupport.scanService([stop].erased(), configuration: configuration),
        ] {
            let hit = await TestSupport.final(service, "onibus")
            XCTAssertEqual(TestSupport.ids(hit), ["stop"], "a query typed in the second installed variant still hits (section 5, rule 3)")
            XCTAssertEqual(hit?.hits.first?.matchedField, .localizedAlt)
            XCTAssertEqual(hit?.hits.first?.matchedLanguage, "pt-BR")
        }

        let library = MapItem(id: "library", title: "Library", text: "x", localizations: ["zh-Hant": SearchLocalization(title: "圖書館")])
        let traditional = TestSupport.configuration(locale: "zh_CN", secondary: .explicit(["zh-Hant-TW"]))
        let projected = SearchProjector(languages: ResolvedLanguages(locale: traditional.locale, configuration: traditional)).project(library)
        XCTAssertTrue(projected.localizedAlt.contains("圖書館"), "\(projected.localizedAlt)")
    }

    // MARK: C1-s01-contracts-08 — the fallback chain follows Apple's rules across scripts

    func test_C1_s01_contracts_08_theFallbackChainDoesNotCrossScripts() {
        // Apple's matcher never answers a Simplified localization for a Traditional preference,
        // nor Latin Serbian for Cyrillic; regions do cross.
        XCTAssertEqual(LanguageTag.chain(available: ["zh-Hans"], preference: "zh-Hant-TW"), [])
        XCTAssertEqual(LanguageTag.chain(available: ["zh-Hans"], preference: "zh-HK"), [])
        XCTAssertEqual(LanguageTag.chain(available: ["zh-Hant"], preference: "zh-CN"), [])
        XCTAssertEqual(LanguageTag.chain(available: ["sr-Latn"], preference: "sr-Cyrl-RS"), [])
        XCTAssertEqual(LanguageTag.chain(available: ["sr"], preference: "sr-Latn-RS"), [])
        XCTAssertEqual(LanguageTag.chain(available: ["zh", "zh-Hant"], preference: "zh-Hant-TW"), ["zh-Hant"], "the bare entry is Simplified, not a fallback for Traditional")
        XCTAssertEqual(LanguageTag.chain(available: ["zh"], preference: "zh-CN"), ["zh"])
        XCTAssertEqual(LanguageTag.chain(available: ["sr"], preference: "sr-Cyrl-RS"), ["sr"])
        XCTAssertEqual(LanguageTag.chain(available: ["pt-BR"], preference: "pt-PT"), ["pt-BR"])
        XCTAssertEqual(LanguageTag.chain(available: ["de", "it", "it-CH", "ja"], preference: "it-CH"), ["it-CH", "it"])
        XCTAssertEqual(LanguageTag.chain(available: ["de", "it", "ja"], preference: "it-IT"), ["it"])
        XCTAssertEqual(LanguageTag.chain(available: ["en-GB"], preference: "en-US"), ["en-GB"])

        let map = MapItem(id: "map", title: "Map", text: "x", localizations: ["zh-Hans": SearchLocalization(title: "地图")])
        let taiwan = SearchProjector.project(map, locale: Locale(identifier: "zh_TW"))
        XCTAssertEqual(taiwan.title, "Map", "the base surface is the fallback when only another script is localized")
        XCTAssertEqual(taiwan.languages.title, "en")
        let china = SearchProjector.project(map, locale: Locale(identifier: "zh_CN"))
        XCTAssertEqual(china.title, "地图")
    }

    // MARK: C1-s01-contracts-09 — shadowed base surfaces follow the secondary-language policy

    func test_C1_s01_contracts_09_shadowedBaseSurfacesFeedLocalizedAltOnlyUnderThePolicy() async {
        let harbor = MapItem(
            id: "harbor", title: "Frozen Harbor", text: "Layout of the harbor.",
            localizations: [
                "it": SearchLocalization(title: "Porto Ghiacciato", text: "Mappa del porto."),
                "ja": SearchLocalization(title: "凍った港", text: "港の地図。"),
            ]
        )
        func project(_ languages: ResolvedLanguages) -> SearchDocument { SearchProjector(languages: languages).project(harbor) }

        let none = project(ResolvedLanguages(active: "it"))
        XCTAssertEqual(none.title, "Porto Ghiacciato")
        XCTAssertEqual(none.localizedAlt, [], "SecondaryLanguages.none: no secondary language, and the base surface is only a fallback (section 5)")

        let japanese = project(ResolvedLanguages(active: "it", secondary: ["ja"]))
        XCTAssertEqual(japanese.localizedAlt, ["凍った港", "港の地図。"], "only the secondary language's surfaces")
        XCTAssertEqual(japanese.languages.localizedAlt, ["ja", "ja"])

        let british = project(ResolvedLanguages(active: "it-IT", secondary: ["en-GB"]))
        XCTAssertEqual(british.localizedAlt, ["Frozen Harbor", "Layout of the harbor."], "the base surface is a second installed language's surface here")
        XCTAssertEqual(british.languages.localizedAlt, ["en", "en"])

        let all = project(ResolvedLanguages(active: "it", includesAllLanguages: true))
        XCTAssertEqual(Set(all.localizedAlt), ["Frozen Harbor", "Layout of the harbor.", "凍った港", "港の地図。"])

        let italian = await TestSupport.indexedService([harbor].erased(), configuration: TestSupport.configuration(locale: "it"))
        await assertHits(italian, "porto ghiacciato", ["harbor"])
        await assertHits(italian, "frozen harbor", [], "under .none the shadowed base is not indexed")
    }

    // MARK: C2-m01-text-index-10 — the dotless-i step is kept, and here is why

    func test_C2_m01_text_index_10_theBareRecipeBreaksTurkishQueriesSoTheDotlessIStepStays() {
        // The specification's recipe alone (NFKC, then folding) leaves U+0131 in place, so under
        // a Turkish locale the title "İstanbul" and the typed "istanbul" fold apart, and under any
        // other locale "IŞIK" and "ışık" do. The engine's one extra step makes them agree.
        let turkish = Locale(identifier: "tr")
        let english = Locale(identifier: "en")
        func recipe(_ string: String, _ locale: Locale) -> String {
            string.precomposedStringWithCompatibilityMapping.folding(options: SearchNormalizer.foldingOptions, locale: locale)
        }
        XCTAssertNotEqual(recipe("İstanbul", turkish), recipe("istanbul", turkish), "the bare recipe is incoherent for Turkish")
        XCTAssertNotEqual(recipe("IŞIK", english), recipe("ışık", english))
        XCTAssertEqual(SearchNormalizer.normalize("İstanbul", locale: turkish), SearchNormalizer.normalize("istanbul", locale: turkish))
        XCTAssertEqual(SearchNormalizer.normalize("IŞIK", locale: english), SearchNormalizer.normalize("ışık", locale: english))
        // Everything else is exactly the recipe.
        for (string, locale) in [("Résumé", english), ("Straße", english), ("ＡＢＣ", english), ("Ångström", turkish), ("ﬁne", english)] {
            XCTAssertEqual(SearchNormalizer.normalize(string, locale: locale), recipe(string, locale), string)
        }
    }

    // MARK: C2-m01-text-index-11 — queries overlap a locale rebuild and never wait for it

    /// A database context re-reads its rows through the connection on a locale change, and the
    /// gated fake holds that read open, so the rebuild is demonstrably in progress while the
    /// queries below are answered: from the old index, without waiting. No sleep decides
    /// anything; a watchdog only turns a hang into a failure.
    func test_C2_m01_text_index_11_queriesAreAnsweredFromTheOldIndexWhileTheRebuildIsHeldOpen() async throws {
        let base = FakeSearchDatabaseConnection()
        await base.createTable("maps", columns: ["id", "title_key", "body"])
        await base.insert(into: "maps", rows: [
            ["id": .int(1), "title_key": .text("map.harbor"), "body": .text("Layout of the harbor.")],
            ["id": .int(2), "title_key": .text("map.temple"), "body": .text("The temple layout.")],
        ])
        let gated = GatedConnection(base: base)
        let resolver = FakeLocalizedStringResolver(
            languageOrder: ["en", "it"],
            strings: ["en": ["map.harbor": "Frozen Harbor", "map.temple": "Sunken Temple"], "it": ["map.harbor": "Porto Ghiacciato", "map.temple": "Tempio Sommerso"]],
            table: "Maps"
        )
        let source = SearchTableSource<CatalogSchema>(
            table: .identifier("maps"), id: .column("id"), kind: .map,
            fields: [
                SearchStringField(role: .title, expression: .column("title_key"), encoding: .localizedKey(table: "Maps", bundle: .main)),
                SearchStringField(role: .text, expression: .column("body"), encoding: .literal(language: "en")),
            ]
        )
        let service = CatalogService(
            context: SearchContext(id: "maps", sources: [.database(gated, [source])], strategy: .indexed, localizedStrings: resolver, indexStorage: .inMemory),
            configuration: TestSupport.configuration(locale: "en")
        )
        await service.waitUntilReady()
        await assertHits(service, "frozen", ["maps#1"])
        await assertHits(service, "porto", [])

        await gated.closeGate()
        let reads = await gated.reads
        async let rebuild: Void = service.setLocale(Locale(identifier: "it"))
        await gated.waitForRead(after: reads)
        // From here the rebuild sits inside its held read. If a query waited for it, the loop
        // below would hang; the watchdog then opens the gate and the test fails on `fired`.
        let watchdog = Task { () -> Bool in
            do {
                try await Task.sleep(nanoseconds: 20_000_000_000)
            } catch {
                return false
            }
            await gated.openGate()
            return true
        }
        for _ in 0..<5 {
            await assertHits(service, "frozen", ["maps#1"], "answered from the old index while the rebuild is held")
            await assertHits(service, "porto", [], "the new index is not in place before the swap")
        }
        watchdog.cancel()
        let fired = await watchdog.value
        XCTAssertFalse(fired, "a query waited for the rebuild")
        let languagesDuring = await service.resolvedLanguages
        XCTAssertEqual(languagesDuring.active, "en", "the generation changes at the swap, not before")

        await gated.openGate()
        await rebuild
        let languagesAfter = await service.resolvedLanguages
        XCTAssertEqual(languagesAfter.active, "it")
        await assertHits(service, "porto", ["maps#1"], "the new index answers after the swap")
        await assertHits(service, "tempio", ["maps#2"])
    }

    // MARK: Performance (C2-m06-tests-gates-02, C2-m01-text-index-02) — parallel builds stay byte-identical

    /// The index builds a large batch in parallel chunks and merges them; the result must be,
    /// byte for byte, the segment one build of all the documents gives, whatever the core count.
    func test_performance_aChunkedParallelBuildIsByteIdenticalToOneBuild() async throws {
        var corpus = RandomCorpus(seed: 31)
        let items = corpus.items(3_000)
        let configuration = TestSupport.configuration(locale: "it", secondary: .explicit(["de", "ja"]))
        let languages = ResolvedLanguages(locale: configuration.locale, configuration: configuration)
        let documents = CatalogService.project(items, languages: languages, reporter: DiagnosticReporter(configuration)).documents
        XCTAssertGreaterThan(LexicalIndex.chunkRanges(count: documents.count).count, 1, "the batch is cut into chunks")

        let index = LexicalIndex()
        await index.upsert(documents)
        // `serialized()` writes the index's (empty) metadata; the direct build gets the same.
        let chunked = try IndexSegment(data: await index.serialized())
        let single = try IndexSegment(data: SegmentBuilder.build([DocumentTokenizer.tokenize(documents)], metadata: IndexMetadata()))
        for section in SegmentFormat.Section.allCases {
            XCTAssertEqual(chunked.sectionRange(section).count, single.sectionRange(section).count, "section \(section)")
        }
        XCTAssertTrue(chunked.data == single.data, "the merged chunks differ from one build")

        // A replacement of every document under another locale (what a locale change does)
        // compares in parallel and marks the old versions while the new segment is built.
        let german = ResolvedLanguages(locale: Locale(identifier: "de"), configuration: configuration)
        let replaced = CatalogService.project(items, languages: german, reporter: DiagnosticReporter(configuration)).documents
        await index.replaceAll(with: replaced, metadata: IndexMetadata(localeTag: "de"))
        await index.settle()
        let count = await index.count
        XCTAssertEqual(count, documents.count)
        // Documents without a German or Italian localization did not change, so they stay in the
        // first segment: the bytes differ from a fresh build by layout alone, the answers may not.
        let fresh = LexicalIndex()
        await fresh.upsert(replaced)
        for text in ["mystery box", "harbor", "東京", "frozen temple", "weapon mk2", "survi", "calculator damage"] {
            let rebuilt = try await index.search(request(text))
            let direct = try await fresh.search(request(text))
            XCTAssertEqual(rebuilt.lexical.map(\.id), direct.lexical.map(\.id), text)
            XCTAssertEqual(rebuilt.lexical.map(\.score), direct.lexical.map(\.score), text)
            XCTAssertEqual(rebuilt.fuzzy.map(\.id), direct.fuzzy.map(\.id), text)
            XCTAssertEqual(rebuilt.fuzzy.map(\.score), direct.fuzzy.map(\.score), text)
        }
    }

    // MARK: - Second verification (TWO_LENS_VERIFICATION_2026-11-20)

    // MARK: D134 — payload corruption the open check cannot see is caught where it is read

    func test_D134_offsetTablesAndAFullIDTableAreRejectedAtOpen() async throws {
        let data = await serialized(Self.sample)
        let segment = try IndexSegment(data: data)
        // The finder's open-time probe: two offsets far past their sections and a full id table.
        var copy = data
        patch(&copy, segment, .idOffsets, word: 1, width: 4, value: 0x7FFF_FFF0)
        XCTAssertThrowsError(try IndexSegment(data: copy), "idOffsets[1] far past the id bytes")
        copy = data
        patch(&copy, segment, .postingOffsets, word: 1, width: 4, value: 0x7FFF_FFF0)
        XCTAssertThrowsError(try IndexSegment(data: copy), "postingOffsets[1] far past the postings")
        copy = data
        for slot in 0..<segment.idHashSlots { patch(&copy, segment, .idHash, word: slot, width: 4, value: 1) }
        XCTAssertThrowsError(try IndexSegment(data: copy), "an id table without an empty slot would make every miss loop forever")
    }

    func test_D134_aPostingNamingADocumentPastTheSegmentThrowsInsteadOfReadingOutOfBounds() async throws {
        let data = await serialized(Self.sample)
        let segment = try IndexSegment(data: data)
        let payloadStart = segment.withView { view -> Int in
            let term = view.find("harbor")!
            return view.postingRange(term: term, field: SearchField.title.ordinal)!.start
        }
        let position = segment.sectionRange(.postings).lowerBound + payloadStart
        // A first gap of documentCount + 1 names ordinal documentCount; a first gap of 0 names -1.
        for gap in [UInt8(segment.documentCount + 1), 0] {
            var copy = data
            copy[copy.startIndex + position] = gap
            let corrupt = try IndexSegment(data: copy)
            let index = LexicalIndex(segment: corrupt, metadata: IndexMetadata())
            do {
                _ = try await index.search(request("harbor", fuzzy: false))
                XCTFail("a posting past the documents must be reported, gap \(gap)")
            } catch let error as SearchError {
                if case .corruptIndex = error {} else { XCTFail("expected corruptIndex, got \(error)") }
            }
            // The other paths over the same list survive it too.
            _ = try? await index.search(request("harbor tempel"))
            await index.remove(["apple"])
            await index.compact()
        }
    }

    func test_D134_trigramRunsNamingTermsPastTheVocabularyAreIgnored() async throws {
        let data = await serialized(Self.sample)
        let segment = try IndexSegment(data: data)
        var copy = data
        for position in segment.sectionRange(.trigramPostings) {
            copy[copy.startIndex + position] = 0x7F
        }
        let corrupt = try IndexSegment(data: copy)
        let index = LexicalIndex(segment: corrupt, metadata: IndexMetadata())
        // Every trigram run now names ordinals far past the vocabulary: the fuzzy channel finds
        // nothing through them and nothing is written outside its scratch tables.
        let response = try await index.search(request("harbr"))
        XCTAssertTrue(response.fuzzyRan)
        XCTAssertTrue(response.fuzzy.isEmpty)
        await index.compact()
        let count = await index.count
        XCTAssertEqual(count, Self.sample.count)
    }

    // MARK: D148 — untrusted lengths and counts never reach a trapping conversion

    func test_D148_hugeVarintLengthsInTheMetadataAndTheStoreThrowInsteadOfTrapping() async throws {
        let index = LexicalIndex()
        await index.upsert(Self.sample)
        await index.setMetadata(IndexMetadata(localeTag: "en-US", secondaryLanguages: ["it"], embeddingModelID: "model"))
        let data = await index.serialized()
        let segment = try IndexSegment(data: data)
        XCTAssertEqual(segment.metadata?.localeTag, "en-US")

        // A ten-byte varint of 2^63 as the locale tag's length.
        var copy = data
        let metadata = segment.sectionRange(.metadata).lowerBound
        for byte in 0..<9 { copy[copy.startIndex + metadata + byte] = 0x80 }
        copy[copy.startIndex + metadata + 9] = 0x01
        XCTAssertThrowsError(try IndexSegment(data: copy)) { error in XCTAssertTrue(error is SearchError, "\(error)") }

        // The same value as the keyword count of a stored document: the record decodes to nothing.
        let (recordStart, countOffset) = segment.withView { view -> (Int, Int) in
            let ordinal = view.ordinal(ofID: "apple")!
            let store = view.storeBuffer(ordinal)
            var reader = ByteReader(store)
            _ = try? reader.string()          // id
            _ = try? reader.string()          // kind
            _ = try? reader.optionalString()  // language
            _ = try? reader.optionalString()  // title
            _ = try? reader.string()          // text
            return (store.baseAddress! - view.base - segment.sectionRange(.storeBytes).lowerBound, reader.offset)
        }
        copy = data
        let position = segment.sectionRange(.storeBytes).lowerBound + recordStart + countOffset
        for byte in 0..<9 { copy[copy.startIndex + position + byte] = 0x80 }
        copy[copy.startIndex + position + 9] = 0x01
        let corrupt = try IndexSegment(data: copy)
        let reopened = LexicalIndex(segment: corrupt, metadata: IndexMetadata())
        let stored = await reopened.document(for: "apple")
        XCTAssertNil(stored, "a record with an impossible count cannot be decoded, and must not trap")
        let others = await reopened.document(for: "banana")
        XCTAssertNotNil(others)
    }

    // MARK: D136 — admission follows what a document can score, never its storage position

    private func filler(_ index: Int) -> AnySearchable<CatalogKind> {
        // "harbor" once in a long text: a low BM25F score for the query `harbor`.
        let text = "harbor " + (0..<40).map { "filler\($0 % 7) word\($0 % 11)" }.joined(separator: " ")
        return AnySearchable(Tool(id: String(format: "doc-%04d", index), title: "Item \(index)", text: text))
    }

    func test_D136_theBestMatchIsAdmittedWhateverTheSegmentLayout() async {
        var configuration = TestSupport.configuration()
        configuration.limits.lexicalCandidates = 50
        let best = AnySearchable<CatalogKind>(Tool(id: "best", title: "Best", text: "harbor"))
        let fillers = (0..<80).map(filler)
        // Fresh: everything in one upsert, the best document first. Incremental: the same live
        // documents, the best one upserted afterwards, into a later segment.
        let fresh = await TestSupport.indexedService([best] + fillers, configuration: configuration)
        let incremental = await TestSupport.indexedService(fillers, configuration: configuration)
        await incremental.index([best])
        let scan = TestSupport.scanService([best] + fillers, configuration: configuration)
        let query = CatalogQuery(text: "harbor ")
        let freshIDs = TestSupport.ids(await TestSupport.final(fresh, query))
        let incrementalIDs = TestSupport.ids(await TestSupport.final(incremental, query))
        let scanIDs = TestSupport.ids(await TestSupport.final(scan, query))
        XCTAssertEqual(freshIDs.first, "best")
        XCTAssertEqual(scanIDs.first, "best")
        XCTAssertEqual(incrementalIDs.first, "best", "same live documents, same query: the best match must not depend on the layout")
        XCTAssertEqual(incrementalIDs, freshIDs, "the admitted set is the same whatever the upsert history")
    }

    // MARK: D38 — the lexical list is the same with and without the fuzzy channel

    func test_D38_fuzzyCorrectionsNeverPushExactMatchesOutOfTheLexicalList() async throws {
        // 120 titles hold "man", a one-edit neighbour of the typed "map"; 30 texts hold "map".
        var documents = (0..<120).map { SearchDocument(id: SearchableID("man-\($0)"), kind: "tool", title: "man \($0)", text: "plain text") }
        documents += (0..<30).map { SearchDocument(id: SearchableID("map-\($0)"), kind: "tool", title: "item \($0)", text: "a map of the area") }
        let index = LexicalIndex()
        await index.upsert(documents)
        var limits = SearchLimits()
        limits.lexicalCandidates = 100
        func request(fuzzy: Bool) -> LexicalRequest {
            LexicalRequest(
                parsed: QueryParser.parse(text: "map ", phrases: [], language: "en", minimumFuzzyLength: 3, session: TokenizerSession()),
                constraints: HardConstraints(), profile: .default, limits: limits, fuzzyEnabled: fuzzy, minimumFuzzyLength: 3
            )
        }
        let withFuzzy = try await index.search(request(fuzzy: true))
        let withoutFuzzy = try await index.search(request(fuzzy: false))
        XCTAssertTrue(withFuzzy.fuzzyRan)
        XCTAssertEqual(withFuzzy.lexical.map(\.id), withoutFuzzy.lexical.map(\.id), "section 7: the channels are independent")
        XCTAssertEqual(withFuzzy.lexical.map(\.score), withoutFuzzy.lexical.map(\.score))
        XCTAssertEqual(withFuzzy.lexical.count, 30, "every document that holds the typed word is in the lexical list")
        XCTAssertEqual(withFuzzy.fuzzy.count, min(limits.fusionEntriesPerChannel, 100), "the corrections take the slots the exact matches leave")
    }

    // MARK: D152 — filter-only lists do not depend on storage order

    func test_D152_matchAllListsAreTheSameForEveryUpsertHistory() async {
        var configuration = TestSupport.configuration()
        configuration.limits.lexicalCandidates = 50
        let all = (0..<70).map { index in
            AnySearchable<CatalogKind>(Tool(id: String(format: "doc-%04d", index), title: "Item \(index)", text: "text \(index)"))
        }
        let incremental = await TestSupport.indexedService(Array(all[10...]), configuration: configuration)
        await incremental.index(Array(all[..<10]))
        let fresh = await TestSupport.indexedService(all, configuration: configuration)
        let scan = TestSupport.scanService(all, configuration: configuration)
        var query = CatalogQuery(text: "", kinds: [.tool])
        query.limit = 60
        let incrementalIDs = TestSupport.ids(await TestSupport.final(incremental, query))
        let freshIDs = TestSupport.ids(await TestSupport.final(fresh, query))
        let scanIDs = TestSupport.ids(await TestSupport.final(scan, query))
        XCTAssertEqual(freshIDs.prefix(3).map { $0 }, ["doc-0000", "doc-0001", "doc-0002"])
        XCTAssertEqual(incrementalIDs, freshIDs, "equal scores, ties by id: the order must not depend on storage")
        XCTAssertEqual(incrementalIDs, scanIDs.prefix(incrementalIDs.count).map { $0 })
    }

    // MARK: D154, D155 — limits of any size cost memory for what is found, not for the cap

    func test_D154_D155_hugeCandidateAndExpansionLimitsNeitherTrapNorReserveByTheCap() async throws {
        var configuration = TestSupport.configuration()
        configuration.limits.lexicalCandidates = .max
        configuration.limits.prefixExpansions = .max
        let items: [AnySearchable<CatalogKind>] = [
            Tool(id: "t1", title: "Harbor tracker", text: "x"), Tool(id: "t2", title: "Harbour guide", text: "y"),
        ].erased()
        let service = await TestSupport.indexedService(items, configuration: configuration)
        // t2 follows through the fuzzy channel ("harbour" is one edit from "harbor").
        await assertHits(service, "harbor tracker", ["t1", "t2"], "an uncapped candidate limit scores every candidate")
        await assertHits(service, "harb", ["t1", "t2"], "prefix expansion with an uncapped limit")
        let index = LexicalIndex()
        await index.upsert([SearchDocument(id: "d", kind: "tool", title: "Harbor harbour", text: "x")])
        let completions = await index.completions(of: "harb", limit: 1 << 43)
        XCTAssertEqual(completions.map(\.term), ["harbor", "harbour"])
        let selector = TopSelector<Int>(limit: .max) { $0 > $1 }
        XCTAssertEqual(selector.elements, [])
    }

    // MARK: D22, D52, D149, D231 — covered by the fixes above, asserted on their own scenarios

    func test_D22_scriptAndRegionalVariantsOfEarlierPreferencesStaySecondary() {
        XCTAssertEqual(ResolvedLanguages(active: "pt-BR", secondary: ["pt-BR", "pt-PT"]).secondary, ["pt-PT"])
        XCTAssertEqual(ResolvedLanguages(active: "zh-Hans", secondary: ["zh-Hans", "zh-Hant"]).secondary, ["zh-Hant"])
        XCTAssertEqual(ResolvedLanguages(active: "en-US", secondary: ["en-US", "en-GB"]).secondary, ["en-GB"])
        XCTAssertEqual(ResolvedLanguages(active: "it", secondary: ["en-US", "en-GB", "en-US"]).secondary, ["en-US", "en-GB"])
    }

    func test_D52_theChainRejectsWhatApplesMatcherRejects() {
        XCTAssertEqual(LanguageTag.chain(available: ["zh-Hans"], preference: "zh-Hant-TW"), [])
        XCTAssertEqual(LanguageTag.chain(available: ["zh"], preference: "zh-Hant-TW"), [])
        XCTAssertEqual(LanguageTag.chain(available: ["sr-Latn"], preference: "sr-Cyrl-RS"), [])
        XCTAssertEqual(LanguageTag.chain(available: ["zh-Hans", "zh-Hant"], preference: "zh-TW"), ["zh-Hant"])
        let item = MapItem(id: "m", title: "Map", text: "x", localizations: ["zh-Hans": SearchLocalization(title: "地图"), "sr-Latn": SearchLocalization(title: "Mapa")])
        XCTAssertEqual(SearchProjector.project(item, locale: Locale(identifier: "zh_TW")).title, "Map", "the base surface wins over another script")
        XCTAssertEqual(SearchProjector.project(item, locale: Locale(identifier: "sr_Cyrl_RS")).title, "Map")
        XCTAssertEqual(SearchProjector.project(item, locale: Locale(identifier: "sr_Latn_RS")).title, "Mapa")
    }

    func test_D149_anIDInAnotherNormalizationFormReplacesAndRemovesTheStoredDocument() async {
        let index = LexicalIndex()
        await index.upsert([SearchDocument(id: SearchableID("caf\u{00E9}"), kind: "tool", title: "First", text: "one")])
        await index.upsert([SearchDocument(id: SearchableID("cafe\u{0301}"), kind: "tool", title: "Second", text: "two")])
        let count = await index.count
        XCTAssertEqual(count, 1, "the NFD spelling replaces the NFC document")
        let stored = await index.document(for: SearchableID("caf\u{00E9}"))
        XCTAssertEqual(stored?.title, "Second")
        await index.remove([SearchableID("cafe\u{0301}")])
        let afterRemoval = await index.count
        XCTAssertEqual(afterRemoval, 0, "the NFD spelling removes the document")
    }

    func test_D231_plansPastSixtyFourClausesKeepEveryMatchedDocument() async {
        // The same scenario as C2-m01-text-index-09, through the scan value type as well.
        let scalars = (0x30A1...0x30F6).map { Character(Unicode.Scalar($0)!) }
        let query = String(scalars)
        let bigrams = (0..<(scalars.count - 1)).map { String([scalars[$0], scalars[$0 + 1]]) }
        let items: [MapItem] = [
            MapItem(id: "head", title: bigrams.prefix(70).joined(separator: " "), text: "head", language: "ja"),
            MapItem(id: "tail", title: bigrams.suffix(2).joined(separator: " "), text: "tail", language: "ja"),
        ]
        let scan = ScanIndex<CatalogSchema>(items: items, locale: Locale(identifier: "ja"))
        XCTAssertEqual(Set(scan.hits(for: CatalogQuery(text: query)).map(\.id.rawValue)), ["head", "tail"])
    }

    // MARK: D138 — halfwidth katakana with a sound mark folds to the fullwidth letter

    func test_D138_halfwidthKatakanaWithSoundMarksFoldToOneSpelling() async {
        XCTAssertEqual(SearchNormalizer.version, 2, "persisted indexes are rebuilt for the new fold")
        for (halfwidth, fullwidth) in [("ﾃﾞｰﾀ", "データ"), ("ﾊﾟﾝ", "パン"), ("ｳﾞｧｲｵﾘﾝ", "ヴァイオリン")] {
            let folded = SearchNormalizer.normalize(halfwidth, language: "ja")
            XCTAssertEqual(
                folded.unicodeScalars.map(\.value), SearchNormalizer.normalize(fullwidth, language: "ja").unicodeScalars.map(\.value),
                "\(halfwidth) and \(fullwidth) are one spelling"
            )
            XCTAssertEqual(SearchNormalizer.normalize(folded, language: "ja"), folded, "normalization is idempotent")
        }
        let items: [AnySearchable<CatalogKind>] = [MapItem(id: "data", title: "データ", text: "x", language: "ja")].erased()
        for service in [
            await TestSupport.indexedService(items, configuration: TestSupport.configuration(locale: "ja")),
            TestSupport.scanService(items, configuration: TestSupport.configuration(locale: "ja")),
        ] {
            await assertHits(service, "ﾃﾞｰﾀ", ["data"], "a halfwidth query finds the fullwidth title in both strategies")
        }
    }

    // MARK: D139 — an explicit Hans script beats a Traditional region

    func test_D139_theChineseTokenizerFollowsTheScriptSubtagBeforeTheRegion() {
        XCTAssertEqual(TokenizerSession.languageKey(for: "zh-Hans-HK"), "zh-Hans")
        XCTAssertEqual(TokenizerSession.languageKey(for: "zh-Hans-TW"), "zh-Hans")
        XCTAssertEqual(TokenizerSession.languageKey(for: "zh-Hans-MO"), "zh-Hans")
        XCTAssertEqual(TokenizerSession.languageKey(for: "zh-Hant-CN"), "zh-Hant")
        XCTAssertEqual(TokenizerSession.languageKey(for: "zh-TW"), "zh-Hant")
        XCTAssertEqual(TokenizerSession.languageKey(for: "zh_HK"), "zh-Hant")
        XCTAssertEqual(TokenizerSession.languageKey(for: "zh-MO"), "zh-Hant")
        XCTAssertEqual(TokenizerSession.languageKey(for: "zh"), "zh-Hans")
        XCTAssertEqual(TokenizerSession.languageKey(for: "zh-CN"), "zh-Hans")
        XCTAssertEqual(TokenizerSession.languageKey(for: "ja-JP"), "ja")
    }

    // MARK: D140 — bridged strings tokenize in linear time

    func test_D140_aBridgedStringTokenizesLikeANativeOneInLinearTime() {
        let native = (0..<60_000).map { "word\($0 % 977)" }.joined(separator: " ")
        let bridged = NSMutableString(string: native) as String
        let nativeDocument = SearchDocument(id: "n", kind: "tool", text: native)
        let bridgedDocument = SearchDocument(id: "b", kind: "tool", text: bridged)
        let start = DispatchTime.now().uptimeNanoseconds
        let bridgedBatch = DocumentTokenizer.tokenize([bridgedDocument], recordingSpans: true)
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
        let nativeBatch = DocumentTokenizer.tokenize([nativeDocument], recordingSpans: true)
        XCTAssertEqual(bridgedBatch.spans.count, 60_000)
        XCTAssertEqual(
            bridgedBatch.spans.map { [$0.term, $0.start, $0.length] }, nativeBatch.spans.map { [$0.term, $0.start, $0.length] },
            "the spans of a bridged text are those of the native text"
        )
        XCTAssertLessThan(elapsed, 5, "quadratic span offsets took tens of seconds for a text of this size")
    }

    // MARK: D150 — a document with fewer language tags than alt surfaces round-trips

    func test_D150_aDocumentDecodedWithFewerLanguageTagsThanAltSurfacesIsStoredAndReadBack() async throws {
        let document = SearchDocument(
            id: "d", kind: "tool", language: "en", title: "T", text: "x", localizedAlt: ["Porto", "Hafen"],
            languages: SearchFieldLanguages(title: "en", text: "en", localizedAlt: ["it", "de"])
        )
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(document)) as? [String: Any])
        var languages = try XCTUnwrap(json["languages"] as? [String: Any])
        languages["localizedAlt"] = ["it"]
        json["languages"] = languages
        let decoded = try JSONDecoder().decode(SearchDocument.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(decoded.localizedAlt.count, 2)
        XCTAssertEqual(decoded.languages.localizedAlt.count, 1, "the synthesized decoder keeps the mismatch")
        let index = LexicalIndex()
        await index.upsert([decoded])
        let stored = await index.document(for: "d")
        XCTAssertEqual(stored?.localizedAlt, ["Porto", "Hafen"])
        XCTAssertEqual(stored?.languages.localizedAlt, ["it", nil])
        let all = await index.allDocuments()
        XCTAssertEqual(all.count, 1)
    }

    // MARK: D151 — merged kind and filter tables hold only what live documents reference

    func test_D151_aMergeDropsTheKindsAndFiltersOnlyDeletedDocumentsCarried() throws {
        let secret = SearchDocument(id: "s", kind: "secret-kind", text: "gone", filters: [FilterRecord(key: "tag", value: "secret-value")])
        let survivors = [
            SearchDocument(id: "a", kind: "tool", text: "alpha", filters: [FilterRecord(key: "platform", value: "ios")]),
            SearchDocument(id: "b", kind: "map", text: "beta"),
        ]
        let later = SearchDocument(id: "c", kind: "tool", text: "gamma", filters: [FilterRecord(key: "platform", value: "mac")])
        let first = try IndexSegment(data: SegmentBuilder.build([DocumentTokenizer.tokenize([secret] + survivors)]))
        let second = try IndexSegment(data: SegmentBuilder.build([DocumentTokenizer.tokenize([later])]))
        var deleted = Bitset()
        deleted.insert(0)
        let merged = try IndexSegment(data: SegmentMerger.merge([
            SegmentMerger.Input(segment: first, tombstones: deleted),
            SegmentMerger.Input(segment: second, tombstones: Bitset()),
        ]))
        XCTAssertEqual(merged.kinds, ["tool", "map"])
        XCTAssertEqual(merged.filters, [FilterRecord(key: "platform", value: "ios"), FilterRecord(key: "platform", value: "mac")])
        let direct = SegmentBuilder.build([DocumentTokenizer.tokenize(survivors + [later])])
        XCTAssertEqual(merged.data, direct, "byte for byte the segment a build of the survivors gives")
    }

    // MARK: D153 — a word one document holds whole does not hide its bigrams in another

    func test_D153_aWordHeldWholeByOneDocumentDoesNotHideItsBigramsInAnother() async {
        let bangkok = MapItem(id: "B", title: "กรุงเทพมหานคร", text: "x", language: "th")
        let short = MapItem(id: "A", title: "กรุงเทพ", text: "y", language: "th")
        let configuration = TestSupport.configuration(locale: "th")
        for query in ["กรุงเทพ ", "กรุงเทพ ผัดไทย"] {
            for items in [[bangkok], [short, bangkok]] {
                for service in [
                    await TestSupport.indexedService(items.erased(), configuration: configuration),
                    TestSupport.scanService(items.erased(), configuration: configuration),
                ] {
                    let found = TestSupport.ids(await TestSupport.final(service, query))
                    XCTAssertTrue(found.contains("B"), "\(query) over \(items.map(\.searchID.rawValue)): \(found)")
                    if items.count == 2 { XCTAssertEqual(found.first, "A", "the document that holds the word whole still ranks first") }
                }
            }
        }
    }

    // MARK: D182, D233 — malformed item vectors are skipped and the order stays total

    func test_D182_malformedVectorsAreSkippedAndTheSemanticOrderStaysTotal() {
        let documents = (0..<6).map { SearchDocument(id: SearchableID("v\($0)"), kind: "tool", text: "vector \($0)") }
        var embeddings: [SearchableID: [Float]] = [:]
        for (index, document) in documents.enumerated() { embeddings[document.id] = [Float(index + 1), 1, 0] }
        embeddings["v0"] = [1, 2]            // another width, first in document order (D233)
        embeddings["v2"] = [.nan, 1, 0]
        embeddings["v3"] = [0, 0, 0]
        embeddings["v4"] = [.infinity, 1, 0]
        let engine = ScanEngine(documents: documents, embeddings: embeddings, vectorDimensions: 3, session: TokenizerSession())
        XCTAssertTrue(engine.hasVectors)
        let nearest = engine.nearest(to: [1, 0, 0], limit: 10, constraints: HardConstraints())
        XCTAssertEqual(nearest.map(\.id.rawValue), ["v5", "v1"], "only finite, non-zero vectors of the model's width take part")
        XCTAssertTrue(nearest.allSatisfy { $0.score.isFinite })
        XCTAssertFalse(RankFusion.precedes(.nan, "a", 1, "b"))
        XCTAssertTrue(RankFusion.precedes(1, "b", .nan, "a"))
        XCTAssertTrue(RankFusion.precedes(.nan, "a", .nan, "b"), "two NaN scores still order by id")
    }

    // MARK: D184 — deletions made during a merge are carried over, never redone

    func test_D184_deletionsMadeWhileAMergeRunsAreCarriedOver() async {
        let index = LexicalIndex()
        var corpus = RandomCorpus(seed: 184)
        let configuration = TestSupport.configuration()
        let languages = ResolvedLanguages(locale: configuration.locale, configuration: configuration)
        var all: [SearchDocument] = []
        for batch in 0..<4 {
            // Four segments of 300 live documents share a tier: a merge of 1,200 is due and runs aside.
            let documents = CatalogService.project(corpus.items(300, prefix: "m\(batch)"), languages: languages, reporter: DiagnosticReporter(configuration)).documents
            all += documents
            await index.upsert(documents)
        }
        let removed = stride(from: 0, to: all.count, by: 24).map { all[$0].id }
        for start in stride(from: 0, to: removed.count, by: 10) {
            await index.remove(Array(removed[start..<min(removed.count, start + 10)]))
            await Task.yield()
        }
        await index.settle()
        let count = await index.count
        XCTAssertEqual(count, all.count - removed.count)
        for id in removed {
            let present = await index.contains(id)
            XCTAssertFalse(present, "\(id) was removed")
        }
        let statistics = await index.mergeStatistics
        XCTAssertEqual(statistics.dropped, 0, "a merge is never redone for deletions made meanwhile: \(statistics)")
        XCTAssertGreaterThan(statistics.installed + statistics.carried, 0, "the tier merge ran: \(statistics)")
        let shape = await index.segmentShape
        XCTAssertEqual(shape.count, 1, "\(shape)")
    }

    // MARK: D185 — mutations are not held up by compaction or saving

    func test_D185_anUpsertDuringCompactionOrSavingIsNotHeldUpAndIsKept() async throws {
        let index = LexicalIndex()
        var corpus = RandomCorpus(seed: 185)
        let configuration = TestSupport.configuration()
        let languages = ResolvedLanguages(locale: configuration.locale, configuration: configuration)
        let first = CatalogService.project(corpus.items(300, prefix: "a"), languages: languages, reporter: DiagnosticReporter(configuration)).documents
        let second = CatalogService.project(corpus.items(300, prefix: "b"), languages: languages, reporter: DiagnosticReporter(configuration)).documents
        await index.upsert(first)
        await index.upsert(second)
        await index.settle()
        let gate = PauseGate()
        await index.setPauseBeforeCompaction { await gate.wait() }

        // Compaction: paused between its snapshot and its merge, the lock released.
        async let compaction: Void = index.compact()
        await gate.waitForArrival()
        await index.upsert([SearchDocument(id: "during", kind: "tool", text: "quokka crossing")])
        await index.remove([first[0].id])
        let countDuring = await index.count
        XCTAssertEqual(countDuring, 600, "the mutations landed while the compaction was paused")
        await gate.open()
        await compaction
        let count = await index.count
        XCTAssertEqual(count, 600)
        let kept = await index.contains("during")
        XCTAssertTrue(kept)
        let removed = await index.contains(first[0].id)
        XCTAssertFalse(removed, "a removal during the compaction is carried over")
        let found = try await index.search(request("quokka"))
        XCTAssertEqual(found.lexical.map(\.id.rawValue), ["during"])

        // Saving: the same, and the file holds the snapshot while the index holds the newer state.
        let directory = TestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("paused.ztsi")
        await gate.close()
        let saving = Task { try await index.save(to: url) }
        await gate.waitForArrival()
        await index.upsert([SearchDocument(id: "during-save", kind: "tool", text: "wombat burrow")])
        let countDuringSave = await index.count
        XCTAssertEqual(countDuringSave, 601, "the upsert landed while the save was paused")
        await gate.open()
        try await saving.value
        let wombat = try await index.search(request("wombat"))
        XCTAssertEqual(wombat.lexical.map(\.id.rawValue), ["during-save"], "the index keeps the newer state")
        let snapshotCopy = LexicalIndex()
        try await snapshotCopy.load(from: url)
        let snapshotCount = await snapshotCopy.count
        XCTAssertEqual(snapshotCount, 600, "the file holds the state the save started from")
        await index.setPauseBeforeCompaction(nil)
        try await index.save(to: url)
        let latest = LexicalIndex()
        try await latest.load(from: url)
        let latestCount = await latest.count
        XCTAssertEqual(latestCount, 601, "the next save writes the newer state")
    }

    // MARK: D191 — a persisted index for other secondary languages is discarded

    func test_D191_aPersistedIndexWhoseSecondaryLanguagesDifferIsDiscarded() async throws {
        let directory = TestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("languages.ztsi")
        let index = LexicalIndex()
        await index.upsert([SearchDocument(id: "a", kind: "tool", text: "alpha")])
        let written = IndexMetadata(localeTag: "en", secondaryLanguages: ["it"], embeddingModelID: "m")
        await index.setMetadata(written)
        for expected in [
            IndexMetadata(localeTag: "en", secondaryLanguages: ["de"], embeddingModelID: "m"),
            IndexMetadata(localeTag: "en", secondaryLanguages: [], embeddingModelID: "m"),
            IndexMetadata(localeTag: "en", secondaryLanguages: ["it"], includesAllLanguages: true, embeddingModelID: "m"),
        ] {
            try await index.save(to: url)
            do {
                try await LexicalIndex().load(from: url, expecting: expected)
                XCTFail("an index persisted for other secondary languages must be discarded: \(expected)")
            } catch let error as SearchError {
                if case .versionMismatch = error {} else { XCTFail("expected versionMismatch, got \(error)") }
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "the file is discarded")
        }
        try await index.save(to: url)
        try await LexicalIndex().load(from: url, expecting: written)
    }

    // MARK: D31, D232, D135, D266, D101 — small contracts

    private struct Pins: EditorialProvider {
        func decision(for id: SearchableID) throws -> EditorialDecision? {
            id.rawValue.hasPrefix("p") ? .pin(rank: Int(id.rawValue.dropFirst()) ?? 0) : nil
        }
    }

    private func fused(_ entries: [(String, String, Double)]) -> [FusedDocument] {
        entries.map { FusedDocument(id: SearchableID($0.0), rawKind: $0.1, updatedAt: nil, score: $0.2, channels: [.lexical]) }
    }

    func test_D31_moreThanThreePinsNeverDisplaceOrganicResults() {
        var profile = RankingProfile.default
        profile.editorial.maximumPins = 6
        XCTAssertEqual(profile.editorial.maximumPins, EditorialPolicy.pinCeiling, "the setter clamps like the initializer")
        let ranker = ResultRanker(profile: profile, signals: SignalProviders(editorial: Pins()), now: Date(), reporter: DiagnosticReporter(TestSupport.configuration()))
        let documents = fused([("o1", "tool", 1.0), ("o2", "tool", 0.9), ("p1", "tool", 0.1), ("p2", "tool", 0.1), ("p3", "tool", 0.1), ("p4", "tool", 0.1), ("p5", "tool", 0.1), ("p6", "tool", 0.1)])
        let pinned = ranker.applyingPins(to: documents)
        XCTAssertEqual(pinned.prefix(4).map(\.id.rawValue), ["p1", "p2", "p3", "o1"], "at most three pins, then the organic head")
    }

    func test_D232_aKindBoostForTheEmptyKindAppliesToEveryDocumentOfIt() {
        var profile = RankingProfile.default
        profile.kindBoosts[""] = 1.5
        let ranker = ResultRanker(profile: profile, signals: .none, now: Date(), reporter: DiagnosticReporter(TestSupport.configuration()))
        let ranked = ranker.rank(fused([("a", "", 1.0), ("b", "", 1.0), ("c", "tool", 1.0), ("d", "", 1.0)]), limit: 10)
        let scores = Dictionary(uniqueKeysWithValues: ranked.map { ($0.id.rawValue, $0.score) })
        XCTAssertEqual(scores["a"], 1.5)
        XCTAssertEqual(scores["b"], 1.5)
        XCTAssertEqual(scores["d"], 1.5)
        XCTAssertEqual(scores["c"], 1.0)
    }

    func test_D135_aLimitOfZeroAcceptsNothingAndTheClampsHoldOnTheSetters() async {
        let selector = TopSelector<Int>(limit: 0) { $0 > $1 }
        XCTAssertFalse(selector.accepts(1))
        var limits = SearchLimits()
        limits.lexicalCandidates = 0
        limits.prefixExpansions = -3
        limits.fusionEntriesPerChannel = -1
        limits.retainedHits = 0
        XCTAssertEqual([limits.lexicalCandidates, limits.prefixExpansions, limits.fusionEntriesPerChannel, limits.retainedHits], [1, 1, 1, 1])
        let index = LexicalIndex()
        await index.upsert([SearchDocument(id: "d", kind: "tool", title: "Harbor harbour", text: "x")])
        let completions = await index.completions(of: "harb", limit: 0)
        XCTAssertTrue(completions.isEmpty)
    }

    func test_D266_resolveDropsARemovedSemanticNeighbour() async {
        let index = LexicalIndex()
        await index.upsert([
            SearchDocument(id: "a", kind: "tool", text: "alpha"),
            SearchDocument(id: "b", kind: "tool", text: "beta"),
            SearchDocument(id: "c", kind: "tool", text: "gamma"),
        ])
        await index.remove(["b"])
        let resolved = await index.resolve(
            [SemanticMatch(id: "b", similarity: 0.9), SemanticMatch(id: "a", similarity: 0.5), SemanticMatch(id: "zzz", similarity: 0.4)],
            constraints: HardConstraints()
        )
        XCTAssertEqual(resolved.map(\.id.rawValue), ["a"], "a removed document and an unknown id never resolve")
    }

    func test_D101_theTokensOfAURLAreNeverFuzzedOrCompleted() async {
        func parse(_ text: String) -> ParsedQuery {
            QueryParser.parse(text: text, phrases: [], language: "en", minimumFuzzyLength: 3, session: TokenizerSession())
        }
        let url = parse("https://exemple.com/calk")
        XCTAssertFalse(url.clauses.isEmpty)
        for clause in url.clauses {
            XCTAssertFalse(clause.allowsFuzzy, clause.term)
            XCTAssertFalse(clause.allowsPrefix, clause.term)
        }
        let mixed = parse("visit exemple.com/calk now")
        XCTAssertEqual(mixed.clauses.first { $0.term == "visit" }?.allowsFuzzy, true, "words outside the URL keep their expansions")
        XCTAssertEqual(mixed.clauses.first { $0.term == "calk" }?.allowsFuzzy, false)
        let service = await TestSupport.indexedService(TestSupport.catalog)
        await assertHits(service, "https://exemple.com/calk", [], "no expansion for URLs (section 7.2)")
        await assertHits(service, "example.com/calc", ["tool-calc"])
    }

    // MARK: D194 — one localizedAlt element per keyword

    func test_D194_shadowedAndSecondaryKeywordsStayOneElementEach() async {
        let tool = Tool(
            id: "mask", title: "Gas mask", text: "Protects.", keywords: ["frozen", "harbor"],
            localizations: ["it": SearchLocalization(title: "Maschera", keywords: ["porto", "ghiaccio"]), "de": SearchLocalization(keywords: ["hafen", "eis"])]
        )
        let configuration = TestSupport.configuration(locale: "it", secondary: .explicit(["en", "de"]))
        let document = SearchProjector(languages: ResolvedLanguages(locale: configuration.locale, configuration: configuration)).project(tool)
        XCTAssertEqual(document.keywords, ["porto", "ghiaccio"])
        XCTAssertEqual(document.localizedAlt, ["Gas mask", "frozen", "harbor", "hafen", "eis"], "no element joins two keywords")
        XCTAssertEqual(document.languages.localizedAlt, ["en", "en", "en", "de", "de"])
        for service in [
            await TestSupport.indexedService([tool].erased(), configuration: configuration),
            TestSupport.scanService([tool].erased(), configuration: configuration),
        ] {
            await assertHits(service, "harbor", ["mask"], "each keyword is still searchable")
            await assertHits(service, CatalogQuery(text: "", tokens: [.phrase("frozen harbor")]), [], "a phrase never matches across two keywords")
            await assertHits(service, CatalogQuery(text: "", tokens: [.phrase("hafen eis")]), [])
        }
    }
}
