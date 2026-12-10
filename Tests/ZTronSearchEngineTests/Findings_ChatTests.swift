import XCTest
import ZTronSearchFixtures
@testable import ZTronSearchEngine

/// Regression tests for the chat findings of the verification (`Verification/REPORT.md`): one
/// method per finding, named after its id, each asserting what the specification requires.
final class Findings_ChatTests: XCTestCase {
    typealias Chat = ChatService<CatalogSchema>

    private static let capable = ChatDeviceProfile(
        operatingSystem: OperatingSystemVersion(majorVersion: 18, minorVersion: 2, patchVersion: 0),
        physicalMemory: 8 * 1024 * 1024 * 1024,
        freeDiskBytes: 64 * 1024 * 1024 * 1024,
        buildFingerprint: "findings-app-1.0(1)|os-18.2"
    )

    private struct Harness {
        let facade: ZTronSearch<CatalogSchema>
        let chat: Chat
        let search: SearchService<CatalogSchema>
        let model: FakeLanguageModel
        let assets: FakeModelAssetProvider
        let store: FakeCalibrationStore
        let recorder: DiagnosticsRecorder
    }

    private func harness(
        available: Bool = true,
        availability: ChatAvailability = .on,
        device: ChatDeviceProfile? = Findings_ChatTests.capable,
        items: [AnySearchable<CatalogKind>] = TestSupport.catalog,
        locale: String = "en",
        semantic: (any SemanticSearching)? = nil,
        contextWindow: Int = 4_096,
        maxNewTokens: Int = 512,
        idleUnload: TimeInterval = 120,
        configure: (inout ChatConfiguration) -> Void = { _ in }
    ) async -> Harness {
        let recorder = DiagnosticsRecorder()
        let search = await TestSupport.indexedService(items, configuration: TestSupport.configuration(locale: locale), semantic: semantic)
        let model = FakeLanguageModel(contextWindow: contextWindow)
        let assets = FakeModelAssetProvider(available: available)
        let store = FakeCalibrationStore()
        var configuration = ChatConfiguration(
            availability: availability,
            contextWindow: contextWindow,
            options: GenerationOptions(maxNewTokens: maxNewTokens),
            idleUnload: idleUnload,
            device: device,
            calibrationStore: store,
            diagnostics: recorder.sink
        )
        configure(&configuration)
        let facade = ZTronSearch(search: search, assets: assets, languageModel: model, chat: configuration)
        return Harness(facade: facade, chat: facade.chat!, search: search, model: model, assets: assets, store: store, recorder: recorder)
    }

    private static func readiness(_ chat: Chat, policy: DownloadPolicy = .wifiOnly) async -> [ChatReadiness] {
        var states: [ChatReadiness] = []
        for await state in await chat.prepare(policy: policy) { states.append(state) }
        return states
    }

    private struct Turn: Sendable {
        var sources: [SearchHit<CatalogKind>] = []
        var text = ""
        var citations: [SearchableID] = []
        var usage: ChatUsage?
        var error: (any Error)?
    }

    private static func send(_ chat: Chat, _ text: String, in session: ChatSessionID) async -> Turn {
        var turn = Turn()
        do {
            for try await event in await chat.send(text, in: session) {
                switch event {
                case .sources(let hits): turn.sources = hits
                case .delta(let delta): turn.text += delta
                case .citation(let id): turn.citations.append(id)
                case .finished(let usage): turn.usage = usage
                }
            }
        } catch {
            turn.error = error
        }
        return turn
    }

    /// The value of `operation` when it ends within `seconds`, else `nil`.
    private func within<T: Sendable>(_ seconds: TimeInterval, _ operation: @escaping @Sendable () async -> T) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await operation() }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private func parse(_ deltas: [String], sources: Set<SearchableID> = ["map-harbor", "tip-doors"]) -> [CitationParser.Output] {
        var parser = CitationParser(sources: sources) { CatalogKind(rawValue: $0) != nil }
        var outputs: [CitationParser.Output] = []
        for delta in deltas { outputs.append(contentsOf: parser.consume(delta)) }
        outputs.append(contentsOf: parser.finish())
        var merged: [CitationParser.Output] = []
        for output in outputs {
            if case .text(let text) = output, case .text(let previous)? = merged.last {
                merged[merged.count - 1] = .text(previous + text)
            } else {
                merged.append(output)
            }
        }
        return merged
    }

    private static func unknownCitations(_ diagnostics: [SearchDiagnostic]) -> [SearchDiagnostic] {
        diagnostics.filter { if case .unknownCitation = $0 { return true } else { return false } }
    }

    // MARK: Calibration

    /// C1-s05-chat-01 (high). Specification section 14.4: the verdict is a measurement of the
    /// first token and the decode rate. A measurement interrupted during the prefill, by a
    /// cancelled turn or by an unload, measured nothing: it must not be persisted as a failing
    /// verdict, which would keep chat off on a capable device until the next app or OS update.
    func test_C1_s05_chat_01_interruptedCalibrationIsNotPersisted() async {
        // A: the first send calibrates lazily (section 14.3, rule 5); Stop is tapped during the prefill.
        let a = await harness(availability: .auto)
        await a.model.setFirstTokenDelay(seconds: 0.4)
        await a.model.setReply((0..<64).map { " t\($0)" })
        let chat = a.chat
        let session = await chat.newSession()
        let turn = Task { await Self.send(chat, "harbor", in: session) }
        let calibrating = await eventually { await a.model.generateCalls == 1 }
        XCTAssertTrue(calibrating)
        await chat.cancel(session)
        _ = await turn.value
        let verdictsA = await a.store.all()
        XCTAssertFalse(verdictsA.values.contains(false), "a cancelled calibration is not a failing verdict: \(verdictsA)")
        let readyA = await Self.readiness(chat)
        XCTAssertEqual(readyA.last, .ready, "the device was never measured as too slow; chat stays available")

        // B: a memory warning (unload) while the calibration prefills, on the prepare path. The
        // runtime ends the interrupted generation with `.finished(.cancelled)`, as MLX does.
        let b = await harness(availability: .auto)
        await b.model.setUnloadCancelsGenerations(true)
        await b.model.setFirstTokenDelay(seconds: 0.4)
        await b.model.setReply((0..<64).map { " t\($0)" })
        let preparing = Task { await Self.readiness(b.chat) }
        let started = await eventually { await b.model.generateCalls == 1 }
        XCTAssertTrue(started)
        await b.chat.unload()
        let states = await preparing.value
        XCTAssertNotEqual(states.last, .unavailable(.device), "an interrupted measurement is no verdict")
        let verdictsB = await b.store.all()
        XCTAssertFalse(verdictsB.values.contains(false), "an unloaded calibration is not a failing verdict: \(verdictsB)")
        let loaded = await b.model.isLoaded
        XCTAssertFalse(loaded, "the unload holds")
        let again = await Self.readiness(b.chat)
        XCTAssertEqual(again.last, .ready, "the next preparation measures again")
        let measurements = await b.model.generateCalls
        XCTAssertEqual(measurements, 2)
    }

    /// C1-s05-chat-09 (low). Specification section 14.4: enable only when the first token is
    /// within 3 s *and* decoding runs at 8 tokens/s or more. A run that produced one token, or one
    /// delta, has no decode rate: it is no verdict, and chat is not enabled unmeasured.
    func test_C1_s05_chat_09_aVerdictNeedsBothMeasurements() async {
        let single = await harness(availability: .auto)
        await single.model.setReply(["one"])
        let states = await Self.readiness(single.chat)
        XCTAssertNotEqual(states.last, .ready, "a run of one token cannot pass the decode gate")
        let verdicts = await single.store.all()
        XCTAssertTrue(verdicts.isEmpty, "an unmeasured rate is no verdict: \(verdicts)")
        if case .unavailable(let reason)? = states.last {
            XCTAssertTrue(reason.isRetryable, "a retry may measure: \(reason)")
        } else {
            XCTFail("expected a retryable unavailability, got \(String(describing: states.last))")
        }

        // The whole text in one delta is a single measurement point too.
        let burst = await harness(availability: .auto)
        await burst.model.setReply(["one two three four five six seven eight"])
        let burstStates = await Self.readiness(burst.chat)
        XCTAssertNotEqual(burstStates.last, .ready)
        let burstVerdicts = await burst.store.all()
        XCTAssertTrue(burstVerdicts.isEmpty, "\(burstVerdicts)")
    }

    // MARK: Lifecycle

    /// C2-m02-query-service-06 (medium). Specification section 14.3 rule 5 and 14.4: an unload
    /// (a memory warning) during a load holds, and the weights are loaded once however many
    /// callers ask while the load runs.
    func test_C2_m02_query_service_06_aLoadIsNeitherUndoneNorRepeated() async {
        // (a) unload() while the weights load: the load must not resurrect them.
        let a = await harness()
        await a.model.setLoadDelay(seconds: 0.3)
        let preparing = Task { await Self.readiness(a.chat) }
        let loading = await eventually { await a.model.loadCalls == 1 }
        XCTAssertTrue(loading)
        await a.chat.unload()
        _ = await preparing.value
        let loaded = await a.model.isLoaded
        XCTAssertFalse(loaded, "the memory warning was undone: the model is resident again")
        await a.model.setLoadDelay(seconds: 0)
        let again = await Self.readiness(a.chat)
        XCTAssertEqual(again.last, .ready, "the next preparation reloads")
        let loads = await a.model.loadCalls
        XCTAssertEqual(loads, 2)

        // (b) prepare() during a send-triggered load joins that load instead of loading twice.
        let b = await harness()
        await b.model.setLoadDelay(seconds: 0.3)
        let chat = b.chat
        let session = await chat.newSession()
        let turn = Task { await Self.send(chat, "harbor", in: session) }
        let sendLoading = await eventually { await b.model.loadCalls == 1 }
        XCTAssertTrue(sendLoading)
        let states = await Self.readiness(chat)
        let answered = await turn.value
        XCTAssertEqual(states.last, .ready)
        XCTAssertNil(answered.error)
        let bLoads = await b.model.loadCalls
        XCTAssertEqual(bLoads, 1, "one load for the send and the prepare together")
    }

    /// C1-s05-chat-04 (medium), core side. Specification section 14.4: downloads continue through
    /// the asset library's own session and the engine only observes progress. Dropping the last
    /// `prepare` stream (the screen was dismissed) stops observing, never the download; stopping it
    /// is explicit, through `cancelPreparation()`, and resumes on the next `prepare`.
    func test_C1_s05_chat_04_droppingTheReadinessStreamDoesNotCancelTheDownload() async {
        let harness = await harness(available: false)
        await harness.assets.setStepDelay(seconds: 0.08)
        let chat = harness.chat
        let consumer = Task { await Self.readiness(chat, policy: .allowCellular) }
        let started = await eventually { await harness.assets.downloadedBytes() >= 250 }
        XCTAssertTrue(started)
        consumer.cancel()
        _ = await consumer.value
        let finished = await eventually { await harness.model.loadCalls == 1 }
        XCTAssertTrue(finished, "the download and the load ran to completion without an observer")
        let cancelled = await harness.assets.cancelledFetches
        let fetches = await harness.assets.fetchCalls
        XCTAssertEqual(cancelled, 0, "an unobserved download is not cancelled")
        XCTAssertEqual(fetches, 1)
        let current = await chat.readiness
        XCTAssertEqual(current, .ready)

        // Stopping a download is explicit, and what was verified is kept for the next prepare.
        let explicit = await self.harness(available: false)
        await explicit.assets.queueFetch([.progress(300), .stall])
        let observer = Task { await Self.readiness(explicit.chat) }
        let partial = await eventually { await explicit.assets.downloadedBytes() == 300 }
        XCTAssertTrue(partial)
        await explicit.chat.cancelPreparation()
        let states = await observer.value
        XCTAssertFalse(states.contains(.ready))
        let stopped = await eventually { await explicit.assets.cancelledFetches == 1 }
        XCTAssertTrue(stopped)
        let loads = await explicit.model.loadCalls
        XCTAssertEqual(loads, 0)
        let resumed = await Self.readiness(explicit.chat)
        XCTAssertEqual(resumed.last, .ready)
        let offsets = await explicit.assets.resumeOffsets
        XCTAssertEqual(offsets, [0, 300], "a resumed fetch starts where the last one stopped")
    }

    /// C1-s05-chat-12 and C2-m02-query-service-16 (low). Specification section 14.3 rule 4 and
    /// the 15.6 cancellation target: a turn that waits for a download or a load ends promptly when
    /// it is cancelled, instead of holding its stream, and the generation lock, until the
    /// preparation ends.
    func test_C1_s05_chat_12_aTurnCancelledDuringAFetchEndsPromptly() async {
        let harness = await harness(available: false)
        await harness.assets.queueFetch([.progress(300), .stall])
        let chat = harness.chat
        let preparing = Task { await Self.readiness(chat, policy: .allowCellular) }
        let downloading = await eventually { await harness.assets.downloadedBytes() == 300 }
        XCTAssertTrue(downloading)
        let session = await chat.newSession()
        let turn = Task { await Self.send(chat, "harbor", in: session) }
        // The turn parks behind the download.
        try? await Task.sleep(nanoseconds: 100_000_000)
        let cancelledAt = Date()
        await chat.cancel(session)
        let ended = await within(2) { await turn.value }
        let latency = Date().timeIntervalSince(cancelledAt)
        XCTAssertNotNil(ended, "the cancelled turn's stream stayed open for over 2 s while the download ran")
        XCTAssertTrue(ended?.error is CancellationError, String(describing: ended?.error))
        XCTAssertLessThan(latency, 1.0, "cancel took \(latency * 1000) ms")
        await chat.cancelPreparation()
        _ = await preparing.value
    }

    /// C2-m02-query-service-05 (low). Specification section 14.3 rule 5: the model unloads after
    /// 120 s idle. A turn that is retrieving or assembling its prompt is not idle: the timer must
    /// never fire into it and cancel it.
    func test_C2_m02_query_service_05_theIdleTimerNeverCancelsATurnInFlight() async {
        let semantic = StubSemantic()
        // Below the semantic cap, so retrieval takes a quarter of a second.
        await semantic.setDelay(seconds: 0.25)
        let harness = await harness(semantic: semantic, idleUnload: 0.15)
        _ = await Self.readiness(harness.chat)
        let session = await harness.chat.newSession()
        // Sent right after the load: retrieval spans the moment the idle timer expires.
        let turn = await Self.send(harness.chat, "harbor", in: session)
        XCTAssertNil(turn.error, "the idle timer fired during retrieval and cancelled the turn: \(String(describing: turn.error))")
        XCTAssertFalse(turn.text.isEmpty)
        let unloadsDuringTurn = await harness.model.unloadCalls
        XCTAssertEqual(unloadsDuringTurn, 0, "a model in use is never unloaded")
        // Idle after the turn: the timer is re-armed and unloads.
        let unloaded = await eventually { await harness.model.unloadCalls == 1 }
        XCTAssertTrue(unloaded)
    }

    /// C2-m02-query-service-15 (low). Specification section 9.1 rule 6: releasing the service frees
    /// everything. Wiring chat through the facade must not retain the chat service from the search
    /// service, or neither is ever freed.
    func test_C2_m02_query_service_15_releasingTheFacadeFreesBothServices() async {
        weak var search: SearchService<CatalogSchema>?
        weak var chat: Chat?
        do {
            let harness = await harness()
            search = harness.search
            chat = harness.chat
            // The facade wires the memory-warning order asynchronously; let it finish first.
            let wired = await eventually { await harness.search.memoryWarningPredecessor != nil }
            XCTAssertTrue(wired)
            let session = await harness.chat.newSession()
            _ = await Self.send(harness.chat, "harbor", in: session)
        }
        let freed = await eventually(timeout: 3) { search == nil && chat == nil }
        XCTAssertTrue(freed, "search service freed: \(search == nil); chat service freed: \(chat == nil)")
    }

    // MARK: Prompt

    /// C1-s05-chat-05 and C2-m02-query-service-18 (report #8, medium). Specification sections
    /// 14.2 and 14.3 step 2: system prompt, sources, history and a 512-token reply fit inside the
    /// window. The runtime renders every message through the chat template, so the budget must
    /// count the template's per-message and per-prompt tokens, for the fixed part and for the
    /// history it trims.
    func test_C1_s05_chat_05_thePromptBudgetCountsTheTemplateOverhead() async throws {
        let count: (String) async -> Int = { FakeLanguageModel.tokens(in: $0) }
        let overhead = ChatTemplateOverhead(tokensPerMessage: 10, tokensPerPrompt: 20)
        let history = (0..<6).flatMap { [ChatMessage(role: .user, content: "q \($0) a b c"), ChatMessage(role: .assistant, content: "a \($0) d e f")] }
        let roomy = try await PromptAssembler(budget: 1_000, overhead: overhead, countTokens: count).assemble(
            system: nil, sources: ["[map:a] A"], grounded: true, history: history, message: "now what"
        )
        let contents = roomy.messages.reduce(0) { $0 + FakeLanguageModel.tokens(in: $1.content) }
        XCTAssertEqual(roomy.droppedHistory, 0)
        XCTAssertEqual(roomy.promptTokens, contents + roomy.messages.count * 10 + 20, "the estimate is the rendered prompt, template included")

        // The fixed part with its template tokens, then room for exactly three history entries of
        // 5 content tokens (15 rendered) each.
        let fixed = FakeLanguageModel.tokens(in: roomy.messages[0].content) + 2 + 2 * 10 + 20
        let tight = try await PromptAssembler(budget: fixed + 45, overhead: overhead, countTokens: count).assemble(
            system: nil, sources: ["[map:a] A"], grounded: true, history: history, message: "now what"
        )
        XCTAssertEqual(tight.droppedHistory, 9)
        XCTAssertEqual(Array(tight.messages.dropFirst().dropLast()), Array(history.suffix(3)))
        XCTAssertEqual(tight.promptTokens, fixed + 45)
        do {
            _ = try await PromptAssembler(budget: fixed - 1, overhead: overhead, countTokens: count).assemble(
                system: nil, sources: ["[map:a] A"], grounded: true, history: history, message: "now what"
            )
            XCTFail("the fixed part does not fit once the template is counted")
        } catch let failure as PromptAssembler.Failure {
            XCTAssertEqual(failure, .exceedsBudget(required: fixed, budget: fixed - 1))
        }

        // End to end, with the descriptor's default overhead: the rendered prompt never exceeds
        // contextWindow - maxNewTokens - 64 as the conversation grows.
        let harness = await harness(contextWindow: 400, maxNewTokens: 100)
        let inUse = harness.model.descriptor.templateOverhead
        XCTAssertEqual(inUse, .conservative, "the default of every descriptor is the one conservative value")
        _ = await Self.readiness(harness.chat)
        let session = await harness.chat.newSession(system: "Be brief.")
        await harness.model.setReply((0..<30).map { "reply\($0) " })
        for round in 0..<12 {
            let message = "harbor question number \(round) " + (0..<20).map { "filler\($0)" }.joined(separator: " ")
            let turn = await Self.send(harness.chat, message, in: session)
            XCTAssertNil(turn.error, "round \(round)")
            let request = await harness.model.requests.last!
            let rendered = request.messages.reduce(inUse.tokensPerPrompt) { $0 + FakeLanguageModel.tokens(in: $1.content) + inUse.tokensPerMessage }
            XCTAssertLessThanOrEqual(rendered, 400 - 100 - 64, "round \(round): the rendered prompt fits contextWindow - maxNewTokens - 64")
            XCTAssertEqual(request.messages.last?.content, message, "the message is never trimmed")
        }
    }

    /// C1-s05-chat-06 and C2-m02-query-service-07 (report #17, medium). Specification section
    /// 14.3 step 1: each source is `[kind:id] title, caption`, at most 80 tokens. A caption in a
    /// script without word spacing is cut at a word boundary inside it, not dropped whole.
    func test_C1_s05_chat_06_truncationKeepsUnspacedCaptions() async {
        // One token per non-whitespace character stands in for a subword tokenizer on these scripts.
        let perCharacter: @Sendable (String) -> Int = { text in
            text.unicodeScalars.reduce(0) { $0 + ($1.properties.isWhitespace ? 0 : 1) }
        }
        let japanese = "[tip:tokyo] 東京の地下鉄の乗り方, "
            + String(repeating: "東京の地下鉄は路線が多く、乗り換えの案内板を確認してから改札を通ると迷いません。", count: 3)
        let chinese = "[map:harbor] 冰冻港口地图, "
            + String(repeating: "地图标出了港口的每一扇门和电源开关，并显示通往灯塔的最短路线。", count: 3)
        let thai = "[tip:bangkok] วิธีขึ้นรถไฟฟ้า, "
            + String(repeating: "รถไฟฟ้าในกรุงเทพมีหลายสาย ควรตรวจสอบป้ายบอกทางก่อนผ่านประตูอัตโนมัติ ", count: 3)
        for (language, text) in [("ja", japanese), ("zh", chinese), ("th", thai)] {
            XCTAssertGreaterThan(perCharacter(text), 80, language)
            let truncated = await PromptAssembler.truncate(text, toTokens: 80, language: language) { perCharacter($0) }
            let kept = perCharacter(truncated)
            XCTAssertLessThanOrEqual(kept, 80, language)
            XCTAssertGreaterThanOrEqual(kept, 60, "\(language): the caption was cut whole, only \(kept) of 80 tokens survive: '\(truncated)'")
            XCTAssertTrue(text.hasPrefix(truncated), "\(language): the cut is a prefix of the source")
        }

        // Latin text still cuts on words: marker, two title words and 77 words make 80 tokens.
        let words = (0..<120).map { "w\($0)" }.joined(separator: " ")
        let latin = await PromptAssembler.truncate("[tip:long] Lantern essay, " + words, toTokens: 80, language: "en") { FakeLanguageModel.tokens(in: $0) }
        XCTAssertEqual(FakeLanguageModel.tokens(in: latin), 80)
        XCTAssertTrue(latin.hasPrefix("[tip:long] Lantern essay, w0 w1"))
        XCTAssertTrue(latin.hasSuffix(" w76"), latin)

        // Through the service: a Japanese tip in a Japanese catalog, counted per character.
        let long = String(repeating: "東京の地下鉄は路線が多く、乗り換えの案内板を確認してから改札を通ると迷いません。", count: 4)
        let items = [AnySearchable(Tip(id: "tip-tokyo", title: "東京の地下鉄の乗り方", text: long))]
        let harness = await harness(items: items, locale: "ja")
        await harness.model.setTokenCounter(perCharacter)
        _ = await Self.readiness(harness.chat)
        let session = await harness.chat.newSession()
        let turn = await Self.send(harness.chat, "東京の地下鉄の乗り方", in: session)
        XCTAssertEqual(turn.sources.map(\.id), ["tip-tokyo"])
        let system = await harness.model.requests.last?.messages.first?.content ?? ""
        let source = system.components(separatedBy: "Sources:\n").last ?? ""
        XCTAssertTrue(source.hasPrefix("[tip:tip-tokyo] 東京の地下鉄の乗り方, 東京の地下鉄"), source)
        XCTAssertLessThanOrEqual(perCharacter(source), 80)
        XCTAssertGreaterThanOrEqual(perCharacter(source), 60, "the rendered source lost its text: '\(source)'")
    }

    // MARK: Citations

    /// C1-s05-chat-07 and C2-m02-query-service-08 (report #9, medium). Specification section 14.3
    /// step 3: `[kind:id]` is parsed with the kind before the first ':' and the id after it, so ids
    /// of the engine's own `.verbatim` and `.prefixed` identities, which may contain ':', are
    /// cited; a marker never reaches the text, and an unknown kind is an unknown citation.
    func test_C1_s05_chat_07_citationIDsMayContainColons() async {
        XCTAssertEqual(parse(["See [map:region:1] here."], sources: ["region:1"]), [.text("See "), .citation("region:1"), .text(" here.")])
        XCTAssertEqual(parse(["[tip:", "tip:42]."], sources: ["tip:42"]), [.citation("tip:42"), .text(".")])
        XCTAssertEqual(parse(["See [ma", "p:m:har", "bor] now"], sources: ["m:harbor"]), [.text("See "), .citation("m:harbor"), .text(" now")])
        // An unknown id with a colon is dropped and reported like any other unknown id.
        XCTAssertEqual(parse(["Try [map:x:y]."], sources: ["region:1"]), [.text("Try "), .unknown("x:y"), .text(".")])
        // An unknown kind is a citation attempt too: dropped and reported, never leaked into the text.
        XCTAssertEqual(
            parse(["See [note:x] and [Map:region:1]."], sources: ["region:1"]),
            [.text("See "), .unknown("note:x"), .text(" and "), .unknown("Map:region:1"), .text(".")]
        )
        // Not citations: no colon, a line break inside, or an unterminated bracket.
        XCTAssertEqual(parse(["Step [1], [link](http://x), [a b"]), [.text("Step [1], [link](http://x), [a b")])
        XCTAssertEqual(parse(["[map:\nmap-harbor]"]), [.text("[map:\nmap-harbor]")])

        // End to end: an id as the engine's `.prefixed("m:")` identity writes it.
        let items = [AnySearchable(Tip(id: "m:harbor", title: "Harbor shortcuts", text: "Cut through the harbor gate."))]
        let harness = await harness(items: items)
        _ = await Self.readiness(harness.chat)
        await harness.model.setReply(["Take the gate ", "[tip:m:harbor]", " then [tip:m:nowhere]."])
        let session = await harness.chat.newSession()
        let turn = await Self.send(harness.chat, "harbor", in: session)
        XCTAssertEqual(turn.sources.map(\.id), ["m:harbor"])
        XCTAssertEqual(turn.citations, ["m:harbor"])
        XCTAssertEqual(turn.text, "Take the gate  then .", "markers never reach the transcript text")
        let diagnostics = await harness.recorder.finish()
        XCTAssertEqual(Self.unknownCitations(diagnostics), [.unknownCitation(id: "m:nowhere")])
    }

    // MARK: Boundary

    /// C1-s05-chat-11 (low). Specification section 14.1: `totalBytes` is a sum and 14.4 doubles it
    /// for the disk check. Absurd byte counts must be judged, never trap.
    func test_C1_s05_chat_11_hugeByteCountsNeverTrap() async {
        let digest = String(repeating: "a", count: 64)
        let huge = ModelAsset(id: "huge", revision: "r", files: [
            ModelFile(name: "a.bin", byteCount: Int64.max, sha256: digest),
            ModelFile(name: "b.bin", byteCount: Int64.max, sha256: digest),
        ])
        XCTAssertEqual(huge.totalBytes, Int64.max, "the sum saturates instead of trapping")

        var device = Self.capable
        device.freeDiskBytes = 10
        let search = await TestSupport.indexedService(TestSupport.catalog)
        let facade = ZTronSearch(
            search: search, assets: FakeModelAssetProvider(available: false), languageModel: FakeLanguageModel(asset: huge),
            chat: ChatConfiguration(availability: .auto, device: device)
        )
        let states = await Self.readiness(facade.chat!)
        XCTAssertEqual(states, [.checking, .unavailable(.insufficientDisk)], "twice the asset does not fit: judged, not trapped")
    }

    /// C1-s01-contracts-12 (low). Specification sections 4 and 5.12: core consults no bundle; 14.4:
    /// the verdict is keyed on the app and OS version. The app version comes from the
    /// configuration's injectable closure, whose default is the only main-bundle lookup.
    func test_C1_s01_contracts_12_theApplicationVersionIsInjected() async {
        let store = FakeCalibrationStore()
        // Floors this Mac passes, so the gate reads the process's own device profile.
        let model = FakeLanguageModel(minimumPhysicalMemory: 1, minimumOS: OperatingSystemVersion(majorVersion: 1, minorVersion: 0, patchVersion: 0))
        await model.setReply((0..<8).map { "t\($0) " })
        let search = await TestSupport.indexedService(TestSupport.catalog)
        let facade = ZTronSearch(
            search: search, assets: FakeModelAssetProvider(available: true), languageModel: model,
            chat: ChatConfiguration(availability: .auto, device: nil, calibrationStore: store, applicationVersion: { "injected-app-9.9(7)" })
        )
        let states = await Self.readiness(facade.chat!)
        XCTAssertEqual(states.last, .ready)
        let keys = await store.all().keys.sorted()
        XCTAssertEqual(keys.count, 1)
        XCTAssertTrue(keys.first?.contains("injected-app-9.9(7)") ?? false, "the verdict is keyed on the injected app version: \(keys)")
        XCTAssertTrue(keys.first?.contains(ProcessInfo.processInfo.operatingSystemVersionString) ?? false, "and on the OS version: \(keys)")
    }

    // MARK: Grounded answers

    /// C1-s06-quality-03 (high). Specification section 15.6, "Grounded answers, 100-question
    /// golden set over the corpus": at least 90% cite a correct source, 100% of unknown citations
    /// dropped, at least 80% decline when the sources do not cover the question. The set, the
    /// runner and the scorer are fixtures; here they run end to end with the scripted fake, which
    /// grounds its answers on the sources block alone, so the measurement exists and the same
    /// harness runs against the real runtime.
    func test_C1_s06_quality_03_groundedAnswersGoldenSetMeetsTheTargets() async {
        XCTAssertEqual(ChatGoldenSet.questions.count, 100)
        XCTAssertEqual(ChatGoldenSet.covered.count, 80)
        XCTAssertEqual(ChatGoldenSet.uncovered.count, 20)
        let problems = ChatGoldenSet.validate()
        XCTAssertEqual(problems, [], problems.joined(separator: "\n"))
        for kind in CatalogKind.allCases {
            XCTAssertEqual(ChatGoldenSet.covered.filter { $0.kind == kind }.count, 16, kind.rawValue)
        }

        let log = ChatDiagnosticsLog()
        let search = await TestSupport.indexedService(GoldenCorpus.items)
        let model = FakeLanguageModel()
        await model.setReplyPolicy(GroundedOracle.reply(to:))
        let facade = ZTronSearch(
            search: search, assets: FakeModelAssetProvider(available: true), languageModel: model,
            chat: ChatConfiguration(availability: .on, device: Self.capable, diagnostics: log.sink)
        )
        let transcripts = await ChatGoldenHarness.run(through: facade.chat!)
        let diagnostics = await log.finish()
        let report = ChatGoldenHarness.score(transcripts, unknownCitations: ChatDiagnosticsLog.unknownCitations(in: diagnostics))
        print("CHAT GOLDEN SET: \(report.summary)")
        XCTAssertEqual(transcripts.count, 100)
        XCTAssertTrue(report.meets(.specification), report.summary + "\n" + report.failures.joined(separator: "\n"))
        XCTAssertGreaterThan(report.unknownCitationsWritten, 0, "the oracle exercises the drop path")
        XCTAssertEqual(report.unknownCitationsLeaked, 0, "no marker reaches the text")
        XCTAssertEqual(report.declined, 20, report.failures.joined(separator: "\n"))
    }
}
