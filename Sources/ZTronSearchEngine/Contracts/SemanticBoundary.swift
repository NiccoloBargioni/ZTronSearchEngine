import Foundation

/// One neighbour returned by the semantic channel.
public struct SemanticMatch: Sendable, Hashable {
    public let id: SearchableID
    /// Cosine similarity between the query and the item, in -1...1.
    public let similarity: Float

    public init(id: SearchableID, similarity: Float) {
        self.id = id
        self.similarity = similarity
    }
}

/// The boundary through which the semantic channel is injected into core.
///
/// Core never imports `ZTronSearchEngineSemantic`; it only streams through this protocol, so the
/// model is swappable and tests use a deterministic fake (specification section 7.3).
///
/// Encoding and neighbour search are separate calls on purpose. Indexed contexts ask for the
/// nearest neighbours of the encoded query; scan contexts only ask for the encoding and compare
/// it with the vectors their items carry by brute-force dot product, never through HNSW
/// (section 9.1, rule 4).
public protocol SemanticSearching: Sendable {
    /// Identity of the embedding space. Recorded in persisted indexes; a mismatch discards them.
    var modelID: String { get }
    /// Dimensions of every vector in the space; at most 384.
    var dimensions: Int { get }

    /// Encodes a query into a unit-length vector. Only queries are ever encoded at runtime.
    func encodeQuery(_ text: String, locale: Locale?) async throws -> [Float]
    /// The `limit` nearest items to a query vector, best first.
    func nearest(to vector: [Float], limit: Int) async throws -> [SemanticMatch]

    /// Adds or replaces precomputed item vectors; a malformed vector refuses the whole batch.
    func upsert(_ vectors: [SearchableID: [Float]]) async throws
    /// Adds or replaces the vectors that are valid for this space (width, finite, non-zero) and
    /// returns the ids of the ones refused, each with the reason, so one malformed item vector
    /// costs that item its semantic reach and not the whole context (section 9.1). The default
    /// calls ``upsert(_:)`` and, when that refuses the batch, returns every id with the error's
    /// description.
    func upsertValid(_ vectors: [SearchableID: [Float]]) async throws -> [SearchableID: String]
    func remove(_ ids: [SearchableID]) async

    /// Switches to the vector set shipped for a locale, with base fallback, when the pipeline
    /// ships per-locale sets. Items are never re-embedded on device.
    func setLocale(_ languageTag: String) async
    /// Loads the embedding model ahead of the first query, off the query's hard cap. The service
    /// calls it when a search session starts and when the app comes to the foreground; the
    /// default does nothing, and a provider that loads lazily keeps working, at the cost of its
    /// first query (section 15.2: a reload costs up to 800 ms, the query cap is 300 ms). A load
    /// that fails throws; the service notes it and the query path loads lazily as before.
    func prepare() async throws
    /// Releases the embedding model. It reloads lazily on the next query.
    func unload() async
    /// Writes the vector set as it is now wherever the channel keeps it on disk, when it keeps
    /// one. The service calls it at its own persistence points (with the lexical index, about a
    /// second after the last mutation), so an item removed at runtime does not come back as a
    /// dead vector at the next launch. The default does nothing.
    func persist() async
}

extension SemanticSearching {
    public func setLocale(_ languageTag: String) async {}
    public func prepare() async throws {}
    public func persist() async {}
    public func upsertValid(_ vectors: [SearchableID: [Float]]) async throws -> [SearchableID: String] {
        do {
            try await upsert(vectors)
            return [:]
        } catch {
            let reason = String(describing: error)
            return Dictionary(uniqueKeysWithValues: vectors.keys.map { ($0, reason) })
        }
    }
}

/// The boundary through which the cross-encoder stage is injected into core (section 7.4).
public protocol Reranking: Sendable {
    var modelID: String { get }

    /// The capability gate under ``RerankingMode/auto``: the persisted calibration verdict,
    /// measured on first use. Never consulted under `.on` or `.off`.
    func isEnabled() async -> Bool
    /// The verdict a previous launch persisted, when one is stored for this model and device:
    /// read before the first query, so that query is reranked without a calibration pass. `nil`
    /// (the default) means "not known": the service measures through ``isEnabled()`` after the
    /// first semantic snapshot, as before.
    func knownVerdict() async -> Bool?
    /// Scores each (query, passage) pair in one batched call; higher is more relevant.
    func scores(query: String, passages: [String]) async throws -> [Float]
    /// Called after three consecutive cap breaches: the verdict must be measured again at the
    /// next launch.
    func invalidateCalibration() async
    /// Loads the model ahead of the first rerank, off the stage's hard cap. The service calls it
    /// once the gate is enabled; the default does nothing. A load that fails throws; the stage
    /// then loads lazily.
    func prepare() async throws
    /// Releases the model. It reloads lazily on the next rerank.
    func unload() async
}

extension Reranking {
    public func invalidateCalibration() async {}
    public func prepare() async throws {}
    public func knownVerdict() async -> Bool? { nil }
}
