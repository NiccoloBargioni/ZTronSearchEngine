import XCTest
import ZTronSearchFixtures
@testable import ZTronSearchEngine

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
        XCTAssertEqual(TestSupport.ids(await TestSupport.final(scan, query)), expected, "both strategies rank identically (section 9.1, rule 3)")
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
        XCTAssertEqual(TestSupport.ids(await TestSupport.final(indexed, query)), expected, "the matches of the heaviest field are admitted before the cap is reached")
        let scan = TestSupport.scanService(titles + ocr, configuration: configuration, profile: profile)
        XCTAssertEqual(TestSupport.ids(await TestSupport.final(scan, query)), expected)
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
        XCTAssertEqual(TestSupport.ids(await TestSupport.final(indexed, watchQuery)), [], "indexed: the stored record is unknown to this build")
        XCTAssertEqual(TestSupport.ids(await TestSupport.final(indexed, tierQuery)), ["phone"])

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
            XCTAssertEqual(TestSupport.ids(await TestSupport.final(service, "地図")), ["ja-map"], "Japanese title under a Simplified Chinese engine")
            XCTAssertEqual(TestSupport.ids(await TestSupport.final(service, "宝箱")), ["ja-chest"])
        }
        let chinese: [AnySearchable<CatalogKind>] = [
            MapItem(id: "zh-map", title: "地图", text: "x", language: "zh-Hans"),
            MapItem(id: "tw-map", title: "地圖", text: "y", language: "zh-Hant"),
        ].erased()
        for service in [
            await TestSupport.indexedService(chinese, configuration: TestSupport.configuration(locale: "ja")),
            TestSupport.scanService(chinese, configuration: TestSupport.configuration(locale: "ja")),
        ] {
            XCTAssertEqual(TestSupport.ids(await TestSupport.final(service, "地图")), ["zh-map"], "Simplified title under a Japanese engine")
            XCTAssertEqual(TestSupport.ids(await TestSupport.final(service, "地圖")), ["tw-map"], "Traditional title under a Japanese engine")
        }
        let simplified = await TestSupport.indexedService(chinese, configuration: TestSupport.configuration(locale: "zh_CN"))
        XCTAssertEqual(TestSupport.ids(await TestSupport.final(simplified, "地圖")), ["tw-map"], "Traditional title under a Simplified engine")
        XCTAssertEqual(TestSupport.ids(await TestSupport.final(simplified, "地图")), ["zh-map"], "same-language queries keep working")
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
        XCTAssertEqual(TestSupport.ids(await TestSupport.final(italian, "porto ghiacciato")), ["harbor"])
        XCTAssertEqual(TestSupport.ids(await TestSupport.final(italian, "frozen harbor")), [], "under .none the shadowed base is not indexed")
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
}
