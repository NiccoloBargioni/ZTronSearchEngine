import Foundation

/// The search engine of one context (specification section 9).
///
/// A query yields a stream of snapshots, each tagged with a generation, so the UI can show
/// lexical results in milliseconds and refine them when the semantic channel lands.
///
/// Concurrency (section 11): all mutable search state lives in this actor. A newer query cancels
/// the prior task before any work starts on the new one, and every `await` inside the service is
/// followed by a generation check before state is touched, which is what guards the actor's
/// reentrancy.
public actor SearchService<Schema: SearchSchema> {
    /// The context this service searches. Every snapshot it produces carries the same id.
    public nonisolated let contextID: SearchContextID

    nonisolated let semantic: (any SemanticSearching)?
    nonisolated let reranker: (any Reranking)?
    nonisolated let signals: SignalProviders
    nonisolated let reporter: DiagnosticReporter
    nonisolated let strategy: SearchStrategy
    nonisolated let indexStorage: SearchIndexStorage
    nonisolated let localizedStrings: (any LocalizedStringResolving)?
    nonisolated let databaseSources: [DatabaseSource]
    /// See `Setup.ownsSources`.
    nonisolated let ownsSources: Bool

    var profile: RankingProfile
    var configuration: SearchEngineConfiguration
    /// The languages of the index generation in service.
    var languages: ResolvedLanguages
    /// The languages requested last (`setLocale`); the ones a rebuild targets. Equal to
    /// `languages` once that rebuild has landed.
    var requestedLanguages: ResolvedLanguages
    var storage: SearchStorage
    let tokenizer = TokenizerSession()

    // Sources, kept so the projection can be rebuilt under another locale.
    var memoryItems: [AnySearchable<Schema.Kind>]
    /// Where each id sits in `memoryItems`, so replacing or removing an item costs the same
    /// however many the service holds.
    var memoryPositions: [SearchableID: Int]
    /// Vectors the items of a scan context carry; the scan strategy compares them by brute force.
    var scanEmbeddings: [SearchableID: [Float]]
    var tables: [TableState] = []
    /// Changes received from the boundary and not applied yet, in arrival order.
    var pendingChanges: [PendingChange] = []
    /// Changes received from the streams, so `persist()` can tell when they have gone quiet.
    var changesReceived: UInt64 = 0
    /// Persists this long after the last change; a burst writes once.
    var persistDebounce: TimeInterval = 1
    /// ... but no later than this after the first change still unpersisted: a steady stream of
    /// changes cannot postpone persistence indefinitely.
    var persistDeadline: TimeInterval = 5
    var firstUnpersistedChange: DispatchTime?
    /// The pause before an index that is not persisted is compacted after a burst of mutations.
    var compactionDelay: TimeInterval = 2
    var changeProcessor: Task<Void, Never>?
    /// Per table: bumped whenever the boundary reports a commit on it.
    var changeSerials: [TableKey: UInt64] = [:]
    /// Per table: whole-table reads in flight, and the changes that arrived during the current one.
    var readsInFlight: [TableKey: Int] = [:]
    /// Per table: re-reads scheduled after a failed change read, cleared by a read that works.
    var readRetries: [TableKey: Int] = [:]
    var deferredChanges: [TableKey: [SearchDatabaseChange]] = [:]
    var persistTask: Task<Void, Never>?
    /// The index revision last written to, or adopted from, the host database's index tables.
    var databasePersistedRevision: UInt64?
    /// Bumped by every wholesale rebuild; a change batch read under an older value is dropped.
    var sourceRevision: UInt64 = 0
    /// `true` once a host-owned index was given the service's languages and model as metadata.
    var indexMetadataChecked = false
    var isReady: Bool
    var readyWaiters: [CheckedContinuation<Void, Never>] = []
    var maintenanceTasks: [Task<Void, Never>] = []
    var rebuildLock = AsyncLock()
    /// Serializes every change to `storage`: a mutation holds it from its first write to the
    /// strategy decision that follows, and a rebuild holds it while it installs its result, so no
    /// mutation can slip between a snapshot of the documents and the swap that is built from it.
    var mutationGate = AsyncLock()
    /// Mutations that landed while a rebuild was reading its sources, in order; `nil` when no
    /// rebuild is in that window. The rebuild replays them onto what it read before installing.
    var rebuildJournal: [JournalEntry]?

    enum JournalEntry: Sendable {
        case upsert([AnySearchable<Schema.Kind>])
        case remove([SearchableID])
        /// A wholesale replacement of the memory items: `removed` are the ids it dropped.
        case replace([AnySearchable<Schema.Kind>], removed: [SearchableID])
    }

    // Query state.
    var generation: UInt64 = 0
    var detachedGeneration: UInt64 = 1 << 63
    var activeTask: Task<Void, Never>?
    /// Queries started (interactive or detached) and runs in flight: the rerank calibration waits
    /// for a quiet moment on both.
    var queriesStarted: UInt64 = 0
    var queriesInFlight = 0
    /// The debounce the lexical phase applies to a typed query
    /// (``SearchEngineConfiguration/lexicalDebounce``), fixed for the service's lifetime, so the
    /// UI can run its suggestions on the same timer (section 11).
    public nonisolated let lexicalDebounce: TimeInterval
    var retained: Retained?

    // Degradation policy (section 15.5).
    var semanticBreaches = 0
    var semanticDisabled = false
    var rerankBreaches = 0
    var rerankDisabled = false
    var rerankGate: GateState = .unknown
    /// `true` while the model may still be loading: from a launch or an unload until the channel
    /// answered once or its `prepare()` returned. The first cap breach in that state is a cold
    /// model load, reported but not counted (section 15.5 counts breaches of the channel, and
    /// section 15.2 gives a reload 800 ms against a 300 ms query cap). Once `prepare()` has
    /// loaded the model every breach counts, so a channel that is simply too slow is disabled
    /// after three, as 15.5 says.
    var semanticColdStart = true
    var rerankColdStart = true
    /// Bumped at every unload, so a `prepare()` that returns after a later unload does not mark
    /// the reloaded-cold model warm.
    var semanticLoadEpoch: UInt64 = 0
    var rerankLoadEpoch: UInt64 = 0
    /// `true` once the semantic channel was told which locale's vector set to use.
    var semanticLocaleSent = false
    var modelUse: UInt64 = 0
    var idleTask: Task<Void, Never>?
    var observersStarted = false
    var memoryWarningPredecessor: (@Sendable () async -> Void)?

    struct Retained {
        let generation: UInt64
        let query: SearchQuery<Schema>
        let documents: [FusedDocument]
        let phase: SearchPhase
        let degraded: Set<SearchChannel>
        let matchTerms: [String: Double]
    }

    enum GateState: Sendable {
        case unknown
        case measuring
        case enabled
        case disabled
    }

    struct DatabaseSource: Sendable {
        let connection: any SearchDatabaseConnection
        let tables: [SearchTableSource<Schema>]
    }

    struct TableKey: Hashable, Sendable {
        let source: Int
        let table: Int
    }

    struct PendingChange: Sendable {
        let source: Int
        var change: SearchDatabaseChange
    }

    struct TableState: Sendable {
        let source: Int
        let table: Int
        var ids: Set<SearchableID> = []
        var rows: [Int64: SearchableID] = [:]
        /// `false` until the table's rows have been read by this process.
        var isKnown = false
    }

    // MARK: Construction

    /// Everything a service starts from.
    struct Setup {
        var contextID: SearchContextID = .default
        var semantic: (any SemanticSearching)?
        var reranker: (any Reranking)?
        var signals: SignalProviders = .none
        var profile: RankingProfile = .default
        var configuration: SearchEngineConfiguration = .default
        var languages: ResolvedLanguages
        var storage: SearchStorage
        var strategy: SearchStrategy = .indexed
        var indexStorage: SearchIndexStorage = .inMemory
        var localizedStrings: (any LocalizedStringResolving)?
        var databaseSources: [DatabaseSource] = []
        var memoryItems: [AnySearchable<Schema.Kind>] = []
        var scanEmbeddings: [SearchableID: [Float]] = [:]
        var isReady = true
        /// `false` for a service over an index the host owns (`init(index:)`): it holds documents
        /// the service cannot project again, is never persisted by the service, and a rebuild
        /// only re-projects the memory items.
        var ownsSources = true
    }

    init(setup: Setup) {
        self.contextID = setup.contextID
        self.semantic = setup.semantic
        self.reranker = setup.reranker
        self.signals = setup.signals
        self.reporter = DiagnosticReporter(setup.configuration)
        self.strategy = setup.strategy
        self.indexStorage = setup.indexStorage
        self.localizedStrings = setup.localizedStrings
        self.databaseSources = setup.databaseSources
        self.ownsSources = setup.ownsSources
        self.profile = setup.profile
        self.configuration = setup.configuration
        self.lexicalDebounce = setup.configuration.lexicalDebounce
        self.languages = setup.languages
        self.requestedLanguages = setup.languages
        self.storage = setup.storage
        self.memoryItems = setup.memoryItems
        self.memoryPositions = Self.positions(of: setup.memoryItems)
        self.scanEmbeddings = setup.scanEmbeddings
        self.isReady = setup.isReady
        // Observed from now on, not from the first query: a memory warning or a locale change
        // posted before any query, or to a service used only through `retrieve(_:)`, is honoured.
        // A synchronous actor initializer cannot touch isolated state once `self` is formed, so
        // the observers are tasks started here and handed to the actor to own (cancelled in
        // `deinit`). The names are spelled out so that no UI framework is imported.
        var observers: [Task<Void, Never>] = []
        if setup.semantic != nil || setup.reranker != nil {
            observers.append(Self.observe("UIApplicationDidReceiveMemoryWarningNotification") { [weak self] in
                guard let self else { return false }
                await self.handleMemoryWarning()
                return true
            })
            observers.append(Self.observe("UIApplicationWillEnterForegroundNotification") { [weak self] in
                guard let self else { return false }
                await self.handleForeground()
                return true
            })
        }
        if setup.configuration.followsSystemLocale {
            observers.append(Self.observe(NSLocale.currentLocaleDidChangeNotification.rawValue) { [weak self] in
                guard let self else { return false }
                await self.setLocale(Locale.current)
                return true
            })
        }
        if !observers.isEmpty {
            Task { [weak self] in await self?.own(observers) }
        }
    }

    /// Observes one notification until the handler reports that the service is gone.
    private static func observe(_ name: String, _ handler: @escaping @Sendable () async -> Bool) -> Task<Void, Never> {
        Task {
            for await _ in NotificationCenter.default.notifications(named: Notification.Name(name)).map({ _ in () }) {
                guard await handler() else { return }
            }
        }
    }

    private func own(_ tasks: [Task<Void, Never>]) {
        maintenanceTasks.append(contentsOf: tasks)
    }

    /// A service over an index the host owns. Items arrive through ``index(_:)``.
    ///
    /// `semantic` is this service's own: a `SemanticSearching` shared by several services mixes
    /// their vectors (one context's items take the neighbour slots of another, and a removal in
    /// one deletes the other's vector), against section 9.1 rule 1.
    public init(
        index: LexicalIndex,
        semantic: (any SemanticSearching)? = nil,
        reranker: (any Reranking)? = nil,
        profile: RankingProfile = .default,
        signals: SignalProviders = .none,
        configuration: SearchEngineConfiguration = .default
    ) {
        self.init(setup: Setup(
            semantic: semantic,
            reranker: reranker,
            signals: signals,
            profile: profile,
            configuration: configuration,
            languages: ResolvedLanguages(locale: configuration.locale, configuration: configuration),
            storage: .indexed(index),
            ownsSources: false
        ))
    }

    deinit {
        activeTask?.cancel()
        idleTask?.cancel()
        // The pending persist is not cancelled: a change applied inside the debounce is written
        // from what the task holds, so a service released right after a sync loses nothing.
        changeProcessor?.cancel()
        for task in maintenanceTasks { task.cancel() }
    }

    // MARK: Indexing

    /// Indexes items, replacing any with the same id. Filters are read from any
    /// `FilterableSearchable` whose `Filter` is the schema's.
    ///
    /// Indexing is incremental: the items are searchable by the next query, without a rebuild.
    public func index<Item: Searchable>(_ items: [Item]) async where Item.Kind == Schema.Kind {
        await upsert(items.map(AnySearchable.init))
    }

    /// The specification's spelling, where the runtime supports constrained existentials.
    @available(iOS 16.0, macOS 13.0, tvOS 16.0, watchOS 9.0, *)
    @_disfavoredOverload
    public func index(_ items: [any Searchable<Schema.Kind>]) async {
        await upsert(items.map { AnySearchable($0) })
    }

    /// Removes items. They stop matching from the next query on.
    public func remove(_ ids: [SearchableID]) async {
        guard !ids.isEmpty else { return }
        startObservers()
        forgetMemoryItems(ids)
        journal(.remove(ids))
        for id in ids { scanEmbeddings[id] = nil }
        await acquireMutationGate()
        await mutateDocuments(upserting: [], removing: ids)
        mutationGate.release()
        // Whatever the strategy, a removed item's vector goes: the channel is the host's vector
        // store for this context, and a lingering vector would take a neighbour slot.
        await semantic?.remove(ids)
        schedulePersist()
    }

    /// Records a mutation for the rebuild in flight, if one is reading its sources.
    func journal(_ entry: JournalEntry) {
        rebuildJournal?.append(entry)
    }

    func acquireMutationGate() async {
        if mutationGate.tryAcquire() { return }
        await withCheckedContinuation { continuation in
            mutationGate.enqueue(continuation)
        }
    }

    /// Keeps the items so a locale change can project them again: the last item of an id wins.
    func rememberMemoryItems(_ items: [AnySearchable<Schema.Kind>]) {
        for item in items {
            let id = item.searchID
            if let position = memoryPositions[id] {
                memoryItems[position] = item
            } else {
                memoryPositions[id] = memoryItems.count
                memoryItems.append(item)
            }
        }
    }

    func forgetMemoryItems(_ ids: [SearchableID]) {
        for id in ids {
            guard let position = memoryPositions.removeValue(forKey: id) else { continue }
            let last = memoryItems.count - 1
            if position != last {
                let moved = memoryItems[last]
                memoryItems[position] = moved
                memoryPositions[moved.searchID] = position
            }
            memoryItems.removeLast()
        }
    }

    static func positions(of items: [AnySearchable<Schema.Kind>]) -> [SearchableID: Int] {
        var positions: [SearchableID: Int] = [:]
        positions.reserveCapacity(items.count)
        for (index, item) in items.enumerated() { positions[item.searchID] = index }
        return positions
    }

    func upsert(_ items: [AnySearchable<Schema.Kind>]) async {
        guard !items.isEmpty else { return }
        startObservers()
        // The items are remembered and journaled before anything suspends: a rebuild that
        // snapshots the memory items from here on sees them, and one that is already reading
        // its sources replays them.
        rememberMemoryItems(items)
        journal(.upsert(items))
        var projected = languages
        var projection = await project(items, languages: projected)
        await acquireMutationGate()
        if projected != languages {
            // A locale change swapped the index while the items were projected under the old one.
            projected = languages
            projection = await project(items, languages: projected)
        }
        await reportKindCollisions(projection.documents)
        if storage.isScan {
            // A scan context's vectors are the ones its items carry (section 9.1 rule 4): an item
            // indexed again without a vector no longer has one, since the old one would match its
            // old text (D178).
            for document in projection.documents where projection.embeddings[document.id] == nil {
                scanEmbeddings[document.id] = nil
            }
            scanEmbeddings.merge(projection.embeddings) { _, new in new }
        }
        await mutateDocuments(upserting: projection.documents, removing: [])
        // A scan context compares vectors by brute force and never asks the injected channel for
        // neighbours (section 9.1 rule 4): its vectors stay in `scanEmbeddings` and reach the
        // channel only on promotion (`upsertVectors` hands nothing over meanwhile). On an indexed
        // context a `nil` embedding means "the vector ships in the vector store" (section 2,
        // `EmbeddableSearchable.embedding`), so the channel's vector of such an item is kept: the
        // host refreshes it through the channel (D178, as the verifier narrowed it).
        await upsertVectors(projection.embeddings)
        await rebalanceStrategy()
        mutationGate.release()
        schedulePersist()
    }

    /// Hands item vectors to the semantic channel. A refusal (a vector of the wrong size, say)
    /// costs the items their semantic reach, not their place in the lexical index, and is reported.
    func upsertVectors(_ vectors: [SearchableID: [Float]]) async {
        guard !vectors.isEmpty, let semantic, !storage.isScan else { return }
        do {
            // One malformed vector costs its item, not the context: the valid ones are stored.
            let refused = try await semantic.upsertValid(vectors)
            reportRefusedVectors(refused)
        } catch {
            reporter.report(.channelDegraded(channel: .semantic, reason: "item vectors were refused: \(error)"))
        }
    }

    /// The refused ids, the first few by name and the rest counted, so a pipeline that embedded
    /// everything with the wrong model does not log once per item.
    private func reportRefusedVectors(_ refused: [SearchableID: String]) {
        guard !refused.isEmpty else { return }
        let named = 8
        let sorted = refused.sorted { $0.key.rawValue < $1.key.rawValue }
        for (id, reason) in sorted.prefix(named) {
            reporter.report(.channelDegraded(channel: .semantic, reason: "the vector of \(id.rawValue) was refused: \(reason)"))
        }
        if sorted.count > named {
            reporter.report(.channelDegraded(channel: .semantic, reason: "\(sorted.count - named) more item vectors were refused"))
        }
    }

    // MARK: Searching

    /// Searches, publishing one snapshot per phase.
    ///
    /// 1. `.lexical`: lexical and fuzzy hits fused by RRF, within the lexical budget.
    /// 2. `.semantic`: the cached lexical lists re-fused with the semantic list.
    /// 3. `.reranked`: on devices past the calibration gate, the head of the second reordered.
    ///
    /// `isFinal` is `true` on the last snapshot that will come. Cancelling the consuming task
    /// terminates the stream and cancels the producer.
    public func results(for query: SearchQuery<Schema>, trigger: SearchTrigger = .typing) -> AsyncStream<SearchSnapshot<Schema>> {
        startObservers()
        generation &+= 1
        let generation = self.generation
        reporter.debug(.searchAccepted(generation: generation))
        // A newer query cancels the prior task before any work starts on the new one.
        activeTask?.cancel()
        retained = nil

        let (stream, continuation) = AsyncStream<SearchSnapshot<Schema>>.makeStream()
        let task = Task {
            await self.run(query, lane: .interactive(generation), trigger: trigger) { snapshot in
                continuation.yield(snapshot)
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        activeTask = task
        return stream
    }

    /// Continues the final snapshot's list. A cursor from a stale generation throws
    /// ``SearchError/staleGeneration``.
    public func page(after cursor: SearchCursor, generation: UInt64) async throws -> SearchSnapshot<Schema> {
        guard let retained, retained.generation == generation else { throw SearchError.staleGeneration }
        guard cursor.offset >= 0, cursor.offset <= retained.documents.count else { throw SearchError.invalidCursor }
        let snapshot = await snapshot(of: retained, from: cursor.offset, isFinal: true)
        // The hits were described across an await: the query may have been replaced meanwhile.
        guard self.retained?.generation == generation else { throw SearchError.staleGeneration }
        return snapshot
    }

    /// Cancels the search in flight and forgets its results. Cursors of earlier generations
    /// become stale.
    public func cancel() {
        generation &+= 1
        activeTask?.cancel()
        activeTask = nil
        retained = nil
    }

    /// The final snapshot of a query, with every phase run immediately. It neither cancels nor
    /// is cancelled by the interactive stream, and it cannot be paged. Used by chat grounding.
    func retrieve(_ query: SearchQuery<Schema>) async -> SearchSnapshot<Schema>? {
        startObservers()
        detachedGeneration &+= 1
        var final: SearchSnapshot<Schema>?
        await run(query, lane: .detached(detachedGeneration), trigger: .submit) { snapshot in
            if snapshot.isFinal { final = snapshot }
        }
        return final
    }

    /// The stored projection of an item: the surfaces a hit's highlights index into.
    public func document(for id: SearchableID) async -> SearchDocument? {
        switch storage {
        case .indexed(let index): return await index.document(for: id)
        case .scan(let engine): return engine.document(for: id)
        }
    }

    /// Documents in the context.
    public var count: Int {
        get async {
            switch storage {
            case .indexed(let index): return await index.count
            case .scan(let engine): return engine.count
            }
        }
    }

    // MARK: Pipeline

    enum Lane: Sendable {
        /// The stream of ``results(for:trigger:)``: only the latest generation may publish.
        case interactive(UInt64)
        /// A one-shot retrieval that lives and dies with its caller.
        case detached(UInt64)

        var generation: UInt64 {
            switch self {
            case .interactive(let generation), .detached(let generation): return generation
            }
        }
    }

    private func isCurrent(_ lane: Lane) -> Bool {
        if Task.isCancelled { return false }
        if case .interactive(let generation) = lane { return generation == self.generation }
        return true
    }

    private func run(
        _ query: SearchQuery<Schema>,
        lane: Lane,
        trigger: SearchTrigger,
        emit: (SearchSnapshot<Schema>) -> Void
    ) async {
        queriesStarted &+= 1
        queriesInFlight += 1
        defer { queriesInFlight -= 1 }
        let started = DispatchTime.now().uptimeNanoseconds
        // One profile for the whole query: a profile swapped meanwhile applies from the next one.
        let profile = self.profile
        let prepared = SearchPipeline.prepare(query, configuration: configuration, languages: languages, session: tokenizer)

        func publish(_ phase: SearchPhase, _ documents: [FusedDocument], matchTerms: [String: Double], degraded: Set<SearchChannel>, isFinal: Bool) async -> Bool {
            let state = Retained(generation: lane.generation, query: query, documents: documents, phase: phase, degraded: degraded, matchTerms: matchTerms)
            let snapshot = await snapshot(of: state, from: query.cursor?.offset ?? 0, isFinal: isFinal)
            guard isCurrent(lane) else { return false }
            if isFinal, case .interactive = lane { retained = state }
            if case .interactive = lane {
                // The publish-order oracle of the gates tests: in actor order, right before emit.
                reporter.debug(.snapshotPublished(generation: lane.generation, phase: phase, isFinal: isFinal))
            }
            emit(snapshot)
            return true
        }

        // Empty and too-short queries: an empty final snapshot, no channel touched.
        if prepared.isEmpty {
            _ = await publish(.lexical, [], matchTerms: [:], degraded: [], isFinal: true)
            return
        }

        // Lexical phase: every debounced keystroke. Scan contexts have no debounce.
        if !storage.isScan && trigger == .typing {
            guard await pause(configuration.lexicalDebounce), isCurrent(lane) else { return }
        }
        let lexical: LexicalResponse
        do {
            lexical = try await lexicalSearch(SearchPipeline.request(for: prepared, profile: profile, configuration: configuration))
        } catch {
            return
        }
        guard isCurrent(lane) else { return }

        let semanticState = semanticAvailability(for: prepared)
        if rerankGate == .unknown, configuration.reranking == .auto, let reranker, profile.rerank != nil {
            // A verdict a previous launch stored is known without measuring, so this query is
            // reranked too; otherwise the calibration starts after this query's semantic snapshot.
            if let verdict = await reranker.knownVerdict() { setRerankGate(verdict) }
            guard isCurrent(lane) else { return }
        }
        let rerankState = rerankAvailability(for: query, profile: profile, semanticWillRun: semanticState == .run)
        var degraded: Set<SearchChannel> = []
        if semanticState == .skipped { degraded.insert(.semantic) }
        if rerankState == .skipped { degraded.insert(.rerank) }

        // One ranker per query: a signal provider that throws is asked once and its signal is
        // absent for the rest of the query, across the phases and the pins (section 8).
        let ranker = ResultRanker(profile: profile, signals: signals, now: configuration.now(), reporter: reporter)
        var signalFailures = Set<String>()
        // Pins apply to the fused result (section 8): they are chosen over the whole fused list,
        // and only then is the list cut to the retained hits, so a pinned item ranked past the
        // cut still leads every snapshot.
        func fused(_ semanticDocuments: [RankedDocument]?) -> [FusedDocument] {
            let whole = SearchPipeline.droppingUnknownKinds(
                SearchPipeline.fuse(lexical: lexical, semantic: semanticDocuments, profile: profile, configuration: configuration, ranker: ranker, failed: &signalFailures, retaining: .max),
                as: Schema.Kind.self,
                reporter: reporter
            )
            return Array(ranker.applyingPins(to: whole, failed: &signalFailures).prefix(configuration.limits.retainedHits))
        }

        let lexicalList = fused(nil)
        let lexicalIsFinal = semanticState != .run
        guard await publish(.lexical, lexicalList, matchTerms: lexical.matchTerms, degraded: degraded, isFinal: lexicalIsFinal),
              !lexicalIsFinal else { return }

        // Semantic phase: only after the typing pause, or immediately on submit.
        if trigger == .typing {
            let elapsed = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000_000
            guard await pause(configuration.semanticDebounce - elapsed), isCurrent(lane) else { return }
        }
        let semanticOutcome = await semanticPhase(prepared)
        guard isCurrent(lane) else { return }
        guard case .documents(let semanticDocuments) = semanticOutcome else {
            if case .cancelled = semanticOutcome { return }
            // The channel is skipped for this snapshot; the lexical snapshot is never withheld
            // and now stands as final.
            degraded.insert(.semantic)
            if rerankState != .notConfigured { degraded.insert(.rerank) }
            _ = await publish(.lexical, lexicalList, matchTerms: lexical.matchTerms, degraded: degraded, isFinal: true)
            return
        }

        let semanticRanked = fused(semanticDocuments)
        let semanticList = semanticRanked
        let willRerank = rerankState == .run && !semanticRanked.isEmpty
        let published = await publish(.semantic, semanticList, matchTerms: lexical.matchTerms, degraded: degraded, isFinal: !willRerank)
        if published { beginRerankCalibration() }
        guard published, willRerank, let spec = profile.rerank else { return }

        // Rerank stage: once per query, after the semantic snapshot.
        let rerankOutcome = await rerankPhase(query: prepared.text, head: Array(semanticRanked.prefix(spec.topN)))
        guard isCurrent(lane) else { return }
        switch rerankOutcome {
        case .scores(let scores):
            let rerankedDocuments = SearchPipeline.reranked(semanticRanked, scores: scores, spec: spec)
            let reranked = ranker.applyingPins(to: rerankedDocuments, failed: &signalFailures)
            _ = await publish(.reranked, reranked, matchTerms: lexical.matchTerms, degraded: degraded, isFinal: true)
        case .breached, .failed:
            // The fused order stands.
            degraded.insert(.rerank)
            _ = await publish(.semantic, semanticList, matchTerms: lexical.matchTerms, degraded: degraded, isFinal: true)
        case .cancelled:
            return
        }
    }

    private func snapshot(of state: Retained, from offset: Int, isFinal: Bool) async -> SearchSnapshot<Schema> {
        let page = SearchPipeline.page(count: state.documents.count, offset: offset, limit: state.query.limit)
        let slice = state.documents[page.range]
        let descriptions = await describe(slice.map(\.id), matchTerms: state.matchTerms)
        return SearchSnapshot(
            query: state.query,
            generation: state.generation,
            phase: state.phase,
            hits: SearchPipeline.hits(slice, descriptions: descriptions, as: Schema.Kind.self),
            nextCursor: isFinal ? page.nextCursor : nil,
            degraded: state.degraded,
            isFinal: isFinal,
            contextID: contextID
        )
    }

    /// Debounce: `Task.sleep(nanoseconds:)`, cancelled by the next keystroke. `false` = cancelled.
    private func pause(_ seconds: TimeInterval) async -> Bool {
        guard seconds > 0 else { return !Task.isCancelled }
        do {
            try await Task.sleep(nanoseconds: Self.nanoseconds(seconds))
            return true
        } catch {
            return false
        }
    }

    /// A duration for `Task.sleep`: non-finite, negative or very large values mean "never", not a
    /// trap (`UInt64(Double)` traps on infinity, NaN and anything past about 1.8e10 s).
    static func nanoseconds(_ seconds: TimeInterval) -> UInt64 {
        guard seconds.isFinite, seconds > 0 else { return seconds > 0 ? .max : 0 }
        let scaled = seconds * 1_000_000_000
        return scaled < Double(UInt64.max) ? UInt64(scaled) : .max
    }

    // MARK: Storage access

    func lexicalSearch(_ request: LexicalRequest) async throws -> LexicalResponse {
        switch storage {
        case .indexed(let index): return try await index.search(request)
        case .scan(let engine): return try engine.search(request, session: tokenizer)
        }
    }

    private func describe(_ ids: [SearchableID], matchTerms: [String: Double]) async -> [MatchDescription] {
        guard !ids.isEmpty else { return [] }
        let weights = SearchPipeline.fieldWeights(profile)
        switch storage {
        case .indexed(let index): return await index.describe(ids, matchTerms: matchTerms, fieldWeights: weights)
        case .scan(let engine): return engine.describe(ids, matchTerms: matchTerms, fieldWeights: weights, session: tokenizer)
        }
    }

    // MARK: Semantic channel

    private enum ChannelState {
        /// The host injected no such channel, or the device does not run it.
        case notConfigured
        /// The channel exists but will not run for this query: reported as degraded.
        case skipped
        case run
    }

    private func semanticAvailability(for prepared: PreparedQuery) -> ChannelState {
        guard semantic != nil else { return .notConfigured }
        if case .scan(let engine) = storage, !engine.hasVectors { return .notConfigured }
        if semanticDisabled || !prepared.isSemanticEligible { return .skipped }
        return .run
    }

    private enum SemanticOutcome {
        case documents([RankedDocument])
        case breached
        case failed
        case cancelled
    }

    private enum SemanticRace: Sendable {
        case resolved([RankedDocument])
        case vector([Float])
        case timeout
        case failed
        case cancelled
    }

    /// How many times more neighbours a constrained query may ask for, at most, when fewer than
    /// `semanticNeighbours` of them satisfy its hard constraints.
    static var constrainedNeighbourCeiling: Int { 16 }

    /// Encodes the query and finds its neighbours under the hard cap.
    ///
    /// The work and the timer are unstructured on purpose: when the cap is breached the channel
    /// must be skipped at once, and a structured scope would wait for an inference that cannot
    /// be interrupted. Both tasks are cancelled before this method returns.
    ///
    /// The neighbour search cannot see the hard constraints (section 8 applies them before
    /// retrieval; the boundary takes a vector and a count), so an indexed context asks for the
    /// specification's `semanticNeighbours` and drops the neighbours that violate a constraint.
    /// When that leaves fewer than `semanticNeighbours` of a constrained query and the channel
    /// had more to give, it asks again for four times as many, up to
    /// ``constrainedNeighbourCeiling`` times the bound: a query without constraints never asks
    /// for more than the bound, and the hard cap bounds the rounds in time.
    ///
    /// The work and the timer are unstructured tasks, the one exception to section 11 rule 2
    /// that the phase needs: an inference that ignores cancellation would otherwise hold the
    /// phase, and the final snapshot, until it ends, past the cap. The timer wins the race at
    /// the cap, the work task is cancelled and its result is dropped when it finally arrives.
    private func semanticPhase(_ prepared: PreparedQuery) async -> SemanticOutcome {
        guard let semantic else { return .failed }
        if !semanticLocaleSent {
            // The vector set of the starting locale, before the first neighbour search; a locale
            // change sends its own.
            semanticLocaleSent = true
            await semantic.setLocale(languages.active)
        }
        noteModelUse()
        let text = prepared.text
        let locale = Locale(identifier: prepared.language)
        let neighbours = configuration.limits.semanticNeighbours
        let phrases = prepared.parsed.phrases
        let constraints = prepared.constraints
        let isConstrained = !constraints.isEmpty || !phrases.isEmpty
        let ceiling = neighbours.multipliedReportingOverflow(by: Self.constrainedNeighbourCeiling)
        let mostRequested = ceiling.overflow ? Int.max : ceiling.partialValue
        let index: LexicalIndex?
        if case .indexed(let current) = storage { index = current } else { index = nil }
        let cap = configuration.semanticHardCap

        let (stream, continuation) = AsyncStream<SemanticRace>.makeStream()
        let work = Task {
            do {
                let vector = try await semantic.encodeQuery(text, locale: locale)
                guard let index else {
                    continuation.yield(.vector(vector))
                    continuation.finish()
                    return
                }
                var requested = neighbours
                while true {
                    let matches = try await semantic.nearest(to: vector, limit: requested)
                    let resolved = await index.resolve(matches, constraints: constraints, phrases: phrases, limit: neighbours)
                    let exhausted = matches.count < requested || requested >= mostRequested
                    if !isConstrained || resolved.count >= neighbours || exhausted {
                        continuation.yield(.resolved(resolved))
                        break
                    }
                    try Task.checkCancellation()
                    requested = min(requested.multipliedReportingOverflow(by: 4).overflow ? Int.max : requested * 4, mostRequested)
                }
            } catch is CancellationError {
                // Only the search's own cancellation (which cancels this task) ends the stream; a
                // CancellationError the provider threw for reasons of its own is a failed channel.
                continuation.yield(Task.isCancelled ? .cancelled : .failed)
            } catch {
                continuation.yield(.failed)
            }
            continuation.finish()
        }
        let timer = Task {
            try? await Task.sleep(nanoseconds: Self.nanoseconds(cap))
            continuation.yield(.timeout)
            continuation.finish()
        }
        var first = SemanticRace.cancelled
        for await value in stream {
            first = value
            break
        }
        timer.cancel()

        switch first {
        case .timeout:
            work.cancel()
            recordSemanticBreach()
            return .breached
        case .failed:
            reporter.report(.channelDegraded(channel: .semantic, reason: "the embedding provider failed"))
            return .failed
        case .cancelled:
            work.cancel()
            return .cancelled
        case .resolved(let documents):
            semanticBreaches = 0
            semanticColdStart = false
            return .documents(documents)
        case .vector(let vector):
            semanticBreaches = 0
            semanticColdStart = false
            guard case .scan(let engine) = storage else { return .failed }
            return .documents(engine.nearest(to: vector, limit: neighbours, constraints: prepared.constraints, phrases: phrases, session: tokenizer))
        }
    }

    private func recordSemanticBreach() {
        if semanticColdStart {
            // A breach while the model may still be loading (after a launch or an unload, before
            // `prepare()` returned) is the load, not the channel being too slow: skipped for this
            // snapshot, not counted. The next one counts.
            semanticColdStart = false
            reporter.report(.channelDegraded(channel: .semantic, reason: "hard cap of \(Int(configuration.semanticHardCap * 1000)) ms breached while the model was loading; not counted"))
            return
        }
        semanticBreaches += 1
        reporter.report(.channelDegraded(channel: .semantic, reason: "hard cap of \(Int(configuration.semanticHardCap * 1000)) ms breached"))
        if semanticBreaches >= configuration.breachesBeforeDisable && !semanticDisabled {
            semanticDisabled = true
            reporter.report(.channelDisabled(channel: .semantic, reason: "\(semanticBreaches) consecutive breaches"))
        }
    }

    // MARK: Rerank stage

    private func rerankAvailability(for query: SearchQuery<Schema>, profile: RankingProfile, semanticWillRun: Bool) -> ChannelState {
        guard reranker != nil, profile.rerank != nil else { return .notConfigured }
        switch configuration.reranking {
        case .off:
            return .notConfigured
        case .on:
            break
        case .auto:
            switch rerankGate {
            case .enabled:
                break
            case .disabled, .measuring:
                return .notConfigured
            case .unknown:
                // Not measured yet: the calibration starts once this query's semantic snapshot
                // is out (`beginRerankCalibration`), and applies from the next query on.
                return .notConfigured
            }
        }
        if rerankDisabled || !semanticWillRun || query.isTokensOnly { return .skipped }
        return .run
    }

    /// One-time calibration on first use (section 7.4). It starts after a semantic snapshot has
    /// been published, so it neither delays a snapshot nor times itself against the query
    /// embedding of the query that triggered it.
    private func beginRerankCalibration() {
        guard let reranker, profile.rerank != nil, configuration.reranking == .auto, rerankGate == .unknown else { return }
        rerankGate = .measuring
        let semantic = self.semantic
        maintenanceTasks.append(Task { [weak self] in
            // The pass times the cross-encoder by wall clock, so it waits until no query has
            // started for a quarter of a second and none is in flight (ten seconds of continuous
            // searching at most): no query encode shares the compute unit with it. The stage is
            // only held back meanwhile.
            var seen = await self?.queriesStarted
            let deadline = DispatchTime.now().uptimeNanoseconds &+ 10_000_000_000
            while !Task.isCancelled, DispatchTime.now().uptimeNanoseconds < deadline {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self else { return }
                let (started, inFlight) = await self.queryActivity()
                if started == seen, inFlight == 0 { break }
                seen = started
            }
            if Task.isCancelled { return }
            // The two models never coexist on a device that has not passed the gate (section
            // 15.2): the embedding model makes room before the pass measures, and reloads cold
            // afterwards.
            if let semantic {
                await self?.markSemanticCold()
                await semantic.unload()
            }
            let enabled = await reranker.isEnabled()
            await self?.setRerankGate(enabled)
        })
    }

    private func queryActivity() -> (started: UInt64, inFlight: Int) {
        (queriesStarted, queriesInFlight)
    }

    private func markSemanticCold() {
        semanticColdStart = true
        semanticLoadEpoch &+= 1
    }

    private func markRerankCold() {
        rerankColdStart = true
        rerankLoadEpoch &+= 1
    }

    /// A `prepare()` returned: the model is loaded, unless it was unloaded since the call began.
    private func semanticPrepared(epoch: UInt64) {
        if epoch == semanticLoadEpoch { semanticColdStart = false }
    }

    private func rerankPrepared(epoch: UInt64) {
        if epoch == rerankLoadEpoch { rerankColdStart = false }
    }

    /// Loads the cross-encoder ahead of its first use; marks it warm when the load succeeds.
    private func prepareReranker(_ reranker: any Reranking) {
        let reporter = reporter
        let epoch = rerankLoadEpoch
        maintenanceTasks.append(Task { [weak self] in
            if await Self.prepare(reranker, reporter: reporter) { await self?.rerankPrepared(epoch: epoch) }
        })
    }

    private func setRerankGate(_ enabled: Bool) {
        rerankGate = enabled ? .enabled : .disabled
        if enabled, let reranker {
            // Ahead of the first rerank, off its cap.
            prepareReranker(reranker)
        }
    }

    private enum RerankOutcome {
        case scores([Float])
        case breached
        case failed
        case cancelled
    }

    private enum RerankRace: Sendable {
        case scores([Float])
        case timeout
        case failed
        case cancelled
    }

    /// Scores the head in one batched call under the hard cap. The work and the timer are
    /// unstructured tasks for the reason given on ``semanticPhase(_:)``.
    private func rerankPhase(query: String, head: [FusedDocument]) async -> RerankOutcome {
        guard let reranker, !head.isEmpty else { return .failed }
        noteModelUse()
        var collected: [String] = []
        collected.reserveCapacity(head.count)
        for document in head {
            collected.append((await self.document(for: document.id)).map(SearchPipeline.passage(for:)) ?? "")
        }
        // Immutable from here on: the scoring task reads it while this method goes on.
        let passages = collected
        let cap = configuration.rerankHardCap

        let (stream, continuation) = AsyncStream<RerankRace>.makeStream()
        let work = Task {
            do {
                continuation.yield(.scores(try await reranker.scores(query: query, passages: passages)))
            } catch is CancellationError {
                continuation.yield(Task.isCancelled ? .cancelled : .failed)
            } catch {
                continuation.yield(.failed)
            }
            continuation.finish()
        }
        let timer = Task {
            try? await Task.sleep(nanoseconds: Self.nanoseconds(cap))
            continuation.yield(.timeout)
            continuation.finish()
        }
        var first = RerankRace.cancelled
        for await value in stream {
            first = value
            break
        }
        timer.cancel()

        switch first {
        case .scores(let scores) where scores.count == passages.count && scores.allSatisfy(\.isFinite):
            rerankBreaches = 0
            rerankColdStart = false
            return .scores(scores)
        case .scores(let scores):
            let reason = scores.count == passages.count ? "the reranker answered a score that is not a number" : "the reranker answered \(scores.count) scores for \(passages.count) passages"
            reporter.report(.channelDegraded(channel: .rerank, reason: reason))
            return .failed
        case .failed:
            reporter.report(.channelDegraded(channel: .rerank, reason: "the reranker failed"))
            return .failed
        case .cancelled:
            work.cancel()
            return .cancelled
        case .timeout:
            work.cancel()
            if rerankColdStart {
                rerankColdStart = false
                reporter.report(.channelDegraded(channel: .rerank, reason: "hard cap of \(Int(cap * 1000)) ms breached while the model was loading; not counted"))
                return .breached
            }
            rerankBreaches += 1
            reporter.report(.channelDegraded(channel: .rerank, reason: "hard cap of \(Int(cap * 1000)) ms breached"))
            if rerankBreaches >= configuration.breachesBeforeDisable && !rerankDisabled {
                // Disabled for the session; recalibrated at the next launch.
                rerankDisabled = true
                reporter.report(.channelDisabled(channel: .rerank, reason: "\(rerankBreaches) consecutive breaches"))
                maintenanceTasks.append(Task { await reranker.invalidateCalibration() })
            }
            return .breached
        }
    }

    // MARK: Model lifecycle

    /// Restarts the idle clock: the embedding model and the reranker unload together after
    /// `modelIdleUnload` seconds without a semantic query.
    private func noteModelUse() {
        modelUse &+= 1
        let use = modelUse
        let idle = configuration.modelIdleUnload
        idleTask?.cancel()
        guard idle > 0, idle.isFinite else { return }
        idleTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: Self.nanoseconds(idle))
            } catch {
                return
            }
            await self?.unloadModels(ifIdleSince: use)
        }
    }

    private func unloadModels(ifIdleSince use: UInt64) async {
        guard use == modelUse else { return }
        markSemanticCold()
        markRerankCold()
        await semantic?.unload()
        await reranker?.unload()
    }

    /// A memory warning disables the semantic channel for the session and unloads the models.
    public func handleMemoryWarning() async {
        idleTask?.cancel()
        modelUse &+= 1
        if semantic != nil && !semanticDisabled {
            semanticDisabled = true
            reporter.report(.channelDisabled(channel: .semantic, reason: "memory warning"))
        }
        // A local language model, when there is one, unloads before the embedding model.
        await memoryWarningPredecessor?()
        markSemanticCold()
        markRerankCold()
        await semantic?.unload()
        await reranker?.unload()
    }

    /// The next foreground re-enables a semantic channel that breaches or a memory warning
    /// disabled, and warms the model ahead of the next query.
    public func handleForeground() {
        semanticDisabled = false
        semanticBreaches = 0
        prepareModels()
    }

    /// Asks the channels to load their models ahead of the first query, off the per-query caps.
    private func prepareModels() {
        let reporter = reporter
        if let semantic {
            let epoch = semanticLoadEpoch
            maintenanceTasks.append(Task { [weak self] in
                do {
                    try await semantic.prepare()
                    await self?.semanticPrepared(epoch: epoch)
                } catch {
                    reporter.debug(.channelDegraded(channel: .semantic, reason: "the embedding model could not be loaded ahead of the first query: \(error)"))
                }
            })
        }
        if let reranker, rerankGate == .enabled || configuration.reranking == .on {
            prepareReranker(reranker)
        }
    }

    /// Loads the cross-encoder ahead of the first rerank; a failure is noted, the stage loads
    /// lazily and `false` is returned.
    private static func prepare(_ reranker: any Reranking, reporter: DiagnosticReporter) async -> Bool {
        do {
            try await reranker.prepare()
            return true
        } catch {
            reporter.debug(.channelDegraded(channel: .rerank, reason: "the cross-encoder could not be loaded ahead of the first rerank: \(error)"))
            return false
        }
    }

    func setMemoryWarningPredecessor(_ predecessor: (@Sendable () async -> Void)?) {
        memoryWarningPredecessor = predecessor
    }

    /// The first use of the service: the models are asked to load ahead of the first semantic
    /// query. The system notifications are observed from `init` (see `observerTokens`).
    func startObservers() {
        guard !observersStarted else { return }
        observersStarted = true
        prepareModels()
    }

    // MARK: Suggestions

    /// Autocomplete proposals for a typed prefix: titles that continue it, then vocabulary
    /// terms that complete its last word. Empty below the minimum query length. A picker shows a
    /// handful; whatever `limit` says, at most ``maximumSuggestions`` come back.
    public func suggestions(for prefix: String, limit: Int) async -> [SearchSuggestion] {
        let typed = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        let limit = min(limit, Self.maximumSuggestions)
        guard limit > 0, typed.count >= configuration.minimumQueryLength || typed.contains(where: ScriptClass.isUnspaced) else { return [] }
        let language = languages.active
        let tokens = tokenizer.tokenize(prefix, language: language).filter { $0.kind == .word }
        guard let last = tokens.last else { return [] }
        let words = tokens.map(\.term)
        let endsWithSpace = prefix.last.map(\.isWhitespace) ?? false
        let typedKey = SearchNormalizer.normalize(typed, language: language)

        var suggestions: [SearchSuggestion] = []
        var seen: Set<String> = [typedKey]
        func add(_ text: String, _ source: SearchSuggestion.Source, _ id: SearchableID?, _ score: Double) {
            guard suggestions.count < limit, seen.insert(SearchNormalizer.normalize(text, language: language)).inserted else { return }
            suggestions.append(SearchSuggestion(text: text, source: source, itemID: id, score: score))
        }

        // Titles: the lexical channel without corrections, kept when the title continues the words.
        var limits = configuration.limits
        limits.fusionEntriesPerChannel = max(limit * 4, 16)
        let parsed = QueryParser.parse(text: prefix, phrases: [], language: language, minimumFuzzyLength: configuration.minimumFuzzyTokenLength, session: tokenizer)
        let request = LexicalRequest(
            parsed: parsed, constraints: HardConstraints(), profile: profile, limits: limits,
            fuzzyEnabled: false, minimumFuzzyLength: configuration.minimumFuzzyTokenLength
        )
        let suppressing = profile.editorial.appliesSuppressions ? signals.editorial : nil
        if let response = try? await lexicalSearch(request) {
            for candidate in response.lexical {
                if suggestions.count >= limit { break }
                // An item the curation system suppresses is never shown, not as a suggestion either.
                if let suppressing, (try? suppressing.decision(for: candidate.id)) == .suppress { continue }
                guard let title = await document(for: candidate.id).flatMap(\.title) else { continue }
                let titleWords = tokenizer.words(title, language: language)
                if Self.continues(titleWords, words, lastIsPrefix: !endsWithSpace) {
                    add(title, .title, candidate.id, candidate.score)
                }
            }
        }

        // Terms: completions of the last word, most frequent first.
        if !endsWithSpace && !last.isExactOnly && suggestions.count < limit {
            let completions: [(term: String, documentFrequency: Int)]
            switch storage {
            case .indexed(let index): completions = await index.completions(of: last.term, limit: limit + 1)
            case .scan(let engine): completions = engine.completions(of: last.term, limit: limit + 1)
            }
            let stem = String(prefix[..<last.range.lowerBound])
            for completion in completions {
                add(stem + completion.term, .term, nil, Double(completion.documentFrequency))
            }
        }
        return suggestions
    }

    /// The most suggestions one call returns, whatever limit it was asked for.
    public static var maximumSuggestions: Int { 1_024 }

    /// `true` when `title` holds `words` consecutively, the last one possibly as a prefix.
    private static func continues(_ title: [String], _ words: [String], lastIsPrefix: Bool) -> Bool {
        guard !words.isEmpty, title.count >= words.count else { return false }
        for start in 0...(title.count - words.count) {
            var matches = true
            for (offset, word) in words.enumerated() {
                let candidate = title[start + offset]
                let isLast = offset == words.count - 1
                if isLast && lastIsPrefix ? !candidate.utf8.starts(with: word.utf8) : candidate != word {
                    matches = false
                    break
                }
            }
            if matches { return true }
        }
        return false
    }

    // MARK: Locale

    /// Changes the active locale: the projection and the lexical index are rebuilt in the
    /// background under a new generation. In-flight and new searches keep using the old index
    /// until the swap; search tasks are cancelled.
    public func setLocale(_ locale: Locale) async {
        var updated = configuration
        updated.locale = locale
        let resolved = ResolvedLanguages(locale: locale, configuration: updated)
        configuration = updated
        // Compared with the request in flight, not with the generation in service: the last
        // request wins, also when it goes back to the languages the index already has while a
        // rebuild for another locale is still reading. That rebuild stops at its next check.
        guard resolved != requestedLanguages else { return }
        requestedLanguages = resolved
        sourceRevision &+= 1
        cancel()
        // The semantic channel switches to the vector set of the new locale first, so the
        // vectors the rebuild hands over land in it once.
        semanticLocaleSent = true
        await semantic?.setLocale(resolved.active)
        await rebuild(scope: .localeChange)
    }

    /// The active locale's BCP 47 tag and the secondary languages of the current index generation.
    public var resolvedLanguages: ResolvedLanguages { languages }

    /// Replaces the ranking profile. Ranking is retuned without touching a domain type or the index.
    public func setProfile(_ profile: RankingProfile) {
        self.profile = profile
    }

    // MARK: Projection

    struct ProjectionOutput: Sendable {
        var documents: [SearchDocument] = []
        var embeddings: [SearchableID: [Float]] = [:]
    }

    /// Projects items: in place for a few, on the cooperative pool in parallel chunks for many.
    func project(_ items: [AnySearchable<Schema.Kind>], languages: ResolvedLanguages) async -> ProjectionOutput {
        let reporter = reporter
        let dimensions = semantic?.dimensions
        if items.count < 2_000 {
            return Self.project(items, languages: languages, reporter: reporter, vectorDimensions: dimensions)
        }
        return await withTaskGroup(of: ProjectionOutput.self, returning: ProjectionOutput.self) { group in
            group.addTask(priority: .utility) {
                await Self.projectInChunks(items, languages: languages, reporter: reporter, vectorDimensions: dimensions)
            }
            return await group.next() ?? ProjectionOutput()
        }
    }

    private static func projectInChunks(
        _ items: [AnySearchable<Schema.Kind>],
        languages: ResolvedLanguages,
        reporter: DiagnosticReporter,
        vectorDimensions: Int?
    ) async -> ProjectionOutput {
        let chunkSize = max(2_000, (items.count + 7) / 8)
        let chunkCount = (items.count + chunkSize - 1) / chunkSize
        let outputs = await withTaskGroup(of: (Int, ProjectionOutput).self, returning: [ProjectionOutput].self) { group in
            for chunk in 0..<chunkCount {
                let slice = Array(items[(chunk * chunkSize)..<min(items.count, (chunk + 1) * chunkSize)])
                group.addTask(priority: .utility) {
                    (chunk, project(slice, languages: languages, reporter: reporter, vectorDimensions: vectorDimensions))
                }
            }
            var results = [ProjectionOutput?](repeating: nil, count: chunkCount)
            for await (chunk, output) in group {
                results[chunk] = output
            }
            return results.compactMap { $0 }
        }
        // An id repeated across two chunks: the last one wins, as it does inside a chunk.
        var merged = ProjectionOutput()
        merged.documents.reserveCapacity(items.count)
        var positions: [SearchableID: Int] = [:]
        positions.reserveCapacity(items.count)
        for output in outputs {
            for document in output.documents {
                if let position = positions[document.id] {
                    reporter.report(.duplicateID(id: document.id))
                    merged.documents[position] = document
                } else {
                    positions[document.id] = merged.documents.count
                    merged.documents.append(document)
                }
            }
            merged.embeddings.merge(output.embeddings) { _, new in new }
        }
        return merged
    }

    /// The projection is pure; the schema checks around it are what this adds: an item whose
    /// `Filter` differs from the schema's loses its filters, records unknown to this build are
    /// ignored, and an id used twice is reported.
    /// `vectorDimensions` is the width the semantic model produces: an item vector of another
    /// width is dropped and reported, as the indexed strategy's upsert refuses it, so a
    /// wrong-width first vector can neither set nor break a scan engine's width.
    static func project(_ items: [AnySearchable<Schema.Kind>], languages: ResolvedLanguages, reporter: DiagnosticReporter, vectorDimensions: Int? = nil) -> ProjectionOutput {
        let projector = SearchProjector(languages: languages)
        var session = SearchProjector.Session()
        var output = ProjectionOutput()
        output.documents.reserveCapacity(items.count)
        var positions: [SearchableID: Int] = [:]
        positions.reserveCapacity(items.count)
        let schemaFilter = ObjectIdentifier(Schema.Filter.self)

        for item in items {
            let projection = projector.project(item, session: &session)
            var document = projection.document
            if let filterType = projection.filterType {
                if ObjectIdentifier(filterType) != schemaFilter {
                    // A programmer error (section 9 rule 6), reported whether or not the item has
                    // filters right now.
                    reporter.report(.filterTypeMismatch(id: document.id, itemFilter: String(describing: filterType), schemaFilter: String(describing: Schema.Filter.self)))
                    if !document.filters.isEmpty { document = document.replacingFilters([]) }
                } else if !document.filters.isEmpty {
                    let known = document.filters.filter { record in
                        if Schema.Filter(key: record.key, value: record.value) != nil { return true }
                        reporter.report(.unknownFilter(id: document.id, record: record))
                        return false
                    }
                    if known.count != document.filters.count { document = document.replacingFilters(known) }
                }
            }
            if let position = positions[document.id] {
                reporter.report(.duplicateID(id: document.id))
                output.documents[position] = document
            } else {
                positions[document.id] = output.documents.count
                output.documents.append(document)
            }
            if let embedding = projection.embedding {
                if let vectorDimensions, embedding.count != vectorDimensions {
                    reporter.report(.channelDegraded(channel: .semantic, reason: "the vector of \(document.id.rawValue) was refused: it has \(embedding.count) dimensions, the model produces \(vectorDimensions); dropped"))
                } else {
                    output.embeddings[document.id] = embedding
                }
            }
        }
        return output
    }

    /// The last item of each id, in first-seen order. An id used twice is a programmer error
    /// (section 4) and is reported, whatever the kinds of the two items.
    static func lastOccurrences(_ items: [AnySearchable<Schema.Kind>], reporter: DiagnosticReporter) -> [AnySearchable<Schema.Kind>] {
        var positions: [SearchableID: Int] = [:]
        var unique: [AnySearchable<Schema.Kind>] = []
        unique.reserveCapacity(items.count)
        for item in items {
            if let position = positions[item.searchID] {
                reporter.report(.duplicateID(id: item.searchID))
                unique[position] = item
            } else {
                positions[item.searchID] = unique.count
                unique.append(item)
            }
        }
        return unique
    }

    /// An id that is already indexed under another kind is a collision across kinds. Every
    /// batch is checked: one lookup per document, against ids the index already holds.
    private func reportKindCollisions(_ documents: [SearchDocument]) async {
        let stored: [String?]
        switch storage {
        case .indexed(let index): stored = await index.rawKinds(of: documents.map(\.id))
        case .scan(let engine): stored = documents.map { engine.document(for: $0.id)?.kind }
        }
        for (document, kind) in zip(documents, stored) {
            if let kind, kind != document.kind {
                reporter.report(.duplicateID(id: document.id))
            }
        }
    }

    /// `true` when the projection of an item can depend on the active locale: only an item
    /// that carries localizations.
    static func isLocalized(_ item: AnySearchable<Schema.Kind>) -> Bool {
        guard let localized = item.base as? any LocalizedSearchable else { return false }
        return !localized.searchLocalizations.isEmpty
    }
}

extension SearchDocument {
    func replacingFilters(_ filters: [FilterRecord]) -> SearchDocument {
        SearchDocument(
            id: id, kind: kind, language: language, title: title, text: text, keywords: keywords,
            caption: caption, ocrText: ocrText, localizedAlt: localizedAlt, filters: filters,
            updatedAt: updatedAt, languages: languages
        )
    }
}
