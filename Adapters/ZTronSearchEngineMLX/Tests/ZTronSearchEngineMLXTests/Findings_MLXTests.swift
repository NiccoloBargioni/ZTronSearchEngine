import MLX
import MLXLMCommon
import os
import XCTest
import ZTronSearchEngine
@testable import ZTronSearchEngineMLX
import ZTronSearchFixtures

// Tests written for the verification findings about this adapter (Verification/REPORT.md, the
// `C2-m05-adapters-*` ids), one method per finding, plus the measurements the report asked for.
// The methods that need the model or MLX's Metal shaders skip without them, like
// `Qwen3IntegrationTests`.

/// Facts about the process and the machine that the measurements print next to their numbers.
enum ProcessMetrics {
    /// Resident memory footprint of the process in bytes: `task_info`'s `phys_footprint`, the
    /// figure core's `Measure.footprint()` reads and the one the OS charges the process with.
    static func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint) : 0
    }

    /// The 1, 5 and 15 minute load averages of the machine, so a timing can be read in context.
    static func loadAverages() -> String {
        var loads = [Double](repeating: 0, count: 3)
        guard getloadavg(&loads, 3) == 3 else { return "unknown" }
        return String(format: "load %.1f %.1f %.1f", loads[0], loads[1], loads[2])
    }

    /// The one-minute load average, or `nil` when it cannot be read.
    static func oneMinuteLoad() -> Double? {
        var loads = [Double](repeating: 0, count: 1)
        return getloadavg(&loads, 1) == 1 ? loads[0] : nil
    }

    /// `true` while the machine runs far more than it has cores for: wall-clock budgets of the
    /// specification, set for an otherwise idle device, cannot be asserted then. The numbers are
    /// still printed.
    static var isSaturated: Bool {
        guard let load = oneMinuteLoad() else { return false }
        return load > 2 * Double(ProcessInfo.processInfo.activeProcessorCount)
    }

    static func megabytes(_ bytes: Int) -> String {
        String(format: "%.0f MB", Double(bytes) / 1e6)
    }
}

/// Samples the footprint every two milliseconds on a thread of its own, so a short peak inside
/// the prompt prefill is seen even while the cooperative pool is busy.
final class FootprintSampler: Sendable {
    struct Sample: Sendable {
        let at: ContinuousClock.Instant
        let footprint: Int
    }

    private struct State: Sendable {
        var samples: [Sample] = []
        var isStopped = false
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let clock = ContinuousClock()

    /// Starts sampling; `stop()` ends it.
    func start() {
        let thread = Thread { [self] in
            while !self.state.withLock({ $0.isStopped }) {
                let sample = Sample(at: self.clock.now, footprint: ProcessMetrics.footprint())
                self.state.withLock { $0.samples.append(sample) }
                usleep(2_000)
            }
        }
        thread.name = "ZTronSearchEngineMLXTests.FootprintSampler"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// Ends sampling and returns every sample taken.
    func stop() -> [Sample] {
        state.withLock { state in
            state.isStopped = true
            return state.samples
        }
    }

    /// The highest footprint sampled in `range`, or `nil` when no sample fell inside it.
    static func peak(of samples: [Sample], in range: Range<ContinuousClock.Instant>) -> Int? {
        samples.filter { range.contains($0.at) }.map(\.footprint).max()
    }
}

/// Stands in for mlx-swift-lm's weight reader in the unit tests: it takes as long as a read would,
/// with or without a cancellation point, and then throws, so no `ModelContext` is ever built and
/// MLX is never touched.
final class FakeModelReader: ModelContextLoading {
    struct ReadEnded: Error {}

    private struct State: Sendable {
        var starts = 0
        var ends = 0
        var inFlight = 0
        var maxInFlight = 0
        var sawCancellation = false
    }

    /// How long one read takes.
    let duration: Duration
    /// `true` reads with a cancellation point (`Task.sleep`); `false` reads the way the library
    /// does, on a dispatch queue behind a continuation, where cancellation cannot reach.
    let cancellable: Bool
    private let state = OSAllocatedUnfairLock(initialState: State())

    init(duration: Duration, cancellable: Bool) {
        self.duration = duration
        self.cancellable = cancellable
    }

    var starts: Int { state.withLock { $0.starts } }
    var ends: Int { state.withLock { $0.ends } }
    var inFlight: Int { state.withLock { $0.inFlight } }
    var maxInFlight: Int { state.withLock { $0.maxInFlight } }
    var sawCancellation: Bool { state.withLock { $0.sawCancellation } }

    func load(
        from directory: URL,
        using tokenizerLoader: any MLXLMCommon.TokenizerLoader,
        bufferCacheLimit: Int?
    ) async throws -> sending ModelContext {
        state.withLock {
            $0.starts += 1
            $0.inFlight += 1
            $0.maxInFlight = max($0.maxInFlight, $0.inFlight)
        }
        defer {
            state.withLock {
                $0.inFlight -= 1
                $0.ends += 1
            }
        }
        if cancellable {
            do {
                try await Task.sleep(for: duration)
            } catch {
                state.withLock { $0.sawCancellation = true }
                throw error
            }
        } else {
            let milliseconds = Int(duration / .milliseconds(1))
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(milliseconds)) {
                    continuation.resume()
                }
            }
        }
        throw ReadEnded()
    }

    /// Nothing to release: the fake never allocates with MLX.
    func releaseBuffers() {}

    /// Waits until `count` reads have started, five seconds at most.
    func waitUntilReading(count: Int = 1) async throws {
        try await wait { $0.starts >= count }
    }

    /// Waits until `count` reads have ended, five seconds at most.
    func waitUntilEnded(count: Int = 1) async throws {
        try await wait { $0.ends >= count }
    }

    private func wait(for condition: @Sendable (State) -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !state.withLock({ condition($0) }) {
            guard ContinuousClock.now < deadline else { throw ReadEnded() }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}

final class Findings_MLXTests: XCTestCase {
    private static let directoryVariable = "ZTRON_QWEN3_DIR"

    /// The runtime never reads the asset's file list; an empty one keeps these tests
    /// independent of the manifest.
    private static let asset = ModelAsset(id: Qwen3Asset.id, revision: Qwen3Asset.revision, files: [])

    private let clock = ContinuousClock()

    // MARK: - Support

    /// The directory named by `ZTRON_QWEN3_DIR`; skips the test when the variable is not set.
    private func localCopy() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment[Self.directoryVariable], !path.isEmpty else {
            throw XCTSkip(
                "Set \(Self.directoryVariable) to a local copy of \(Qwen3Asset.repository) at revision "
                    + "\(Qwen3Asset.revision) to run this test "
                    + "(with xcodebuild: TEST_RUNNER_\(Self.directoryVariable)=<directory>)."
            )
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    /// The directory to load the model from; also skips when this build cannot evaluate MLX.
    private func modelDirectory() throws -> URL {
        let directory = try localCopy()
        guard Self.metalLibraryIsBuilt else {
            throw XCTSkip("MLX's Metal shaders (default.metallib) are not part of this build; run through xcodebuild.")
        }
        return directory
    }

    /// Whether the compiled Metal library MLX needs is where MLX looks for it (see
    /// `Qwen3IntegrationTests.metalLibraryIsBuilt`).
    private static let metalLibraryIsBuilt: Bool = {
        let fileManager = FileManager.default
        var candidates: [URL] = []
        let resourceRoots = [Bundle.main.bundleURL]
            + Bundle.allBundles.compactMap(\.resourceURL)
            + Bundle.allFrameworks.compactMap(\.resourceURL)
        for root in resourceRoots {
            if let resources = Bundle(url: root.appendingPathComponent("mlx-swift_Cmlx.bundle"))?.resourceURL {
                candidates.append(resources.appendingPathComponent("default.metallib"))
            }
        }
        if let binaryDirectory = Bundle(for: Findings_MLXTests.self).executableURL?.deletingLastPathComponent() {
            candidates += ["mlx.metallib", "Resources/mlx.metallib", "Resources/default.metallib", "default.metallib"]
                .map { binaryDirectory.appendingPathComponent($0) }
        }
        return candidates.contains { fileManager.fileExists(atPath: $0.path) }
    }()

    private func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) * 1e-18
    }

    private func milliseconds(_ seconds: Double) -> String {
        String(format: "%.0f ms", seconds * 1_000)
    }

    /// One short greedy generation, used to warm the GPU kernels up after a load.
    private func warmUp(_ model: MLXLanguageModel) async throws {
        let request = GenerationRequest(
            messages: [ChatMessage(role: .user, content: "Say hello.")],
            options: GenerationOptions(temperature: 0, topP: 1, maxNewTokens: 4, seed: 0)
        )
        for try await _ in model.generate(request) {}
    }

    /// A conversation of `count` messages: a system message, then user and assistant turns in
    /// alternation, so the last message is a user message whenever `count` is even.
    private func conversation(messages count: Int) -> [ChatMessage] {
        let system = "You answer questions about the indexed items. Cite a source as [kind:id] and say so when the sources do not cover the question."
        let userTexts = [
            "Where is the lighthouse on the Naples map?",
            "Which tips mention the ferry schedule, and is any of them about the night boat?",
            "Thanks. What about the old harbour?",
            "Summarise the three sources about the castle in two sentences.",
        ]
        let assistantTexts = [
            "The lighthouse is marked on the Molo San Vincenzo map [map:naples-harbour].",
            "Two tips mention the ferry schedule [tip:ferry-times] [tip:night-boat]; the second is about the night boat.",
            "The sources do not cover the old harbour.",
            "The castle sources describe its Angevin origin, its role as a royal residence and the museum it houses today [tip:castle-1] [tip:castle-2] [tip:castle-3].",
        ]
        return (0 ..< count).map { index in
            if index == 0 {
                return ChatMessage(role: .system, content: system)
            } else if index % 2 == 1 {
                return ChatMessage(role: .user, content: userTexts[(index / 2) % userTexts.count])
            } else {
                return ChatMessage(role: .assistant, content: assistantTexts[(index / 2 - 1) % assistantTexts.count])
            }
        }
    }

    // MARK: - Report #8: the chat template's token overhead

    /// Core's `PromptAssembler` budgets message contents only. This measures, with Qwen3's real
    /// tokenizer and template, the tokens the template adds around the contents as a function of
    /// the message count, with thinking off (the template then closes an empty think block in
    /// the generation prompt) and on. Tokenizer only: no weights, no MLX.
    func test_report08_chatTemplateTokenOverheadOfQwen3() throws {
        let directory = try localCopy()
        let tokenizer = try LocalTokenizerLoader.loadSynchronously(from: directory)

        func overhead(messages count: Int, thinking: Bool) throws -> (rendered: Int, contents: Int) {
            let messages = conversation(messages: count)
            let rendered = try tokenizer.applyChatTemplate(
                messages: ChatPrompt.templateMessages(messages),
                tools: nil,
                additionalContext: ChatPrompt.templateContext(thinking: thinking)
            )
            let contents = messages.reduce(0) { $0 + tokenizer.encode(text: $1.content, addSpecialTokens: false).count }
            return (rendered.count, contents)
        }

        let counts = [1, 2, 4, 8, 16, 32]
        var constants: [Bool: (fixed: Int, perMessage: Int)] = [:]
        for thinking in [false, true] {
            print("Template overhead, thinking \(thinking ? "on" : "off") (rendered tokens - content tokens):")
            var overheads: [Int: Int] = [:]
            for count in counts {
                let measured = try overhead(messages: count, thinking: thinking)
                overheads[count] = measured.rendered - measured.contents
                print("  \(count) messages: rendered \(measured.rendered), contents \(measured.contents), overhead \(overheads[count]!)")
            }
            // The regular part of the series: system + alternating turns, last message a user one.
            let perMessage = (overheads[32]! - overheads[2]!) / 30
            let fixed = overheads[2]! - 2 * perMessage
            constants[thinking] = (fixed, perMessage)
            print("  => fixed \(fixed) tokens + \(perMessage) tokens per message")
            for count in counts where count >= 2 {
                XCTAssertEqual(
                    overheads[count], fixed + count * perMessage,
                    "the overhead is not linear in the message count at \(count) messages (thinking \(thinking))"
                )
            }
            XCTAssertGreaterThan(perMessage, 0)
            XCTAssertGreaterThan(fixed, 0)
        }

        // The generation prompt with thinking off carries the empty think block on top of the one with thinking on.
        let off = try XCTUnwrap(constants[false])
        let on = try XCTUnwrap(constants[true])
        XCTAssertEqual(off.perMessage, on.perMessage, "thinking changes the generation prompt only")
        XCTAssertGreaterThan(off.fixed, on.fixed, "thinking off adds the empty think block")
        print("Empty think block of thinking off: \(off.fixed - on.fixed) tokens")

        // The descriptor hands these constants to core's prompt budget (report #8): they must be
        // what the template costs, and never below it in either thinking setting.
        let declared = MLXLanguageModel.chatMLTemplateOverhead
        XCTAssertEqual(declared.tokensPerMessage, off.perMessage, "the descriptor's per-message overhead is the measured one")
        XCTAssertEqual(declared.tokensPerPrompt, max(off.fixed, on.fixed), "the descriptor's per-prompt overhead is the larger measured generation prompt")
        XCTAssertEqual(MLXLanguageModel.descriptor(for: Self.asset).templateOverhead, declared)

        // The rendering itself, for the record.
        let two = try tokenizer.applyChatTemplate(
            messages: ChatPrompt.templateMessages(conversation(messages: 2)),
            tools: nil,
            additionalContext: ChatPrompt.templateContext(thinking: false)
        )
        print("Rendering of 2 messages, thinking off, \(two.count) tokens:")
        print(tokenizer.decode(tokenIds: two, skipSpecialTokens: false).debugDescription)
        print("Token by token: \(two.map { tokenizer.decode(tokenIds: [$0], skipSpecialTokens: false).debugDescription }.joined(separator: " "))")
    }

    // MARK: - C2-m05-adapters-06: the footprint across the phases of a generation

    /// Samples the footprint before the load, after it, during the prefill of a 3,500-token prompt,
    /// during decode and after `unload()`. The existing 1.8 GB test samples on visible deltas
    /// only, after MLX has already released the prefill's buffers.
    func test_C2_m05_adapters_06_footprintAcrossLoadPrefillDecodeAndUnload() async throws {
        let directory = try modelDirectory()
        print("Footprint phases (\(ProcessMetrics.loadAverages())):")
        let beforeLoad = ProcessMetrics.footprint()
        print("  before load: \(ProcessMetrics.megabytes(beforeLoad)), MLX \(MLX.Memory.snapshot())")

        let model = MLXLanguageModel(asset: Self.asset)
        addTeardownBlock { await model.unload() }
        try await model.load(from: directory)
        let afterLoad = ProcessMetrics.footprint()
        print("  after load: \(ProcessMetrics.megabytes(afterLoad)), MLX \(MLX.Memory.snapshot())")

        try await warmUp(model)
        let afterWarmUp = ProcessMetrics.footprint()
        print("  after a 4-token generation: \(ProcessMetrics.megabytes(afterWarmUp)), MLX \(MLX.Memory.snapshot())")

        let request = await ChatCalibration.request(for: model, promptTokens: 3_500, decodeTokens: 128)
        let sampler = FootprintSampler()
        sampler.start()
        let start = clock.now
        var firstDelta: ContinuousClock.Instant?
        var finished: ContinuousClock.Instant?
        var usage: (prompt: Int, generated: Int)?
        var duringDecode = 0
        for try await event in model.generate(request) {
            switch event {
            case .delta:
                if firstDelta == nil { firstDelta = clock.now }
                duringDecode = max(duringDecode, ProcessMetrics.footprint())
            case .usage(let prompt, let generated):
                usage = (prompt, generated)
            case .finished:
                finished = clock.now
            }
        }
        let samples = sampler.stop()
        let afterGeneration = ProcessMetrics.footprint()
        let mlxAfterGeneration = MLX.Memory.snapshot()

        await model.unload()
        let afterUnload = ProcessMetrics.footprint()
        let mlxAfterUnload = MLX.Memory.snapshot()

        let firstDeltaAt = try XCTUnwrap(firstDelta)
        let finishedAt = try XCTUnwrap(finished)
        let prefillPeak = try XCTUnwrap(FootprintSampler.peak(of: samples, in: start ..< firstDeltaAt), "no sample fell inside the prefill")
        let decodePeak = try XCTUnwrap(FootprintSampler.peak(of: samples, in: firstDeltaAt ..< finishedAt), "no sample fell inside the decode")
        let prefillSamples = samples.filter { (start ..< firstDeltaAt).contains($0.at) }.count
        let usageReport = usage.map { "prompt \($0.prompt), generated \($0.generated)" } ?? "no usage"
        print("  prompt: \(usageReport); prefill \(milliseconds(seconds(firstDeltaAt - start))), decode \(milliseconds(seconds(finishedAt - firstDeltaAt)))")
        print("  during prefill (peak of \(prefillSamples) samples): \(ProcessMetrics.megabytes(prefillPeak))")
        print("  during decode (peak of sampler): \(ProcessMetrics.megabytes(decodePeak)); peak on deltas, as the existing test samples: \(ProcessMetrics.megabytes(duringDecode))")
        print("  after the generation: \(ProcessMetrics.megabytes(afterGeneration)), MLX \(mlxAfterGeneration)")
        print("  after unload: \(ProcessMetrics.megabytes(afterUnload)), MLX \(mlxAfterUnload)")
        print("  weights + runtime (after load - before load): \(ProcessMetrics.megabytes(afterLoad - beforeLoad)); released by unload: \(ProcessMetrics.megabytes(afterGeneration - afterUnload))")

        XCTAssertEqual(usage?.generated, 128)
        XCTAssertGreaterThan(prefillSamples, 10, "the sampler must see the prefill")
        XCTAssertLessThan(afterUnload, afterLoad, "unload must give the weights back")
        // Specification 15.6: resident memory during generation, 1.8 GB. The prefill is part of
        // the generation, so the peak over both phases is what the budget bounds.
        let peak = max(prefillPeak, decodePeak)
        print("  peak during generation: \(ProcessMetrics.megabytes(peak)) (budget 1800 MB)")
        XCTAssertLessThanOrEqual(Double(peak), 1.8e9, "15.6: resident memory during generation")
    }

    // MARK: - C2-m05-adapters-05 / C1-s05-chat-08: cancellation during the prompt prefill

    /// Cancels in the middle of the prefill of a 3,500-token prompt and measures how long the
    /// runtime takes to report `.finished(.cancelled)` and to be idle again, for several prefill
    /// step sizes; also the cost in time to first token of a 512-token prompt for each.
    /// Specification 15.6: generation stops within one token, at most 150 ms.
    func test_C2_m05_adapters_05_prefillCancellationLatencyWithTheRealModel() async throws {
        let directory = try modelDirectory()

        struct Row {
            let step: Int?
            var load = ""
            var saturated = false
            var timeToFirstToken512 = 0.0
            var prefill3500 = 0.0
            var latencies: [Double] = []
            var idle: [Double] = []
            var generatedWhenCancelled: [Int] = []
        }
        var rows: [Row] = []

        for step in [nil, 256, 128, 64, 32] as [Int?] {
            var row = Row(step: step)
            row.load = ProcessMetrics.loadAverages()
            row.saturated = ProcessMetrics.isSaturated
            let model = MLXLanguageModel(asset: Self.asset, tuning: .init(prefillStepSize: step))
            try await model.load(from: directory)
            try await warmUp(model)

            row.timeToFirstToken512 = try await model.calibrate().timeToFirstToken

            let long = await ChatCalibration.request(for: model, promptTokens: 3_500, decodeTokens: 4)
            let started = clock.now
            var firstDelta: ContinuousClock.Instant?
            for try await event in model.generate(long) {
                if case .delta = event, firstDelta == nil { firstDelta = clock.now }
            }
            row.prefill3500 = seconds(try XCTUnwrap(firstDelta) - started)

            for _ in 0 ..< 3 {
                let localClock = clock
                let consumer = Task { () -> (finished: ContinuousClock.Instant?, generated: Int?) in
                    var finished: ContinuousClock.Instant?
                    var generated: Int?
                    for try await event in model.generate(long) {
                        switch event {
                        case .delta: break
                        case .usage(_, let count): generated = count
                        case .finished: finished = localClock.now
                        }
                    }
                    return (finished, generated)
                }
                // Well inside the prefill: a third of the way through it.
                try await Task.sleep(for: .seconds(row.prefill3500 / 3))
                let cancelledAt = clock.now
                model.cancelGenerations()
                let outcome = try await consumer.value
                _ = await model.isLoaded
                let idleAt = clock.now
                row.latencies.append(seconds(try XCTUnwrap(outcome.finished) - cancelledAt))
                row.idle.append(seconds(idleAt - cancelledAt))
                row.generatedWhenCancelled.append(try XCTUnwrap(outcome.generated))
            }
            await model.unload()
            rows.append(row)
        }

        print("Prefill cancellation (\(ProcessMetrics.loadAverages()) at the end):")
        print("  step | load at the row's start | TTFT 512 | prefill 3,500 | cancel -> .finished | cancel -> idle | tokens generated when cancelled")
        for row in rows {
            let step = row.step.map(String.init) ?? "nil (512)"
            print("  \(step) | \(row.load) | \(milliseconds(row.timeToFirstToken512)) | \(milliseconds(row.prefill3500)) | \(row.latencies.map(milliseconds)) | \(row.idle.map(milliseconds)) | \(row.generatedWhenCancelled)")
        }

        let defaults = try XCTUnwrap(rows.first { $0.step == MLXLanguageModel.Tuning.default.prefillStepSize })
        XCTAssertTrue(defaults.generatedWhenCancelled.allSatisfy { $0 == 0 }, "the cancellations must land inside the prefill")
        // The mechanism, whatever the load: the work after a cancellation is the chunk in flight,
        // so the latency cannot exceed what the prefill of that many tokens took in the same run
        // plus the time the prefill of one more chunk would take (scheduling and delivery).
        let chunk = Double(MLXLanguageModel.Tuning.defaultPrefillStepSize) * defaults.prefill3500 / 3_500
        XCTAssertLessThanOrEqual(try XCTUnwrap(defaults.latencies.max()), 2 * chunk, "more than one chunk was in flight at the cancellation")
        // The budget of 15.6, set for an otherwise idle device.
        let slowest = try XCTUnwrap(defaults.latencies.max())
        if defaults.saturated {
            throw XCTSkip("the machine was saturated (\(defaults.load)) while the default step was measured: \(milliseconds(slowest)) against the 150 ms budget is indicative only")
        }
        XCTAssertLessThanOrEqual(slowest, 0.150, "15.6: generation stops within 150 ms, also during the prefill")
    }

    // MARK: - C2-m05-adapters-04: the reference asset comes out of the package

    /// A host gets the reference `ModelAsset` from the package alone: every file with its SHA-256,
    /// the two the public metadata lacks included, validated against the public metadata.
    func test_C2_m05_adapters_04_theReferenceAssetIsBuiltByThePackageAlone() throws {
        let asset = try Qwen3Asset.asset()
        XCTAssertEqual(asset.id, "qwen3-1.7b-4bit")
        XCTAssertEqual(asset.revision, Qwen3Asset.revision)
        XCTAssertEqual(asset.files.map(\.name), ["config.json", "model.safetensors", "tokenizer.json", "tokenizer_config.json"])
        XCTAssertEqual(asset.totalBytes, 979_513_507)
        XCTAssertTrue(asset.files.allSatisfy { $0.sha256.count == 64 && $0.sha256.allSatisfy { $0.isHexDigit && !$0.isUppercase } })
        // The two values the pin script computed from the files at the pinned revision.
        XCTAssertEqual(asset.files.first { $0.name == "config.json" }?.sha256, "507a6701220524eb8b283425bf0856a9ae4f21f4052e563896ddd668994b1dc7")
        XCTAssertEqual(asset.files.first { $0.name == "tokenizer_config.json" }?.sha256, "253153d0738ceb4c668d2eff957714dd2bea0b56de772a9fdccd96cbf517e6a0")
        // The same asset the documented file path yields; the file and the constant are one text,
        // in the encoder's own format, so a regenerated file diffs cleanly.
        let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let shipped = packageRoot.appendingPathComponent("Scripts/qwen3-1.7b-4bit.manifest.json")
        XCTAssertEqual(try Qwen3Asset.asset(pinnedManifestAt: shipped), asset)
        XCTAssertEqual(try ModelAssetManifest(contentsOf: shipped), Qwen3Asset.pinnedManifest)
        XCTAssertEqual(String(decoding: try Qwen3Asset.pinnedManifest.jsonData(), as: UTF8.self), Qwen3Asset.pinnedManifestJSON)
        XCTAssertEqual(try String(contentsOf: shipped, encoding: .utf8), Qwen3Asset.pinnedManifestJSON + "\n")

        // The pinned manifest is the verified one plus the two SHA-256 values, nothing else.
        XCTAssertTrue(Qwen3Asset.pinnedManifest.isComplete)
        XCTAssertNoThrow(try Qwen3Asset.pinnedManifest.validate(against: Qwen3Asset.verifiedManifest))
        for (pinned, verified) in zip(Qwen3Asset.pinnedManifest.files, Qwen3Asset.verifiedManifest.files) {
            XCTAssertEqual(pinned.name, verified.name)
            XCTAssertEqual(pinned.byteCount, verified.byteCount)
            XCTAssertEqual(pinned.gitBlobSHA1, verified.gitBlobSHA1)
            if let sha256 = verified.sha256 {
                XCTAssertEqual(pinned.sha256, sha256)
            }
        }
    }

    // MARK: - C2-m05-adapters-08: a SHA-256 is tied to the pinned commit by the bytes, not by a copied blob id

    /// Public metadata knows only the Git blob ids of `config.json` and `tokenizer_config.json`. A
    /// manifest that copies those ids and invents the two SHA-256s claims a tie it does not have.
    func test_C2_m05_adapters_08_aSHA256ThatLiesNextToTheRightBlobIDIsRefused() {
        let lying = ModelAssetManifest(
            id: Qwen3Asset.id,
            repository: Qwen3Asset.repository,
            revision: Qwen3Asset.revision,
            files: Qwen3Asset.verifiedManifest.files.map { file in
                ModelAssetManifest.File(
                    name: file.name,
                    byteCount: file.byteCount,
                    sha256: file.sha256 ?? String(repeating: "f", count: 64),
                    gitBlobSHA1: file.gitBlobSHA1
                )
            }
        )
        XCTAssertThrowsError(try Qwen3Asset.asset(pinnedBy: lying), "an invented SHA-256 next to a copied blob id was accepted") { error in
            XCTAssertEqual(error as? ModelAssetManifest.ManifestError, .fileMismatch(file: "config.json", field: "sha256"))
        }
    }

    /// The tie itself: both digests come from one read of the bytes. `verify(contentsOf:)` sees a
    /// lie that `validate(against:)` cannot, when the reference knows only the blob id.
    func test_C2_m05_adapters_08_verifyingTheLocalFilesTiesTheChecksumsToTheBytes() throws {
        typealias File = ModelAssetManifest.File
        typealias ManifestError = ModelAssetManifest.ManifestError
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tie-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        try Data("hello\n".utf8).write(to: directory.appendingPathComponent("a.bin"))

        // `sha256("hello\n")` and `git hash-object` of the same bytes.
        let sha256 = "5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03"
        let blob = "ce013625030ba8dba906f756967f9e9ca394464a"
        func manifest(_ files: [File]) -> ModelAssetManifest {
            ModelAssetManifest(id: "x", repository: "org/x", revision: "v1.0", files: files)
        }
        func assertMismatch(_ file: File, field: String, line: UInt = #line) {
            XCTAssertThrowsError(try manifest([file]).verify(contentsOf: directory), "a manifest that lies about \(field) was accepted", line: line) { error in
                XCTAssertEqual(error as? ManifestError, .localFileMismatch(file: "a.bin", field: field), line: line)
            }
        }

        let digest = try ModelFileDigest(contentsOf: directory.appendingPathComponent("a.bin"))
        XCTAssertEqual(digest.byteCount, 6)
        XCTAssertEqual(digest.sha256, sha256)
        XCTAssertEqual(digest.gitBlobSHA1, blob)

        XCTAssertNoThrow(try manifest([File(name: "a.bin", byteCount: 6, sha256: sha256, gitBlobSHA1: blob)]).verify(contentsOf: directory))
        XCTAssertNoThrow(try manifest([File(name: "a.bin", byteCount: 6, gitBlobSHA1: blob)]).verify(contentsOf: directory))
        XCTAssertNoThrow(try manifest([File(name: "a.bin", byteCount: 6, sha256: sha256)]).verify(contentsOf: directory))

        let liesAboutSHA256 = File(name: "a.bin", byteCount: 6, sha256: String(repeating: "f", count: 64), gitBlobSHA1: blob)
        assertMismatch(liesAboutSHA256, field: "sha256")
        assertMismatch(File(name: "a.bin", byteCount: 6, sha256: sha256, gitBlobSHA1: String(repeating: "a", count: 40)), field: "gitBlobSHA1")
        assertMismatch(File(name: "a.bin", byteCount: 7, sha256: sha256, gitBlobSHA1: blob), field: "byteCount")
        XCTAssertThrowsError(try manifest([File(name: "b.bin", byteCount: 6, sha256: sha256)]).verify(contentsOf: directory)) { error in
            XCTAssertEqual(error as? ManifestError, .localFileMissing(file: "b.bin"))
        }

        // Without the bytes, a reference that knows only the blob id cannot see the lie: that is
        // the limit `validate(against:)` documents, and the reason `verify(contentsOf:)` exists.
        let reference = manifest([File(name: "a.bin", byteCount: 6, gitBlobSHA1: blob)])
        XCTAssertNoThrow(try manifest([liesAboutSHA256]).validate(against: reference))
    }

    /// With the model files present: the shipped manifest describes them, byte for byte.
    func test_C2_m05_adapters_08_thePinnedManifestDescribesTheLocalCopy() throws {
        let directory = try localCopy()
        XCTAssertNoThrow(try Qwen3Asset.pinnedManifest.verify(contentsOf: directory))
        for file in Qwen3Asset.pinnedManifest.files {
            let digest = try ModelFileDigest(contentsOf: directory.appendingPathComponent(file.name))
            XCTAssertEqual(digest.byteCount, file.byteCount, file.name)
            XCTAssertEqual(digest.sha256, file.sha256, file.name)
            if let blob = file.gitBlobSHA1 {
                XCTAssertEqual(digest.gitBlobSHA1, blob, file.name)
            }
        }
    }

    // MARK: - C2-m05-adapters-05: the scripted prefill loop

    /// The library's chunk loop, driven with the parameters the runtime hands it and a stand-in
    /// for the GPU that works synchronously (as the runtime's wait after each chunk makes the real
    /// one): a cancellation that arrives while a chunk runs stops the prefill at the end of that
    /// chunk, so the work after the cancellation is bounded by one chunk, 64 tokens by default
    /// against 500 with the model's own 512-token step.
    func test_C2_m05_adapters_05_scriptedPrefillStopsAtTheEndOfTheChunkInFlight() async throws {
        let defaults = MLXLanguageModel.prefillParameters(for: .default)
        XCTAssertEqual(defaults.stepSize, 64)
        XCTAssertNotNil(defaults.progress, "the runtime must wait for each chunk before the next is submitted")
        XCTAssertNil(MLXLanguageModel.prefillParameters(for: .init(prefillStepSize: nil)).stepSize)

        /// Runs `forEachChunk` over a 3,500-token prompt and cancels the task while chunk
        /// `cancelDuringChunk` (1-based) runs. Returns the chunks that ran and the error.
        func prefill(stepSize: Int?, cancelDuringChunk: Int) async -> (chunks: [Range<Int>], error: Error?) {
            // The runtime's wait is MLX work; the stand-in GPU is synchronous, so no wait is needed here.
            var parameters = MLXLanguageModel.prefillParameters(for: .init(prefillStepSize: stepSize))
            parameters.progress = nil
            return await Task.detached {
                var chunks: [Range<Int>] = []
                do {
                    _ = try parameters.forEachChunk(total: 3_500, reserving: 1) { range in
                        chunks.append(range)
                        if chunks.count == cancelDuringChunk {
                            withUnsafeCurrentTask { $0?.cancel() }
                        }
                    }
                    return (chunks, nil)
                } catch {
                    return (chunks, error)
                }
            }.value
        }

        let withDefaults = await prefill(stepSize: MLXLanguageModel.Tuning.default.prefillStepSize, cancelDuringChunk: 11)
        XCTAssertTrue(withDefaults.error is CancellationError, "\(String(describing: withDefaults.error))")
        XCTAssertEqual(withDefaults.chunks.count, 11, "no chunk may start after the cancellation")
        XCTAssertTrue(withDefaults.chunks.allSatisfy { $0.count <= 64 })
        XCTAssertEqual(withDefaults.chunks.last, 640 ..< 704)

        let withModelDefault = await prefill(stepSize: nil, cancelDuringChunk: 2)
        XCTAssertTrue(withModelDefault.error is CancellationError)
        XCTAssertEqual(withModelDefault.chunks.count, 2)
        XCTAssertEqual(withModelDefault.chunks.last?.count, 500, "the model's own step chunks 3,499 tokens into 7 pieces of 500")
        print("Prefill tokens that run after a cancellation: at most \(withDefaults.chunks.last?.count ?? 0) with the default tuning, \(withModelDefault.chunks.last?.count ?? 0) with the model's 512-token step")
    }

    // MARK: - C2-m05-adapters-11: a load under way

    private func modelWithFakeReader(_ reader: FakeModelReader) -> MLXLanguageModel {
        MLXLanguageModel(descriptor: MLXLanguageModel.descriptor(for: Self.asset), tuning: .default, loader: reader)
    }

    /// `unload()` while the weights are being read: the caller of `load` learns at once that the
    /// load was superseded, and the read is cancelled where the reader has a cancellation point.
    func test_C2_m05_adapters_11_unloadDuringALoadReleasesTheCallerAndCancelsTheRead() async throws {
        let reader = FakeModelReader(duration: .seconds(2), cancellable: true)
        let model = modelWithFakeReader(reader)
        let directory = try ModelDirectoryFixture.make(for: self)

        let loading = Task { try await model.load(from: directory) }
        try await reader.waitUntilReading()
        let unloadedAt = clock.now
        await model.unload()
        let result = await loading.result
        let waited = seconds(clock.now - unloadedAt)

        guard case .failure(let error) = result else {
            return XCTFail("the superseded load did not throw")
        }
        XCTAssertEqual(error as? MLXLanguageModelError, .loadSuperseded)
        XCTAssertLessThan(waited, 0.5, "the caller waited \(waited) s for a read that was unloaded")
        try await reader.waitUntilEnded()
        XCTAssertTrue(reader.sawCancellation, "the pending read was never cancelled")
        let isLoaded = await model.isLoaded
        XCTAssertFalse(isLoaded)
    }

    /// A caller whose task is cancelled stops waiting; the read goes on for anyone else waiting.
    func test_C2_m05_adapters_11_aCancelledCallerStopsWaitingWhileTheReadGoesOn() async throws {
        let reader = FakeModelReader(duration: .seconds(2), cancellable: false)
        let model = modelWithFakeReader(reader)
        let directory = try ModelDirectoryFixture.make(for: self)

        let loading = Task { try await model.load(from: directory) }
        try await reader.waitUntilReading()
        let cancelledAt = clock.now
        loading.cancel()
        let result = await loading.result
        let waited = seconds(clock.now - cancelledAt)

        guard case .failure(let error) = result else {
            return XCTFail("the cancelled caller did not throw")
        }
        XCTAssertTrue(error is CancellationError, "expected CancellationError, got \(error)")
        XCTAssertLessThan(waited, 0.5, "the cancelled caller waited \(waited) s for the read")
        XCTAssertEqual(reader.inFlight, 1, "the read must go on for the callers that still wait")
        try await reader.waitUntilEnded()
    }

    /// A load issued after `unload()` interrupted another waits for that read to end: one copy of
    /// the weights is in flight at a time.
    func test_C2_m05_adapters_11_aLoadAfterAnUnloadWaitsForTheSupersededRead() async throws {
        let reader = FakeModelReader(duration: .seconds(1), cancellable: false)
        let model = modelWithFakeReader(reader)
        let first = try ModelDirectoryFixture.make(for: self)
        let second = try ModelDirectoryFixture.make(for: self)

        let firstLoad = Task { try await model.load(from: first) }
        try await reader.waitUntilReading()
        await model.unload()
        let secondLoad = Task { try await model.load(from: second) }
        _ = await secondLoad.result
        _ = await firstLoad.result

        XCTAssertEqual(reader.starts, 2)
        XCTAssertEqual(reader.maxInFlight, 1, "two copies of the weights were being read at once")
    }

    // MARK: - C2-m05-adapters-14: calibration counts tokens, not visible text

    private func stream(_ events: [GenerationEvent]) -> AsyncThrowingStream<GenerationEvent, Error> {
        let (stream, continuation) = AsyncThrowingStream<GenerationEvent, Error>.makeStream()
        for event in events {
            continuation.yield(event)
        }
        continuation.finish()
        return stream
    }

    /// A device that produces its first token 2.0 s after the request and then decodes at
    /// 7.5 tokens/s: 64 tokens, the first three a think block the model opens anyway, token k
    /// produced at 2.0 + (k − 1) / 7.5 s. Such a device fails the gate's 8 tokens/s; the runtime's
    /// measurement must say 2.0 s and 7.5 tokens/s whatever the first tokens decode to.
    func test_C2_m05_adapters_14_hiddenLeadingTokensDoNotSkewTheCalibration() async throws {
        let timeOfToken: (Int) -> TimeInterval = { 2.0 + Double($0 - 1) / 7.5 }
        let vocabulary: [Int: String] = [1: " word", 3: "<think>", 4: "plan", 5: "</think>"]
        let script = [3, 4, 5] + Array(repeating: 1, count: 61)

        // The runtime's loop over scripted tokens: the timing records each token as the loop
        // pulls it, the think filter hides the first three, the first visible text is token 4.
        let base = ContinuousClock.now
        let timing = GenerationTiming()
        var produced = 0
        var firstVisibleToken: Int?
        let outcome = GenerationLoop.run(
            tokenBudget: 64,
            nextToken: {
                guard produced < script.count else { return nil }
                produced += 1
                timing.recordToken(at: base + .seconds(timeOfToken(produced)))
                return script[produced - 1]
            },
            isStopToken: { $0 == 0 },
            detokenize: { vocabulary[$0] },
            isCancelled: { false },
            emit: { _ in
                if firstVisibleToken == nil { firstVisibleToken = produced }
                return true
            }
        )
        XCTAssertEqual(outcome, .init(generatedTokens: 64, stopReason: .maxTokens))
        XCTAssertEqual(firstVisibleToken, 4, "the first delta comes with the fourth token")
        XCTAssertEqual(timing.tokens, 64)

        func seconds(_ instant: ContinuousClock.Instant?) -> TimeInterval? {
            instant.map { Double(($0 - base).components.seconds) + Double(($0 - base).components.attoseconds) * 1e-18 }
        }
        let calibration = ChatCalibration(
            promptTokens: 524,
            generatedTokens: 64,
            start: 0,
            firstToken: seconds(timing.firstToken),
            lastToken: seconds(timing.lastToken),
            end: timeOfToken(64) + 0.05,
            stopReason: .maxTokens
        )
        XCTAssertEqual(calibration.timeToFirstToken, 2.0, accuracy: 1e-6)
        XCTAssertEqual(calibration.tokensPerSecond, 7.5, accuracy: 1e-6)
        XCTAssertFalse(calibration.passes(), "a 7.5 tokens/s device passed the gate")

        // For the record: the same device measured through the boundary alone, where the first
        // delta stands for the first token, reads later and faster, and passes the gate.
        var readings = [0, timeOfToken(4), timeOfToken(64) + 0.05]
        let throughTheBoundary = try await ChatCalibration.measure(
            events: stream(Array(repeating: .delta("x"), count: 61) + [.usage(prompt: 524, generated: 64), .finished(.maxTokens)]),
            now: { readings.isEmpty ? .nan : readings.removeFirst() }
        )
        print("Calibration of a 2.0 s / 7.5 tokens/s device with three hidden leading tokens: runtime \(calibration.timeToFirstToken) s, \(calibration.tokensPerSecond) tokens/s; through the boundary \(throughTheBoundary.timeToFirstToken) s, \(throughTheBoundary.tokensPerSecond) tokens/s, passes \(throughTheBoundary.passes())")
        XCTAssertGreaterThan(throughTheBoundary.timeToFirstToken, calibration.timeToFirstToken)
    }

    // MARK: - Second verification (TWO_LENS_VERIFICATION_2026-11-20): D43

    /// The gate compares `descriptor.minimumPhysicalMemory` with `ProcessInfo.physicalMemory`,
    /// and iOS reports less than the marketed size: the repository's fixture for a device sold
    /// as 4 GB is 3,952,000,000 bytes (RerankCalibrationGateTests), which the verification scaled
    /// by 1.5 for a device sold as 6 GB. The specification's "6 GB" names the marketed size, so
    /// such a device must clear the floor and a 4 GB one must not.
    func test_D43_aDeviceSoldAs6GBClearsTheMemoryFloorAndA4GBDeviceDoesNot() {
        let fourGigabyteDevice: Int64 = 3_952_000_000
        let sixGigabyteDevice: Int64 = 3_952_000_000 / 2 * 3
        let floor = MLXLanguageModel.descriptor(for: Self.asset).minimumPhysicalMemory
        XCTAssertEqual(floor, MLXLanguageModel.minimumPhysicalMemory)
        XCTAssertLessThanOrEqual(floor, sixGigabyteDevice, "a device sold as 6 GB (reporting \(sixGigabyteDevice) bytes) is refused by a floor of \(floor)")
        XCTAssertLessThanOrEqual(floor, 5_500_000_000, "margin for 6 GB models that report less than the scaled fixture")
        XCTAssertGreaterThan(floor, fourGigabyteDevice, "a device sold as 4 GB must stay below the floor")
        XCTAssertGreaterThan(floor, 4 * 1024 * 1024 * 1024, "even a 4 GB device that reported every byte must stay below the floor")
        XCTAssertLessThan(ChatDeviceProfile.iPhone6s.physicalMemory, floor)
    }

    // MARK: - D166 (covered by C2-m05-adapters-11)

    /// The verification's scenario: `unload()` while the weights are being read, then a reload of
    /// the same directory. The reload must not read a second copy while the abandoned read runs.
    func test_D166_aReloadOfTheSameDirectoryAfterAnUnloadDuringTheLoadWaitsForTheAbandonedRead() async throws {
        // Like the library: no cancellation point in the read.
        let reader = FakeModelReader(duration: .seconds(1), cancellable: false)
        let model = modelWithFakeReader(reader)
        let directory = try ModelDirectoryFixture.make(for: self)

        let first = Task { try await model.load(from: directory) }
        try await reader.waitUntilReading()
        await model.unload()
        XCTAssertEqual(reader.inFlight, 1, "the abandoned read goes on: the library offers no cancellation point")
        guard case .failure(let error) = await first.result else {
            return XCTFail("the abandoned load did not throw")
        }
        XCTAssertEqual(error as? MLXLanguageModelError, .loadSuperseded)

        let second = Task { try await model.load(from: directory) }
        _ = await second.result
        XCTAssertEqual(reader.starts, 2, "the reload reads the weights again")
        XCTAssertEqual(reader.maxInFlight, 1, "the reload read a second copy of the weights while the abandoned read ran")
        XCTAssertEqual(reader.ends, 2)
    }

    // MARK: - D167: symbolic links

    /// A Hugging Face cache snapshot and the directory the asset provider produces hold one
    /// symbolic link per file. The size a digest records must be the target's, not the link's.
    func test_D167_digestsAndVerificationFollowSymbolicLinks() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("links-\(UUID().uuidString)", isDirectory: true)
        let blobs = root.appendingPathComponent("blobs", isDirectory: true)
        let snapshot = root.appendingPathComponent("snapshot", isDirectory: true)
        try FileManager.default.createDirectory(at: blobs, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: snapshot, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }

        let content = Data(repeating: 0x41, count: 937)
        let blob = blobs.appendingPathComponent("0a78ffc3980b062021a450199988d0ed8537239d")
        try content.write(to: blob)
        let link = snapshot.appendingPathComponent("config.json")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "../blobs/0a78ffc3980b062021a450199988d0ed8537239d")

        // The trap the verification found: the link's own size is the length of its target path.
        let linkSize = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: link.path)[.size] as? Int)
        XCTAssertNotEqual(linkSize, content.count)

        let viaLink = try ModelFileDigest(contentsOf: link)
        XCTAssertEqual(viaLink, try ModelFileDigest(contentsOf: blob))
        XCTAssertEqual(viaLink.byteCount, 937)

        let manifest = ModelAssetManifest(
            id: "x",
            repository: "org/x",
            revision: "v1.0",
            files: [ModelAssetManifest.File(name: "config.json", byteCount: 937, sha256: viaLink.sha256, gitBlobSHA1: viaLink.gitBlobSHA1)]
        )
        XCTAssertNoThrow(try manifest.verify(contentsOf: snapshot))
    }

    /// A snapshot of symbolic links to the model files: the pinning script and the package's
    /// verification both accept it, byte for byte.
    private func symbolicLinkSnapshot(of directory: URL) throws -> URL {
        let snapshot = FileManager.default.temporaryDirectory.appendingPathComponent("snapshot-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: snapshot, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: snapshot) }
        for file in Qwen3Asset.pinnedManifest.files {
            try FileManager.default.createSymbolicLink(
                atPath: snapshot.appendingPathComponent(file.name).path,
                withDestinationPath: directory.appendingPathComponent(file.name).path
            )
        }
        return snapshot
    }

    func test_D167_thePinnedManifestVerifiesASnapshotOfSymbolicLinksToTheModelFiles() throws {
        let snapshot = try symbolicLinkSnapshot(of: localCopy())
        XCTAssertNoThrow(try Qwen3Asset.pinnedManifest.verify(contentsOf: snapshot))
        XCTAssertEqual(try ModelFileDigest(contentsOf: snapshot.appendingPathComponent("config.json")).byteCount, 937)
    }

    #if os(macOS)
    /// Runs `Scripts/pin-qwen3-asset.swift` on the snapshot: it must write the pinned manifest.
    /// macOS only: the script runs as a child process, and iOS has no `Process`.
    func test_D167_thePinScriptAcceptsASnapshotOfSymbolicLinks() throws {
        let snapshot = try symbolicLinkSnapshot(of: localCopy())
        let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let script = packageRoot.appendingPathComponent("Scripts/pin-qwen3-asset.swift")
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("pinned-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: output) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["swift", script.path, snapshot.path, "--output", output.path]
        let standardError = Pipe()
        process.standardError = standardError
        process.standardOutput = Pipe()
        try process.run()
        process.waitUntilExit()
        let messages = String(decoding: standardError.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        print("pin-qwen3-asset.swift on a snapshot of symbolic links (\(ProcessMetrics.loadAverages())): exit \(process.terminationStatus)\n\(messages)")

        XCTAssertEqual(process.terminationStatus, 0, messages)
        XCTAssertEqual(try ModelAssetManifest(contentsOf: output), Qwen3Asset.pinnedManifest)
    }
    #endif

    // MARK: - D245: byte counts whose sum does not fit

    func test_D245_byteCountsThatOverflowTheTotalAreRefusedAndTheTotalNeverTraps() throws {
        typealias File = ModelAssetManifest.File
        typealias ManifestError = ModelAssetManifest.ManifestError
        let huge = try ModelAssetManifest(json: Data("""
            {
              "id": "x", "repository": "org/x", "revision": "v1.0",
              "files": [
                {"name": "a.bin", "byteCount": 5000000000000000000, "sha256": "\(String(repeating: "a", count: 64))"},
                {"name": "b.bin", "byteCount": 5000000000000000000, "sha256": "\(String(repeating: "b", count: 64))"}
              ]
            }
            """.utf8))
        XCTAssertThrowsError(try huge.validate(), "two sizes whose sum overflows Int64 passed validation") { error in
            XCTAssertEqual(error as? ManifestError, .invalidByteTotal)
        }
        XCTAssertThrowsError(try huge.asset())
        // Reading the total of an unvalidated manifest saturates instead of trapping.
        XCTAssertEqual(huge.totalBytes, Int64.max)

        // The free-disk rule doubles the total (specification section 14.4), so a total above
        // half of Int64.max is refused as well, for a single file too.
        let half = ModelAssetManifest(
            id: "x", repository: "org/x", revision: "v1.0",
            files: [File(name: "a.bin", byteCount: Int64.max / 2 + 1, sha256: String(repeating: "a", count: 64))]
        )
        XCTAssertThrowsError(try half.validate(), "a total the free-disk rule cannot double passed validation") { error in
            XCTAssertEqual(error as? ManifestError, .invalidByteTotal)
        }
        let largest = ModelAssetManifest(
            id: "x", repository: "org/x", revision: "v1.0",
            files: [File(name: "a.bin", byteCount: Int64.max / 2, sha256: String(repeating: "a", count: 64))]
        )
        XCTAssertNoThrow(try largest.validate())
        XCTAssertEqual(largest.totalBytes, Int64.max / 2)
        XCTAssertNoThrow(try Qwen3Asset.pinnedManifest.validate())
    }

    // MARK: - D246: unusable chat templates

    /// One rule for every source of a template: a blank string is no template, and a list of
    /// named templates needs a `default` entry with a non-blank string, which is the one
    /// swift-transformers renders when no tools are passed.
    func test_D246_blankOrUnusableChatTemplatesAreRefusedBeforeTheWeightsLoad() throws {
        func directory(tokenizerConfig: [String: Any], files: [String: Data] = [:]) throws -> URL {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("template-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
            try Data(#"{"model_type":"qwen3"}"#.utf8).write(to: directory.appendingPathComponent("config.json"))
            try Data(#"{"version":"1.0"}"#.utf8).write(to: directory.appendingPathComponent("tokenizer.json"))
            try JSONSerialization.data(withJSONObject: tokenizerConfig).write(to: directory.appendingPathComponent("tokenizer_config.json"))
            try Data("x".utf8).write(to: directory.appendingPathComponent("model.safetensors"))
            for (name, data) in files {
                try data.write(to: directory.appendingPathComponent(name))
            }
            return directory
        }
        func assertRefused(_ directory: URL, _ what: String, line: UInt = #line) {
            XCTAssertThrowsError(try ModelDirectory(validating: directory), "\(what) was accepted", line: line) { error in
                XCTAssertEqual(error as? MLXLanguageModelError, .missingChatTemplate, what, line: line)
            }
        }

        assertRefused(try directory(tokenizerConfig: ["chat_template": ""]), "an empty inline template")
        assertRefused(try directory(tokenizerConfig: ["chat_template": " \n\t"]), "a blank inline template")
        assertRefused(try directory(tokenizerConfig: [:], files: ["chat_template.jinja": Data()]), "an empty chat_template.jinja")
        assertRefused(try directory(tokenizerConfig: [:], files: ["chat_template.jinja": Data("\n\n".utf8)]), "a blank chat_template.jinja")
        assertRefused(
            try directory(tokenizerConfig: [:], files: ["chat_template.json": try JSONSerialization.data(withJSONObject: ["chat_template": ""])]),
            "a chat_template.json whose template is empty"
        )
        assertRefused(
            try directory(tokenizerConfig: ["chat_template": [["name": "tool_use", "template": "{{ 'tools' }}"]]]),
            "a list of named templates without a default"
        )
        assertRefused(try directory(tokenizerConfig: ["chat_template": [42, "x"]]), "a list of junk")
        assertRefused(
            try directory(tokenizerConfig: ["chat_template": [["name": "default", "template": "  "]]]),
            "a list whose default template is blank"
        )
        // The usable shapes still pass.
        XCTAssertNoThrow(try ModelDirectory(validating: try directory(tokenizerConfig: ["chat_template": "{{ messages }}"])))
        XCTAssertNoThrow(try ModelDirectory(validating: try directory(
            tokenizerConfig: ["chat_template": [["name": "tool_use", "template": "{{ 'tools' }}"], ["name": "default", "template": "{{ messages }}"]]]
        )))
        XCTAssertNoThrow(try ModelDirectory(validating: try directory(tokenizerConfig: [:], files: ["chat_template.jinja": Data("{{ messages }}".utf8)])))
    }

    // MARK: - D247: the token count before the first load

    /// Qwen3's tokenizer normalizes to NFC before its byte-level BPE, and NFC can expand a code
    /// point, so the UTF-8 byte count of the text is not a bound; the byte count of its NFC
    /// form is. U+0F73 (3 bytes) becomes U+0F71 U+0F72 (6 bytes); U+0344 (2 bytes) becomes
    /// U+0308 U+0301 (4 bytes).
    func test_D247_theTokenCountBeforeTheFirstLoadBoundsATokenizerThatNormalizesFirst() async throws {
        let model = MLXLanguageModel(asset: Self.asset)
        let tibetanVowelII = "\u{0F73}"
        let dialytikaTonos = "\u{0344}"
        let tibetanCount = await model.countTokens(tibetanVowelII)
        let tonosCount = await model.countTokens(dialytikaTonos)
        XCTAssertEqual(tibetanCount, 6, "U+0F73 is 3 UTF-8 bytes but 6 after NFC")
        XCTAssertEqual(tonosCount, 4, "U+0344 is 2 UTF-8 bytes but 4 after NFC")
        let ascii = await model.countTokens("hello")
        XCTAssertEqual(ascii, 5)
        let composed = await model.countTokens("città")
        XCTAssertEqual(composed, 6, "a composed character stays composed under NFC")
        let empty = await model.countTokens("")
        XCTAssertEqual(empty, 0)

        // With the real tokenizer (tokenizer only, no MLX): its counts exceed the UTF-8 byte
        // count the old fallback returned and stay within the bound.
        guard let path = ProcessInfo.processInfo.environment[Self.directoryVariable], !path.isEmpty else { return }
        let tokenizer = try LocalTokenizerLoader.loadSynchronously(from: URL(fileURLWithPath: path, isDirectory: true))
        for text in [tibetanVowelII, dialytikaTonos, tibetanVowelII + tibetanVowelII + dialytikaTonos] {
            let real = tokenizer.encode(text: text, addSpecialTokens: false).count
            let bound = await model.countTokens(text)
            print("D247: \(text.unicodeScalars.map { String(format: "U+%04X", $0.value) }.joined(separator: " ")): utf8 \(text.utf8.count), real tokens \(real), bound \(bound)")
            XCTAssertGreaterThan(real, text.utf8.count, "the UTF-8 byte count is exceeded by the real tokenizer")
            XCTAssertLessThanOrEqual(real, bound, "the NFC byte count bounds the real tokenizer")
        }
    }

    // MARK: - D248: narrowing to Float

    /// The verification's values: finite as `Double`, meaningless once narrowed to `Float`. The
    /// values MLX receives are sanitized after narrowing.
    func test_D248_extremeSamplingValuesAreSanitizedAfterNarrowingToFloat() {
        let tiny = SamplingPlan(options: GenerationOptions(temperature: 1e-40), generationConfig: nil)
        XCTAssertGreaterThan(Float(tiny.temperature), 0, "narrowed, 1e-40 is a subnormal Float: not greedy for the sampler")
        XCTAssertFalse((1 / Float(tiny.temperature)).isFinite, "and its reciprocal overflows, which turns the logits into infinities")
        XCTAssertEqual(tiny.mlxTemperature, 0, "a temperature Float cannot invert means greedy decoding")

        let huge = SamplingPlan(options: GenerationOptions(temperature: 1e39), generationConfig: nil)
        XCTAssertFalse(Float(huge.temperature).isFinite)
        XCTAssertEqual(huge.mlxTemperature, .greatestFiniteMagnitude)
        XCTAssertTrue((1 / huge.mlxTemperature).isFinite)

        let tinyTopP = SamplingPlan(options: GenerationOptions(topP: 1e-50), generationConfig: nil)
        XCTAssertEqual(Float(tinyTopP.topP), 0, "narrowed, the nucleus is gone")
        XCTAssertEqual(tinyTopP.mlxTopP, .ulpOfOne)
        XCTAssertLessThan(1 - tinyTopP.mlxTopP, 1, "the complement the sampler computes is representable")

        // Ordinary and edge values pass through.
        let ordinary = SamplingPlan(options: .default, generationConfig: nil)
        XCTAssertEqual(ordinary.mlxTemperature, 0.7)
        XCTAssertEqual(ordinary.mlxTopP, 0.8)
        let greedy = SamplingPlan(options: ChatCalibration.options(), generationConfig: nil)
        XCTAssertEqual(greedy.mlxTemperature, 0)
        XCTAssertEqual(greedy.mlxTopP, 1)
        let smallestNormal = SamplingPlan(options: GenerationOptions(temperature: Double(Float.leastNormalMagnitude)), generationConfig: nil)
        XCTAssertEqual(smallestNormal.mlxTemperature, .leastNormalMagnitude)
        let almostOne = SamplingPlan(options: GenerationOptions(topP: 0.999_999_999_999), generationConfig: nil)
        XCTAssertEqual(almostOne.mlxTopP, 1, "a nucleus Float cannot tell from 1 is off")
    }

    // MARK: - D249 (covered by C2-m05-adapters-08)

    /// The verification's exact probe: 64 `d` characters as the SHA-256 of both small files, next
    /// to the public blob ids. `Qwen3Asset.asset(pinnedBy:)` must refuse it.
    func test_D249_anArbitrarySHA256NextToTheCopiedBlobIDIsRefused() {
        let bogus = String(repeating: "d", count: 64)
        let files = Qwen3Asset.verifiedManifest.files.map { file in
            ModelAssetManifest.File(name: file.name, byteCount: file.byteCount, sha256: file.sha256 ?? bogus, gitBlobSHA1: file.gitBlobSHA1)
        }
        let manifest = ModelAssetManifest(id: Qwen3Asset.id, repository: Qwen3Asset.repository, revision: Qwen3Asset.revision, files: files)
        XCTAssertThrowsError(try Qwen3Asset.asset(pinnedBy: manifest), "an arbitrary SHA-256 was accepted for config.json and tokenizer_config.json") { error in
            XCTAssertEqual(error as? ModelAssetManifest.ManifestError, .fileMismatch(file: "config.json", field: "sha256"))
        }
    }

    // MARK: - D76 (covered by C2-m05-adapters-05)

    /// The verification's scenario: a prompt of about 3,000 tokens. With the default tuning the
    /// work after a cancellation is one chunk of at most 64 tokens, not up to 512.
    func test_D76_aCancellationDuringA3000TokenPrefillStopsWithinOne64TokenChunk() async {
        XCTAssertEqual(MLXLanguageModel.Tuning.default.prefillStepSize, 64)
        var parameters = MLXLanguageModel.prefillParameters(for: .default)
        XCTAssertNotNil(parameters.progress, "the runtime waits for each chunk before submitting the next")
        parameters.progress = nil
        let chunks = await Task.detached { () -> [Range<Int>] in
            var chunks: [Range<Int>] = []
            _ = try? parameters.forEachChunk(total: 3_000, reserving: 1) { range in
                chunks.append(range)
                if chunks.count == 5 {
                    withUnsafeCurrentTask { $0?.cancel() }
                }
            }
            return chunks
        }.value
        XCTAssertEqual(chunks.count, 5, "no chunk starts after the cancellation")
        XCTAssertLessThanOrEqual(chunks.last?.count ?? .max, 64)
        XCTAssertLessThan(chunks.reduce(0) { $0 + $1.count }, 3_000)
    }

    // MARK: - D47 / C1-s06-quality-03: grounded answers against the real model

    /// Specification 15.6, "Grounded answers, 100-question golden set over the corpus": at least
    /// 90% of the covered questions cite a correct source, 100% of unknown citations are dropped,
    /// at least 80% of the uncovered questions are declined. Core measures the pipeline with its
    /// scripted oracle (`Findings_ChatTests.test_C1_s06_quality_03_…`); this runs the same set,
    /// harness and corpus through the real runtime, greedily and seeded so a run is reproducible.
    /// Opt in with `ZTRON_RUN_GOLDEN_SET=1` next to `ZTRON_QWEN3_DIR`: a hundred turns of the
    /// model are 20-40 minutes on a loaded M3, so the ordinary model run stays short.
    func test_D47_groundedAnswersGoldenSetAgainstTheRealModel() async throws {
        let directory = try modelDirectory()
        guard ProcessInfo.processInfo.environment["ZTRON_RUN_GOLDEN_SET"] == "1" else {
            throw XCTSkip("set ZTRON_RUN_GOLDEN_SET=1 (with \(Self.directoryVariable)) to run the 100-question golden set against the model: 20-40 minutes")
        }
        print("Golden set against the model: start (\(ProcessMetrics.loadAverages()))")
        let started = clock.now

        // 1. The corpus the questions are about, in English.
        let search = SearchService<CatalogSchema>(
            index: LexicalIndex(),
            configuration: SearchEngineConfiguration(
                locale: Locale(identifier: "en"),
                followsSystemLocale: false,
                secondaryLanguages: .none,
                preferredLanguages: { [] }
            )
        )
        await search.index(GoldenCorpus.items)

        // 2. The runtime over the local files. Any `ModelAssetProviding` works: the fake answers
        //    `.available(directory)` for the directory that holds the verified files.
        let runtime = MLXLanguageModel(asset: try Qwen3Asset.asset())
        addTeardownBlock { await runtime.unload() }
        let log = ChatDiagnosticsLog()
        let facade = ZTronSearch(
            search: search,
            assets: FakeModelAssetProvider(available: true, directory: directory),
            languageModel: runtime,
            chat: ChatConfiguration(
                availability: .on,
                options: GenerationOptions(temperature: 0, topP: 1, seed: 0),
                diagnostics: log.sink
            )
        )
        let chat = try XCTUnwrap(facade.chat)
        var readiness: [ChatReadiness] = []
        for await state in await chat.prepare(policy: .never) {
            readiness.append(state)
        }
        print("prepare: \(readiness)")
        XCTAssertEqual(readiness.last, .ready)

        // 3. The hundred questions, then the score.
        let transcripts = await ChatGoldenHarness.run(through: chat)
        let diagnostics = await log.finish()
        let report = ChatGoldenHarness.score(transcripts, unknownCitations: ChatDiagnosticsLog.unknownCitations(in: diagnostics))
        let elapsed = seconds(clock.now - started)
        print("CHAT GOLDEN SET against Qwen3-1.7B-4bit (\(ProcessMetrics.loadAverages()), \(Int(elapsed)) s): \(report.summary)")
        for failure in report.failures {
            print("  - \(failure)")
        }
        // The answers to the uncovered questions, so a decline the harness does not recognise is visible.
        for transcript in transcripts where !transcript.question.isCovered {
            print("  uncovered \(transcript.question.id): citations \(transcript.citations.map(\.rawValue)) text '\(transcript.text.prefix(200))'")
        }
        let tokens = transcripts.compactMap(\.usage).map(\.generatedTokens)
        print("  generated tokens: total \(tokens.reduce(0, +)), max \(tokens.max() ?? 0), turns with usage \(tokens.count), errors \(transcripts.filter { $0.error != nil }.count)")

        XCTAssertEqual(transcripts.count, 100)
        XCTAssertEqual(report.unknownCitationsLeaked, 0, "no marker reaches the text")
        XCTAssertTrue(report.meets(.specification), report.summary + "\n" + report.failures.joined(separator: "\n"))
    }

    // MARK: - D15 (adapter side)

    /// The adapter's calibration request is fixed: it takes no host options, decodes greedily
    /// with thinking off and asks for a long answer, so a host that enables thinking for chat
    /// cannot make the measurement spend its 64 tokens inside a think block.
    func test_D15_theCalibrationRequestIsFixedAndIgnoresHostOptions() async {
        let options = ChatCalibration.options()
        XCTAssertEqual(options, GenerationOptions(temperature: 0, topP: 1, maxNewTokens: 64, seed: 0, thinking: false))
        XCTAssertFalse(options.thinking)
        let request = await ChatCalibration.request(for: MLXLanguageModel(asset: Self.asset))
        XCTAssertEqual(request.options, options)
        XCTAssertEqual(request.messages.map(\.role), [.user])
        XCTAssertTrue(request.messages[0].content.hasSuffix("at least two hundred words."), "the instruction asks for a long answer so the turn does not end early")
    }
}
