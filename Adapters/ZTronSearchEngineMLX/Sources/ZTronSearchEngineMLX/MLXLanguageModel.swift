import Foundation
import MLX
import MLXLLM
import MLXLMCommon
import os
import ZTronSearchEngine

/// The MLX runtime behind core's `LocalLanguageModel` boundary (specification section 14).
///
/// One instance owns one model: its weights, its tokenizer and the chat template that ships with
/// it. All of it is read from a local directory; the runtime never opens a network connection.
///
/// ## Threading
///
/// The actor runs on a thread of its own instead of Swift's cooperative pool. Applying the chat
/// template, the prompt prefill and every decode step happen on that thread, so a generation
/// never occupies a cooperative thread. A generation is one uninterrupted job: other calls to the
/// same instance (`countTokens`, `load`, another `generate`) wait until it ends, in arrival order.
/// Reading the weight files is done by mlx-swift-lm on a global dispatch queue.
///
/// ## Events
///
/// `generate(_:)` yields `.delta` for each decoded piece of visible text, then one `.usage`, then
/// one `.finished`, and ends. `<think>` blocks never reach `.delta`. Errors found before the first
/// token (no model loaded, a prompt that does not fit) end the stream by throwing.
///
/// ## Cancellation
///
/// A generation stops when the consumer of its stream goes away (its task is cancelled or it
/// stops iterating), when ``cancelGenerations()`` is called and when `unload()` is called. No
/// token is requested after that: at most the token that was being computed completes. A
/// consumer that went away cannot receive anything more, so `.finished(.cancelled)` reaches only
/// consumers whose generation was stopped by ``cancelGenerations()`` or `unload()`. During the
/// prompt prefill, cancellation takes effect between two prefill chunks of
/// `Tuning.prefillStepSize` tokens, one of which is in flight at a time.
public actor MLXLanguageModel: LocalLanguageModel {
    /// Knobs of the runtime that are not part of core's contract.
    public struct Tuning: Sendable, Hashable {
        /// Upper bound, in bytes, of the buffers MLX keeps for reuse after they are freed.
        ///
        /// MLX's default lets this cache grow to gigabytes, which an iPhone does not survive. The
        /// limit is a process-wide MLX setting and is applied on every `load`. `nil` leaves MLX's
        /// own setting alone.
        public var bufferCacheLimit: Int?

        /// Most prompt tokens evaluated in one forward pass while the prompt is prefilled.
        ///
        /// The runtime waits for each chunk before the next one is submitted and cancellation is
        /// checked in between, so a cancellation during the prefill takes effect within one
        /// chunk: a smaller chunk means a shorter wait and costs some prefill throughput. `nil`
        /// keeps the model's own default (512 for Qwen3), which lets a cancellation wait for a
        /// whole 512-token forward.
        public var prefillStepSize: Int?

        /// The prefill chunk used unless told otherwise: 64 tokens. Measured with Qwen3-1.7B-4bit
        /// on an M3 (see the README), one 64-token chunk keeps the cancellation latency during the
        /// prefill within the 150 ms of specification section 15.6 with margin, at no measurable
        /// cost in time to first token.
        public static let defaultPrefillStepSize = 64

        /// Creates a tuning.
        public init(bufferCacheLimit: Int? = 32 * 1024 * 1024, prefillStepSize: Int? = Tuning.defaultPrefillStepSize) {
            self.bufferCacheLimit = bufferCacheLimit
            self.prefillStepSize = prefillStepSize
        }

        /// A 32 MB buffer cache and 64-token prefill chunks.
        public static let `default` = Tuning()
    }

    /// The working window of specification section 14.2, in tokens.
    public static let defaultContextWindow = 4_096

    /// Physical memory the device gate asks for: what a device sold with 6 GB reports
    /// (specification section 14.4).
    ///
    /// iOS reports less than the marketed size. The repository's fixtures record 2,104,541,184,
    /// 2,960,523,264 and 3,952,000,000 bytes for devices sold as 2, 3 and 4 GB (86-98% of the
    /// binary size), so a device sold as 6 GB reports about 5.5-5.9 × 10⁹ bytes, and a floor of
    /// 6 × 1024³ bytes would refuse every one of them. 4.5 GiB, 4,831,838,208 bytes, is the
    /// midpoint between what a 4 GB device reports (at most 4.0 × 10⁹) and what a 6 GB one
    /// reports: the first stays 18% below it, the second clears it by 14% or more. The gate
    /// compares bytes, so the floor is a byte count; a figure rounded to whole gigabytes would
    /// refuse a 6 GB device that reports 5.29 GiB.
    public static let minimumPhysicalMemory: Int64 = 9 * 512 * 1024 * 1024

    /// The OS floor of mlx-swift on the platform this was built for: iOS 17.0, or macOS 14.0.
    ///
    /// The device gate compares it with the version the process runs on, and on a Mac that is
    /// the macOS version. A flat 17.0 would switch chat off on macOS 14 and 15.
    public static let minimumOS: OperatingSystemVersion = {
        #if os(macOS)
            return OperatingSystemVersion(majorVersion: 14, minorVersion: 0, patchVersion: 0)
        #else
            return OperatingSystemVersion(majorVersion: 17, minorVersion: 0, patchVersion: 0)
        #endif
    }()

    /// What Qwen3's ChatML template adds to a rendered prompt, measured with the real tokenizer
    /// and template of `mlx-community/Qwen3-1.7B-4bit` (`Findings_MLXTests`, report #8): every
    /// message costs `<|im_start|>`, the role, a newline, `<|im_end|>` and a newline (5 tokens);
    /// the generation prompt costs 3 tokens, plus the empty `<think>` block (4 tokens) that the
    /// template closes when thinking is off. 7 per prompt covers both settings.
    public static let chatMLTemplateOverhead = ChatTemplateOverhead(tokensPerMessage: 5, tokensPerPrompt: 7)

    /// The descriptor of this runtime for `asset`: a 4,096-token window unless told otherwise,
    /// 6 GB of physical memory, ``minimumOS``, and ``chatMLTemplateOverhead`` so core's prompt
    /// budget counts what the template really adds.
    public static func descriptor(
        for asset: ModelAsset,
        contextWindow: Int = MLXLanguageModel.defaultContextWindow
    ) -> LanguageModelDescriptor {
        LanguageModelDescriptor(
            asset: asset,
            contextWindow: contextWindow,
            minimumPhysicalMemory: minimumPhysicalMemory,
            minimumOS: minimumOS,
            templateOverhead: chatMLTemplateOverhead
        )
    }

    /// What core's device gate reads: the asset, the context window, and the memory and OS floors.
    public nonisolated let descriptor: LanguageModelDescriptor

    /// The tuning this instance was created with.
    public nonisolated let tuning: Tuning

    private nonisolated let executor: DedicatedThreadExecutor
    /// Reads the weights: mlx-swift-lm's factory, or a stand-in in the unit tests.
    private nonisolated let loader: any ModelContextLoading
    /// The generations that are running or waiting for the thread.
    nonisolated let generations = GenerationRegistry()

    /// The executor of the actor: one dedicated thread, not Swift's cooperative pool.
    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        executor.asUnownedSerialExecutor()
    }

    /// What `load` leaves behind.
    private struct LoadedModel {
        /// Standardized path of the directory, the identity loads are compared by.
        let directoryPath: String
        let context: ModelContext
        let stopTokens: StopTokens
        let generationConfig: AssetGenerationConfig?
    }

    /// A load that has not finished yet.
    private struct PendingLoad {
        let id: UInt64
        let directoryPath: String
        let task: Task<Void, Error>
        /// What the callers of `load` wait for.
        let completion: LoadCompletion
    }

    private var loaded: LoadedModel?
    private var pendingLoad: PendingLoad?
    /// The task of a load that `unload()` or another `load` superseded while its weights were
    /// being read. mlx-swift-lm reads the weights without a cancellation point, so the task ends
    /// only when the read ends; the next load waits for it first, so that one copy of the weights
    /// is being read at any time.
    private var supersededRead: Task<Void, Error>?
    private var loadCounter: UInt64 = 0
    /// The directory of the last successful load, kept across `unload()` for token counting.
    private var lastDirectory: URL?
    /// A tokenizer loaded on its own to count tokens while no model is loaded.
    private var standbyTokenizer: Task<(any MLXLMCommon.Tokenizer)?, Never>?

    /// Creates a runtime for `asset` with the descriptor of ``descriptor(for:contextWindow:)``.
    ///
    /// Nothing is loaded yet. For the reference model, `asset` comes from
    /// ``Qwen3Asset/asset(pinnedManifestAt:)``.
    public init(
        asset: ModelAsset,
        contextWindow: Int = MLXLanguageModel.defaultContextWindow,
        tuning: Tuning = .default
    ) {
        self.init(descriptor: Self.descriptor(for: asset, contextWindow: contextWindow), tuning: tuning)
    }

    /// Creates a runtime with a descriptor of the caller's making.
    public init(descriptor: LanguageModelDescriptor, tuning: Tuning = .default) {
        self.init(descriptor: descriptor, tuning: tuning, loader: FactoryModelContextLoader())
    }

    /// Creates a runtime whose weights are read by `loader`. The unit tests stand in a reader
    /// that needs no weights; everything else uses mlx-swift-lm's factory.
    init(descriptor: LanguageModelDescriptor, tuning: Tuning, loader: any ModelContextLoading) {
        self.descriptor = descriptor
        self.tuning = tuning
        self.loader = loader
        self.executor = DedicatedThreadExecutor(threadName: "ZTronSearchEngineMLX.MLXLanguageModel")
    }

    deinit {
        executor.shutdown()
    }

    // MARK: - Loading

    /// Loads the weights, the tokenizer and the chat template from `directory`.
    ///
    /// The directory must hold `config.json`, `tokenizer.json`, `tokenizer_config.json`, at least
    /// one `.safetensors` file and a chat template (inside `tokenizer_config.json`, or as
    /// `chat_template.jinja` / `chat_template.json`). This is checked first, before MLX is
    /// touched, and reported as ``MLXLanguageModelError``. Only local files are read.
    ///
    /// Loading the directory that is already loaded does nothing. A second call for a directory
    /// that is still loading waits for that load. Loading another directory unloads the current
    /// model first. A load that `unload()` or another `load` overtakes throws
    /// ``MLXLanguageModelError/loadSuperseded`` to its callers as soon as it is overtaken.
    ///
    /// A caller whose task is cancelled stops waiting with `CancellationError`; the load itself
    /// goes on for the other callers and for the next `generate`. The weight read inside
    /// mlx-swift-lm has no cancellation point, so a load that is overtaken keeps reading until
    /// the read ends and drops the result then; a load that follows waits for that read to end
    /// before it starts its own, so one copy of the weights is read at a time.
    public func load(from directory: URL) async throws {
        let directory = directory.standardizedFileURL
        let path = directory.path
        if let loaded, loaded.directoryPath == path {
            return
        }
        if let pendingLoad, pendingLoad.directoryPath == path {
            return try await pendingLoad.completion.wait()
        }

        // Another directory, or nothing loaded yet. A tokenizer that was loaded to count tokens
        // for this very directory is handed to the load instead of being parsed again.
        let standby = lastDirectory?.path == path ? standbyTokenizer : nil
        releaseModel()
        loadCounter += 1
        let id = loadCounter
        let completion = LoadCompletion()
        let superseded = supersededRead
        let task = Task {
            try await self.performLoad(from: directory, id: id, reusing: standby, after: superseded, completion: completion)
        }
        pendingLoad = PendingLoad(id: id, directoryPath: path, task: task, completion: completion)
        try await completion.wait()
    }

    private func performLoad(
        from directory: URL,
        id: UInt64,
        reusing standby: Task<(any MLXLMCommon.Tokenizer)?, Never>?,
        after superseded: Task<Void, Error>?,
        completion: LoadCompletion
    ) async throws {
        defer {
            if pendingLoad?.id == id {
                pendingLoad = nil
            }
        }
        do {
            // One read of the weights at a time: a load overtaken while reading cannot stop, so
            // wait for its read to end before another begins.
            if let superseded {
                _ = await superseded.result
            }
            guard pendingLoad?.id == id, !Task.isCancelled else {
                throw MLXLanguageModelError.loadSuperseded
            }

            // Plain file inspection first: a directory that cannot work is rejected before any MLX
            // state exists.
            let validated = try ModelDirectory(validating: directory)
            let generationConfig = try AssetGenerationConfig.load(from: validated.url)

            // The tokenizer loads while mlx-swift-lm reads the weights.
            let tokenizerTask = Task<any MLXLMCommon.Tokenizer, Error>.detached {
                if let tokenizer = await standby?.value {
                    return tokenizer
                }
                return try await LocalTokenizerLoader().load(from: validated.url)
            }

            let context: ModelContext
            do {
                context = try await loader.load(
                    from: validated.url,
                    using: SharedTokenizerLoader(task: tokenizerTask),
                    bufferCacheLimit: tuning.bufferCacheLimit
                )
            } catch {
                guard pendingLoad?.id == id else {
                    // Overtaken while reading: whatever ended the read, the outcome is moot.
                    loader.releaseBuffers()
                    throw MLXLanguageModelError.loadSuperseded
                }
                if let error = error as? MLXLanguageModelError {
                    throw error
                }
                throw MLXLanguageModelError.loadFailed(Self.describe(error))
            }

            guard pendingLoad?.id == id else {
                // `unload()` or another `load` ran while the weights were being read. The context
                // dies with this scope; hand its buffers back.
                loader.releaseBuffers()
                throw MLXLanguageModelError.loadSuperseded
            }

            let tokenizer = context.tokenizer
            let extraTokenIDs = context.configuration.extraEOSTokens.compactMap { tokenizer.convertTokenToId($0) }
            loaded = LoadedModel(
                directoryPath: directory.path,
                context: context,
                stopTokens: StopTokens(
                    configured: context.configuration.eosTokenIds,
                    eosTokenID: tokenizer.eosTokenId,
                    unknownTokenID: tokenizer.unknownTokenId,
                    extraTokenIDs: extraTokenIDs
                ),
                generationConfig: generationConfig
            )
            lastDirectory = directory
            standbyTokenizer = nil
            completion.resolve(.success(()))
        } catch {
            // A completion that `releaseModel()` resolved already keeps its `loadSuperseded`.
            completion.resolve(.failure(error))
            throw error
        }
    }

    /// Stops every generation, frees the weights, the tokenizer and the chat template, and
    /// empties MLX's buffer cache.
    ///
    /// Generations that are running or waiting end with `.finished(.cancelled)`; the one that is
    /// running stops within one token. A load in progress is abandoned: its callers get
    /// ``MLXLanguageModelError/loadSuperseded`` at once, and the weights it was reading are
    /// dropped as soon as mlx-swift-lm's read ends, which has no cancellation point. The model
    /// files stay on disk.
    public nonisolated func unload() async {
        generations.cancelAll()
        await releaseModel()
    }

    private func releaseModel() {
        if let pendingLoad {
            // The callers learn now. The task is cancelled for the sake of any cancellation point
            // the reader has; the read of mlx-swift-lm 3.32.3 has none and ends on its own.
            pendingLoad.completion.resolve(.failure(MLXLanguageModelError.loadSuperseded))
            pendingLoad.task.cancel()
            supersededRead = pendingLoad.task
            self.pendingLoad = nil
        }
        standbyTokenizer = nil
        guard loaded != nil else {
            // Nothing was loaded, so MLX may never have been initialised: leave it alone.
            return
        }
        loaded = nil
        loader.releaseBuffers()
    }

    /// `true` while a model is loaded.
    public var isLoaded: Bool {
        loaded != nil
    }

    // MARK: - Tokens

    /// The number of tokens `text` encodes to, without special tokens.
    ///
    /// While a model is loaded this is the count of its tokenizer. After `unload()` the tokenizer
    /// alone is loaded again from the last directory, on first use, so counts stay exact between
    /// an idle unload and the next load. Before the first successful load there is no tokenizer:
    /// the result is then the number of UTF-8 bytes of the NFC form of `text`, which a byte-level
    /// BPE tokenizer that normalizes to NFC first, as Qwen3's does, cannot exceed: every byte of
    /// the normalized text starts one symbol, and merges and added tokens only reduce the count.
    /// The text's own byte count would not do, because NFC expands some code points (U+0F73
    /// becomes U+0F71 U+0F72). It is an upper bound to budget with, not a count.
    public func countTokens(_ text: String) async -> Int {
        guard !text.isEmpty else { return 0 }
        guard let tokenizer = await countingTokenizer() else {
            return text.precomposedStringWithCanonicalMapping.utf8.count
        }
        return tokenizer.encode(text: text, addSpecialTokens: false).count
    }

    private func countingTokenizer() async -> (any MLXLMCommon.Tokenizer)? {
        if let loaded {
            return loaded.context.tokenizer
        }
        if standbyTokenizer == nil, let directory = lastDirectory {
            standbyTokenizer = Task.detached {
                try? await LocalTokenizerLoader().load(from: directory)
            }
        }
        return await standbyTokenizer?.value
    }

    // MARK: - Generation

    /// Generates a reply to `request.messages`.
    ///
    /// The messages are rendered with the chat template of the asset. Thinking mode is requested
    /// from the template through its `enable_thinking` variable and is off unless
    /// `request.options.thinking` is `true`; whatever the model does, `<think>` blocks are removed
    /// from the text. Sampling follows ``SamplingPlan``. The reply never takes the prompt plus the
    /// generated tokens past `descriptor.contextWindow`: a prompt that leaves no room throws
    /// ``MLXLanguageModelError/promptTooLong(promptTokens:contextWindow:)``, and a reply that
    /// reaches the edge of the window ends with `.finished(.maxTokens)`.
    ///
    /// `.usage` reports the tokens of the rendered prompt and the tokens the model produced,
    /// those inside `<think>` blocks included and the end-of-turn token excluded.
    public nonisolated func generate(_ request: GenerationRequest) -> AsyncThrowingStream<GenerationEvent, Error> {
        generate(request, timing: nil)
    }

    /// ``generate(_:)`` that also records when each token is produced, for the calibration.
    nonisolated func generate(_ request: GenerationRequest, timing: GenerationTiming?) -> AsyncThrowingStream<GenerationEvent, Error> {
        let (stream, continuation) = AsyncThrowingStream<GenerationEvent, Error>.makeStream()
        let cancellation = generations.register()
        let task = Task { [generations] in
            await self.run(request, cancellation: cancellation, timing: timing, continuation: continuation)
            generations.unregister(cancellation)
        }
        cancellation.attach(task)
        continuation.onTermination = { _ in
            cancellation.cancel()
        }
        return stream
    }

    /// Stops every generation that is running or waiting, without unloading the model.
    ///
    /// Their streams stay open long enough to end with `.usage` and `.finished(.cancelled)`.
    /// This is the way to stop a generation and still learn how many tokens it produced: a
    /// consumer that cancels its own task loses the stream with it.
    public nonisolated func cancelGenerations() {
        generations.cancelAll()
    }

    /// The numbers of one finished generation.
    private struct Completion {
        let promptTokens: Int
        let generatedTokens: Int
        let stopReason: StopReason
    }

    private func run(
        _ request: GenerationRequest,
        cancellation: GenerationCancellation,
        timing: GenerationTiming?,
        continuation: AsyncThrowingStream<GenerationEvent, Error>.Continuation
    ) {
        do {
            let completion = try generateSynchronously(request, cancellation: cancellation, timing: timing) { text in
                if case .terminated = continuation.yield(.delta(text)) {
                    return false
                }
                return true
            }
            continuation.yield(.usage(prompt: completion.promptTokens, generated: completion.generatedTokens))
            continuation.yield(.finished(completion.stopReason))
            continuation.finish()
        } catch {
            continuation.finish(throwing: error)
        }
    }

    /// What the runtime asks mlx-swift-lm for when it prefills a prompt: chunks of
    /// `tuning.prefillStepSize` tokens, and a wait for each chunk to be evaluated before the next
    /// is submitted. The library checks for cancellation between chunks but submits them with
    /// `asyncEval`, so without the wait several chunks are on the GPU at once and a cancellation
    /// waits for all of them; with it, the work in flight is one chunk.
    nonisolated static func prefillParameters(for tuning: Tuning) -> PrefillParameters {
        var parameters = PrefillParameters()
        parameters.stepSize = tuning.prefillStepSize
        parameters.progress = { _, _ in
            // Runs on the runtime's thread right after a chunk is submitted.
            MLX.Stream.defaultStream.synchronize()
        }
        return parameters
    }

    /// Runs one generation from prompt to last token on the runtime's thread.
    private func generateSynchronously(
        _ request: GenerationRequest,
        cancellation: GenerationCancellation,
        timing: GenerationTiming?,
        emit: (String) -> Bool
    ) throws -> Completion {
        if cancellation.isCancelled {
            return Completion(promptTokens: 0, generatedTokens: 0, stopReason: .cancelled)
        }
        guard let loaded else {
            throw MLXLanguageModelError.notLoaded
        }
        guard !request.messages.isEmpty else {
            throw MLXLanguageModelError.emptyRequest
        }

        let tokenizer = loaded.context.tokenizer
        let promptTokens: [Int]
        do {
            promptTokens = try tokenizer.applyChatTemplate(
                messages: ChatPrompt.templateMessages(request.messages),
                tools: nil,
                additionalContext: ChatPrompt.templateContext(thinking: request.options.thinking)
            )
        } catch {
            throw MLXLanguageModelError.chatTemplateFailed(Self.describe(error))
        }

        let contextWindow = descriptor.contextWindow
        guard promptTokens.count < contextWindow else {
            throw MLXLanguageModelError.promptTooLong(promptTokens: promptTokens.count, contextWindow: contextWindow)
        }

        let plan = SamplingPlan(options: request.options, generationConfig: loaded.generationConfig)
        let budget = plan.tokenBudget(promptTokens: promptTokens.count, contextWindow: contextWindow)
        guard budget > 0 else {
            return Completion(promptTokens: promptTokens.count, generatedTokens: 0, stopReason: .maxTokens)
        }

        var parameters = GenerateParameters(
            maxTokens: budget,
            temperature: plan.mlxTemperature,
            topP: plan.mlxTopP,
            topK: plan.topK,
            repetitionPenalty: plan.repetitionPenalty.map { Float($0) },
            seed: plan.seed
        )
        parameters.prefill = Self.prefillParameters(for: tuning)

        // Creating the iterator evaluates the prompt. mlx-swift-lm checks the task for
        // cancellation between prefill chunks and throws `CancellationError`; each chunk is
        // waited for before the next, so at most one chunk is in flight when that happens.
        var iterator: TokenIterator
        do {
            iterator = try autoreleasepool {
                try TokenIterator(
                    input: LMInput(tokens: MLXArray(promptTokens)),
                    model: loaded.context.model,
                    parameters: parameters
                )
            }
        } catch is CancellationError {
            MLX.Stream.defaultStream.synchronize()
            return Completion(promptTokens: promptTokens.count, generatedTokens: 0, stopReason: .cancelled)
        } catch {
            throw MLXLanguageModelError.generationFailed(Self.describe(error))
        }

        var detokenizer = NaiveStreamingDetokenizer(tokenizer: tokenizer)
        let stopTokens = loaded.stopTokens
        let outcome = GenerationLoop.run(
            tokenBudget: budget,
            nextToken: {
                // One forward pass leaves hundreds of autoreleased objects; drain them per token.
                let token = autoreleasepool { iterator.next() }
                if token != nil {
                    // The instant of the token itself, before the detokenizer and the think
                    // filter decide whether it shows.
                    timing?.recordToken()
                }
                return token
            },
            isStopToken: { stopTokens.contains($0) },
            detokenize: { token in
                autoreleasepool {
                    detokenizer.append(token: token)
                    return detokenizer.next()
                }
            },
            isCancelled: { cancellation.isCancelled || Task.isCancelled },
            emit: emit
        )

        // The iterator computes one token ahead with `asyncEval`. Wait for that work so nothing
        // is still evaluating when the model is released or the app goes to the background.
        MLX.Stream.defaultStream.synchronize()

        return Completion(
            promptTokens: promptTokens.count,
            generatedTokens: outcome.generatedTokens,
            stopReason: outcome.stopReason
        )
    }

    // MARK: - Support

    private static func describe(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? String(describing: error)
    }
}

/// Reads a model directory into a `ModelContext`: the configuration, the weights and the tokenizer
/// (through the loader it is handed), and owns the MLX memory calls that go with a read. The
/// runtime uses mlx-swift-lm's factory; the unit tests stand in a reader that needs no weights
/// and never reaches MLX, which a build without the Metal shaders cannot even initialise.
protocol ModelContextLoading: Sendable {
    /// Reads the model. `bufferCacheLimit`, when not `nil`, is applied to MLX's buffer cache
    /// before the read.
    func load(
        from directory: URL,
        using tokenizerLoader: any MLXLMCommon.TokenizerLoader,
        bufferCacheLimit: Int?
    ) async throws -> sending ModelContext

    /// Hands the buffers of a context that died back: MLX's buffer cache is emptied.
    func releaseBuffers()
}

/// mlx-swift-lm's `LLMModelFactory`.
struct FactoryModelContextLoader: ModelContextLoading {
    func load(
        from directory: URL,
        using tokenizerLoader: any MLXLMCommon.TokenizerLoader,
        bufferCacheLimit: Int?
    ) async throws -> sending ModelContext {
        if let bufferCacheLimit {
            MLX.Memory.cacheLimit = bufferCacheLimit
        }
        return try await LLMModelFactory.shared.load(from: directory, using: tokenizerLoader)
    }

    func releaseBuffers() {
        MLX.Memory.clearCache()
    }
}

/// The outcome of one load, awaited by every caller that joined it.
///
/// It is resolved once: by the load when it ends, or earlier by `unload()` or a superseding
/// load. Waiting ends with `CancellationError` when the waiting task is cancelled; the load
/// itself goes on.
final class LoadCompletion: Sendable {
    private struct State: Sendable {
        var result: Result<Void, any Error>?
        var waiters: [UUID: CheckedContinuation<Void, any Error>] = [:]
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    /// Settles the outcome and wakes every waiter. The first call wins; later ones do nothing.
    func resolve(_ result: Result<Void, any Error>) {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, any Error>] in
            guard state.result == nil else { return [] }
            state.result = result
            let all = Array(state.waiters.values)
            state.waiters.removeAll()
            return all
        }
        for waiter in waiters {
            waiter.resume(with: result)
        }
    }

    /// Waits for the outcome, or throws `CancellationError` as soon as the current task is
    /// cancelled.
    func wait() async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let settled = state.withLock { state -> Result<Void, any Error>? in
                    if let result = state.result {
                        return result
                    }
                    if Task.isCancelled {
                        // The handler below may have run before this waiter was registered.
                        return .failure(CancellationError())
                    }
                    state.waiters[id] = continuation
                    return nil
                }
                if let settled {
                    continuation.resume(with: settled)
                }
            }
        } onCancel: {
            let waiter = state.withLock { $0.waiters.removeValue(forKey: id) }
            waiter?.resume(throwing: CancellationError())
        }
    }
}

/// Turns core's chat messages into what a chat template consumes.
enum ChatPrompt {
    /// The messages as the role/content dictionaries every Hugging Face chat template expects.
    static func templateMessages(_ messages: [ChatMessage]) -> [[String: any Sendable]] {
        messages.map { ["role": $0.role.rawValue, "content": $0.content] }
    }

    /// The extra template variables: `enable_thinking` switches Qwen3's thinking mode. With
    /// `false` the template closes an empty `<think>` block in the prompt, so the model answers
    /// directly. Templates that do not know the variable ignore it.
    static func templateContext(thinking: Bool) -> [String: any Sendable] {
        ["enable_thinking": thinking]
    }
}
