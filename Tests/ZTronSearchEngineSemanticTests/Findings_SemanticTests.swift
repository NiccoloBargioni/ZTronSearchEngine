import Foundation
import XCTest
import ZTronSearchEngine
@testable import ZTronSearchEngineSemantic

/// Tests written for the defects the verification found in the semantic product (cycle 2,
/// module m03-semantic, and the aging risks D1, D2, B1 and B2).
///
/// One method per finding, named after its id. Each asserts what the specification requires,
/// so every one of them failed, or trapped, on the audited code (commit `cee4620`); the record
/// of the failures and of the fixes is `Verification/fixes/semantic.md`.
final class Findings_SemanticTests: XCTestCase {
    // MARK: C2-m03-semantic-02

    /// `QuantizedVectorStore.build` must refuse a quantization whose dimensions are not those
    /// of the space with `dimensionMismatch`, before it encodes anything. The audited code ran
    /// the vDSP kernels over the quantization's dimensions and wrote past its buffers.
    func test_C2_m03_semantic_02_buildRejectsMismatchedDimensions() {
        assertThrows(.dimensionMismatch(expected: 4, found: 384)) {
            try QuantizedVectorStore.build(
                from: [("a", [1, 0, 0, 0]), ("b", [0, 1, 0, 0])], modelID: "m", dimensions: 4,
                quantization: .uniform(dimensions: 384)
            )
        }
        assertThrows(.dimensionMismatch(expected: 4, found: 2)) {
            try QuantizedVectorStore.build(
                from: [("a", [1, 0, 0, 0])], modelID: "m", dimensions: 4, quantization: .uniform(dimensions: 2)
            )
        }
        // A matching quantization still builds.
        XCTAssertNoThrow(try QuantizedVectorStore.build(
            from: [("a", [1, 0, 0, 0])], modelID: "m", dimensions: 4, quantization: .uniform(dimensions: 4)
        ))
    }

    // MARK: C2-m03-semantic-03

    /// A `limit` beyond the node count asks for everything the index holds: the search must
    /// answer with every live vector, once, and neither trap on `Int.max` nor size its scratch
    /// memory by the limit (specification section 10, bounded work).
    func test_C2_m03_semantic_03_aLimitBeyondTheNodeCountIsClampedWithoutOverflow() async throws {
        var generator = SeededGenerator(seed: 3)
        let entries = (0..<200).map { (SearchableID("v\($0)"), generator.unitVector(32)) }
        let query = generator.unitVector(32)
        let store = try QuantizedVectorStore.build(from: entries, modelID: "m", dimensions: 32)
        let index = try await HNSWIndex.build(over: store)

        let everything = try await index.search(query, limit: Int.max)
        XCTAssertEqual(everything.count, 200)
        XCTAssertEqual(Set(everything.map(\.id)).count, 200, "every vector once")
        let exact = try await index.exhaustiveSearch(query, limit: Int.max)
        XCTAssertEqual(Set(everything.map(\.id)), Set(exact.map(\.id)))
        XCTAssertEqual(everything.map(\.similarity), everything.map(\.similarity).sorted(by: >), "best first")

        // The scratch memory is sized by what the index holds, not by the limit asked for.
        let scratch = await index.scratchEntryCapacity
        XCTAssertLessThan(scratch, 100_000, "the workspace holds \(scratch) entries after a search with limit Int.max")

        // The same through core's boundary.
        let semantic = try SemanticIndex(provider: FakeEmbeddingProvider(dimensions: 32))
        try await semantic.upsert(Dictionary(uniqueKeysWithValues: entries))
        let all = try await semantic.nearest(to: query, limit: Int.max)
        XCTAssertEqual(all.count, 200)
        let some = try await semantic.nearest(to: query, limit: 7)
        XCTAssertEqual(some.map(\.id), Array(all.prefix(7).map(\.id)))
    }

    // MARK: C2-m03-semantic-04

    /// A `##` continuation piece whose first character is a combining mark (`##ं`, `##ि`: the
    /// marks of Indic, Thai and Arabic scripts in every multilingual WordPiece vocabulary) is a
    /// continuation like any other. The audited code compared the prefix by `Character`, where
    /// the second `#` and the mark form one grapheme, and filed such pieces as word-initial, so
    /// every word that needs one became `[UNK]`.
    func test_C2_m03_semantic_04_continuationPiecesStartingWithACombiningMarkAreFound() throws {
        // क U+0915; anusvara ं U+0902 (Mn); vowel sign ि U+093F (Mc); र U+0930; हि; ##ंदी.
        let vocabulary = ["[PAD]", "[UNK]", "[CLS]", "[SEP]", "क", "##ं", "##ि", "हि", "##ंदी", "##र", "र"]
        let reference = ReferenceWordPiece(vocabulary: vocabulary)
        let words = ["क\u{0902}", "क\u{093F}", "हिंदी", "कर", "क", "कxर"]

        let cased = try WordPieceTokenizer(vocabulary: vocabulary, options: .init(lowercase: false))
        for word in words {
            XCTAssertEqual(cased.tokenize(word), reference.tokenize(word, lowercase: false), "cased '\(word)'")
        }
        XCTAssertEqual(cased.tokenize("क\u{0902}"), [4, 5])
        XCTAssertEqual(cased.tokenize("क\u{093F}"), [4, 6])
        XCTAssertEqual(cased.tokenize("हिंदी"), [7, 8])
        XCTAssertEqual(cased.tokenize("कर"), [4, 9])

        // Uncased: BERT's accent stripping decomposes and drops nonspacing marks (Mn), so the
        // anusvara goes and the spacing vowel sign (Mc) stays.
        let uncased = try WordPieceTokenizer(vocabulary: vocabulary)
        for word in words {
            XCTAssertEqual(uncased.tokenize(word), reference.tokenize(word, lowercase: true), "uncased '\(word)'")
        }
        XCTAssertEqual(uncased.tokenize("क\u{0902}"), [4])
        XCTAssertEqual(uncased.tokenize("क\u{093F}"), [4, 6])

        // The same vocabulary through a tokenizer.json.
        let entries = vocabulary.enumerated().map { #""\#($0.element)": \#($0.offset)"# }.joined(separator: ",")
        let json = #"""
        {"added_tokens": [{"id": 1, "content": "[UNK]", "special": true}],
         "normalizer": {"type": "BertNormalizer", "clean_text": true, "handle_chinese_chars": true, "strip_accents": false, "lowercase": false},
         "pre_tokenizer": {"type": "BertPreTokenizer"},
         "post_processor": {"type": "BertProcessing", "sep": ["[SEP]", 3], "cls": ["[CLS]", 2]},
         "model": {"type": "WordPiece", "unk_token": "[UNK]", "continuing_subword_prefix": "##", "max_input_chars_per_word": 100, "vocab": {\#(entries)}}}
        """#
        let loaded = try TokenizerLoader.tokenizer(fromTokenizerJSON: Data(json.utf8))
        XCTAssertEqual(loaded.tokenize("हिंदी"), [7, 8])
    }

    // MARK: C2-m03-semantic-05

    /// An upsert that is cancelled part-way is refused as a whole: the index holds exactly what
    /// it held before the call. The audited code kept the first 128 vectors of the batch without
    /// recording them, and dropped them again at the next refit or locale switch.
    func test_C2_m03_semantic_05_aCancelledUpsertLeavesTheIndexAsItWas() async throws {
        let dimensions = 16
        var generator = SeededGenerator(seed: 5)
        func batch(_ prefix: String, _ count: Int) -> [SearchableID: [Float]] {
            var result: [SearchableID: [Float]] = [:]
            for index in 0..<count { result[SearchableID("\(prefix)-\(index)")] = generator.unitVector(dimensions) }
            return result
        }
        let index = try SemanticIndex(provider: FakeEmbeddingProvider(dimensions: dimensions))
        try await index.upsert(batch("kept", 10))

        // More than 128 vectors, so the insertion reaches its cancellation check.
        let cancelled = batch("cancelled", 200)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await index.upsert(cancelled)
        }
        do {
            try await task.value
            XCTFail("a cancelled upsert must throw")
        } catch is CancellationError {
            // Expected.
        }
        var count = await index.count
        XCTAssertEqual(count, 10, "a refused batch stores nothing")
        for id in ["cancelled-0", "cancelled-127", "cancelled-199"] {
            let contains = await index.contains(SearchableID(id))
            XCTAssertFalse(contains, "'\(id)' belongs to the refused batch")
        }
        var tombstones = await index.tombstoneCount
        XCTAssertEqual(tombstones, 0)

        // The same batch, not cancelled, is stored whole, and the refit that follows keeps it.
        try await index.upsert(cancelled)
        count = await index.count
        XCTAssertEqual(count, 210)
        try await index.upsert(batch("late", 60))
        count = await index.count
        tombstones = await index.tombstoneCount
        let kept = await index.contains("cancelled-0")
        XCTAssertEqual(count, 270)
        XCTAssertEqual(tombstones, 0)
        XCTAssertTrue(kept)
    }

    // MARK: C2-m03-semantic-07

    /// A vector file or a graph file whose tombstone words set a bit beyond the last row or node
    /// is damaged and refused. The audited decoders only compared the number of set bits with
    /// the live count, so such a file was accepted and the next row appended was born tombstoned.
    func test_C2_m03_semantic_07_tombstoneBitsBeyondTheRowCountAreRefused() async throws {
        let directory = try TemporaryDirectory()
        var generator = SeededGenerator(seed: 7)
        let entries = (0..<50).map { (SearchableID("item-\($0)"), generator.unitVector(16)) }
        func padded(_ count: Int, to alignment: Int) -> Int { (count + alignment - 1) / alignment * alignment }

        // Vector file: header (56 bytes), model id padded to 8, offsets and scales, tombstones.
        var store = try QuantizedVectorStore.build(from: entries, modelID: "m", dimensions: 16)
        store.remove("item-10")
        let honest = directory.file("honest.ztvec")
        try await store.write(to: honest)
        var bytes = try Data(contentsOf: honest)
        let tombstonesAt = 56 + padded(1, to: 8) + 2 * 16 * 4
        XCTAssertEqual(bytes.word(at: tombstonesAt), 1 << 10, "row 10 is the tombstone")
        // The one tombstone moves to bit 50: the counts still agree, the row does not exist.
        bytes.setWord(1 << 50, at: tombstonesAt)
        let crafted = directory.file("crafted.ztvec")
        try bytes.write(to: crafted)
        XCTAssertThrowsError(try QuantizedVectorStore.open(crafted), "a tombstone beyond the rows") { error in
            guard case SemanticError.corruptFile = error else { return XCTFail("unexpected \(error)") }
        }
        XCTAssertNoThrow(try QuantizedVectorStore.open(honest))

        // Graph file: header (80 bytes), model id padded to 8, levels padded to 8, tombstones;
        // the tombstone count sits at byte 52.
        let clean = try QuantizedVectorStore.build(from: entries, modelID: "m", dimensions: 16)
        let graphURL = directory.file("graph.zthnsw")
        try await HNSWIndex.build(over: clean).write(graphTo: graphURL)
        var graph = try Data(contentsOf: graphURL)
        let deletedAt = 80 + padded(1, to: 8) + padded(50, to: 8)
        XCTAssertEqual(graph.word(at: deletedAt), 0)
        graph.setWord(1 << 50, at: deletedAt)
        graph.replaceSubrange(52..<56, with: [1, 0, 0, 0])
        let craftedGraph = directory.file("crafted.zthnsw")
        try graph.write(to: craftedGraph)
        XCTAssertThrowsError(try HNSWIndex(store: clean, graphAt: craftedGraph), "a tombstone beyond the nodes") { error in
            guard case SemanticError.corruptFile = error else { return XCTFail("unexpected \(error)") }
        }
        XCTAssertNoThrow(try HNSWIndex(store: clean, graphAt: graphURL))
    }

    // MARK: C2-m03-semantic-08

    /// Two spellings of one id, composed and decomposed, are one id to `SearchableID` and must
    /// be one vector to the index: found, replaced and removed through either spelling. The
    /// audited store looked rows of a mapped file up by bytes, so the other spelling missed,
    /// an upsert appended a second row and a removal left the first one live.
    func test_C2_m03_semantic_08_canonicallyEquivalentIDsAreOneVector() async throws {
        let composed = SearchableID("caf\u{E9}")
        let decomposed = SearchableID("cafe\u{301}")
        XCTAssertEqual(composed, decomposed, "one id to Swift collections")
        XCTAssertNotEqual(Array(composed.rawValue.utf8), Array(decomposed.rawValue.utf8))
        let dimensions = 16
        var generator = SeededGenerator(seed: 8)
        let first = generator.unitVector(dimensions)
        let second = generator.unitVector(dimensions)
        let other = generator.unitVector(dimensions)

        // A shipped file that spells the id composed.
        let directory = try TemporaryDirectory()
        let shipped = try QuantizedVectorStore.build(
            from: [(composed, first), ("other", other)], modelID: "fake-embedding-v1", dimensions: dimensions,
            quantization: .uniform(dimensions: dimensions)
        )
        let vectorsURL = directory.file("vectors.ztvec")
        let graphURL = directory.file("vectors.zthnsw")
        try await HNSWIndex.build(over: shipped).write(vectorsTo: vectorsURL, graphTo: graphURL)
        let opened = try QuantizedVectorStore.open(vectorsURL)
        XCTAssertTrue(opened.contains(decomposed), "the decomposed spelling finds the composed row")
        XCTAssertEqual(opened.ordinal(of: decomposed), 0)

        let index = try await SemanticIndex(provider: FakeEmbeddingProvider(dimensions: dimensions), vectors: vectorsURL, graph: graphURL)
        var contains = await index.contains(decomposed)
        XCTAssertTrue(contains)
        // Replacing through the other spelling replaces; it does not add.
        try await index.upsert([decomposed: second])
        var count = await index.count
        XCTAssertEqual(count, 2)
        let matches = try await index.nearest(to: second, limit: 5)
        XCTAssertEqual(matches.filter { $0.id == composed }.count, 1, "one vector, returned once")
        XCTAssertEqual(matches.first?.id, composed)
        let stored = await index.vector(for: composed)
        XCTAssertEqual(VectorKernels.dot(try XCTUnwrap(stored), second), 1, accuracy: 0.01, "the replacement is what is stored")
        // Removing through either spelling removes the one vector.
        await index.remove([composed])
        contains = await index.contains(decomposed)
        XCTAssertFalse(contains)
        count = await index.count
        XCTAssertEqual(count, 1)

        // A set created at runtime behaves the same.
        let runtime = try SemanticIndex(provider: FakeEmbeddingProvider(dimensions: dimensions))
        try await runtime.upsert([composed: first])
        try await runtime.upsert([decomposed: second])
        count = await runtime.count
        XCTAssertEqual(count, 1)
    }

    // MARK: C2-m03-semantic-11

    /// Switching to a locale whose set is unusable keeps the base set that is already in use
    /// without reloading it. The audited code opened the base files again, rebuilt the graph
    /// when the base ships without one, and threw the result away, on every call.
    func test_C2_m03_semantic_11_anUnusableLocaleSetDoesNotReloadTheActiveBaseSet() async throws {
        let directory = try TemporaryDirectory()
        let dimensions = 16
        var generator = SeededGenerator(seed: 11)
        let entries = (0..<300).map { (SearchableID("item-\($0)"), generator.unitVector(dimensions)) }
        // The base set ships without a graph file: a reload rebuilds the graph on device.
        let store = try QuantizedVectorStore.build(from: entries, modelID: "fake-embedding-v1", dimensions: dimensions)
        try await store.write(to: directory.file("vectors.ztvec"))
        try Data([1, 2, 3]).write(to: directory.file("vectors.de.ztvec"))
        let discovered = try await VectorSetCatalog.discover(in: directory.url)
        let catalog = try XCTUnwrap(discovered)
        XCTAssertNil(catalog.base.graph)
        XCTAssertNotNil(catalog.localized["de"])

        let index = try await SemanticIndex(provider: FakeEmbeddingProvider(dimensions: dimensions), catalog: catalog, languageTag: "en")
        var loads = await index.vectorSetLoadCount
        XCTAssertEqual(loads, 1)
        try await index.upsert(["late": generator.unitVector(dimensions)])

        for _ in 0..<3 {
            await index.setLocale("de")
        }
        loads = await index.vectorSetLoadCount
        XCTAssertEqual(loads, 1, "the base set stays in use: it is neither re-mapped nor rebuilt")
        let active = await index.activeLanguageTag
        XCTAssertNil(active)
        let count = await index.count
        XCTAssertEqual(count, 301)
        let late = await index.contains("late")
        XCTAssertTrue(late)
        // A locale with no set of its own resolves to the base, which is in use: no load either.
        await index.setLocale("fr")
        loads = await index.vectorSetLoadCount
        XCTAssertEqual(loads, 1)
    }

    // MARK: C2-m03-semantic-12

    /// A removal is recorded whether or not the active set holds the id, so an item that only
    /// another locale's set holds stays removed after the switch to that set. The audited code
    /// recorded only the ids the active set had.
    func test_C2_m03_semantic_12_aRemovalIsCarriedToTheSetsThatHoldTheID() async throws {
        let directory = try TemporaryDirectory()
        let dimensions = 16
        var generator = SeededGenerator(seed: 12)
        let shared = (0..<10).map { (SearchableID("item-\($0)"), generator.unitVector(dimensions)) }
        let italianOnly = (SearchableID("it-only"), generator.unitVector(dimensions))
        func ship(_ entries: [(SearchableID, [Float])], as name: String) async throws {
            let store = try QuantizedVectorStore.build(
                from: entries, modelID: "fake-embedding-v1", dimensions: dimensions, quantization: .uniform(dimensions: dimensions)
            )
            try await HNSWIndex.build(over: store).write(vectorsTo: directory.file("\(name).ztvec"), graphTo: directory.file("\(name).zthnsw"))
        }
        try await ship(shared, as: "vectors")
        try await ship(shared + [italianOnly], as: "vectors.it")
        let discovered = try await VectorSetCatalog.discover(in: directory.url)
        let catalog = try XCTUnwrap(discovered)

        let index = try await SemanticIndex(provider: FakeEmbeddingProvider(dimensions: dimensions), catalog: catalog, languageTag: "en")
        var active = await index.activeLanguageTag
        XCTAssertNil(active, "the base set is in use")
        await index.remove(["it-only", "item-5"])

        await index.setLocale("it")
        active = await index.activeLanguageTag
        XCTAssertEqual(active, "it")
        var italianOnlyPresent = await index.contains("it-only")
        XCTAssertFalse(italianOnlyPresent, "removed while another set was active, still removed")
        let shared5 = await index.contains("item-5")
        XCTAssertFalse(shared5)
        let count = await index.count
        XCTAssertEqual(count, 9)
        let found = try await index.nearest(to: italianOnly.1, limit: 1)
        XCTAssertNotEqual(found.first?.id, "it-only")

        // Away and back: still removed.
        await index.setLocale("fr")
        await index.setLocale("it")
        italianOnlyPresent = await index.contains("it-only")
        XCTAssertFalse(italianOnlyPresent)
    }

    // MARK: C2-m03-semantic-01

    /// The model budgets of specification section 15.2 (80 MB embedding, 60 MB reranker) are
    /// resident memory once the model is loaded, not only bytes on disk. The on-disk check stays
    /// as the guard before anything is loaded; the load itself is measured as the growth of the
    /// process's physical footprint, and a model over its budget is released again and refused,
    /// so the engine runs the channels it can afford (section 15.5). The audited adapters
    /// compared file sizes only, while the iOS 15 conversion route expands 8-bit weights at load.
    func test_C2_m03_semantic_01_aModelOverItsResidentBudgetIsReleasedAndRefused() async throws {
        let megabyte: Int64 = 1_048_576
        // The measurement itself: pages that are touched count.
        let before = ProcessMemory.physicalFootprint()
        XCTAssertGreaterThan(before, 0)
        var ballast = [UInt8](repeating: 0xA5, count: Int(40 * megabyte))
        ballast[ballast.count / 2] = 0x5A
        let during = ProcessMemory.physicalFootprint()
        XCTAssertGreaterThanOrEqual(during - before, 38 * megabyte, "touched pages count")
        ballast.removeAll()
        XCTAssertTrue(ballast.isEmpty)

        // The allocator keeps a block this size resident after it is freed and hands it to the
        // next request of the same size, which would then measure nothing: every stand-in model
        // below is larger than the one before it.
        let tokenizer = try WordPieceTokenizer(vocabulary: WordPieceTokenizerTests.vocabulary)
        let modelURL = URL(fileURLWithPath: "/models/Model.mlmodelc")
        let modelLoads = CallCounter()
        func loader(ballast: Int64, outputWidth: Int) -> SequenceModelLoader {
            SequenceModelLoader(
                footprint: { _ in 30 * megabyte },
                tokenizer: { _, _ in tokenizer },
                model: { _, _, _, _, _ in
                    modelLoads.increment()
                    return HeavyModel(ballast: Int(ballast), outputWidth: outputWidth)
                }
            )
        }
        func embedding(residentBudget: Int64) -> CoreMLEmbeddingProvider.Configuration {
            .init(modelURL: modelURL, modelID: "m", dimensions: 8, residentBudget: residentBudget)
        }

        // 48 MB resident, 30 MB on disk, against a resident budget of 16 MB: refused and released.
        let heavy = CoreMLEmbeddingProvider(configuration: embedding(residentBudget: 16 * megabyte), loader: loader(ballast: 48 * megabyte, outputWidth: 8))
        for attempt in 1...2 {
            do {
                _ = try await heavy.encode("the cat", locale: nil)
                XCTFail("a model over its resident budget must be refused (attempt \(attempt))")
            } catch let error as SemanticError {
                guard case .modelResidentOverBudget(let bytes, let budget) = error else { return XCTFail("unexpected \(error)") }
                XCTAssertGreaterThanOrEqual(bytes, 48 * megabyte)
                XCTAssertEqual(budget, 16 * megabyte)
            }
        }
        var isLoaded = await heavy.isLoaded
        XCTAssertFalse(isLoaded, "the model is released")
        let loads = await heavy.loadCount
        XCTAssertEqual(loads, 0)
        XCTAssertEqual(modelLoads.value, 1, "a refused model is not loaded again in this process: the retry would reuse the freed memory and read lower")
        var measured = await heavy.residentFootprint
        XCTAssertGreaterThanOrEqual(measured ?? 0, 48 * megabyte, "the measurement is reported even when the model is refused")

        // A model under the default budget loads, and what it took is reported.
        let fits = CoreMLEmbeddingProvider(configuration: embedding(residentBudget: SemanticLimits.embeddingModelBudget), loader: loader(ballast: 56 * megabyte, outputWidth: 8))
        _ = try await fits.encode("the cat", locale: nil)
        isLoaded = await fits.isLoaded
        XCTAssertTrue(isLoaded)
        measured = await fits.residentFootprint
        let footprint = try XCTUnwrap(measured)
        XCTAssertGreaterThanOrEqual(footprint, 56 * megabyte)
        XCTAssertLessThan(footprint, 56 * megabyte + 64 * megabyte, "the growth of the load, not the whole process")
        XCTAssertEqual(CoreMLEmbeddingProvider.Configuration(modelURL: modelURL, modelID: "m", dimensions: 8).residentBudget, 80 * megabyte)

        // The cross-encoder has the same guard, at 60 MB by default.
        let reranker = CoreMLCrossEncoder(
            configuration: .init(modelURL: modelURL, modelID: "r", residentBudget: 16 * megabyte),
            loader: loader(ballast: 64 * megabyte, outputWidth: 1)
        )
        do {
            _ = try await reranker.scores(query: "the cat", passages: ["the mat"])
            XCTFail("a reranker over its resident budget must be refused")
        } catch let error as SemanticError {
            guard case .modelResidentOverBudget(let bytes, let budget) = error else { return XCTFail("unexpected \(error)") }
            XCTAssertGreaterThanOrEqual(bytes, 64 * megabyte)
            XCTAssertEqual(budget, 16 * megabyte)
        }
        let rerankerLoaded = await reranker.isLoaded
        XCTAssertFalse(rerankerLoaded)
        XCTAssertEqual(CoreMLCrossEncoder.Configuration(modelURL: modelURL, modelID: "r").residentBudget, 60 * megabyte)
    }

    // MARK: C2-m03-semantic-09

    /// `tokenizer.json` files that use features this package does not implement are refused,
    /// with every such feature named, and a file that asks for no normalization gets none. The
    /// audited loader ignored `byte_fallback`, gave a WordPiece file without a normalizer BERT's
    /// uncased normalization, reproduced `Nmt` with NFKC and threw on the first unknown feature
    /// only.
    func test_C2_m03_semantic_09_unsupportedTokenizerFeaturesAreRefusedByName() throws {
        let vocabulary = #"[["<s>", 0], ["<pad>", 0], ["</s>", 0], ["<unk>", 0], ["▁a", -1.0], ["<0xC3>", -2.0]]"#
        let unsupported = #"""
        {"model": {"type": "Unigram", "unk_id": 3, "byte_fallback": true, "vocab": \#(vocabulary)},
         "normalizer": {"type": "Sequence", "normalizers": [{"type": "NFKC"}, {"type": "Mystery"}]},
         "pre_tokenizer": {"type": "ByteLevel", "add_prefix_space": false},
         "post_processor": {"type": "ByteLevel"}}
        """#
        do {
            _ = try TokenizerLoader.tokenizer(fromTokenizerJSON: Data(unsupported.utf8))
            XCTFail("a file with unsupported features must be refused")
        } catch let error as SemanticError {
            guard case .tokenizerUnavailable(let reason) = error else { return XCTFail("unexpected \(error)") }
            for feature in ["byte_fallback", "normalizer 'Mystery'", "pre-tokenizer 'ByteLevel'", "post-processor 'ByteLevel'"] {
                XCTAssertTrue(reason.contains(feature), "'\(reason)' names \(feature)")
            }
        }
        // Without those features the same vocabulary loads.
        let supported = #"""
        {"model": {"type": "Unigram", "unk_id": 3, "byte_fallback": false, "vocab": \#(vocabulary)},
         "normalizer": {"type": "NFKC"},
         "pre_tokenizer": {"type": "Metaspace", "replacement": "▁", "prepend_scheme": "always", "split": true}}
        """#
        XCTAssertNoThrow(try TokenizerLoader.tokenizer(fromTokenizerJSON: Data(supported.utf8)))

        // A WordPiece file without a normalizer applies none: the case and the accents stay.
        let pieces = WordPieceTokenizerTests.vocabulary.enumerated().map { #""\#($0.element)": \#($0.offset)"# }.joined(separator: ",")
        let plain = #"""
        {"normalizer": null, "pre_tokenizer": {"type": "BertPreTokenizer"},
         "post_processor": {"type": "BertProcessing", "sep": ["[SEP]", 3], "cls": ["[CLS]", 2]},
         "model": {"type": "WordPiece", "unk_token": "[UNK]", "continuing_subword_prefix": "##", "vocab": {\#(pieces)}}}
        """#
        let wordPiece = try TokenizerLoader.tokenizer(fromTokenizerJSON: Data(plain.utf8))
        XCTAssertEqual(wordPiece.tokenize("café"), [34, 35], "caf + ##é: the accent stays")
        XCTAssertEqual(wordPiece.tokenize("Hello"), [36], "the case stays")
        XCTAssertEqual(wordPiece.tokenize("CAFÉ"), [1])

        // An `Nmt` normalizer cleans control characters and whitespace without NFKC.
        let nmt = try TokenizerLoader.tokenizer(fromTokenizerJSON: TokenizerLoaderTests.unigramTokenizerJSON(normalizer: #"{"type":"Nmt"}"#))
        XCTAssertEqual(nmt.tokenize("hello\u{7}\u{00A0}world"), [5, 6])
        XCTAssertNotEqual(nmt.tokenize("ｈｅｌｌｏ"), [5], "no compatibility decomposition")
    }

    // MARK: C2-m03-semantic-10

    /// Items embedded on device are encoded as documents, with the model's document prefix;
    /// queries keep the query prefix. The audited `embedMissing` encoded items through
    /// `encodeQuery`, so they carried the query prefix of an asymmetric model.
    func test_C2_m03_semantic_10_itemsEmbeddedOnDeviceGetTheDocumentPrefix() async throws {
        let tokenizer = try WordPieceTokenizer(vocabulary: WordPieceTokenizerTests.vocabulary)
        let recorder = InputRecorder()
        let provider = CoreMLEmbeddingProvider(
            configuration: .init(
                modelURL: URL(fileURLWithPath: "/models/Model.mlmodelc"), modelID: "m", dimensions: 8,
                queryPrefix: "hello , ", documentPrefix: "world . "
            ),
            loader: SequenceModelLoader(
                footprint: { _ in 1 },
                tokenizer: { _, _ in tokenizer },
                model: { _, _, _, _, _ in RecordingModel(recorder) }
            )
        )
        let index = try SemanticIndex(provider: provider)
        let embedded = try await index.embedMissing([("item", "the cat")])
        XCTAssertEqual(embedded, ["item"])
        _ = try await index.encodeQuery("the cat", locale: nil)
        let rows = recorder.rows
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.first, tokenizer.encode("world . the cat").inputIDs, "an item is encoded as a document")
        XCTAssertEqual(rows.last, tokenizer.encode("hello , the cat").inputIDs, "a query is encoded as a query")

        // A provider without a document form of its own encodes items like queries.
        let symmetric = FakeEmbeddingProvider(dimensions: 8)
        let asDocument = try await symmetric.encodeDocument("the cat", locale: nil)
        let asQuery = try await symmetric.encode("the cat", locale: nil)
        XCTAssertEqual(asDocument, asQuery)
    }

    // MARK: C2-m03-semantic-14

    /// Every `Scripts/...` path the semantic sources and scripts mention exists, and the
    /// cross-encoder's truncation doc describes the rule the code applies. The audited docs
    /// pointed at `Scripts/convert_*.py`, `Scripts/requirements.txt` and
    /// `Scripts/test_vocabulary_pruning.py`, none of which exists.
    func test_C2_m03_semantic_14_documentedScriptPathsExist() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let documents = [
            "Sources/ZTronSearchEngineSemantic/CoreML/CoreMLEmbeddingProvider.swift",
            "Sources/ZTronSearchEngineSemantic/CoreML/CoreMLCrossEncoder.swift",
            "Scripts/semantic/convert_embedding_model.py",
            "Scripts/semantic/convert_cross_encoder.py",
            "Scripts/semantic/ztron_conversion.py",
            "Scripts/semantic/test_vocabulary_pruning.py",
            "README.md",
        ]
        let pattern = try NSRegularExpression(pattern: #"Scripts/[A-Za-z0-9_./-]+\.(?:py|txt|sh)"#)
        var mentions = 0
        for document in documents {
            let text = try String(contentsOf: root.appendingPathComponent(document), encoding: .utf8)
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                let path = String(text[Range(match.range, in: text)!])
                mentions += 1
                XCTAssertTrue(
                    FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path),
                    "\(document) mentions \(path), which does not exist"
                )
            }
        }
        XCTAssertGreaterThan(mentions, 4, "the docs do name the scripts")
        let crossEncoder = try String(contentsOf: root.appendingPathComponent(documents[1]), encoding: .utf8)
        XCTAssertFalse(crossEncoder.contains("the passage giving way when the pair is too long"), "PairTruncation cuts the longer text first")
    }

    // MARK: Aging risk D1

    /// Vector files record a content fingerprint of the embedding model's files next to its
    /// id, so new weights shipped under the same id are refused instead of mixing two spaces.
    /// The audited check compared the host-supplied id string only.
    func test_D1_vectorFilesRecordTheModelsContentFingerprint() async throws {
        let directory = try TemporaryDirectory()
        let model = directory.file("Model.mlmodelc")
        try FileManager.default.createDirectory(at: model.appendingPathComponent("weights"), withIntermediateDirectories: true)
        var generator = SeededGenerator(seed: 0xD1)
        var weights = Data((0..<262_144).map { _ in UInt8(truncatingIfNeeded: generator.next()) })
        try weights.write(to: model.appendingPathComponent("weights/weight.bin"))
        try Data("program".utf8).write(to: model.appendingPathComponent("model.mil"))
        let tokenizer = try WordPieceTokenizer(vocabulary: WordPieceTokenizerTests.vocabulary)
        func provider() -> CoreMLEmbeddingProvider {
            CoreMLEmbeddingProvider(
                configuration: .init(modelURL: model, modelID: "fp-test", dimensions: 8),
                loader: SequenceModelLoader(
                    footprint: { _ in 1 }, tokenizer: { _, _ in tokenizer },
                    model: { _, _, _, _, _ in RecordingModel(InputRecorder()) }
                )
            )
        }
        let first = provider()
        let fingerprint = try await first.modelFingerprint()
        XCTAssertNotNil(fingerprint)
        XCTAssertNotEqual(fingerprint, 0)
        let again = try await provider().modelFingerprint()
        XCTAssertEqual(again, fingerprint, "the same bytes, the same fingerprint")

        let index = try SemanticIndex(provider: first)
        try await index.upsert(["a": [1, 0, 0, 0, 0, 0, 0, 0], "b": [0, 1, 0, 0, 0, 0, 0, 0]])
        let vectorsURL = directory.file("vectors.ztvec")
        let graphURL = directory.file("vectors.zthnsw")
        try await index.save(vectorsTo: vectorsURL, graphTo: graphURL)
        XCTAssertEqual(try QuantizedVectorStore.open(vectorsURL).modelFingerprint, fingerprint ?? 0, "the file records the fingerprint")

        // The same model opens the files; new weights under the same id do not.
        _ = try await SemanticIndex(provider: provider(), vectors: vectorsURL, graph: graphURL)
        weights[1_000] ^= 0xFF
        try weights.write(to: model.appendingPathComponent("weights/weight.bin"))
        let changed = provider()
        let changedFingerprint = try await changed.modelFingerprint()
        XCTAssertNotEqual(changedFingerprint, fingerprint)
        do {
            _ = try await SemanticIndex(provider: changed, vectors: vectorsURL, graph: graphURL)
            XCTFail("new weights under the same id must be refused")
        } catch let error as SemanticError {
            guard case .modelContentMismatch(let expected, let found) = error else { return XCTFail("unexpected \(error)") }
            XCTAssertEqual(expected, changedFingerprint)
            XCTAssertEqual(found, fingerprint)
        }

        // A file written for a provider without a fingerprint opens under any model of that id.
        let plain = try SemanticIndex(provider: FakeEmbeddingProvider(modelID: "fp-test", dimensions: 8))
        try await plain.upsert(["a": [1, 0, 0, 0, 0, 0, 0, 0]])
        try await plain.save(vectorsTo: directory.file("plain.ztvec"), graphTo: directory.file("plain.zthnsw"))
        XCTAssertEqual(try QuantizedVectorStore.open(directory.file("plain.ztvec")).modelFingerprint, 0)
        _ = try await SemanticIndex(provider: changed, vectors: directory.file("plain.ztvec"), graph: directory.file("plain.zthnsw"))
    }

    // MARK: Aging risk D2

    /// The conversion scripts are pinned: every requirement to an exact version, and the model
    /// to a revision of its repository. The audited requirements were lower bounds and
    /// `--model` took no revision.
    func test_D2_conversionRequirementsArePinnedExactly() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let requirements = try String(contentsOf: root.appendingPathComponent("Scripts/semantic/requirements.txt"), encoding: .utf8)
        let pins = requirements.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("#") }
        XCTAssertGreaterThanOrEqual(pins.count, 6)
        for pin in pins {
            XCTAssertTrue(pin.contains("=="), "'\(pin)' is not an exact pin")
            XCTAssertFalse(pin.contains(">=") || pin.contains("~="), "'\(pin)' is a range")
        }
        for script in ["convert_embedding_model.py", "convert_cross_encoder.py"] {
            let text = try String(contentsOf: root.appendingPathComponent("Scripts/semantic/\(script)"), encoding: .utf8)
            XCTAssertTrue(text.contains("\"--revision\""), "\(script) takes --revision")
            XCTAssertEqual(text.components(separatedBy: "revision=arguments.revision").count - 1, 2, "\(script) passes the revision to both from_pretrained calls")
            XCTAssertTrue(text.contains("\"revision\": arguments.revision"), "\(script) records the revision in the model identity")
        }
    }

    // MARK: Aging risk B1

    /// Tombstones past the configured share of the rows are compacted by the change that
    /// crosses it, so a long-lived set does not keep paying for its replacements and removals
    /// until the host remembers to call `compact()`.
    func test_B1_tombstonesPastTheConfiguredShareAreCompactedAutomatically() async throws {
        let dimensions = 16
        var generator = SeededGenerator(seed: 0xB1)
        var vectors: [SearchableID: [Float]] = [:]
        for index in 0..<300 { vectors[SearchableID("item-\(index)")] = generator.unitVector(dimensions) }
        let ids = vectors.keys.sorted()
        let policy = SemanticIndex.AutomaticCompaction(tombstoneShare: 0.25, minimumTombstones: 50)
        let index = try SemanticIndex(provider: FakeEmbeddingProvider(dimensions: dimensions), configuration: .init(automaticCompaction: policy))
        try await index.upsert(vectors)

        // 40 of 300 rows (13%): kept as tombstones.
        await index.remove(Array(ids.prefix(40)))
        var tombstones = await index.tombstoneCount
        XCTAssertEqual(tombstones, 40)
        // 80 of 300 (27%), and at least 50: compacted inside the call.
        await index.remove(Array(ids[40..<80]))
        tombstones = await index.tombstoneCount
        var count = await index.count
        XCTAssertEqual(tombstones, 0, "compacted on removal")
        XCTAssertEqual(count, 220)
        let survivor = ids[150]
        var best = try await index.nearest(to: vectors[survivor]!, limit: 1)
        XCTAssertEqual(best.first?.id, survivor)

        // Replacements count too: 60 of 280 rows (21%) stay, 80 of 300 (27%) compact.
        var replaced: [SearchableID: [Float]] = [:]
        for id in ids[80..<140] { replaced[id] = generator.unitVector(dimensions) }
        try await index.upsert(replaced)
        tombstones = await index.tombstoneCount
        XCTAssertEqual(tombstones, 60)
        var more: [SearchableID: [Float]] = [:]
        for id in ids[140..<160] { more[id] = generator.unitVector(dimensions) }
        try await index.upsert(more)
        tombstones = await index.tombstoneCount
        count = await index.count
        XCTAssertEqual(tombstones, 0, "compacted on replacement")
        XCTAssertEqual(count, 220)
        best = try await index.nearest(to: more[ids[150]]!, limit: 1)
        XCTAssertEqual(best.first?.id, ids[150])
        XCTAssertEqual(best.first?.similarity ?? 0, 1, accuracy: 0.02)

        // The default policy leaves a small set alone: 100 tombstones are below its minimum.
        let lenient = try SemanticIndex(provider: FakeEmbeddingProvider(dimensions: dimensions))
        try await lenient.upsert(vectors)
        await lenient.remove(Array(ids.prefix(100)))
        tombstones = await lenient.tombstoneCount
        XCTAssertEqual(tombstones, 100)
        XCTAssertEqual(SemanticIndex.AutomaticCompaction.default, .init(tombstoneShare: 0.25, minimumTombstones: 1_024))
        XCTAssertEqual(SemanticIndex.Configuration.default.automaticCompaction, .default)
    }

    // MARK: Aging risk B2

    /// Compaction refits the quantization to the vectors the store has seen, when the data
    /// allows it: a component that clamped against a range fixed at fit time is stored
    /// precisely once the vector is given again after the refit. The audited compaction copied
    /// the codes under the old ranges.
    func test_B2_compactionRefitsTheQuantizationWhenTheDataAllows() async throws {
        var generator = SeededGenerator(seed: 0xB2)
        var entries: [(SearchableID, [Float])] = []
        for index in 0..<300 {
            entries.append((SearchableID("item-\(index)"), (0..<8).map { _ in (generator.unit() - 0.5) * 0.4 }))
        }
        // Ranges fixed at +-0.25 per component, as a store fitted on a narrow sample would have.
        var store = try QuantizedVectorStore.build(from: entries, modelID: "m", dimensions: 8, quantization: .uniform(dimensions: 8, bound: 0.25))
        let wide: [Float] = [0.9, -0.6, 0, 0, 0, 0, 0, 0]
        try store.upsert("wide", vector: wide)
        // Clamping before: the stored components sit at the edge of the range.
        let clamped = try XCTUnwrap(store.vector(for: "wide"))
        XCTAssertEqual(clamped[0], 0.25, accuracy: 0.002)
        XCTAssertEqual(clamped[1], -0.25, accuracy: 0.002)
        XCTAssertGreaterThan(abs(clamped[0] - wide[0]), 0.5)

        // Compaction refits to the values the store was given.
        let refitted = try store.compacted()
        XCTAssertEqual(refitted.count, 301)
        XCTAssertEqual(refitted.liveCount, 301)
        XCTAssertNotEqual(refitted.quantization, store.quantization, "the ranges were refitted")
        XCTAssertGreaterThanOrEqual(refitted.quantization.range(dimension: 0).upperBound, 0.9)
        XCTAssertLessThanOrEqual(refitted.quantization.range(dimension: 1).lowerBound, -0.6)
        // Precision after: the same vector, given again, is within half a step on every component.
        var updated = refitted
        try updated.upsert("wide", vector: wide)
        let precise = try XCTUnwrap(updated.vector(for: "wide"))
        for dimension in 0..<8 {
            let bound = updated.quantization.maximumRoundTripError(dimension: dimension) * 1.001 + 1e-6
            XCTAssertLessThanOrEqual(abs(precise[dimension] - wide[dimension]), bound, "dimension \(dimension)")
        }
        // Rows that were inside the old range keep their values to within half the old step
        // plus half the new one: the error they had, plus the re-encoding's.
        func bound(old: QuantizedVectorStore, new: QuantizedVectorStore, _ dimension: Int) -> Float {
            (old.quantization.maximumRoundTripError(dimension: dimension) + new.quantization.maximumRoundTripError(dimension: dimension)) * 1.001 + 1e-6
        }
        for (id, vector) in entries.prefix(60) {
            let decoded = try XCTUnwrap(updated.vector(for: id))
            for dimension in 0..<8 {
                XCTAssertLessThanOrEqual(abs(decoded[dimension] - vector[dimension]), bound(old: store, new: updated, dimension), "'\(id)' dimension \(dimension)")
            }
        }

        // A store opened from a file has no raw values. Its decoded codes allow a refit only when
        // none of them sits at the clamp limit; here one row does, so the ranges are kept.
        let directory = try TemporaryDirectory()
        let url = directory.file("clamped.ztvec")
        try await store.write(to: url)
        let reopened = try QuantizedVectorStore.open(url)
        XCTAssertEqual(try reopened.compacted().quantization, store.quantization, "saturated codes cannot say what the values were")
        // Without a saturated code the decoded values are within half a step of the originals: a
        // fit from them is sound, and worth it when the range is far too wide for the data (the
        // provisional range of a runtime set, +-1, around data within +-0.2).
        let wideRange = try QuantizedVectorStore.build(from: entries, modelID: "m", dimensions: 8, quantization: .uniform(dimensions: 8))
        let wideURL = directory.file("wide-range.ztvec")
        try await wideRange.write(to: wideURL)
        let fromCodes = try QuantizedVectorStore.open(wideURL).compacted()
        XCTAssertNotEqual(fromCodes.quantization, wideRange.quantization)
        XCTAssertLessThan(fromCodes.quantization.scales[0], wideRange.quantization.scales[0] / 2, "the step at least halved")
        for (id, vector) in entries.prefix(60) {
            let decoded = try XCTUnwrap(fromCodes.vector(for: id))
            for dimension in 0..<8 {
                XCTAssertLessThanOrEqual(abs(decoded[dimension] - vector[dimension]), bound(old: wideRange, new: fromCodes, dimension), "'\(id)' dimension \(dimension)")
            }
        }
        // Ranges that fit their data are kept, and the codes copied as they are.
        let fitted = try QuantizedVectorStore.build(from: entries, modelID: "m", dimensions: 8)
        let compactFitted = try fitted.compacted()
        XCTAssertEqual(compactFitted.quantization, fitted.quantization)
        XCTAssertEqual(compactFitted.codes(at: 7), fitted.codes(at: 7))
    }

    // MARK: - Two-lens verification of 2026-11-20, medium entries

    /// D141 (covered by C2-m03-semantic-04): continuation pieces whose first character is a
    /// spacing or nonspacing mark, an emoji modifier or a variation selector are continuations.
    /// (A zero-width joiner is not tested: BERT's text cleaning removes format characters, as the
    /// reference does, so no word can carry one into the lookup.)
    func test_D141_continuationPiecesStartingWithAnyMarkOrModifierAreFound() throws {
        // क U+0915, ##ा U+093E (Mc), ##ि U+093F (Mc); ก U+0E01, ##ั U+0E31 (Mn); 👍 U+1F44D,
        // ##🏻 U+1F3FB (Sk, an emoji modifier); ☀ U+2600, ##️ U+FE0F (Mn, variation selector 16).
        let vocabulary = ["[PAD]", "[UNK]", "[CLS]", "[SEP]", "क", "##\u{093E}", "##\u{093F}", "ก", "##\u{0E31}", "👍", "##\u{1F3FB}", "☀", "##\u{FE0F}"]
        let cased = try WordPieceTokenizer(vocabulary: vocabulary, options: .init(lowercase: false))
        let reference = ReferenceWordPiece(vocabulary: vocabulary)
        let words: [(String, [Int32])] = [
            ("क\u{093E}", [4, 5]), ("क\u{093F}", [4, 6]), ("ก\u{0E31}", [7, 8]), ("👍\u{1F3FB}", [9, 10]), ("☀\u{FE0F}", [11, 12]),
        ]
        for (word, expected) in words {
            XCTAssertEqual(cased.tokenize(word), expected, "'\(word)'")
            XCTAssertEqual(cased.tokenize(word), reference.tokenize(word, lowercase: false), "'\(word)' against the reference")
        }
        // The same through a tokenizer.json read from disk.
        let entries = vocabulary.enumerated().map { #""\#($0.element)": \#($0.offset)"# }.joined(separator: ",")
        let json = #"""
        {"normalizer": {"type": "BertNormalizer", "clean_text": true, "handle_chinese_chars": true, "strip_accents": false, "lowercase": false},
         "pre_tokenizer": {"type": "BertPreTokenizer"},
         "post_processor": {"type": "BertProcessing", "sep": ["[SEP]", 3], "cls": ["[CLS]", 2]},
         "model": {"type": "WordPiece", "unk_token": "[UNK]", "continuing_subword_prefix": "##", "vocab": {\#(entries)}}}
        """#
        let directory = try TemporaryDirectory()
        try Data(json.utf8).write(to: directory.file("tokenizer.json"))
        let loaded = try TokenizerLoader.load(from: directory.url)
        for (word, expected) in words {
            XCTAssertEqual(loaded.tokenize(word), expected, "'\(word)' from tokenizer.json")
        }
    }

    /// D169: items whose vectors are identical, or nearly so, inserted together, stay reachable:
    /// every live node keeps an incoming link on the bottom layer, and a search for their vector
    /// returns all of them. The audited pruning treated equal distances as diverse and placed
    /// the new node last among them, so runs of identical rows left nodes no search could reach.
    func test_D169_identicalVectorsInsertedTogetherStayReachable() async throws {
        let dimensions = 32
        var generator = SeededGenerator(seed: 99)
        let duplicate = generator.unitVector(dimensions)
        func inDegrees(_ index: HNSWIndex) async -> [Int] {
            let nodeCount = await index.nodeCount
            var degrees = [Int](repeating: 0, count: nodeCount)
            for node in 0..<nodeCount {
                for neighbour in await index.neighbours(ofRow: node, level: 0) { degrees[neighbour] += 1 }
            }
            return degrees
        }
        func check(_ entries: [(SearchableID, [Float])], query: [Float], label: String) async throws {
            let store = try QuantizedVectorStore.build(from: entries, modelID: "m", dimensions: dimensions)
            let index = try await HNSWIndex.build(over: store)
            try await index.validateGraph()
            let wanted = entries.filter { $0.0.rawValue.hasPrefix("dup-") }.count
            let exact = try await index.exhaustiveSearch(query, limit: wanted)
            let approximate = try await index.search(query, limit: wanted, efSearch: 4_096)
            let exactDuplicates = exact.filter { $0.id.rawValue.hasPrefix("dup-") }.count
            let foundDuplicates = approximate.filter { $0.id.rawValue.hasPrefix("dup-") }.count
            XCTAssertEqual(foundDuplicates, exactDuplicates, "\(label): every item holding the query vector is found")
            let degrees = await inDegrees(index)
            let orphans = degrees.enumerated().filter { $0.offset > 0 && $0.element == 0 }.count
            XCTAssertEqual(orphans, 0, "\(label): every node but the first has an incoming link on the bottom layer")
        }

        // 600 random vectors, then 200 identical ones.
        var consecutive: [(SearchableID, [Float])] = []
        for index in 0..<600 { consecutive.append((SearchableID("random-\(index)"), generator.unitVector(dimensions))) }
        for index in 0..<200 { consecutive.append((SearchableID("dup-\(index)"), duplicate)) }
        try await check(consecutive, query: duplicate, label: "consecutive")
        // Nothing but identical vectors.
        try await check((0..<200).map { (SearchableID("dup-\($0)"), duplicate) }, query: duplicate, label: "only duplicates")
        // Interleaved with random ones.
        var interleaved: [(SearchableID, [Float])] = []
        for index in 0..<600 {
            interleaved.append((SearchableID("random-\(index)"), generator.unitVector(dimensions)))
            if index % 3 == 0 { interleaved.append((SearchableID("dup-\(index / 3)"), duplicate)) }
        }
        try await check(interleaved, query: duplicate, label: "interleaved")
        // Nearly identical: the same vector with a little noise.
        var near: [(SearchableID, [Float])] = []
        for index in 0..<600 { near.append((SearchableID("random-\(index)"), generator.unitVector(dimensions))) }
        for index in 0..<200 {
            var vector = duplicate
            for dimension in 0..<dimensions { vector[dimension] += (generator.unit() - 0.5) * 0.002 }
            VectorKernels.normalize(&vector)
            near.append((SearchableID("dup-\(index)"), vector))
        }
        try await check(near, query: duplicate, label: "near-identical")

        // Through the public entry point: items sharing an embedding text share a vector, and a
        // request for more than is stored returns everything, once.
        let provider = FakeEmbeddingProvider(dimensions: 64)
        let index = try SemanticIndex(provider: provider)
        var vectors: [SearchableID: [Float]] = [:]
        for item in 0..<300 { vectors[SearchableID(String(format: "item-%03d", item))] = generator.unitVector(64) }
        let shared = FakeEmbeddingProvider.embed("image Screenshot", dimensions: 64)
        for shot in 0..<120 { vectors[SearchableID(String(format: "screenshot-%03d", shot))] = shared }
        try await index.upsert(vectors)
        let everything = try await index.nearest(to: shared, limit: 1_000)
        XCTAssertEqual(everything.count, 420, "a request for more than is stored returns everything")
        XCTAssertEqual(Set(everything.map(\.id)).count, 420)
        XCTAssertEqual(everything.filter { $0.id.rawValue.hasPrefix("screenshot-") }.count, 120)
    }

    /// D170 (covered by C2-m03-semantic-05): what the index holds after a failed batch is what
    /// its bookkeeping knows, so neither the refit nor a locale switch drops vectors later.
    func test_D170_aFailedBatchLeavesTheBookkeepingConsistentWithTheIndex() async throws {
        let dimensions = 16
        var generator = SeededGenerator(seed: 170)
        func batch(_ prefix: String, _ count: Int) -> [SearchableID: [Float]] {
            var result: [SearchableID: [Float]] = [:]
            for index in 0..<count { result[SearchableID("\(prefix)-\(index)")] = generator.unitVector(dimensions) }
            return result
        }
        // A runtime set: a cancelled upsert, then the upsert that crosses the sample count.
        let index = try SemanticIndex(provider: FakeEmbeddingProvider(dimensions: dimensions))
        try await index.upsert(batch("a", 10))
        let cancelled = batch("b", 200)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await index.upsert(cancelled)
        }
        do {
            try await task.value
            XCTFail("a cancelled upsert throws")
        } catch is CancellationError {}
        let afterCancel = await index.count
        let bPresent = await index.contains("b-0")
        try await index.upsert(batch("c", 250))
        let afterRefit = await index.count
        let bStill = await index.contains("b-0")
        XCTAssertEqual(afterRefit, afterCancel + 250, "vectors the index held before the refit survive it")
        XCTAssertEqual(bStill, bPresent, "an item that held a vector does not lose it to an unrelated upsert")

        // A catalog: a cancelled upsert, then a locale switch.
        let directory = try TemporaryDirectory()
        let shipped = batch("item", 50).sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        for name in ["vectors", "vectors.it"] {
            let store = try QuantizedVectorStore.build(from: shipped, modelID: "fake-embedding-v1", dimensions: dimensions, quantization: .uniform(dimensions: dimensions))
            try await HNSWIndex.build(over: store).write(vectorsTo: directory.file("\(name).ztvec"), graphTo: directory.file("\(name).zthnsw"))
        }
        let discovered = try await VectorSetCatalog.discover(in: directory.url)
        let localized = try await SemanticIndex(provider: FakeEmbeddingProvider(dimensions: dimensions), catalog: try XCTUnwrap(discovered), languageTag: "en")
        let runtime = batch("rt", 200)
        let switching = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await localized.upsert(runtime)
        }
        _ = try? await switching.value
        let before = await localized.count
        let heldBefore = await localized.contains("rt-0")
        await localized.setLocale("it")
        let tag = await localized.activeLanguageTag
        XCTAssertEqual(tag, "it")
        let after = await localized.count
        let heldAfter = await localized.contains("rt-0")
        XCTAssertEqual(after, before, "vectors held at runtime follow a locale switch")
        XCTAssertEqual(heldAfter, heldBefore)
    }

    /// D171 (covered by C2-m03-semantic-03): a huge limit returns everything and costs memory in
    /// proportion to the index, not to the limit.
    func test_D171_aHugeLimitReturnsEverythingWithoutGrowingTheWorkspace() async throws {
        var generator = SeededGenerator(seed: 171)
        let entries = (0..<20).map { (SearchableID("v\($0)"), generator.unitVector(16)) }
        let semantic = try SemanticIndex(provider: FakeEmbeddingProvider(dimensions: 16))
        try await semantic.upsert(Dictionary(uniqueKeysWithValues: entries))
        let everything = try await semantic.nearest(to: entries[0].1, limit: Int.max)
        XCTAssertEqual(everything.count, 20)
        let index = try await HNSWIndex.build(over: QuantizedVectorStore.build(from: entries, modelID: "m", dimensions: 16))
        let hits = try await index.search(entries[0].1, limit: 10_000_000)
        XCTAssertEqual(hits.count, 20)
        let scratch = await index.scratchEntryCapacity
        XCTAssertLessThan(scratch, 20_000, "scratch for a 20-node index after a 10,000,000 limit: \(scratch) entries")
    }

    /// D172: a vector file whose id-offset table is not ascending, points past the id blob, or
    /// whose sorted ordinals are out of range, repeated or unsorted, is refused at open as
    /// `corruptFile`. The audited decoder checked the last offset only; lookups then missed and
    /// the first `encoded()` trapped.
    func test_D172_aDamagedIDTableIsRefusedAtOpen() async throws {
        let directory = try TemporaryDirectory()
        var generator = SeededGenerator(seed: 172)
        let entries: [(SearchableID, [Float])] = ["a", "b", "c"].map { (SearchableID($0), generator.unitVector(8)) }
        let honest = directory.file("honest.ztvec")
        try await QuantizedVectorStore.build(from: entries, modelID: "m", dimensions: 8).write(to: honest)
        let bytes = try Data(contentsOf: honest)
        // Header 56, model id "m" padded to 8, offsets and scales (2 x 8 x 4), one tombstone word;
        // then the id offsets [0, 1, 2, 3], the blob "abc" padded to 8, the sorted ordinals.
        let idOffsetsAt = 56 + 8 + 64 + 8
        let sortedAt = idOffsetsAt + 16 + 8
        XCTAssertEqual((0..<4).map { bytes.uint32(at: idOffsetsAt + 4 * $0) }, [0, 1, 2, 3], "layout")
        XCTAssertEqual((0..<3).map { bytes.uint32(at: sortedAt + 4 * $0) }, [0, 1, 2], "layout")

        func refused(_ patch: (inout Data) -> Void, _ message: String) throws {
            var damaged = bytes
            patch(&damaged)
            let url = directory.file("damaged-\(UUID().uuidString).ztvec")
            try damaged.write(to: url)
            XCTAssertThrowsError(try QuantizedVectorStore.open(url), message) { error in
                guard case SemanticError.corruptFile = error else { return XCTFail("\(message): unexpected \(error)") }
            }
        }
        try refused({ $0.setUInt32(3, at: idOffsetsAt + 4) }, "non-monotonic offsets [0, 3, 2, 3]")
        try refused({ $0.setUInt32(9, at: idOffsetsAt + 8) }, "an offset past the blob")
        try refused({ $0.setUInt32(1, at: idOffsetsAt) }, "a first offset that is not 0")
        try refused({ $0.setUInt32(7, at: sortedAt + 4) }, "a sorted ordinal beyond the rows")
        try refused({ $0.setUInt32(0, at: sortedAt + 4) }, "a sorted ordinal twice")
        try refused({ $0.setUInt32(2, at: sortedAt); $0.setUInt32(0, at: sortedAt + 8) }, "sorted ordinals out of id order")
        XCTAssertNoThrow(try QuantizedVectorStore.open(honest))
    }

    /// D173 (covered by C2-m03-semantic-08): two spellings of one id are one row, through upsert,
    /// search, removal and build.
    func test_D173_normalizationFormsOfAnIDAreOneRow() async throws {
        let composed = SearchableID("caf\u{E9}")
        let decomposed = SearchableID("cafe\u{301}")
        var generator = SeededGenerator(seed: 173)
        let v1 = generator.unitVector(16), v2 = generator.unitVector(16), v3 = generator.unitVector(16)
        let index = try SemanticIndex(provider: FakeEmbeddingProvider(dimensions: 16))
        try await index.upsert([composed: v1, "other": v2])
        try await index.upsert([decomposed: v3])
        var count = await index.count
        XCTAssertEqual(count, 2)
        let matches = try await index.nearest(to: v3, limit: 5)
        XCTAssertEqual(matches.count, 2)
        XCTAssertEqual(matches.filter { $0.id == composed }.count, 1, "one row for the id, whatever its spelling")
        await index.remove([composed])
        let stillThere = await index.contains(decomposed)
        XCTAssertFalse(stillThere)
        let afterRemoval = try await index.nearest(to: v1, limit: 5)
        XCTAssertFalse(afterRemoval.contains { $0.id == composed }, "the old vector is not served after the removal")
        count = await index.count
        XCTAssertEqual(count, 1)
        // A build with both spellings keeps one row, found under either.
        let built = try QuantizedVectorStore.build(from: [(composed, v1), (decomposed, v3)], modelID: "m", dimensions: 16)
        XCTAssertEqual(built.count, 1)
        XCTAssertTrue(built.contains(composed))
        XCTAssertTrue(built.contains(decomposed))
    }

    /// D174 (covered by C2-m03-semantic-02): a wider quantization is refused before a code is
    /// written.
    func test_D174_aWiderQuantizationIsRefusedBeforeEncoding() {
        var generator = SeededGenerator(seed: 174)
        let entries = (0..<4).map { (SearchableID("v\($0)"), generator.unitVector(16)) }
        assertThrows(.dimensionMismatch(expected: 16, found: 384)) {
            try QuantizedVectorStore.build(from: entries, modelID: "m", dimensions: 16, quantization: .uniform(dimensions: 384))
        }
        XCTAssertNoThrow(try QuantizedVectorStore.build(from: entries, modelID: "m", dimensions: 16, quantization: .uniform(dimensions: 16)))
    }

    /// D175: a sample without spread cannot be fitted; it keeps the uniform range, and a
    /// dimension that never moves in a sample gets a range suited to unit vectors. The audited
    /// fit collapsed the ranges of 300 identical vectors to a step of 4e-9, clamping every later
    /// vector to the sample.
    func test_D175_aSampleWithoutSpreadKeepsTheUniformRange() async throws {
        let same: [Float] = [0.5, 0.5, 0.5, 0.5]
        let identical = try VectorQuantization.fitted(to: Array(repeating: same, count: 300), dimensions: 4)
        XCTAssertEqual(identical, try VectorQuantization.uniform(dimensions: 4), "no spread to fit: the uniform range")
        XCTAssertEqual(try identical.decode(identical.encode([-0.5, 0.5, 0.5, 0.5]))[0], -0.5, accuracy: 0.01)

        var generator = SeededGenerator(seed: 175)
        var vectors = (0..<300).map { _ in generator.unitVector(16) }
        for index in vectors.indices { vectors[index][3] = 0.25 }
        let fitted = try VectorQuantization.fitted(to: vectors, dimensions: 16)
        let range = fitted.range(dimension: 3)
        XCTAssertGreaterThanOrEqual(range.upperBound - range.lowerBound, 0.25 - 1e-6, "a dimension that never moved still has a range suited to unit vectors")
        XCTAssertEqual(try fitted.decode(fitted.encode(vectors[0]))[3], 0.25, accuracy: 1e-3)

        // Through SemanticIndex: 300 items sharing one vector, then 500 distinct ones, which are
        // stored as themselves instead of being crushed onto the shared vector.
        let dimensions = 64
        let index = try SemanticIndex(provider: FakeEmbeddingProvider(dimensions: dimensions))
        let shared = generator.unitVector(dimensions)
        var first: [SearchableID: [Float]] = [:]
        for item in 0..<300 { first[SearchableID("same-\(item)")] = shared }
        try await index.upsert(first)
        var later: [SearchableID: [Float]] = [:]
        for item in 0..<500 { later[SearchableID("later-\(item)")] = generator.unitVector(dimensions) }
        try await index.upsert(later)
        var worst: Float = 1
        for item in stride(from: 0, to: 500, by: 10) {
            let id = SearchableID("later-\(item)")
            let stored = await index.vector(for: id)
            worst = min(worst, VectorKernels.dot(try XCTUnwrap(stored), later[id]!))
        }
        XCTAssertGreaterThanOrEqual(worst, 0.99, "later vectors are stored as themselves")
    }

    /// D181: a batch with one malformed vector keeps its valid vectors through the lenient
    /// `upsertValid`, which reports the refused ids; the strict `upsert` of core's boundary stays
    /// all or nothing. The audited index only had the strict form, so one bad item cost a whole
    /// context its semantic channel.
    func test_D181_oneMalformedVectorDoesNotCostTheBatchItsVectors() async throws {
        let dimensions = 64
        var generator = SeededGenerator(seed: 181)
        var vectors: [SearchableID: [Float]] = [:]
        for item in 0..<50 { vectors[SearchableID("item-\(item)")] = generator.unitVector(dimensions) }
        vectors["narrow"] = generator.unitVector(32)
        vectors["zero"] = [Float](repeating: 0, count: dimensions)
        let index = try SemanticIndex(provider: FakeEmbeddingProvider(dimensions: dimensions))

        let refused = try await index.upsertValid(vectors)
        XCTAssertEqual(Set(refused.keys), ["narrow", "zero"])
        XCTAssertTrue(refused["narrow"]?.contains("32 dimensions") ?? false, "\(refused)")
        XCTAssertTrue(refused["zero"]?.contains("direction") ?? false, "\(refused)")
        let count = await index.count
        XCTAssertEqual(count, 50, "the valid vectors are stored")
        let best = try await index.nearest(to: vectors["item-7"]!, limit: 1)
        XCTAssertEqual(best.first?.id, "item-7")
        // A clean batch refuses nothing.
        let clean = try await index.upsertValid(["more": generator.unitVector(dimensions)])
        XCTAssertTrue(clean.isEmpty)

        // The strict form of the boundary is all or nothing, as documented.
        let strict = try SemanticIndex(provider: FakeEmbeddingProvider(dimensions: dimensions))
        await assertThrowsAsync(.dimensionMismatch(expected: dimensions, found: 32)) { try await strict.upsert(vectors) }
        let nothing = await strict.count
        XCTAssertEqual(nothing, 0)
    }
}

/// A stand-in model that holds `ballast` bytes of touched memory, the way weights expanded at
/// load do, and answers every row with one unit vector of `outputWidth` components.
private final class HeavyModel: SequenceModelRunning {
    private let ballast: [UInt8]
    private let outputWidth: Int

    init(ballast: Int, outputWidth: Int) {
        self.ballast = [UInt8](repeating: 0xA5, count: ballast)
        self.outputWidth = outputWidth
    }

    func predict(_ batch: ModelInputBatch) throws -> [ModelOutputRow] {
        var values = [Float](repeating: 0, count: outputWidth)
        values[0] = Float(ballast.first ?? 1) / Float(ballast.first ?? 1)
        return (0..<batch.rowCount).map { _ in ModelOutputRow(shape: [1, outputWidth], values: values) }
    }
}

/// How often something happened, from any thread.
private final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func increment() {
        lock.lock()
        defer { lock.unlock() }
        count += 1
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

/// The token windows a model was given, in call order.
private final class InputRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [[Int32]] = []

    func record(_ row: [Int32]) {
        lock.lock()
        defer { lock.unlock() }
        recorded.append(row)
    }

    var rows: [[Int32]] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }
}

/// A model that records its input and answers with a fixed unit vector of 8 components.
private final class RecordingModel: SequenceModelRunning {
    private let recorder: InputRecorder

    init(_ recorder: InputRecorder) {
        self.recorder = recorder
    }

    func predict(_ batch: ModelInputBatch) throws -> [ModelOutputRow] {
        (0..<batch.rowCount).map { row in
            recorder.record(Array(batch.inputIDs(row: row)))
            return ModelOutputRow(shape: [1, 8], values: [1, 0, 0, 0, 0, 0, 0, 0])
        }
    }
}

private extension Data {
    /// A little-endian 64-bit word at `offset`.
    func word(at offset: Int) -> UInt64 {
        UInt64(littleEndian: withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt64.self) })
    }

    mutating func setWord(_ value: UInt64, at offset: Int) {
        replaceSubrange(offset..<(offset + 8), with: Swift.withUnsafeBytes(of: value.littleEndian) { Array($0) })
    }

    func uint32(at offset: Int) -> UInt32 {
        UInt32(littleEndian: withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) })
    }

    mutating func setUInt32(_ value: UInt32, at offset: Int) {
        replaceSubrange(offset..<(offset + 4), with: Swift.withUnsafeBytes(of: value.littleEndian) { Array($0) })
    }
}

/// The reference WordPiece algorithm, as the BERT tokenizer and the Hugging Face `tokenizers`
/// library run it: BERT's basic normalization (optionally NFD, nonspacing marks dropped,
/// lowercased), words cut at whitespace and punctuation, then, over the code points of each
/// word, greedy longest-match-first against the vocabulary with `##` in front of every piece
/// that does not start the word; a word with an unspellable part is `[UNK]` as a whole.
private struct ReferenceWordPiece {
    private let ids: [String: Int32]

    init(vocabulary: [String]) {
        ids = Dictionary(uniqueKeysWithValues: vocabulary.enumerated().map { ($0.element, Int32($0.offset)) })
    }

    func tokenize(_ text: String, lowercase: Bool) -> [Int32] {
        var normalized = text
        if lowercase {
            let decomposed = normalized.decomposedStringWithCanonicalMapping.unicodeScalars
            normalized = String(String.UnicodeScalarView(decomposed.filter { $0.properties.generalCategory != .nonspacingMark })).lowercased()
        }
        var result: [Int32] = []
        for word in normalized.unicodeScalars.split(whereSeparator: { $0.properties.isWhitespace || TextPreTokenizer.isPunctuation($0) }) {
            let scalars = Array(word)
            var start = 0
            var pieces: [Int32] = []
            while start < scalars.count {
                var end = scalars.count
                var found: Int32?
                while start < end {
                    var piece = String(String.UnicodeScalarView(scalars[start..<end]))
                    if start > 0 { piece = "##" + piece }
                    if let id = ids[piece] {
                        found = id
                        break
                    }
                    end -= 1
                }
                guard let found else {
                    pieces = [ids["[UNK]"]!]
                    break
                }
                pieces.append(found)
                start = end
            }
            result.append(contentsOf: pieces)
        }
        return result
    }
}
