import XCTest
import ZTronSearchFixtures
@testable import ZTronSearchEngine

/// Regression tests for the chat entries of the two-lens verification
/// (`Verification/TWO_LENS_VERIFICATION_2026-11-20.md`): one method per D-id, each asserting the
/// entry's own scenario, adapted from the finder probes of units A13, A14 and B6.
final class Findings_TwoLens_ChatTests: XCTestCase {
    typealias Chat = ChatService<CatalogSchema>

    private static let capable = ChatDeviceProfile(
        operatingSystem: OperatingSystemVersion(majorVersion: 18, minorVersion: 2, patchVersion: 0),
        physicalMemory: 8 * 1024 * 1024 * 1024,
        freeDiskBytes: 64 * 1024 * 1024 * 1024,
        buildFingerprint: "twolens-app-1.0(1)|os-18.2"
    )

    private static let memoryWarning = Notification.Name("UIApplicationDidReceiveMemoryWarningNotification")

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
        device: ChatDeviceProfile? = Findings_TwoLens_ChatTests.capable,
        items: [AnySearchable<CatalogKind>] = TestSupport.catalog,
        locale: String = "en",
        idleUnload: TimeInterval = 120,
        store: FakeCalibrationStore = FakeCalibrationStore(),
        configure: (inout ChatConfiguration) -> Void = { _ in }
    ) async -> Harness {
        let recorder = DiagnosticsRecorder()
        let search = await TestSupport.indexedService(items, configuration: TestSupport.configuration(locale: locale))
        let model = FakeLanguageModel()
        let assets = FakeModelAssetProvider(available: available)
        var configuration = ChatConfiguration(
            availability: availability, idleUnload: idleUnload, device: device, calibrationStore: store, diagnostics: recorder.sink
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

    private func parse(_ deltas: [String], sources: Set<SearchableID>) -> [CitationParser.Output] {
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

    private static func sourceLine(of model: FakeLanguageModel) async -> String {
        let system = await model.requests.last?.messages.first?.content ?? ""
        return system.components(separatedBy: "Sources:\n").last ?? ""
    }

    /// One token per non-whitespace character: what a byte-level BPE spends on CJK and Thai text.
    private static let perCharacter: @Sendable (String) -> Int = { text in
        text.unicodeScalars.reduce(0) { $0 + ($1.properties.isWhitespace ? 0 : 1) }
    }

    // MARK: High

    /// D1 (high; A14-01, B6-01). Covered by C1-s05-chat-01. The runtime ends an interrupted
    /// generation the way MLX does: `.usage`, `.finished(.cancelled)`, no error. A1: the host
    /// unloads during the first calibration; A2: the memory-warning notification lands during it.
    /// Neither leaves a verdict; the device is measured again and passes, this launch and the next.
    func test_D1_anInterruptedFirstCalibrationLeavesNoVerdict() async {
        let store = FakeCalibrationStore()
        let a = await harness(availability: .auto, store: store)
        await a.model.setUnloadCancelsGenerations(true)
        await a.model.setFirstTokenDelay(seconds: 0.5)
        await a.model.setTokenDelay(seconds: 0.002)
        await a.model.setReply((0..<64).map { " w\($0)" })
        let preparing = Task { await Self.readiness(a.chat) }
        let calibrating = await eventually { await a.model.generateCalls == 1 }
        XCTAssertTrue(calibrating, "the first load calibrates")
        await a.chat.unload()
        let states = await preparing.value
        let verdicts = await store.all()
        XCTAssertFalse(verdicts.values.contains(false), "a calibration stopped by unload() measured nothing: \(verdicts)")
        XCTAssertNotEqual(states.last, .unavailable(.device))
        let again = await Self.readiness(a.chat)
        XCTAssertEqual(again.last, .ready, "measured again, the capable device passes")
        // The next launch of the same app version on the same OS, with the same store.
        let relaunched = FakeLanguageModel()
        await relaunched.setReply((0..<64).map { " w\($0)" })
        let relaunch = ZTronSearch(
            search: a.search, assets: FakeModelAssetProvider(available: true), languageModel: relaunched,
            chat: ChatConfiguration(availability: .auto, device: Self.capable, calibrationStore: store)
        )
        let afterRelaunch = await Self.readiness(relaunch.chat!)
        XCTAssertEqual(afterRelaunch.last, .ready, "a fast device is not gated until the next app or OS update")

        let b = await harness(availability: .auto)
        await b.model.setUnloadCancelsGenerations(true)
        await b.model.setFirstTokenDelay(seconds: 0.5)
        await b.model.setReply((0..<64).map { " w\($0)" })
        let preparingB = Task { await Self.readiness(b.chat) }
        let calibratingB = await eventually { await b.model.generateCalls == 1 }
        XCTAssertTrue(calibratingB)
        NotificationCenter.default.post(name: Self.memoryWarning, object: nil)
        let statesB = await preparingB.value
        let verdictsB = await b.store.all()
        XCTAssertFalse(verdictsB.values.contains(false), "a memory warning during the first calibration persisted a failing verdict: \(verdictsB)")
        XCTAssertNotEqual(statesB.last, .unavailable(.device))
        let unloads = await b.model.unloadCalls
        XCTAssertGreaterThanOrEqual(unloads, 1, "the warning unloaded the model")
        let measuredAgain = await Self.readiness(b.chat)
        XCTAssertEqual(measuredAgain.last, .ready)
    }

    /// D7 (high; A13-03, B6-02). Covered by report #17 (C1-s05-chat-06). The probes' sources:
    /// a Chinese caption of 170 characters, a Thai run of 30 repeats, a Japanese tip in a Japanese
    /// catalog, a long unspaced title, and an English title with a Japanese body, all counted one
    /// token per character.
    func test_D7_unspacedSourcesAreCutToTheLimitNotDropped() async {
        let caption = String(repeating: "港口地图显示每扇门和电源开关的位置", count: 10)
        let chinese = await PromptAssembler.truncate("[map:map-harbor] 冰封港口, " + caption, toTokens: 80, language: "zh") { $0.count }
        XCTAssertGreaterThan(chinese.count, 60, "about 80 tokens of the source survive: '\(chinese)'")
        XCTAssertLessThanOrEqual(chinese.count, 80)
        XCTAssertTrue(chinese.hasPrefix("[map:map-harbor] 冰封港口, 港口地图"), chinese)

        let thai = "[tip:tip-doors] ประตู, " + String(repeating: "เปิดประตูทุกบานก่อนรอบที่ห้า", count: 30)
        let thaiCut = await PromptAssembler.truncate(thai, toTokens: 80, language: "th") { $0.unicodeScalars.count }
        XCTAssertGreaterThan(thaiCut.unicodeScalars.count, 60, thaiCut)
        XCTAssertLessThanOrEqual(thaiCut.unicodeScalars.count, 80)

        // A Japanese tip in a Japanese catalog: title kept, body cut at the budget.
        let body = String(repeating: "神殿の地図と宝箱の出現場所。", count: 10)
        let japanese = await harness(items: [AnySearchable(Tip(id: "jp1", title: "沈んだ神殿", text: body, language: "ja"))], locale: "ja")
        await japanese.model.setTokenCounter(Self.perCharacter)
        let session = await japanese.chat.newSession()
        let turn = await Self.send(japanese.chat, "神殿", in: session)
        XCTAssertEqual(turn.sources.map(\.id), ["jp1"])
        let source = await Self.sourceLine(of: japanese.model)
        XCTAssertLessThanOrEqual(Self.perCharacter(source), 80)
        XCTAssertTrue(source.contains("沈んだ神殿"), "the title is kept: \(source)")
        XCTAssertTrue(source.contains("神殿の地図"), "the body is cut at the budget, not dropped: \(source)")

        // A long unspaced title keeps its start.
        let title = String(repeating: "沈んだ神殿の完全攻略ガイド", count: 6)
        let longTitle = await harness(items: [AnySearchable(Tip(id: "jp2", title: title, text: "宝箱の出現場所。", language: "ja"))], locale: "ja")
        await longTitle.model.setTokenCounter(Self.perCharacter)
        let session2 = await longTitle.chat.newSession()
        let turn2 = await Self.send(longTitle.chat, "神殿", in: session2)
        XCTAssertEqual(turn2.sources.map(\.id), ["jp2"])
        let source2 = await Self.sourceLine(of: longTitle.model)
        XCTAssertTrue(source2.contains("沈んだ神殿"), source2)

        // An English title with a 192-character Japanese body.
        let body2 = String(repeating: "港の門を開けてから発電機の電源を入れてください。", count: 8)
        let mixed = await harness(items: [AnySearchable(Tip(id: "tip-ja", title: "Harbor guide", text: body2))])
        await mixed.model.setTokenCounter(Self.perCharacter)
        let session3 = await mixed.chat.newSession()
        let turn3 = await Self.send(mixed.chat, "harbor guide", in: session3)
        XCTAssertEqual(turn3.sources.map(\.id), ["tip-ja"])
        let source3 = await Self.sourceLine(of: mixed.model)
        XCTAssertTrue(source3.contains("港の門"), "the source keeps up to 80 tokens of its body: \(source3)")
        XCTAssertLessThanOrEqual(Self.perCharacter(source3), 80)
    }

    /// D37 (high; A14-02, A13-01). Covered by C1-s05-chat-04. The first observer of a running
    /// download is cancelled and a second prepare arrives at once (what a re-appearing screen
    /// does): the download is never cancelled and the second stream ends on `.ready`. Ten trials,
    /// each must hold.
    func test_D37_theLastObserverLeavingNeverCancelsTheDownload() async {
        var cancelledFetchTrials = 0
        var strandedTrials = 0
        var extraFetches = 0
        for _ in 0..<10 {
            let harness = await harness(available: false)
            await harness.assets.queueFetch(Array(repeating: .progress(10), count: 100))
            await harness.assets.setStepDelay(seconds: 0.01)
            let chat = harness.chat
            let (seen, signal) = AsyncStream<Void>.makeStream()
            let first = Task {
                for await state in await chat.prepare(policy: .allowCellular) {
                    if case .downloading = state { signal.yield() }
                }
            }
            var iterator = seen.makeAsyncIterator()
            _ = await iterator.next()
            first.cancel()
            let states = await Self.readiness(chat, policy: .allowCellular)
            let cancelled = await harness.assets.cancelledFetches
            let fetches = await harness.assets.fetchCalls
            if cancelled > 0 { cancelledFetchTrials += 1 }
            if fetches != 1 { extraFetches += 1 }
            switch states.last {
            case .ready?, .unavailable?: break
            default: strandedTrials += 1
            }
            _ = await first.value
        }
        XCTAssertEqual(cancelledFetchTrials, 0, "re-preparing while a download runs cancelled the download")
        XCTAssertEqual(strandedTrials, 0, "a second prepare stream ended without a terminal readiness")
        XCTAssertEqual(extraFetches, 0, "the second prepare attached instead of fetching again")
    }

    // MARK: Medium

    /// D11 (medium; A13-02, B6-03). Covered by report #9 (C1-s05-chat-07): `[map:game:harbor]`
    /// and `[map:map:42]`, in the parser and end to end through the service.
    func test_D11_idsThatContainColonsAreCitedAndTheMarkerNeverLeaks() async {
        XCTAssertEqual(parse(["See [map:game:harbor] now."], sources: ["game:harbor"]), [.text("See "), .citation("game:harbor"), .text(" now.")])
        XCTAssertEqual(parse(["See [map:map:42] now."], sources: ["map:42"]), [.text("See "), .citation("map:42"), .text(" now.")])

        let gameHarbor = await harness(items: [
            AnySearchable(MapItem(id: "game:harbor", title: "Frozen Harbor", text: "Layout of the harbor with every door.")),
        ])
        await gameHarbor.model.setReply(["See ", "[map:game:harbor]", " for the doors."])
        let session = await gameHarbor.chat.newSession()
        let turn = await Self.send(gameHarbor.chat, "frozen harbor", in: session)
        XCTAssertNil(turn.error)
        XCTAssertEqual(turn.sources.map(\.id), ["game:harbor"])
        let system = await gameHarbor.model.requests.last?.messages.first?.content ?? ""
        XCTAssertTrue(system.contains("[map:game:harbor] Frozen Harbor"), "the prompt tells the model to cite [map:game:harbor]")
        XCTAssertEqual(turn.citations, ["game:harbor"])
        XCTAssertEqual(turn.text, "See  for the doors.", "the marker never reaches the transcript text")

        let map42 = await harness(items: [AnySearchable(MapItem(id: "map:42", title: "Frozen Harbor", text: "Layout of the harbor."))])
        await map42.model.setReply(["The harbor is on ", "[map:map:42]", "."])
        let session2 = await map42.chat.newSession()
        let turn2 = await Self.send(map42.chat, "frozen harbor", in: session2)
        XCTAssertEqual(turn2.citations, ["map:42"])
        XCTAssertEqual(turn2.text, "The harbor is on .")
    }

    /// D12 (medium; A13-04, B6-07). Covered by C2-m02-query-service-06. A memory warning while the
    /// weights load, with a runtime that cannot abort its load (MLX): the service ends on disk,
    /// nothing stays resident, and the next message reloads the weights and is answered. With a
    /// runtime that finishes the load (the fake), the weights are not left resident either.
    func test_D12_anUnloadDuringTheLoadIsHonoured() async {
        let mlxLike = await harness()
        await mlxLike.model.setLoadDelay(seconds: 0.3)
        await mlxLike.model.setLoadIgnoresCancellation(true)
        let preparing = Task { await Self.readiness(mlxLike.chat) }
        let loading = await eventually { await mlxLike.model.loadCalls == 1 }
        XCTAssertTrue(loading)
        NotificationCenter.default.post(name: Self.memoryWarning, object: nil)
        let states = await preparing.value
        XCTAssertNotEqual(states.last, .unavailable(.loadFailed), "an unload during the load is not a load failure")
        XCTAssertEqual(states.last, .ready, "on disk counts as ready")
        let resident = await mlxLike.model.isLoaded
        XCTAssertFalse(resident, "the memory warning holds")
        let session = await mlxLike.chat.newSession()
        let turn = await Self.send(mlxLike.chat, "harbor", in: session)
        XCTAssertNil(turn.error, "the next message only reloads the weights")
        XCTAssertEqual(turn.text, "Hello there.")
        let loads = await mlxLike.model.loadCalls
        XCTAssertEqual(loads, 2)

        let finishing = await harness()
        await finishing.model.setLoadDelay(seconds: 0.3)
        let preparing2 = Task { await Self.readiness(finishing.chat) }
        let loading2 = await eventually { await finishing.model.loadCalls == 1 }
        XCTAssertTrue(loading2)
        await finishing.chat.unload()
        _ = await preparing2.value
        let resident2 = await finishing.model.isLoaded
        XCTAssertFalse(resident2, "a memory warning while loading must not leave the weights resident")
        let readiness = await finishing.chat.readiness
        XCTAssertEqual(readiness, .ready)
    }

    /// A runtime that frames every message like Qwen3's chat template (5 tokens per message, 7 for
    /// the generation prompt) and caps or refuses the reply exactly like `MLXLanguageModel`.
    actor TemplatedRuntime: LocalLanguageModel {
        nonisolated let descriptor: LanguageModelDescriptor
        nonisolated let replyWords: Int
        private(set) var replyBudgets: [Int] = []
        private(set) var renderedPrompts: [Int] = []

        struct PromptTooLong: Error {
            let promptTokens: Int
        }

        init(replyWords: Int) {
            descriptor = LanguageModelDescriptor(
                asset: FakeModelAssetProvider.sampleAsset, contextWindow: 4_096, minimumPhysicalMemory: 1,
                minimumOS: OperatingSystemVersion(majorVersion: 1, minorVersion: 0, patchVersion: 0)
            )
            self.replyWords = replyWords
        }

        func load(from directory: URL) async throws {}
        func unload() async {}
        func countTokens(_ text: String) async -> Int { FakeLanguageModel.tokens(in: text) }

        private func note(rendered: Int, budget: Int) {
            renderedPrompts.append(rendered)
            replyBudgets.append(budget)
        }

        nonisolated func generate(_ request: GenerationRequest) -> AsyncThrowingStream<GenerationEvent, Error> {
            let (stream, continuation) = AsyncThrowingStream<GenerationEvent, Error>.makeStream()
            let window = descriptor.contextWindow
            let wanted = replyWords
            Task {
                let rendered = request.messages.reduce(0) { $0 + FakeLanguageModel.tokens(in: $1.content) + 5 } + 7
                let budget = max(0, min(request.options.maxNewTokens, window - rendered))
                await self.note(rendered: rendered, budget: budget)
                guard rendered < window else {
                    continuation.finish(throwing: PromptTooLong(promptTokens: rendered))
                    return
                }
                let written = min(wanted, budget)
                for index in 0..<written { continuation.yield(.delta("w\(index) ")) }
                continuation.yield(.usage(prompt: rendered, generated: written))
                continuation.yield(.finished(written < wanted ? .maxTokens : .endOfTurn))
                continuation.finish()
            }
            return stream
        }
    }

    /// D13 (medium; A13-05, A14-04, B6-04). Covered by report #8 (C1-s05-chat-05). Against a
    /// runtime that renders the template and caps the reply like MLX, every turn of a long session
    /// keeps its 512-token reply and no prompt ever reaches the window: typical (15/150, 40
    /// turns), quick (12/20, 130 turns) and terse (3/3, 420 turns) exchanges.
    func test_D13_theRenderedPromptAlwaysLeavesTheFullReplyBudget() async {
        func run(question: Int, reply: Int, rounds: Int) async -> (budgets: [Int], rendered: [Int], failures: Int) {
            let search = await TestSupport.indexedService(TestSupport.catalog)
            let runtime = TemplatedRuntime(replyWords: reply)
            let chat = ZTronSearch(
                search: search, assets: FakeModelAssetProvider(available: true), languageModel: runtime,
                chat: ChatConfiguration(availability: .on, device: Self.capable)
            ).chat!
            let session = await chat.newSession()
            var failures = 0
            for round in 0..<rounds {
                let text = "harbor question \(round) " + (0..<max(0, question - 3)).map { "q\($0)" }.joined(separator: " ")
                let turn = await Self.send(chat, text, in: session)
                if turn.error != nil { failures += 1 }
            }
            return (await runtime.replyBudgets, await runtime.renderedPrompts, failures)
        }
        let typical = await run(question: 15, reply: 150, rounds: 40)
        XCTAssertEqual(typical.failures, 0)
        XCTAssertEqual(typical.budgets.filter { $0 < 512 }, [], "every turn keeps room for a 512-token reply (typical)")
        XCTAssertLessThanOrEqual(typical.rendered.max() ?? 0, 4_096 - 512)
        let quick = await run(question: 12, reply: 20, rounds: 130)
        XCTAssertEqual(quick.failures, 0, "no prompt may exceed the context window (quick)")
        XCTAssertEqual(quick.budgets.filter { $0 < 512 }, [])
        let terse = await run(question: 3, reply: 3, rounds: 420)
        XCTAssertEqual(terse.failures, 0, "no prompt may exceed the context window (terse)")
        XCTAssertEqual(terse.budgets.filter { $0 < 512 }, [])
    }

    /// D14 (medium; A14-03, B6-05). A prepare that arrives while a cancelled preparation is still
    /// unwinding must be served: its stream ends on a terminal readiness and the model is actually
    /// prepared. Deterministic on the load path (a load that cannot be aborted unwinds for 0.3 s)
    /// and checked on the fetch path (cancel, then prepare at once).
    func test_D14_aPrepareDuringTheUnwindOfACancelledPreparationIsServed() async {
        let loading = await harness()
        await loading.model.setLoadDelay(seconds: 0.3)
        await loading.model.setLoadIgnoresCancellation(true)
        let first = Task { await Self.readiness(loading.chat) }
        let started = await eventually { await loading.model.loadCalls == 1 }
        XCTAssertTrue(started)
        await loading.chat.cancelPreparation()
        // Arrives while the cancelled preparation waits for its load to end.
        let second = await Self.readiness(loading.chat)
        _ = await first.value
        XCTAssertEqual(second.last, .ready)
        let resident = await loading.model.isLoaded
        XCTAssertTrue(resident, "the prepare that joined a dying preparation must still end with the weights loaded: \(second)")
        let loads = await loading.model.loadCalls
        XCTAssertEqual(loads, 2, "the overtaken load was released and a fresh one served the new prepare")

        let fetching = await harness(available: false)
        await fetching.assets.queueFetch([.progress(300), .stall])
        let observer = Task { await Self.readiness(fetching.chat) }
        let partial = await eventually { await fetching.assets.downloadedBytes() == 300 }
        XCTAssertTrue(partial)
        await fetching.chat.cancelPreparation()
        let resumed = await Self.readiness(fetching.chat)
        _ = await observer.value
        XCTAssertEqual(resumed.last, .ready, "cancel then prepare at once: the download resumes and the stream ends on ready")
        let offsets = await fetching.assets.resumeOffsets
        XCTAssertEqual(offsets, [0, 300])
    }

    /// D15 (medium; A14-05, B6-09). Covered by C1-s05-chat-01 step 6: the calibration request has
    /// fixed options (temperature 0, top-p 1, 64 tokens, seed 0, thinking off) whatever the host
    /// configured, so thinking on never spends the budget inside `<think>`; the turns keep the
    /// host's options.
    func test_D15_theCalibrationRequestUsesFixedOptionsNotTheHosts() async {
        let hostOptions = GenerationOptions(temperature: 0.9, topP: 0.5, maxNewTokens: 256, seed: nil, thinking: true)
        let harness = await harness(availability: .auto) { $0.options = hostOptions }
        // With thinking on this runtime answers inside a <think> block only: no delta ever arrives.
        await harness.model.setReplyPolicy { request in request.options.thinking ? [] : (0..<64).map { " w\($0)" } }
        let states = await Self.readiness(harness.chat)
        XCTAssertEqual(states.last, .ready, "a fast device passes: the calibration did not inherit thinking")
        let calibration = await harness.model.requests.first?.options
        XCTAssertEqual(calibration, GenerationOptions(temperature: 0, topP: 1, maxNewTokens: 64, seed: 0, thinking: false))
        let verdicts = await harness.store.all()
        XCTAssertEqual(Array(verdicts.values), [true])
        let session = await harness.chat.newSession()
        _ = await Self.send(harness.chat, "harbor", in: session)
        let turn = await harness.model.requests.last?.options
        XCTAssertEqual(turn, hostOptions, "the turns keep the host's options")
    }

    /// D164 (medium; B6-06). Covered by C2-m02-query-service-06: a prepare during a send's lazy
    /// load joins it. One load under `.on`; under `.auto` one load, one calibration (never two
    /// generations at once) and one verdict.
    func test_D164_aPrepareDuringALazyLoadJoinsItInsteadOfLoadingAgain() async {
        let on = await harness()
        await on.model.setLoadDelay(seconds: 0.4)
        let session = await on.chat.newSession()
        let turn = Task { await Self.send(on.chat, "harbor", in: session) }
        let loading = await eventually { await on.model.loadCalls == 1 }
        XCTAssertTrue(loading)
        let states = await Self.readiness(on.chat)
        let result = await turn.value
        XCTAssertEqual(states.last, .ready)
        XCTAssertNil(result.error)
        let loads = await on.model.loadCalls
        XCTAssertEqual(loads, 1, "one load of the weights; prepare attached to the load in flight")

        let auto = await harness(availability: .auto)
        await auto.model.setLoadDelay(seconds: 0.2)
        await auto.model.setFirstTokenDelay(seconds: 0.2)
        await auto.model.setReply((0..<64).map { " w\($0)" })
        let autoSession = await auto.chat.newSession()
        let autoTurn = Task { await Self.send(auto.chat, "harbor", in: autoSession) }
        let autoLoading = await eventually { await auto.model.loadCalls == 1 }
        XCTAssertTrue(autoLoading)
        let autoStates = await Self.readiness(auto.chat)
        let autoResult = await autoTurn.value
        XCTAssertEqual(autoStates.last, .ready)
        XCTAssertNil(autoResult.error)
        let autoLoads = await auto.model.loadCalls
        let concurrent = await auto.model.maximumConcurrentGenerations
        let writes = await auto.store.writes
        XCTAssertEqual(autoLoads, 1)
        XCTAssertEqual(concurrent, 1, "one generation at a time on the device")
        XCTAssertEqual(writes, 1, "one calibration, one verdict")
    }

    /// D165 (medium; B6-08). `idleUnload = .infinity`, the natural way to say "never unload", and
    /// an interval whose nanoseconds exceed `UInt64.max` must mean never, not trap after the load.
    func test_D165_anInfiniteIdleUnloadMeansNever() async {
        for interval in [TimeInterval.infinity, 1e12] {
            let harness = await harness(idleUnload: interval)
            let states = await Self.readiness(harness.chat)
            XCTAssertEqual(states.last, .ready, "\(interval)")
            let session = await harness.chat.newSession()
            let turn = await Self.send(harness.chat, "harbor", in: session)
            XCTAssertNil(turn.error, "\(interval)")
            try? await Task.sleep(nanoseconds: 200_000_000)
            let unloads = await harness.model.unloadCalls
            XCTAssertEqual(unloads, 0, "\(interval): never unloads on idleness")
        }
    }

    /// D43 (medium; A14-06; core side, the floor itself is the MLX adapter's). The gate compares
    /// memory in whole gigabytes, as devices are sold and as the semantic rerank gate does:
    /// `ProcessInfo.physicalMemory` of a device sold as 6 GB reports less than 6 x 1024^3 bytes
    /// (scaled from the 4 GB fixture of RerankCalibrationGateTests, 3,952,000,000 bytes).
    func test_D43_theMemoryFloorIsComparedInWholeGigabytes() async {
        let soldAsSixGB = ChatDeviceProfile(
            operatingSystem: OperatingSystemVersion(majorVersion: 17, minorVersion: 5, patchVersion: 0),
            physicalMemory: 3_952_000_000 / 2 * 3, freeDiskBytes: 64 * 1024 * 1024 * 1024, buildFingerprint: "six-gb"
        )
        let six = await harness(availability: .auto, device: soldAsSixGB)
        let gate = await six.chat.gate()
        XCTAssertNotEqual(gate, .unavailable(.device), "a device sold as 6 GB passes a 6 GB floor")
        let states = await Self.readiness(six.chat)
        XCTAssertEqual(states.last, .ready)

        var soldAsFourGB = soldAsSixGB
        soldAsFourGB.physicalMemory = 3_952_000_000
        let four = await harness(availability: .auto, device: soldAsFourGB)
        let refused = await four.chat.gate()
        XCTAssertEqual(refused, .unavailable(.device), "a 4 GB device still fails the floor")
    }

    // MARK: Low

    /// D74 (low; A14-11). Covered by C1-s05-chat-09, extended: a run of one token at 2 tokens/s,
    /// and a 64-token reply delivered in one delta, measure no decode rate. Neither passes, neither
    /// persists a verdict; the state is retryable rather than the non-retryable `.device`, since
    /// nothing was measured.
    func test_D74_aOneTokenOrBunchedReplyIsNoVerdict() async {
        let slow = await harness(availability: .auto)
        await slow.model.setTokenDelay(seconds: 0.5)
        await slow.model.setReply(["one"])
        let slowStates = await Self.readiness(slow.chat)
        XCTAssertNotEqual(slowStates.last, .ready, "one decoded token measured no decode rate")
        let slowVerdicts = await slow.store.all()
        XCTAssertTrue(slowVerdicts.isEmpty, "\(slowVerdicts)")

        let bunched = await harness(availability: .auto)
        await bunched.model.setReply([(0..<64).map { "w\($0)" }.joined(separator: " ")])
        await bunched.model.setReportedGeneratedTokens(64)
        let bunchedStates = await Self.readiness(bunched.chat)
        XCTAssertNotEqual(bunchedStates.last, .ready, "64 tokens in one delta give no decode window: the rate is not measured")
        let bunchedVerdicts = await bunched.store.all()
        XCTAssertTrue(bunchedVerdicts.isEmpty, "\(bunchedVerdicts)")
        if case .unavailable(let reason)? = bunchedStates.last {
            XCTAssertTrue(reason.isRetryable, "\(reason)")
        } else {
            XCTFail("expected a retryable unavailability, got \(String(describing: bunchedStates.last))")
        }
    }

    /// D77 (low; A14-14). Specification section 14.4: free disk of twice the asset before a
    /// download starts, whatever the availability that preceded it. A provider reporting
    /// `.failed(.offline)` with 1 byte free: no fetch starts.
    func test_D77_theDiskCheckAlsoRunsAfterAFailedAvailability() async {
        var device = Self.capable
        device.freeDiskBytes = 1
        let harness = await harness(available: false, availability: .auto, device: device)
        await harness.assets.setAvailabilityOverride(.failed(.offline))
        let states = await Self.readiness(harness.chat, policy: .allowCellular)
        let fetches = await harness.assets.fetchCalls
        XCTAssertEqual(fetches, 0, "a download started with 1 byte free")
        XCTAssertEqual(states.last, .unavailable(.insufficientDisk))
    }

    /// D78 (low; A14-15). Specification section 14.4: `.on` overrides the gate for QA builds, and
    /// free disk is one of the gate's criteria: with `.on` the download starts with 1 byte free.
    func test_D78_onOverridesTheDiskCriterionOfTheGate() async {
        var device = Self.capable
        device.freeDiskBytes = 1
        let harness = await harness(available: false, availability: .on, device: device)
        let states = await Self.readiness(harness.chat, policy: .allowCellular)
        XCTAssertNotEqual(states.last, .unavailable(.insufficientDisk), ".on skips the gate, disk included")
        XCTAssertEqual(states.last, .ready)
        let fetches = await harness.assets.fetchCalls
        XCTAssertEqual(fetches, 1)
    }

    /// D239 (low; B6-10). Covered by C2-m02-query-service-06 and report #19: a turn cancelled while
    /// the weights load lazily ends with `CancellationError`, the load is kept, and every later
    /// send is answered without a `prepare()`.
    func test_D239_cancellingATurnDuringItsLazyLoadDoesNotPoisonLaterSends() async {
        let harness = await harness()
        await harness.model.setLoadDelay(seconds: 0.4)
        let session = await harness.chat.newSession()
        let first = Task { await Self.send(harness.chat, "harbor", in: session) }
        let loading = await eventually { await harness.model.loadCalls == 1 }
        XCTAssertTrue(loading)
        await harness.chat.cancel(session)
        let cancelled = await first.value
        XCTAssertTrue(cancelled.error is CancellationError, "the cancelled turn reports its cancellation, not a load failure: \(String(describing: cancelled.error))")
        let second = await Self.send(harness.chat, "harbor", in: session)
        let third = await Self.send(harness.chat, "harbor", in: session)
        XCTAssertNil(second.error, "the next message is answered")
        XCTAssertNil(third.error)
        let readiness = await harness.chat.readiness
        XCTAssertEqual(readiness, .ready)
        let loads = await harness.model.loadCalls
        XCTAssertEqual(loads, 1, "the load the cancelled turn started was kept")
    }

    /// D240 (low; B6-11). On a generation error, the text the citation parser held back is released
    /// and the exchange is recorded, as on the success and cancellation paths.
    func test_D240_aGenerationFailureKeepsHeldTextAndTheExchange() async {
        let harness = await harness()
        await harness.model.setReply(["Step ", "[1", " of 3", " is next."])
        await harness.model.setFailsAfterTokens(3)
        let session = await harness.chat.newSession()
        let turn = await Self.send(harness.chat, "harbor", in: session)
        guard case .generationFailed? = turn.error as? ChatError else { return XCTFail("expected generationFailed, got \(String(describing: turn.error))") }
        XCTAssertEqual(turn.text, "Step [1 of 3", "generated text must not vanish")
        let history = await harness.chat.history(of: session)
        XCTAssertEqual(history.map(\.role), [.user, .assistant], "the exchange the host shows is the history the next prompt sees")
        XCTAssertEqual(history.last?.content, "Step [1 of 3")
    }

    /// D241 (low; B6-12). A turn the service cuts short, by `unload()` or a memory warning, ends
    /// with `ChatError.interrupted`; a turn the host cancels still ends with `CancellationError`.
    func test_D241_aTurnCutByTheServiceEndsWithInterrupted() async {
        let harness = await harness()
        _ = await Self.readiness(harness.chat)
        await harness.model.setTokenDelay(seconds: 0.02)
        await harness.model.setReply((0..<200).map { "t\($0) " })
        let session = await harness.chat.newSession()

        let unloaded = Task { await Self.send(harness.chat, "harbor", in: session) }
        let streaming = await eventually { await harness.model.generateCalls == 1 }
        XCTAssertTrue(streaming)
        try? await Task.sleep(nanoseconds: 80_000_000)
        await harness.chat.unload()
        let cut = await unloaded.value
        XCTAssertEqual(cut.error as? ChatError, .interrupted, "cut by unload(): \(String(describing: cut.error))")
        XCTAssertFalse(cut.text.isEmpty, "what was said stays")
        let history = await harness.chat.history(of: session)
        XCTAssertEqual(history.map(\.role), [.user, .assistant])

        let warned = Task { await Self.send(harness.chat, "harbor again", in: session) }
        let streamingAgain = await eventually { await harness.model.generateCalls == 2 }
        XCTAssertTrue(streamingAgain)
        try? await Task.sleep(nanoseconds: 80_000_000)
        NotificationCenter.default.post(name: Self.memoryWarning, object: nil)
        let warnedResult = await warned.value
        XCTAssertEqual(warnedResult.error as? ChatError, .interrupted, "cut by a memory warning: \(String(describing: warnedResult.error))")

        let cancelled = Task { await Self.send(harness.chat, "harbor once more", in: session) }
        let streamingThird = await eventually { await harness.model.generateCalls == 3 }
        XCTAssertTrue(streamingThird)
        try? await Task.sleep(nanoseconds: 80_000_000)
        await harness.chat.cancel(session)
        let cancelledResult = await cancelled.value
        XCTAssertTrue(cancelledResult.error is CancellationError, "a host cancel stays a CancellationError: \(String(describing: cancelledResult.error))")
    }

    /// D242 (low; B6-13). Covered by report #19 (C1-s05-chat-12): a turn parked behind a stalled
    /// download ends within a second of `cancel(_:)`.
    func test_D242_aTurnWaitingForADownloadCanBeCancelled() async {
        let harness = await harness(available: false)
        await harness.assets.queueFetch([.progress(300), .stall])
        let chat = harness.chat
        let preparing = Task { await Self.readiness(chat, policy: .allowCellular) }
        let downloading = await eventually { await harness.assets.downloadedBytes() == 300 }
        XCTAssertTrue(downloading)
        let session = await chat.newSession()
        let turn = Task { await Self.send(chat, "harbor", in: session) }
        try? await Task.sleep(nanoseconds: 100_000_000)
        await chat.cancel(session)
        let ended = await within(1) { await turn.value }
        XCTAssertNotNil(ended, "the cancelled turn should end within a second")
        XCTAssertTrue(ended?.error is CancellationError, String(describing: ended?.error))
        await chat.cancelPreparation()
        _ = await preparing.value
    }

    /// D243 (low; B6-14). Covered by C2-m02-query-service-15: dropping the facade releases the
    /// search service, the chat service, the asset provider and the runtime.
    func test_D243_droppingTheFacadeReleasesServicesProviderAndRuntime() async {
        weak var search: SearchService<CatalogSchema>?
        weak var chat: Chat?
        weak var provider: FakeModelAssetProvider?
        weak var runtime: FakeLanguageModel?
        do {
            let harness = await harness()
            search = harness.search
            chat = harness.chat
            provider = harness.assets
            runtime = harness.model
            let wired = await eventually { await harness.search.memoryWarningPredecessor != nil }
            XCTAssertTrue(wired)
            let session = await harness.chat.newSession()
            _ = await Self.send(harness.chat, "harbor", in: session)
        }
        let freed = await eventually(timeout: 3) { search == nil && chat == nil && provider == nil && runtime == nil }
        XCTAssertTrue(freed, "search \(search == nil), chat \(chat == nil), provider \(provider == nil), runtime \(runtime == nil)")
    }
}
