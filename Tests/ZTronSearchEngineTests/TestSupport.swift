import XCTest
import ZTronSearchFixtures
@testable import ZTronSearchEngine

typealias CatalogService = SearchService<CatalogSchema>
typealias CatalogQuery = SearchQuery<CatalogSchema>
typealias CatalogSnapshot = SearchSnapshot<CatalogSchema>

/// Collects diagnostics without locks: the sink yields into a stream the test drains afterwards.
struct DiagnosticsRecorder: Sendable {
    let sink: @Sendable (SearchDiagnostic) -> Void
    private let stream: AsyncStream<SearchDiagnostic>
    private let continuation: AsyncStream<SearchDiagnostic>.Continuation

    init() {
        let (stream, continuation) = AsyncStream<SearchDiagnostic>.makeStream()
        self.stream = stream
        self.continuation = continuation
        self.sink = { continuation.yield($0) }
    }

    /// Everything reported so far. Ends the recording.
    func finish() async -> [SearchDiagnostic] {
        continuation.finish()
        var all: [SearchDiagnostic] = []
        for await diagnostic in stream { all.append(diagnostic) }
        return all
    }
}

enum TestSupport {
    /// A deterministic engine configuration: English, no secondary language, no debounce,
    /// programmer errors reported instead of trapped.
    static func configuration(
        locale: String = "en",
        secondary: SecondaryLanguages = .none,
        diagnostics: (@Sendable (SearchDiagnostic) -> Void)? = nil,
        lexicalDebounce: TimeInterval = 0,
        semanticDebounce: TimeInterval = 0
    ) -> SearchEngineConfiguration {
        SearchEngineConfiguration(
            locale: Locale(identifier: locale),
            followsSystemLocale: false,
            secondaryLanguages: secondary,
            preferredLanguages: { [] },
            lexicalDebounce: lexicalDebounce,
            semanticDebounce: semanticDebounce,
            diagnostics: diagnostics,
            assertsOnProgrammerError: false,
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
    }

    /// The final snapshot of a submitted query, or `nil` when the stream ended without one: a
    /// query that published nothing, or a stream cancelled or superseded after a non-final
    /// snapshot. A test that treats `nil` as "no hits" is checked by
    /// `Findings_GatesTests.test_D268_*`: a zero-hit query does publish its final snapshot, so the
    /// engine mutation that makes it publish nothing turns that pin red rather than the negative
    /// assertions green (D268).
    static func final<Schema: SearchSchema>(
        _ service: SearchService<Schema>,
        _ query: SearchQuery<Schema>,
        trigger: SearchTrigger = .submit
    ) async -> SearchSnapshot<Schema>? {
        var last: SearchSnapshot<Schema>?
        for await snapshot in await service.results(for: query, trigger: trigger) {
            last = snapshot
        }
        return last?.isFinal == true ? last : nil
    }

    static func final<Schema: SearchSchema>(_ service: SearchService<Schema>, _ text: String) async -> SearchSnapshot<Schema>? {
        await final(service, SearchQuery<Schema>(text: text))
    }

    /// Every snapshot of a submitted query, in order.
    static func all<Schema: SearchSchema>(
        _ service: SearchService<Schema>,
        _ query: SearchQuery<Schema>,
        trigger: SearchTrigger = .submit
    ) async -> [SearchSnapshot<Schema>] {
        var snapshots: [SearchSnapshot<Schema>] = []
        for await snapshot in await service.results(for: query, trigger: trigger) {
            snapshots.append(snapshot)
        }
        return snapshots
    }

    static func ids<Schema: SearchSchema>(_ snapshot: SearchSnapshot<Schema>?) -> [String] {
        snapshot?.hits.map(\.id.rawValue) ?? []
    }

    static func indexedService(
        _ items: [AnySearchable<CatalogKind>],
        configuration: SearchEngineConfiguration = configuration(),
        profile: RankingProfile = .default,
        signals: SignalProviders = .none,
        semantic: (any SemanticSearching)? = nil,
        reranker: (any Reranking)? = nil
    ) async -> CatalogService {
        let service = CatalogService(
            index: LexicalIndex(), semantic: semantic, reranker: reranker, profile: profile, signals: signals, configuration: configuration
        )
        await service.index(items)
        return service
    }

    static func scanService(
        _ items: [AnySearchable<CatalogKind>],
        id: SearchContextID = "scan",
        configuration: SearchEngineConfiguration = configuration(),
        profile: RankingProfile = .default,
        signals: SignalProviders = .none,
        semantic: (any SemanticSearching)? = nil
    ) -> CatalogService {
        CatalogService(
            context: SearchContext(id: id, sources: [.memory(items)], strategy: .scan, indexStorage: .inMemory),
            semantic: semantic, profile: profile, signals: signals, configuration: configuration
        )
    }

    static func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ztron-search-tests-\(UUID().uuidString)", isDirectory: true)
    }

    /// `true` when the Thread Sanitizer runtime is loaded into the process (`swift test
    /// --sanitize=thread`): every actor hop and task switch is then many times slower, so the
    /// timing figures of the liveness tests are printed rather than asserted.
    static var isThreadSanitizerActive: Bool {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), "__tsan_init") != nil
    }

    /// A small hand-written catalog with every kind, filters and localizations.
    static let catalog: [AnySearchable<CatalogKind>] = {
        let tools = [
            Tool(id: "tool-box", title: "Mystery Box Tracker", text: "Track every mystery box location round by round.",
                 keywords: ["box", "tracker"], filters: [.platform(.ios), .category(.trackers)]),
            Tool(id: "tool-timer", title: "Round Timer", text: "A timer for high rounds with m1911-a1 presets and v1.2.3 notes.",
                 keywords: ["timer", "rounds"], filters: [.platform(.mac), .category(.trackers)]),
            Tool(id: "tool-calc", title: "Damage Calculator", text: "Compute weapon damage per round at example.com/calc.",
                 keywords: ["calculator", "damage"], filters: [.platform(.ios), .platform(.mac), .category(.calculators)]),
        ]
        let maps = [
            MapItem(id: "map-harbor", title: "Frozen Harbor", text: "Layout of the harbor with every door and power switch.",
                    filters: [.category(.maps), .platform(.ios), .region(.italy)],
                    localizations: [
                        "it": SearchLocalization(title: "Porto Ghiacciato", text: "Mappa del porto con ogni porta e interruttore."),
                        "de": SearchLocalization(title: "Gefrorener Hafen", text: "Karte des Hafens mit jeder Tür."),
                    ]),
            MapItem(id: "map-temple", title: "Sunken Temple", text: "The temple layout with the mystery box spawn points.",
                    filters: [.category(.maps), .region(.japan)],
                    localizations: ["ja": SearchLocalization(title: "沈んだ神殿", text: "神殿の地図と宝箱の出現場所。")]),
        ]
        let tips = [
            Tip(id: "tip-thirty", title: "Surviving round thirty", text: "Stay near the mystery box and keep moving in circles.",
                updatedAt: Date(timeIntervalSince1970: 1_799_000_000)),
            Tip(id: "tip-doors", title: "Which doors to open first", text: "Open the harbor gate before buying the power switch.",
                updatedAt: Date(timeIntervalSince1970: 1_700_000_000)),
        ]
        let games = [
            Game(id: "game-outbreak", title: "Outbreak Protocol", text: "A cooperative survival game set in a frozen research base.",
                 keywords: ["coop", "survival"], filters: [.platform(.tv), .category(.guides)]),
        ]
        let images = [
            ImageItem(id: "image-harbor", title: "Harbor at dawn", altText: "A screenshot of the frozen harbor at sunrise.",
                      tags: ["harbor", "screenshot"], caption: "The lighthouse over the frozen harbor", ocrText: "DOCK 7 EXIT"),
        ]
        return tools.erased() + maps.erased() + tips.erased() + games.erased() + images.erased()
    }()
}

/// A scripted semantic channel: fixed matches per query text, with delay, gate and failure hooks.
///
/// What it records is what the concurrency tests observe on the producer's side: when an encode was
/// cancelled (`encodeCancellations`, `lastCancellationAt`) and whether the producer went on to ask
/// for neighbours (`nearestCalls`, `lastNearestAt`).
actor StubSemantic: SemanticSearching {
    nonisolated let modelID: String
    nonisolated let dimensions: Int
    private var matches: [String: [SemanticMatch]] = [:]
    private var vector: [Float]
    private var delay: UInt64 = 0
    private var fails = false
    private var gated = false
    private var parked: [(ticket: UInt64, continuation: CheckedContinuation<Void, Error>)] = []
    private var parkWaiters: [CheckedContinuation<UInt64, Never>] = []
    private var nextTicket: UInt64 = 0
    private(set) var encodeCalls = 0
    private(set) var nearestCalls = 0
    /// The `limit` of every `nearest(to:limit:)` call, in order.
    private(set) var requestedLimits: [Int] = []
    private(set) var unloadCalls = 0
    private(set) var encodeCancellations = 0
    private(set) var lastCancellationAt: Date?
    private(set) var lastNearestAt: Date?
    /// Calls to `prepare()`: the service asking for the model ahead of the first query.
    private(set) var prepareCalls = 0
    private(set) var upserted: [SearchableID: [Float]] = [:]
    private(set) var removed: [SearchableID] = []
    private(set) var localeTags: [String] = []
    private var lastQuery = ""

    init(modelID: String = "stub-model", dimensions: Int = 4) {
        self.modelID = modelID
        self.dimensions = dimensions
        vector = [Float](repeating: 0.5, count: dimensions)
    }

    func script(_ query: String, _ ids: [String]) {
        matches[query] = ids.enumerated().map { SemanticMatch(id: SearchableID($1), similarity: 0.9 - Float($0) * 0.01) }
    }

    func setDelay(seconds: Double) { delay = UInt64(seconds * 1_000_000_000) }
    func setFails(_ fails: Bool) { self.fails = fails }
    func setVector(_ vector: [Float]) { self.vector = vector }

    /// Gate mode: every `encodeQuery` parks until it is released by ticket, instead of sleeping.
    /// Encodes get tickets in order of arrival at the gate; a test waits for the next ticket
    /// (``waitForParkedEncode(after:)``) and releases exactly that encode
    /// (``release(ticket:)``), so two producers in flight at once (the superseded one and its
    /// successor) can never be confused. The wait honours cancellation: a cancelled encode throws
    /// `CancellationError` at once (only that encode: others stay parked) and is counted in
    /// `encodeCancellations`. Deterministic parking for the stale-snapshot test: a producer is
    /// known to be inside its semantic phase, and nothing is timed.
    func setGated(_ gated: Bool) {
        self.gated = gated
        if !gated { releaseAll() }
    }

    /// Lets the encode with this ticket go on, if it is still parked. Nothing is banked: a
    /// cancelled or already released encode makes this a no-op, so a release can never reach
    /// another producer's encode.
    @discardableResult
    func release(ticket: UInt64) -> Bool {
        guard let position = parked.firstIndex(where: { $0.ticket == ticket }) else { return false }
        parked.remove(at: position).continuation.resume()
        return true
    }

    /// Lets every parked encode go on.
    func releaseAll() {
        for entry in parked { entry.continuation.resume() }
        parked.removeAll()
    }

    /// Encodes parked at the gate right now.
    var parkedCount: Int { parked.count }

    /// The ticket of the encode that parked last (parked encodes that were since released or
    /// cancelled count too).
    private(set) var lastParkedTicket: UInt64 = 0

    /// Returns the ticket of the first encode to park after `ticket`: at once when one already
    /// has, otherwise when the next encode arrives at the gate.
    func waitForParkedEncode(after ticket: UInt64) async -> UInt64 {
        if lastParkedTicket > ticket { return lastParkedTicket }
        return await withCheckedContinuation { parkWaiters.append($0) }
    }

    func encodeQuery(_ text: String, locale: Locale?) async throws -> [Float] {
        encodeCalls += 1
        lastQuery = text
        do {
            if gated {
                try await park()
            } else if delay > 0 {
                try await Task.sleep(nanoseconds: delay)
            }
        } catch is CancellationError {
            encodeCancellations += 1
            lastCancellationAt = Date()
            throw CancellationError()
        }
        if fails { throw SearchError.unsupported("stub failure") }
        return vector
    }

    private func park() async throws {
        nextTicket += 1
        let ticket = nextTicket
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                // Cancelled before parking: fail at once, nothing to park.
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    parked.append((ticket, continuation))
                    lastParkedTicket = ticket
                    for waiter in parkWaiters { waiter.resume(returning: ticket) }
                    parkWaiters.removeAll()
                }
            }
        } onCancel: {
            Task { await self.cancelParked(ticket) }
        }
    }

    /// Resumes one cancelled encode with `CancellationError`; a later encode parked behind it is
    /// left alone.
    private func cancelParked(_ ticket: UInt64) {
        guard let position = parked.firstIndex(where: { $0.ticket == ticket }) else { return }
        parked.remove(at: position).continuation.resume(throwing: CancellationError())
    }

    func nearest(to vector: [Float], limit: Int) async throws -> [SemanticMatch] {
        nearestCalls += 1
        requestedLimits.append(limit)
        lastNearestAt = Date()
        return Array((matches[lastQuery] ?? []).prefix(limit))
    }

    func upsert(_ vectors: [SearchableID: [Float]]) async throws {
        upserted.merge(vectors) { _, new in new }
    }

    /// Ids whose vectors `upsertValid` refuses, as a malformed vector would be refused.
    private var refusing: Set<SearchableID> = []
    func setRefusing(_ ids: Set<SearchableID>) { refusing = ids }

    func upsertValid(_ vectors: [SearchableID: [Float]]) async throws -> [SearchableID: String] {
        var accepted = vectors
        var refused: [SearchableID: String] = [:]
        for id in refusing where vectors[id] != nil {
            accepted[id] = nil
            refused[id] = "stub refusal"
        }
        upserted.merge(accepted) { _, new in new }
        return refused
    }

    func remove(_ ids: [SearchableID]) async {
        removed.append(contentsOf: ids)
    }

    func setLocale(_ languageTag: String) async {
        localeTags.append(languageTag)
    }

    func prepare() async {
        prepareCalls += 1
    }

    /// Calls to `persist()`: the service asking for the vectors to be written with the index.
    private(set) var persistCalls = 0

    func persist() async {
        persistCalls += 1
    }

    func unload() async {
        unloadCalls += 1
    }
}

/// A scripted cross-encoder.
actor StubReranker: Reranking {
    nonisolated let modelID = "stub-reranker"
    private var enabled: Bool
    private var delay: UInt64 = 0
    private var scorer: @Sendable (String, [String]) -> [Float]
    private var failure: (any Error)?
    private(set) var scoreCalls = 0
    private(set) var enabledCalls = 0
    private(set) var unloadCalls = 0
    /// Calls to `prepare()`: the service asking for the model ahead of the first rerank.
    private(set) var prepareCalls = 0
    private(set) var invalidations = 0
    private(set) var lastPassages: [String] = []

    init(enabled: Bool = true, scorer: @escaping @Sendable (String, [String]) -> [Float] = { _, passages in
        passages.indices.map { Float(passages.count - $0) }
    }) {
        self.enabled = enabled
        self.scorer = scorer
    }

    func setDelay(seconds: Double) { delay = UInt64(seconds * 1_000_000_000) }
    func setScorer(_ scorer: @escaping @Sendable (String, [String]) -> [Float]) { self.scorer = scorer }
    /// An error every `scores` call throws until cleared.
    func setFailure(_ failure: (any Error)?) { self.failure = failure }

    func isEnabled() async -> Bool {
        enabledCalls += 1
        return enabled
    }

    func scores(query: String, passages: [String]) async throws -> [Float] {
        scoreCalls += 1
        lastPassages = passages
        if let failure { throw failure }
        if delay > 0 { try await Task.sleep(nanoseconds: delay) }
        return scorer(query, passages)
    }

    func invalidateCalibration() async {
        invalidations += 1
    }

    func prepare() async {
        prepareCalls += 1
    }

    func unload() async {
        unloadCalls += 1
    }
}

/// Polls a condition until it holds or the timeout passes. Never sleeps blindly.
func eventually(timeout: TimeInterval = 5, _ condition: () async -> Bool) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if await condition() { return true }
        try? await Task.sleep(nanoseconds: 5_000_000)
    }
    return await condition()
}
