import MLX
import MLXLMCommon
import os
import XCTest
import ZTronSearchEngine
@testable import ZTronSearchEngineMLX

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
}
