import Foundation
import ZTronSearchEngine

/// A deterministic embedding that knows nothing: feature hashing of the folded Latin tokens and
/// the Japanese character bigrams of a text into `dimensions` coordinates, scaled to unit length.
///
/// The non-oracle counterpart of ``FakeEmbeddingProvider``. That fake maps a concept's synonyms
/// and translations onto one vector, so paraphrase and cross-language queries find their items by
/// construction; this one gives every distinct token its own pseudo-random direction, so two
/// texts are close only when they share tokens. A relevance gate this embedding passes is carried
/// by the lexical channels or by shared tokens, not by meaning; a gate it fails is one that needs
/// a model that understands the query (C2-m06-tests-gates-11).
///
/// Nothing is random at run time: the same text yields the same vector on every run and platform.
public struct HashingEmbeddingProvider: FakeEmbedding {
    /// Dimensions of every vector.
    public let dimensions: Int
    /// Identity of the space.
    public let modelID: String
    /// Words of an item's text that enter its composition, as for the lexicon fake.
    public let shortDescriptionWordLimit = 24

    /// Creates a space. `dimensions` is clamped to `8...384`.
    public init(dimensions: Int = FakeEmbeddingProvider.maximumDimensions) {
        let clamped = min(max(dimensions, 8), FakeEmbeddingProvider.maximumDimensions)
        self.dimensions = clamped
        self.modelID = "hashing-token-embedding-v1-d\(clamped)"
    }

    /// The unit vector of a text: one hashed direction per Latin token, one per Japanese bigram.
    public func vector(for text: String) -> [Float] {
        encode(text)
    }

    /// The same as ``vector(for:)``: a token hasher has no notion of a partial word.
    public func queryVector(for text: String) -> [Float] {
        encode(text)
    }

    private func encode(_ text: String) -> [Float] {
        var sum = [Float](repeating: 0, count: dimensions)
        let dimensions = self.dimensions
        // A token touches four coordinates picked by its hash, with a sign each.
        func add(_ hash: UInt64) {
            let mixed = SeededGenerator.mix(hash)
            for slot in 0..<4 {
                let position = Int((mixed >> UInt64(slot * 12)) & 0xFFF) % dimensions
                let negative = (mixed >> UInt64(60 + slot)) & 1 == 1
                sum[position] += negative ? -1 : 1
            }
        }
        FixtureText.scan(text) { piece in
            switch piece {
            case .latin(let bytes):
                add(FixtureText.hash(bytes))
            case .japanese(let scalars):
                // Character bigrams: the unit the engine indexes scripts without word spacing by.
                guard scalars.count > 1 else {
                    if scalars.count == 1 { add(FixtureText.hash(scalars)) }
                    return
                }
                for index in 0..<(scalars.count - 1) {
                    var pair = [scalars[index], scalars[index + 1]]
                    pair.withUnsafeMutableBufferPointer { add(FixtureText.hash(UnsafeBufferPointer($0))) }
                }
            }
        }
        return FakeEmbeddingProvider.normalized(sum)
    }
}
