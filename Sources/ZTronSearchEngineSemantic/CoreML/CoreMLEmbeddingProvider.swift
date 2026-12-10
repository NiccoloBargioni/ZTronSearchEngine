import Foundation
import os

/// The production ``EmbeddingProvider``: a multilingual sentence-embedding model converted to
/// Core ML (`Scripts/semantic/convert_embedding_model.py`).
///
/// Encoding a text tokenizes it with the tokenizer found next to the model, pads or truncates
/// it to the 128-token window, runs the model, mean-pools the token embeddings under the
/// attention mask (or takes the pooled output when the model has one) and scales the result to
/// unit length. Queries carry the model's query prefix, items embedded on device its document
/// prefix (``Configuration/queryPrefix``, ``Configuration/documentPrefix``).
///
/// The model and its tokenizer load lazily, on the first call to ``encode(_:locale:)``, and
/// ``unload()`` releases them. The budget of 80 MB (specification sections 15.2 and 15.5) is
/// checked twice: against the model's files before anything is loaded, and against what the
/// load adds to the process's resident memory once it is done. A model over either is not
/// used: refused before the load, or released again after it.
///
/// The actor runs on its own serial queue: loading a model and running a prediction are
/// synchronous Core ML calls that must not block the cooperative thread pool (specification
/// section 11, rule 7). `MLModel` offers an asynchronous prediction only from iOS 17 on; the
/// synchronous call on a private queue behaves the same on every system the package supports.
public actor CoreMLEmbeddingProvider: EmbeddingProvider {
    /// Settings of a ``CoreMLEmbeddingProvider``.
    public struct Configuration: Sendable, Hashable {
        /// The compiled model, a `.mlmodelc` directory.
        public var modelURL: URL
        /// Identity of the embedding space; recorded in vector files and graph files.
        public var modelID: String
        /// Width of the model's sentence vectors; at most 384.
        public var dimensions: Int
        /// Processors Core ML may use. The reference device only has the CPU.
        public var computeUnits: ModelComputeUnits
        /// The input window, in tokens.
        public var sequenceLength: Int
        /// The names of the model's inputs and output.
        public var features: ModelFeatureNames
        /// How a sentence vector is made from the model's output.
        public var pooling: EmbeddingPoolingStrategy
        /// Text put in front of every query. Some models are trained with one, e.g.
        /// `"query: "` for the multilingual-e5 family.
        public var queryPrefix: String
        /// Text put in front of every item text embedded on device
        /// (``SemanticIndex/embedMissing(_:locale:)``): the document form of an asymmetric
        /// model, e.g. `"passage: "` for the multilingual-e5 family. Empty for symmetric models.
        public var documentPrefix: String
        /// Where the tokenizer files are. `nil` looks next to the model
        /// (``TokenizerLoader/tokenizerDirectory(forModelAt:)``).
        public var tokenizerDirectory: URL?
        /// The most the model may take on disk, in bytes. Checked before anything is loaded.
        public var sizeBudget: Int64
        /// The most the loaded model, with its tokenizer, may add to the process's resident
        /// memory, in bytes (specification section 15.2). Measured as the growth of the physical
        /// footprint across the load; a model over it is released again and refused.
        public var residentBudget: Int64
        /// Release the tokenizer together with the model. A 250,000-piece vocabulary takes a
        /// few megabytes and a moment to parse; keeping it shortens the reload.
        public var releasesTokenizerOnUnload: Bool

        /// Creates a configuration; the window is at least one token.
        public init(
            modelURL: URL,
            modelID: String,
            dimensions: Int,
            computeUnits: ModelComputeUnits = .all,
            sequenceLength: Int = SemanticLimits.tokenWindow,
            features: ModelFeatureNames = ModelFeatureNames(),
            pooling: EmbeddingPoolingStrategy = .automatic,
            queryPrefix: String = "",
            documentPrefix: String = "",
            tokenizerDirectory: URL? = nil,
            sizeBudget: Int64 = SemanticLimits.embeddingModelBudget,
            residentBudget: Int64 = SemanticLimits.embeddingModelBudget,
            releasesTokenizerOnUnload: Bool = true
        ) {
            self.modelURL = modelURL
            self.modelID = modelID
            self.dimensions = dimensions
            self.computeUnits = computeUnits
            self.sequenceLength = max(1, sequenceLength)
            self.features = features
            self.pooling = pooling
            self.queryPrefix = queryPrefix
            self.documentPrefix = documentPrefix
            self.tokenizerDirectory = tokenizerDirectory
            self.sizeBudget = sizeBudget
            self.residentBudget = residentBudget
            self.releasesTokenizerOnUnload = releasesTokenizerOnUnload
        }
    }

    /// Identity of the embedding space.
    public nonisolated let modelID: String
    /// Width of the vectors the provider returns.
    public nonisolated let dimensions: Int
    /// The settings the provider was created with.
    public nonisolated let configuration: Configuration

    private let loader: SequenceModelLoader
    private let executor: SerialQueueExecutor
    private var tokenizer: (any TextTokenizing)?
    private var model: (any SequenceModelRunning)?
    private var fingerprint: UInt64?

    /// The provider's private serial queue: Core ML's synchronous calls run there, not on the
    /// cooperative thread pool.
    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        executor.asUnownedSerialExecutor()
    }

    /// Creates a provider for the compiled model named by `configuration`. Nothing is loaded yet.
    public init(configuration: Configuration) {
        self.init(configuration: configuration, loader: .coreML)
    }

    /// The designated initializer; tests substitute the loader.
    init(configuration: Configuration, loader: SequenceModelLoader) {
        self.configuration = configuration
        self.modelID = configuration.modelID
        self.dimensions = configuration.dimensions
        self.loader = loader
        self.executor = SerialQueueExecutor(label: "com.ztron.searchengine.semantic.embedding-model")
    }

    /// `true` while the model is in memory.
    public var isLoaded: Bool { model != nil }
    /// How many times the model was brought into memory since the adapter was created.
    public private(set) var loadCount = 0
    /// How many calls the model has served. A rerank is one call, whatever the number of pairs.
    public private(set) var predictionCount = 0
    /// What the last load added to the process's resident memory, in bytes: the model and, on
    /// the first load, its tokenizer. `nil` before the first load. The first load of a process
    /// is the honest measurement; a reload after ``unload()`` may read lower, because the
    /// allocator can hand the model the memory the previous load released.
    public private(set) var residentFootprint: Int64?
    /// The footprint of a load that was refused. The model is not tried again in this process:
    /// the allocator hands a later load the memory the refused one released, so the next
    /// measurement would read lower, not because the model got smaller.
    private var refusedResident: Int64?

    /// Encodes a query into a unit-length vector, loading the model first when needed.
    ///
    /// - Throws: ``SemanticError/modelOverBudget(bytes:budget:)`` when the model's files exceed
    ///   the budget, ``SemanticError/modelResidentOverBudget(bytes:budget:)`` when the loaded
    ///   model does, ``SemanticError/tokenizerUnavailable(_:)`` or
    ///   ``SemanticError/modelUnavailable(_:)`` when it cannot be loaded or run,
    ///   ``SemanticError/dimensionMismatch(expected:found:)`` when its width is not
    ///   ``dimensions``, `CancellationError` when the task is cancelled before the model runs.
    public func encode(_ text: String, locale: Locale?) async throws -> [Float] {
        try encode(text, prefix: configuration.queryPrefix)
    }

    /// Encodes the embedding text of an item into a unit-length vector, with the model's
    /// document prefix. Same errors as ``encode(_:locale:)``.
    public func encodeDocument(_ text: String, locale: Locale?) async throws -> [Float] {
        try encode(text, prefix: configuration.documentPrefix)
    }

    private func encode(_ text: String, prefix: String) throws -> [Float] {
        try Task.checkCancellation()
        let (tokenizer, model) = try load()
        // The load can take hundreds of milliseconds; a task cancelled meanwhile does not run the model.
        try Task.checkCancellation()
        let batch = ModelInputBatch.texts([prefix + text], tokenizer: tokenizer, sequenceLength: configuration.sequenceLength)
        predictionCount += 1
        let outputs = try model.predict(batch)
        guard outputs.count == 1 else {
            throw SemanticError.unexpectedModelOutput("\(outputs.count) outputs for one text")
        }
        return try EmbeddingPooling.sentenceVector(
            from: outputs[0], attentionMask: batch.attentionMask(row: 0),
            strategy: configuration.pooling, dimensions: dimensions
        )
    }

    /// Loads the model and its tokenizer now, with the same budget checks as a query's load,
    /// so that the first query does not pay for it inside core's hard cap. Nothing is encoded;
    /// a model already loaded costs nothing.
    public func prepare() async throws {
        try Task.checkCancellation()
        _ = try load()
    }

    /// Releases the model. It loads again on the next ``encode(_:locale:)``.
    public func unload() async {
        model = nil
        if configuration.releasesTokenizerOnUnload {
            tokenizer = nil
        }
    }

    /// A fingerprint of the model's files: every regular file of the compiled model, by
    /// relative path, size and content. New weights under the same ``modelID`` get another
    /// fingerprint, and ``SemanticIndex`` refuses vector files recorded for them.
    ///
    /// Read once per process and cached; the files are memory-mapped and read on the actor's own
    /// queue, so the one pass over the model (its size on disk, 80 MB at the budget) blocks
    /// nothing else. `nil` for a model that is not on disk: nothing to fingerprint, and it will
    /// not load either.
    ///
    /// - Throws: ``SemanticError/io(_:)`` when the model's files cannot be read.
    public func modelFingerprint() async throws -> UInt64? {
        if let fingerprint { return fingerprint }
        let computed = try loader.fingerprint(configuration.modelURL)
        fingerprint = computed
        return computed
    }

    private func load() throws -> (any TextTokenizing, any SequenceModelRunning) {
        if let tokenizer, let model { return (tokenizer, model) }
        if let refusedResident {
            throw SemanticError.modelResidentOverBudget(bytes: refusedResident, budget: configuration.residentBudget)
        }
        // The budget on disk first: a model that does not fit is refused before anything is loaded.
        let bytes = try loader.footprint(configuration.modelURL)
        guard bytes <= configuration.sizeBudget else {
            throw SemanticError.modelOverBudget(bytes: bytes, budget: configuration.sizeBudget)
        }
        // Then the budget in memory, measured as what the load adds to the process's physical
        // footprint (specification section 15.2): weights the iOS 15 conversion route expands
        // at load count here, not on disk. Over it, the model is released again, the error
        // names both figures, and the channel is skipped (section 15.5).
        let before = loader.residentFootprint()
        let tokenizer = try self.tokenizer ?? loader.tokenizer(configuration.modelURL, configuration.tokenizerDirectory)
        let model = try loader.model(
            configuration.modelURL, configuration.computeUnits, configuration.features, configuration.sequenceLength, .embedding
        )
        let resident = max(0, loader.residentFootprint() - before)
        residentFootprint = resident
        Logger.semantic.info(
            "embedding model loaded: \(bytes, privacy: .public) bytes on disk, \(resident, privacy: .public) bytes resident, budget \(self.configuration.residentBudget, privacy: .public)"
        )
        guard resident <= configuration.residentBudget else {
            refusedResident = resident
            throw SemanticError.modelResidentOverBudget(bytes: resident, budget: configuration.residentBudget)
        }
        self.tokenizer = tokenizer
        self.model = model
        loadCount += 1
        return (tokenizer, model)
    }
}
