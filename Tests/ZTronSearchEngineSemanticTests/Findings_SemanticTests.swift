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
        let stored = try XCTUnwrap(await index.vector(for: composed))
        XCTAssertEqual(VectorKernels.dot(stored, second), 1, accuracy: 0.01, "the replacement is what is stored")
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
        let catalog = try XCTUnwrap(try await VectorSetCatalog.discover(in: directory.url))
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
        let catalog = try XCTUnwrap(try await VectorSetCatalog.discover(in: directory.url))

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
}

private extension Data {
    /// A little-endian 64-bit word at `offset`.
    func word(at offset: Int) -> UInt64 {
        UInt64(littleEndian: withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt64.self) })
    }

    mutating func setWord(_ value: UInt64, at offset: Int) {
        replaceSubrange(offset..<(offset + 8), with: withUnsafeBytes(of: value.littleEndian) { Array($0) })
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
