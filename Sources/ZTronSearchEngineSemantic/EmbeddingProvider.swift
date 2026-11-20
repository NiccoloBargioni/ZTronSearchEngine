import Foundation

/// Turns text into vectors of one embedding space.
///
/// The model behind the semantic channel is swappable: the engine only ever talks to this
/// protocol, production injects ``CoreMLEmbeddingProvider`` and tests inject a deterministic
/// fake (specification section 7.3).
///
/// Conformers load their model lazily, on the first call to ``encode(_:locale:)``, and release
/// it in ``unload()``; the next call loads it again.
public protocol EmbeddingProvider: Sendable {
    /// Identity of the embedding space. Recorded in vector files and graph files; a file written
    /// for another model is refused.
    var modelID: String { get }
    /// Dimensions of every vector the provider returns; at most
    /// ``SemanticLimits/maximumDimensions``.
    var dimensions: Int { get }

    /// Encodes `text`, a query, into a unit-length vector of ``dimensions`` components.
    ///
    /// - Parameters:
    ///   - text: The text to embed.
    ///   - locale: The language of `text` when the caller knows it; multilingual models ignore it.
    func encode(_ text: String, locale: Locale?) async throws -> [Float]

    /// Encodes `text`, the embedding text of an item, into a unit-length vector.
    ///
    /// Asymmetric models embed queries and documents differently, with a prefix for each
    /// (`"query: "` and `"passage: "` for the multilingual-e5 family); ``SemanticIndex`` encodes
    /// the items it embeds on device through this call and queries through
    /// ``encode(_:locale:)``. A symmetric model encodes both the same way, which is the default.
    func encodeDocument(_ text: String, locale: Locale?) async throws -> [Float]

    /// Releases the model. It loads again on the next call to ``encode(_:locale:)``.
    func unload() async
}

extension EmbeddingProvider {
    /// Symmetric by default: a document is encoded like a query.
    public func encodeDocument(_ text: String, locale: Locale?) async throws -> [Float] {
        try await encode(text, locale: locale)
    }
}
