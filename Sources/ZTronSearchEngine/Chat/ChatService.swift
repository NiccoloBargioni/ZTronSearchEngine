import Foundation

/// Failures of a chat turn.
public enum ChatError: Error, Sendable, Hashable {
    case unknownSession
    /// The model is not loaded and cannot be loaded without `prepare(policy:)`.
    case notReady(ChatReadiness)
    /// The system prompt, the sources and the message alone exceed the context budget.
    case messageTooLong(required: Int, budget: Int)
    case generationFailed(String)
    /// The service cut the turn short: the model was unloaded by `unload()` or a memory warning
    /// while the turn ran. What was generated stays in the transcript and the history; the next
    /// message reloads the weights. A turn the host cancelled ends with `CancellationError` instead.
    case interrupted
}

/// Grounded chat over the indexed corpus through a local language model
/// (specification section 14.3).
///
/// Core never links a runtime or an asset library: both boundaries arrive as existentials
/// through ``ZTronSearch``. Everything runs on device.
///
/// Lifecycle, seven states: the device gate decides first (Unavailable), then the model is
/// fetched (Fetching, resumable), verified (On disk), loaded (Loading), and is Ready until
/// 120 s of idleness or a memory warning unloads it back to On disk; Generating runs one
/// generation at a time; Failed allows a retry.
///
/// Every fetch and load runs in one preparation task, whether `prepare(policy:)` or a lazy
/// `send` asked for it, so callers that arrive meanwhile join it instead of starting another.
public actor ChatService<Schema: SearchSchema> {
    public typealias Grounding = ChatGrounding<Schema.Kind>

    nonisolated let search: SearchService<Schema>
    nonisolated let assets: any ModelAssetProviding
    nonisolated let model: any LocalLanguageModel
    nonisolated let configuration: ChatConfiguration
    nonisolated let reporter: DiagnosticReporter

    enum Lifecycle: Sendable {
        /// Nothing asked yet.
        case idle
        /// The gate failed.
        case unavailable(UnavailableReason)
        case fetching
        /// Files verified on disk; weights not in memory.
        case onDisk(URL)
        case loading(URL)
        case ready(URL)
        case generating(URL)
        /// Fetching or loading failed; a retry is allowed.
        case failed(UnavailableReason)
    }

    private struct Session {
        var system: String?
        var grounding: Grounding
        var history: [ChatMessage] = []
        var turn: UUID?
        var task: Task<Void, Never>?
        /// The turn an `unload()` cut short, which ends with `ChatError.interrupted`.
        var interruptedTurn: UUID?
    }

    /// What one calibration run yielded.
    private enum CalibrationOutcome {
        /// Both numbers were measured; the verdict is persisted.
        case verdict(Bool)
        /// The run was cut short by a cancelled preparation or an unload: nothing is persisted,
        /// and the next load measures again.
        case interrupted
        /// The runtime failed, or fewer than two tokens were decoded: nothing is persisted, and
        /// a retry may measure.
        case inconclusive
    }

    private struct GenerationWaiter {
        let id: UUID
        /// Resumed with `true` when the lock is handed over, `false` when the waiter gave up.
        let continuation: CheckedContinuation<Bool, Never>
    }

    /// Tokens the calibration prefills and decodes (specification section 14.4).
    static var calibrationPromptTokens: Int { 512 }
    static var calibrationDecodeTokens: Int { 64 }

    private(set) var lifecycle: Lifecycle = .idle
    private var currentReadiness: ChatReadiness = .checking
    private var observers: [UUID: AsyncStream<ChatReadiness>.Continuation] = [:]
    private var preparation: Task<Void, Never>?
    /// The policy of a `prepare()` that arrived while a cancelled preparation was unwinding.
    private var pendingRestart: DownloadPolicy?
    private var preparationWaiters: [UUID: CheckedContinuation<Void, Never>] = [:]
    private var sessions: [ChatSessionID: Session] = [:]
    /// One generation at a time: held while a turn runs, the other turns queued in arrival order.
    private var generationHeld = false
    private var generationWaiters: [GenerationWaiter] = []
    private var use: UInt64 = 0
    /// Turns past the lock, retrieving, assembling or generating: the idle timer waits for them.
    private var activeTurns = 0
    private var idleTask: Task<Void, Never>?
    private var memoryObserver: Task<Void, Never>?

    init(search: SearchService<Schema>, assets: any ModelAssetProviding, model: any LocalLanguageModel, configuration: ChatConfiguration) {
        self.search = search
        self.assets = assets
        self.model = model
        self.configuration = configuration
        self.reporter = DiagnosticReporter(sink: configuration.diagnostics, assertsOnProgrammerError: false)
    }

    deinit {
        preparation?.cancel()
        idleTask?.cancel()
        memoryObserver?.cancel()
        for session in sessions.values { session.task?.cancel() }
    }

    // MARK: Readiness

    /// The model asset the service fetches and loads: what a consent card states before the
    /// first fetch (`asset.totalBytes`, specification section 14.5).
    public nonisolated var asset: ModelAsset {
        model.descriptor.asset
    }

    /// Sessions that have not been ended. A host-owned `ZTronChatModel` ends its session when it
    /// is released.
    public var sessionCount: Int {
        sessions.count
    }

    /// What the readiness card shows right now.
    public var readiness: ChatReadiness {
        switch lifecycle {
        case .idle: return .checking
        case .unavailable(let reason), .failed(let reason): return .unavailable(reason)
        case .fetching: return currentReadiness
        case .loading: return .loading
        // On disk counts as ready: the next message only reloads the weights.
        case .onDisk, .ready, .generating: return .ready
        }
    }

    /// What a host can show before anything was prepared: the device gate, then whether the
    /// files are already on disk. The asset provider is consulted only when the gate passes.
    ///
    /// `.unavailable(.device)`: show no entry point. `.unavailable(.downloadNotAllowed)`: the
    /// files are missing; ask for consent, then call `prepare(policy:)`.
    public func gate() async -> ChatReadiness {
        // A preparation in flight is the authority on readiness.
        guard case .idle = lifecycle, preparation == nil else { return readiness }
        if let reason = await gateFailure() {
            if case .idle = lifecycle, preparation == nil { lifecycle = .unavailable(reason) }
            return .unavailable(reason)
        }
        guard case .idle = lifecycle, preparation == nil else { return readiness }
        let availability = await assets.availability(of: model.descriptor.asset)
        guard case .idle = lifecycle, preparation == nil else { return readiness }
        switch availability {
        case .available(let directory):
            lifecycle = .onDisk(directory)
            return .ready
        case .downloading(let bytes, let total):
            return .downloading(bytes: bytes, of: total)
        case .missing:
            return .unavailable(.downloadNotAllowed)
        case .failed(let error):
            return .unavailable(.assetFailed(error))
        }
    }

    /// Makes the model ready: the device gate first, then available-or-download, then load.
    ///
    /// `.available` loads, `.missing` fetches under the download policy, and a preparation that
    /// is already running is attached to instead of started again. The stream ends on `.ready`
    /// or `.unavailable`. Dropping the stream only stops observing: a download in flight
    /// continues through the asset library's own session (specification section 14.4) and is
    /// stopped by `cancelPreparation()` alone.
    public func prepare(policy: DownloadPolicy = .wifiOnly) -> AsyncStream<ChatReadiness> {
        startMemoryObserver()
        let (stream, continuation) = AsyncStream<ChatReadiness>.makeStream()
        switch lifecycle {
        case .ready, .generating:
            continuation.yield(.ready)
            continuation.finish()
            return stream
        case .unavailable(let reason) where !reason.isRetryable:
            continuation.yield(.unavailable(reason))
            continuation.finish()
            return stream
        default:
            break
        }
        let id = UUID()
        observers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeObserver(id) }
        }
        if let running = preparation {
            if running.isCancelled {
                // A cancelled preparation is still unwinding: this call is served by the one that
                // follows it, started from the unwind under the first policy asked for.
                if pendingRestart == nil { pendingRestart = policy }
            } else {
                continuation.yield(readiness)
            }
        } else {
            startPreparation(policy: policy)
        }
        return stream
    }

    /// Stops the preparation in flight, if any. A download is interrupted and resumes on the
    /// next `prepare(policy:)`; a load in flight ends and its weights are released; a
    /// calibration in flight measured nothing and leaves no verdict. The streams of `prepare`
    /// end.
    public func cancelPreparation() {
        preparation?.cancel()
    }

    private func removeObserver(_ id: UUID) {
        // Dropping a stream only stops observing. The engine never owns the download: it goes
        // on through the asset library's own session until `cancelPreparation()`.
        observers[id] = nil
    }

    private func publish(_ readiness: ChatReadiness) {
        currentReadiness = readiness
        for observer in observers.values { observer.yield(readiness) }
    }

    private func finishObservers() {
        for observer in observers.values { observer.finish() }
        observers = [:]
    }

    private func settle(_ lifecycle: Lifecycle, _ readiness: ChatReadiness) {
        self.lifecycle = lifecycle
        publish(readiness)
    }

    private func startPreparation(policy: DownloadPolicy) {
        preparation = Task { await self.runPreparation(policy: policy) }
    }

    private func runPreparation(policy: DownloadPolicy) async {
        defer {
            preparation = nil
            if let restart = pendingRestart, !observers.isEmpty {
                // A prepare() arrived while this preparation was being cancelled: start over for
                // it, keeping its observers, so its stream ends on a terminal readiness.
                pendingRestart = nil
                startPreparation(policy: restart)
            } else {
                pendingRestart = nil
                finishObservers()
            }
            // Waiters wait for whatever preparation is running, the restarted one included.
            let waiters = preparationWaiters
            preparationWaiters = [:]
            for waiter in waiters.values { waiter.resume() }
        }
        publish(.checking)

        // The device gate decides first, without touching the asset provider.
        if let reason = await gateFailure() {
            settle(.unavailable(reason), .unavailable(reason))
            return
        }
        guard !Task.isCancelled else { return }

        // Files verified earlier (by `gate()`, a preparation or an unload): only the weights.
        if case .onDisk(let directory) = lifecycle {
            await load(from: directory)
            return
        }

        let asset = model.descriptor.asset
        var directory: URL?
        let availability = await assets.availability(of: asset)
        guard !Task.isCancelled else { return }
        if case .available(let url) = availability {
            directory = url
        } else {
            guard policy != .never else {
                settle(.failed(.downloadNotAllowed), .unavailable(.downloadNotAllowed))
                return
            }
            // Free disk of at least twice the asset before a download starts (section 14.4),
            // whatever the provider reported before, `.missing` or a failure left by an earlier
            // fetch; a fetch that is already running is only attached to. The check is a gate
            // criterion, so `.on` skips it with the rest of the gate.
            var startsADownload = true
            if case .downloading = availability { startsADownload = false }
            if startsADownload, configuration.availability == .auto, let free = device.freeDiskBytes {
                let (required, overflow) = asset.totalBytes.multipliedReportingOverflow(by: 2)
                if overflow || free < required {
                    settle(.failed(.insufficientDisk), .unavailable(.insufficientDisk))
                    return
                }
            }
            lifecycle = .fetching
            // Progress is only ever what the provider reports: a resumed download does not
            // flash back to zero.
            if case .downloading(let bytes, let total) = availability {
                publish(.downloading(bytes: bytes, of: total))
            }
            do {
                // `fetch` is resumable: a retry re-verifies and resumes instead of starting over,
                // and a fetch that is already running is attached to by the provider.
                for try await event in assets.fetch(asset, policy: policy) {
                    try Task.checkCancellation()
                    switch event {
                    case .downloading(let bytes, let total): publish(.downloading(bytes: bytes, of: total))
                    case .available(let url): directory = url
                    case .failed(let error): throw error
                    case .missing: break
                    }
                }
                try Task.checkCancellation()
            } catch is CancellationError {
                lifecycle = .idle
                return
            } catch let error as ModelAssetError {
                settle(.failed(.assetFailed(error)), .unavailable(.assetFailed(error)))
                return
            } catch {
                settle(.failed(.assetFailed(.offline)), .unavailable(.assetFailed(.offline)))
                return
            }
        }
        guard let directory else {
            settle(.failed(.assetFailed(.offline)), .unavailable(.assetFailed(.offline)))
            return
        }
        lifecycle = .onDisk(directory)
        await load(from: directory)
    }

    private var device: ChatDeviceProfile {
        configuration.device ?? ChatDeviceProfile.current(applicationVersion: configuration.applicationVersion())
    }

    private var calibrationKey: String {
        let asset = model.descriptor.asset
        return "chat-calibration|\(device.buildFingerprint)|\(asset.id)@\(asset.revision)"
    }

    private var calibrationStore: any ChatCalibrationStoring {
        configuration.calibrationStore ?? UserDefaultsCalibrationStore()
    }

    /// OS, physical memory and a calibration verdict already on record.
    private func gateFailure() async -> UnavailableReason? {
        switch configuration.availability {
        case .off:
            return .disabled
        case .on:
            return nil
        case .auto:
            let descriptor = model.descriptor
            let device = device
            // Memory is compared in whole gigabytes, as devices are sold: a device sold as 6 GB
            // reports fewer than 6 x 1024^3 bytes.
            guard ChatDeviceProfile.version(device.operatingSystem, isAtLeast: descriptor.minimumOS),
                  ChatDeviceProfile.wholeGigabytes(device.physicalMemory) >= ChatDeviceProfile.wholeGigabytes(descriptor.minimumPhysicalMemory)
            else { return .device }
            if await calibrationStore.verdict(forKey: calibrationKey) == false { return .device }
            return nil
        }
    }

    /// Loads the weights, then, once per app and OS version, calibrates. Runs inside the
    /// preparation task: an `unload()` meanwhile cancels that task, and the load then releases
    /// whatever it brought in instead of settling on `.ready`.
    private func load(from directory: URL) async {
        settle(.loading(directory), .loading)
        do {
            try await model.load(from: directory)
        } catch is CancellationError {
            await releaseOvertakenLoad(directory)
            return
        } catch {
            if Task.isCancelled {
                await releaseOvertakenLoad(directory)
            } else {
                settle(.failed(.loadFailed), .unavailable(.loadFailed))
            }
            return
        }
        guard !Task.isCancelled else {
            await releaseOvertakenLoad(directory)
            return
        }
        if configuration.availability == .auto {
            switch await calibrate() {
            case .verdict(true):
                break
            case .verdict(false):
                await model.unload()
                settle(.unavailable(.device), .unavailable(.device))
                return
            case .interrupted:
                await releaseOvertakenLoad(directory)
                return
            case .inconclusive:
                await model.unload()
                settle(.failed(.loadFailed), .unavailable(.loadFailed))
                return
            }
            guard !Task.isCancelled else {
                await releaseOvertakenLoad(directory)
                return
            }
        }
        settle(.ready(directory), .ready)
        if activeTurns == 0 { armIdleTimer() }
    }

    /// An unload or `cancelPreparation()` overtook the load: nothing stays resident, the files
    /// stay on disk, and the next message or preparation loads again.
    private func releaseOvertakenLoad(_ directory: URL) async {
        await model.unload()
        settle(.onDisk(directory), .ready)
    }

    /// One-time calibration after the first load (specification section 14.4): prefill 512
    /// tokens and decode 64, and enable only when the first token arrives within the limit and
    /// decoding keeps the minimum rate. The verdict is persisted and measured again after an app
    /// or OS update.
    ///
    /// Only a complete run is a verdict. A run cut short by a cancelled preparation or an unload,
    /// and a run that failed or decoded fewer than two tokens, measured nothing: neither leaves
    /// a verdict behind, so an interrupted first send never disables chat on a capable device.
    private func calibrate() async -> CalibrationOutcome {
        let store = calibrationStore
        let key = calibrationKey
        if let verdict = await store.verdict(forKey: key) { return .verdict(verdict) }
        guard !Task.isCancelled else { return .interrupted }

        let request = await calibrationRequest()
        guard !Task.isCancelled else { return .interrupted }
        let started = DispatchTime.now().uptimeNanoseconds
        var first: UInt64?
        var finished: (reason: StopReason, at: UInt64)?
        var pieces = 0
        var reported: Int?
        do {
            for try await event in model.generate(request) {
                switch event {
                case .delta:
                    if first == nil { first = DispatchTime.now().uptimeNanoseconds }
                    pieces += 1
                case .usage(_, let generated):
                    reported = generated
                case .finished(let reason):
                    finished = (reason, DispatchTime.now().uptimeNanoseconds)
                }
            }
        } catch is CancellationError {
            return .interrupted
        } catch {
            return .inconclusive
        }
        // No `.finished`: the consuming task was cancelled. `.cancelled`: the runtime's own
        // unload ended the run. Neither measured anything.
        guard let finished, finished.reason != .cancelled, !Task.isCancelled else { return .interrupted }
        let generated = max(reported ?? pieces, pieces)
        // The first token is timed from the request; the rate needs at least one more token, and
        // at least two deltas: tokens that arrive bunched in one delta give no decode window.
        guard let first, generated >= 2, pieces >= 2 else { return .inconclusive }
        let timeToFirstToken = Double(first - started) / 1_000_000_000
        // The first token belongs to the prefill; the rate runs from it to the end of the turn.
        let decodeSeconds = max(Double(finished.at - first) / 1_000_000_000, 1e-9)
        let rate = Double(generated - 1) / decodeSeconds
        let verdict = timeToFirstToken <= configuration.maximumTimeToFirstToken && rate >= configuration.minimumTokensPerSecond
        await store.setVerdict(verdict, forKey: key)
        return .verdict(verdict)
    }

    /// The calibration request: a passage of at least 512 tokens followed by a request for a
    /// long answer, decoded greedily (temperature 0, top-p 1, seed 0, thinking off) for 64
    /// tokens, so the run is the same on every device and does not end its turn early.
    private func calibrationRequest() async -> GenerationRequest {
        let sentence = "The quick brown fox jumps over the lazy dog near the quiet river bank. "
        let perSentence = max(1, await model.countTokens(sentence))
        let repeats = (Self.calibrationPromptTokens + perSentence - 1) / perSentence
        let prompt = String(repeating: sentence, count: max(1, repeats))
            + "\n\nWrite a detailed summary of the text above in one long paragraph of at least two hundred words."
        let options = GenerationOptions(temperature: 0, topP: 1, maxNewTokens: Self.calibrationDecodeTokens, seed: 0, thinking: false)
        return GenerationRequest(messages: [ChatMessage(role: .user, content: prompt)], options: options)
    }

    // MARK: Sessions

    public func newSession(system: String? = nil, grounding: Grounding = .corpus(topK: 6, kinds: nil)) -> ChatSessionID {
        let id = ChatSessionID()
        sessions[id] = Session(system: system, grounding: grounding)
        return id
    }

    /// The messages exchanged in a session so far. A session keeps its history across unloads.
    public func history(of session: ChatSessionID) -> [ChatMessage] {
        sessions[session]?.history ?? []
    }

    public func endSession(_ session: ChatSessionID) {
        sessions[session]?.task?.cancel()
        sessions[session] = nil
    }

    // MARK: Sending

    /// Answers a message: retrieval, prompt assembly, then generation streamed as `.delta`.
    ///
    /// One generation at a time on the device: a new `send` in the same session cancels the one
    /// in flight; other sessions queue. The model loads lazily on the first send when its files
    /// are already on disk; it is never downloaded from here.
    public func send(_ text: String, in session: ChatSessionID) -> AsyncThrowingStream<ChatEvent<Schema.Kind>, Error> {
        startMemoryObserver()
        let (stream, continuation) = AsyncThrowingStream<ChatEvent<Schema.Kind>, Error>.makeStream()
        guard sessions[session] != nil else {
            continuation.finish(throwing: ChatError.unknownSession)
            return stream
        }
        sessions[session]?.task?.cancel()
        let turn = UUID()
        let task = Task {
            do {
                try await self.runTurn(text, session: session, turn: turn) { event in
                    continuation.yield(event)
                }
                continuation.finish()
            } catch is CancellationError {
                continuation.finish(throwing: self.ending(of: turn, in: session))
            } catch {
                continuation.finish(throwing: error)
            }
        }
        sessions[session]?.turn = turn
        sessions[session]?.task = task
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    /// What a cancelled turn reports: `.interrupted` when the service cut it short (an unload or a
    /// memory warning), the cancellation itself when the host did.
    private func ending(of turn: UUID, in id: ChatSessionID) -> any Error {
        guard sessions[id]?.interruptedTurn == turn else { return CancellationError() }
        sessions[id]?.interruptedTurn = nil
        return ChatError.interrupted
    }

    /// Cancels the generation in flight in a session.
    public func cancel(_ session: ChatSessionID) async {
        sessions[session]?.task?.cancel()
    }

    /// Releases the weights. The files and every session's history stay, so the next message
    /// only reloads the weights. A load in flight is overtaken: it releases what it brought in.
    public func unload() async {
        idleTask?.cancel()
        use &+= 1
        for (id, session) in sessions {
            if let turn = session.turn, session.task != nil { sessions[id]?.interruptedTurn = turn }
            session.task?.cancel()
        }
        switch lifecycle {
        case .ready(let directory), .generating(let directory):
            await model.unload()
            lifecycle = .onDisk(directory)
        case .loading(let directory):
            preparation?.cancel()
            lifecycle = .onDisk(directory)
        default:
            break
        }
    }

    // MARK: One generation at a time

    /// Takes the generation lock, or throws `CancellationError` when the turn is cancelled while
    /// it waits. Waiters are served in arrival order; a cancelled waiter leaves the queue.
    private func acquireGenerationLock() async throws {
        if !generationHeld {
            generationHeld = true
            return
        }
        let id = UUID()
        let granted = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                if Task.isCancelled {
                    continuation.resume(returning: false)
                } else {
                    generationWaiters.append(GenerationWaiter(id: id, continuation: continuation))
                }
            }
        } onCancel: {
            Task { await self.abandonGenerationWait(id) }
        }
        guard granted else { throw CancellationError() }
    }

    private func abandonGenerationWait(_ id: UUID) {
        guard let index = generationWaiters.firstIndex(where: { $0.id == id }) else { return }
        generationWaiters.remove(at: index).continuation.resume(returning: false)
    }

    private func releaseGenerationLock() {
        if generationWaiters.isEmpty {
            generationHeld = false
        } else {
            generationWaiters.removeFirst().continuation.resume(returning: true)
        }
    }

    /// Waits for the preparation in flight to end, or throws `CancellationError` when the turn
    /// is cancelled while it waits.
    private func awaitPreparation() async throws {
        while preparation != nil {
            let id = UUID()
            await withTaskCancellationHandler {
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    if Task.isCancelled || preparation == nil {
                        continuation.resume()
                    } else {
                        preparationWaiters[id] = continuation
                    }
                }
            } onCancel: {
                Task { await self.resumePreparationWaiter(id) }
            }
            try Task.checkCancellation()
        }
    }

    private func resumePreparationWaiter(_ id: UUID) {
        preparationWaiters.removeValue(forKey: id)?.resume()
    }

    private func runTurn(
        _ text: String,
        session id: ChatSessionID,
        turn: UUID,
        emit: (ChatEvent<Schema.Kind>) -> Void
    ) async throws {
        try await acquireGenerationLock()
        defer { releaseGenerationLock() }
        try Task.checkCancellation()
        guard let session = sessions[id], session.turn == turn else { throw CancellationError() }
        beginUse()
        defer { endUse() }

        let directory = try await ensureLoaded()
        try Task.checkCancellation()

        // 1. Retrieval: the final snapshot for the message, restricted to the session's kinds.
        var hits: [SearchHit<Schema.Kind>] = []
        var rendered: [String] = []
        var grounded = false
        if case .corpus(let topK, let kinds) = session.grounding {
            grounded = true
            var query = SearchQuery<Schema>(text: text, kinds: kinds)
            query.limit = max(1, topK)
            if let snapshot = await search.retrieve(query) {
                hits = Array(snapshot.hits.prefix(max(0, topK)))
            }
            try Task.checkCancellation()
            emit(.sources(hits))
            for hit in hits {
                rendered.append(await render(hit))
            }
        }

        // 2. Prompt assembly inside contextWindow - maxNewTokens - margin, the chat template's
        //    tokens counted with the contents.
        let window = min(configuration.contextWindow, model.descriptor.contextWindow)
        let budget = window - configuration.options.maxNewTokens - configuration.safetyMargin
        let model = model
        let assembler = PromptAssembler(budget: budget, overhead: model.descriptor.templateOverhead) { await model.countTokens($0) }
        let assembly: PromptAssembler.Assembly
        do {
            assembly = try await assembler.assemble(
                system: session.system, sources: rendered, grounded: grounded, history: session.history, message: text
            )
        } catch PromptAssembler.Failure.exceedsBudget(let required, let budget) {
            throw ChatError.messageTooLong(required: required, budget: budget)
        }
        try Task.checkCancellation()

        // 3. Generation, with citations parsed incrementally.
        lifecycle = .generating(directory)
        defer {
            if case .generating(let directory) = lifecycle { lifecycle = .ready(directory) }
        }
        var parser = CitationParser(sources: Set(hits.map(\.id))) { Schema.Kind(rawValue: $0) != nil }
        var raw = ""
        var promptTokens = assembly.promptTokens
        var generatedTokens = 0
        var stop = StopReason.endOfTurn
        func forward(_ outputs: [CitationParser.Output]) {
            for output in outputs {
                switch output {
                case .text(let text): emit(.delta(text))
                case .citation(let id): emit(.citation(id))
                // Unknown ids are dropped and logged.
                case .unknown(let id): reporter.report(.unknownCitation(id: id))
                }
            }
        }
        func remember() {
            sessions[id]?.history.append(ChatMessage(role: .user, content: text))
            if !raw.isEmpty {
                sessions[id]?.history.append(ChatMessage(role: .assistant, content: raw))
            }
        }
        do {
            for try await event in model.generate(GenerationRequest(messages: assembly.messages, options: configuration.options)) {
                switch event {
                case .delta(let delta):
                    raw += delta
                    forward(parser.consume(delta))
                case .usage(let prompt, let generated):
                    promptTokens = prompt
                    generatedTokens = generated
                case .finished(let reason):
                    stop = reason
                }
            }
        } catch is CancellationError {
            forward(parser.finish())
            remember()
            throw CancellationError()
        } catch {
            // What the host already shows stays the history the next prompt sees.
            forward(parser.finish())
            remember()
            throw ChatError.generationFailed(String(describing: error))
        }
        forward(parser.finish())
        remember()
        if Task.isCancelled {
            throw CancellationError()
        }
        emit(.finished(ChatUsage(promptTokens: promptTokens, generatedTokens: generatedTokens, stopReason: stop)))
    }

    /// The weights, loaded lazily through the preparation task, so a `prepare(policy:)` that
    /// arrives meanwhile joins the load instead of starting another. Nothing is downloaded from
    /// here: that needs `prepare(policy:)`.
    private func ensureLoaded() async throws -> URL {
        // A message sent while the model is being fetched or loaded waits for that to end.
        try await awaitPreparation()
        switch lifecycle {
        case .ready(let directory), .generating(let directory):
            return directory
        case .onDisk:
            break
        case .idle:
            if let reason = await gateFailure() {
                lifecycle = .unavailable(reason)
                throw ChatError.notReady(.unavailable(reason))
            }
            guard case .available(let directory) = await assets.availability(of: model.descriptor.asset) else {
                throw ChatError.notReady(.unavailable(.downloadNotAllowed))
            }
            try Task.checkCancellation()
            if case .idle = lifecycle, preparation == nil { lifecycle = .onDisk(directory) }
        case .unavailable(let reason), .failed(let reason):
            throw ChatError.notReady(.unavailable(reason))
        case .fetching, .loading:
            throw ChatError.notReady(readiness)
        }
        if preparation == nil, case .onDisk = lifecycle {
            startPreparation(policy: .never)
        }
        try await awaitPreparation()
        switch lifecycle {
        case .ready(let directory), .generating(let directory):
            return directory
        case .onDisk:
            // The load was overtaken by an unload or `cancelPreparation()`: this turn is over.
            throw CancellationError()
        case .unavailable(let reason), .failed(let reason):
            throw ChatError.notReady(.unavailable(reason))
        case .idle, .fetching, .loading:
            throw ChatError.notReady(readiness)
        }
    }

    /// `[kind:id] title, caption` from the hit's localized surface, at most 80 tokens, cut on a
    /// word boundary of the surface's language.
    private func render(_ hit: SearchHit<Schema.Kind>) async -> String {
        let marker = "[\(hit.kind.rawValue):\(hit.id.rawValue)]"
        guard let document = await search.document(for: hit.id) else { return marker }
        var parts: [String] = []
        if let title = SearchProjector.nonEmpty(document.title) { parts.append(title) }
        if let caption = SearchProjector.nonEmpty(document.caption) {
            parts.append(caption)
        } else if let text = SearchProjector.nonEmpty(document.text) {
            parts.append(text)
        }
        let model = model
        return await PromptAssembler.truncate(
            marker + " " + parts.joined(separator: ", "),
            toTokens: configuration.maximumSourceTokens,
            language: document.language
        ) { await model.countTokens($0) }
    }

    // MARK: Idle and memory

    /// A turn is using the model: the idle timer waits for it to end.
    private func beginUse() {
        activeTurns += 1
        use &+= 1
        idleTask?.cancel()
    }

    private func endUse() {
        activeTurns -= 1
        if activeTurns == 0 { armIdleTimer() }
    }

    /// Starts the idle countdown, when the weights are resident and no turn is using them. An
    /// interval that is not finite, not positive, or too large for nanoseconds means never.
    private func armIdleTimer() {
        use &+= 1
        let current = use
        let idle = configuration.idleUnload
        idleTask?.cancel()
        guard idle.isFinite, idle > 0, idle * 1_000_000_000 <= Double(Int64.max), case .ready = lifecycle else { return }
        idleTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(idle * 1_000_000_000))
            } catch {
                return
            }
            await self?.unloadIfIdle(since: current)
        }
    }

    private func unloadIfIdle(since current: UInt64) async {
        guard current == use, activeTurns == 0, case .ready = lifecycle else { return }
        await unload()
    }

    /// A memory warning unloads the model. The name is spelled out so no UI framework is imported.
    private func startMemoryObserver() {
        guard memoryObserver == nil else { return }
        memoryObserver = Task { [weak self] in
            let name = Notification.Name("UIApplicationDidReceiveMemoryWarningNotification")
            for await _ in NotificationCenter.default.notifications(named: name).map({ _ in () }) {
                guard let self else { return }
                await self.unload()
            }
        }
    }
}

extension ChatDeviceProfile {
    /// The device the process runs on, keyed on the main bundle's version and build.
    public static var current: ChatDeviceProfile {
        current(applicationVersion: ChatConfiguration.mainBundleApplicationVersion())
    }

    /// The device the process runs on. Its `buildFingerprint` is `applicationVersion` and the OS
    /// version, which is what the calibration verdict is keyed on (specification section 14.4).
    public static func current(applicationVersion: String) -> ChatDeviceProfile {
        let process = ProcessInfo.processInfo
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let free = (try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage
        return ChatDeviceProfile(
            operatingSystem: process.operatingSystemVersion,
            physicalMemory: Int64(clamping: process.physicalMemory),
            freeDiskBytes: free,
            buildFingerprint: "\(applicationVersion)|\(process.operatingSystemVersionString)"
        )
    }

    /// Memory in whole gigabytes, rounded to the nearest: what a device is sold as. Devices report
    /// less than their marketed memory (a 4 GB iPhone about 3.95e9 bytes), so the gate compares
    /// marketed sizes, as the rerank calibration gate does.
    static func wholeGigabytes(_ bytes: Int64) -> Int {
        Int((Double(max(0, bytes)) / 1_073_741_824).rounded())
    }

    static func version(_ version: OperatingSystemVersion, isAtLeast minimum: OperatingSystemVersion) -> Bool {
        if version.majorVersion != minimum.majorVersion { return version.majorVersion > minimum.majorVersion }
        if version.minorVersion != minimum.minorVersion { return version.minorVersion > minimum.minorVersion }
        return version.patchVersion >= minimum.patchVersion
    }
}

/// The default calibration store: one boolean per key in `UserDefaults`.
public struct UserDefaultsCalibrationStore: ChatCalibrationStoring {
    public let suiteName: String?

    public init(suiteName: String? = nil) {
        self.suiteName = suiteName
    }

    private var defaults: UserDefaults {
        suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }

    public func verdict(forKey key: String) async -> Bool? {
        defaults.object(forKey: key) as? Bool
    }

    public func setVerdict(_ verdict: Bool, forKey key: String) async {
        defaults.set(verdict, forKey: key)
    }
}

/// The facade the host wires once (specification section 14.1).
///
/// The asset provider (the host's adapter over ZTronAssetKit) and the runtime (for example
/// ZTronSearchEngineMLX) are injected here; `chat` is `nil` when either boundary is absent.
/// Releasing the facade releases both services (section 9.1): nothing in the wiring retains
/// the chat service from the search service.
public final class ZTronSearch<Schema: SearchSchema>: Sendable {
    public let search: SearchService<Schema>
    /// `nil` when either boundary is absent.
    public let chat: ChatService<Schema>?

    public init(
        search: SearchService<Schema>,
        assets: (any ModelAssetProviding)? = nil,
        languageModel: (any LocalLanguageModel)? = nil,
        chat configuration: ChatConfiguration = .default
    ) {
        self.search = search
        if let assets, let languageModel {
            let service = ChatService(search: search, assets: assets, model: languageModel, configuration: configuration)
            chat = service
            // On a memory warning the language model unloads before the embedding model. The
            // search service holds this closure for its lifetime, so it must not hold the chat
            // service, which holds the search service.
            Task { [weak service] in
                await search.setMemoryWarningPredecessor { [weak service] in await service?.unload() }
            }
        } else {
            chat = nil
        }
    }
}
