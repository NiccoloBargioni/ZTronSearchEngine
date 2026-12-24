import UIKit
import ZTronSearchEngineUI

/// The app side of the channel: executes the commands of a driver on the stage, keeps what a
/// script captured, and compares it when the driver says the cell is finished.
@MainActor
public final class ParitySession {
    public let stage: ParityStageController
    public let channel: ParityChannel
    private var nextRequest = 1
    private var timer: Timer?
    private var isBusy = false

    private var captures: [FieldSide: [CapturedField]] = [:]
    private var logs: [FieldSide: [ParityEvent]] = [:]
    private var keyPresses: [FieldSide: Int] = [:]
    private var recordings: [FieldSide: AnimationRecording] = [:]
    private var recorder: (side: FieldSide, recorder: AnimationRecorder)?
    private var cellStart = Date()

    public init(stage: ParityStageController, channel: ParityChannel) {
        self.stage = stage
        self.channel = channel
    }

    /// Starts answering requests. They are numbered from 1 and answered in order.
    public func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    private func poll() {
        guard !isBusy, let request = channel.read(ParityRequest.self, from: channel.requestURL(nextRequest)) else { return }
        isBusy = true
        Task { @MainActor in
            var response = ParityResponse(id: request.id)
            do {
                try await self.execute(request.command, into: &response)
            } catch {
                response.error = String(describing: error)
            }
            try? self.channel.write(response, to: self.channel.responseURL(request.id))
            self.nextRequest = request.id + 1
            self.isBusy = false
        }
    }

    static func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private func execute(_ command: ParityCommand, into response: inout ParityResponse) async throws {
        switch command {
        case .environment:
            response.environment = stage.hostEnvironment
        case .begin(let setup):
            captures = [:]
            logs = [:]
            keyPresses = [:]
            recordings = [:]
            recorder = nil
            cellStart = Date()
            try await rebuild(setup)
        case .rebuild(let setup):
            finishRecording()
            try await rebuild(setup)
        case .geometry(let side):
            var geometry = stage.geometry(side)
            geometry.inputTrace = ParityWindow.inputTrace()
            geometry.keyPresses = ParityWindow.keyPressCount
            response.geometry = geometry
        case .perform(let side, let step):
            try await perform(step, on: side)
        case .capture(let side, let checkpoint, let nodes):
            await Self.pause(0.05)
            if let recorder, !recorder.recorder.isRecording { finishRecording() }
            captures[side, default: []].append(try stage.capture(side, checkpoint: checkpoint, nodes: nodes))
            logs[side] = side == .reference ? stage.reference.events : stage.clone.events
            keyPresses[side] = ParityWindow.keyPressCount
        case .finish(let cell, let options):
            finishRecording()
            let result = try compare(cell, options: options)
            try result.write(under: URL(fileURLWithPath: options.resultsDirectory))
            response.summary = CellSummary(status: result.status, failures: result.failures, path: cell.relativePath + ".json")
        case .sample:
            response.sample = try await ReferenceSampler(stage: stage).sample()
        case .dump(let name):
            if name.hasPrefix("symbol-lab-") {
                let lines = await SymbolLab(stage: stage).run(symbol: String(name.dropFirst("symbol-lab-".count)))
                try lines.joined(separator: "\n").write(to: channel.directory.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
            } else {
                try dump(named: name)
            }
        }
    }

    private func rebuild(_ setup: FieldSetup) async throws {
        stage.rebuild(setup)
        ParityWindow.resetKeyPressCount()
        await Self.pause(0.25)
        guard stage.reference.isObserving else {
            throw ParityError("the search bar took its text field's delegate back: the reference's log would be empty")
        }
    }

    // MARK: In-process steps

    private func perform(_ step: ScriptStep, on side: FieldSide) async throws {
        switch step {
        case .setFocus(let focused):
            switch side {
            case .reference:
                let field = stage.reference.textField
                _ = focused ? field.becomeFirstResponder() : field.resignFirstResponder()
            case .clone:
                stage.clone.setFocus(focused)
            }
            await Self.pause(0.35)
        case .settle(let seconds):
            await Self.pause(seconds)
        case .watchAnimation(let seconds):
            finishRecording()
            let recorder = AnimationRecorder(view: side == .reference ? stage.reference.searchBar : stage.clone.view)
            recorder.start(seconds: seconds)
            self.recorder = (side, recorder)
        case .insertToken(let spec, let index):
            switch side {
            case .reference: stage.reference.insertToken(spec, at: index)
            case .clone: stage.clone.insertToken(spec, at: index)
            }
            await Self.pause(0.1)
        case .removeToken(let index):
            switch side {
            case .reference: stage.reference.removeToken(at: index)
            case .clone: stage.clone.removeToken(at: index)
            }
            await Self.pause(0.1)
        case .convertText:
            switch side {
            case .reference: stage.reference.convertText()
            case .clone: stage.clone.convertText()
            }
            await Self.pause(0.1)
        case .tapField, .tapText, .type, .backspace, .submit, .tapToken, .tapTokenTrailingHalf, .tapClear, .tapCancel:
            throw ParityError("\(step) is an input event: the UI test delivers it, the app does not fake it")
        }
    }

    private func finishRecording() {
        guard let recorder else { return }
        recorder.recorder.stop()
        recordings[recorder.side] = recorder.recorder.recording
        self.recorder = nil
    }

    // MARK: Comparison

    private func compare(_ cell: ParityCell, options: FinishOptions) throws -> CellResult {
        let environment = stage.hostEnvironment
        let mismatches = environment.mismatches(with: cell)
        guard mismatches.isEmpty else {
            return CellResult(
                cell: cell, status: .notRunnable,
                reason: "the simulator is not in the cell's configuration: " + mismatches.joined(separator: "; "),
                environment: environment, driver: options.driver
            )
        }
        var result = CellResult(cell: cell, status: .pass, reason: nil, environment: environment, driver: options.driver)
        result.referenceKeyPresses = keyPresses[.reference] ?? 0
        result.cloneKeyPresses = keyPresses[.clone] ?? 0
        result.failures += options.driverProblems.map { Self.driverFailurePrefix + $0 }

        let reference = captures[.reference] ?? []
        let clone = captures[.clone] ?? []
        if reference.count != clone.count {
            result.failures.append("checkpoints: the reference reached \(reference.map(\.capture.checkpoint)), the clone \(clone.map(\.capture.checkpoint))")
        }
        let artifacts = URL(fileURLWithPath: options.resultsDirectory).appendingPathComponent(cell.relativePath)
        try? FileManager.default.removeItem(at: artifacts)
        for (first, second) in zip(reference, clone) {
            let name = first.capture.checkpoint
            guard name == second.capture.checkpoint else {
                result.failures.append("checkpoints: the reference is at \(name), the clone at \(second.capture.checkpoint)")
                continue
            }
            var checkpoint = compare(first, second)
            if options.keepsAllSnapshots || !checkpoint.pixels.passes {
                checkpoint.artifacts = try writeSnapshots(first, second, checkpoint: name, to: artifacts)
            }
            if let directory = options.referenceSnapshotsDirectory, let png = first.image.pngData() {
                let url = URL(fileURLWithPath: directory).appendingPathComponent(cell.relativePath).appendingPathComponent("\(name).png")
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try png.write(to: url)
            }
            record(checkpoint, handles: first.capture.selectionHandles.count, in: &result)
            result.checkpoints.append(checkpoint)
        }

        let log = EventLogComparator.compare(
            reference: logs[.reference] ?? [], clone: logs[.clone] ?? [],
            comparesTextSelection: ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 18
        )
        result.eventLog = log
        result.toleratedDeviations += log.appliedDeviations
        if log.sentinelLeaked { result.failures.append("event log: the clone's log carries the sentinel U+200B") }
        if let index = log.firstDifference {
            let first = index < log.comparedReference.count ? log.comparedReference[index].description : "(end of log)"
            let second = index < log.comparedClone.count ? log.comparedClone[index].description : "(end of log)"
            result.failures.append("event log: entry \(index) is \(first) on the reference, \(second) on the clone")
        }
        result.failures += Self.modifierFailures(referenceLog: logs[.reference] ?? [], comparedReferenceLog: log.comparedReference, counts: stage.clone.modifierCounts)

        if let first = recordings[.reference], let second = recordings[.clone] {
            let final = result.checkpoints.last?.pixels.passes ?? false
            let animation = AnimationComparator.compare(reference: first, clone: second, sameFinalFrame: final)
            result.animation = animation
            if !animation.passes {
                result.failures.append(String(
                    format: "animation: reference %.0f ms (%d changed frames), clone %.0f ms (%d), difference %.1f ms, final frame %@%@",
                    first.duration * 1000, first.changedFrames, second.duration * 1000, second.changedFrames,
                    animation.durationDifference * 1000, final ? "same" : "different",
                    animation.precisionNote.map { "; " + $0 } ?? ""
                ))
            }
        } else if recordings[.reference] != nil || recordings[.clone] != nil {
            result.failures.append("animation: recorded on one field only")
        }

        // The sentinel must not reach the text binding or the accessibility tree either.
        for capture in clone.map(\.capture) {
            if capture.text.unicodeScalars.contains("\u{200B}") {
                result.failures.append("\(capture.checkpoint): the clone's text binding carries the sentinel U+200B")
            }
            if capture.accessibility.contains(where: { ($0.label + ($0.value ?? "")).unicodeScalars.contains("\u{200B}") }) {
                result.failures.append("\(capture.checkpoint): the clone's accessibility tree carries the sentinel U+200B")
            }
        }

        (result.status, result.reason) = Self.status(failures: result.failures, driverProblems: options.driverProblems)
        result.durationSeconds = Date().timeIntervalSince(cellStart)
        return result
    }

    /// How the driver words a key it did not find on the on-screen keyboard, and a key of the
    /// hardware keyboard that XCUITest did not deliver.
    public static let missingKeyMarker = "the on-screen keyboard shows no"
    public static let undeliveredKeyMarker = "XCUITest did not deliver the hardware keyboard's"
    /// How the driver words an app process that stopped reporting itself idle.
    public static let stalledMarker = "the app stopped reporting itself idle"
    /// How a driver problem is recorded among a cell's failures.
    public static let driverFailurePrefix = "driver: "

    /// The status of a cell from everything recorded against it (`failures`, the driver's
    /// problems among them under ``driverFailurePrefix``) and the driver's problems themselves.
    ///
    /// A comparison that ran and failed is a failure of the clone, whatever became of the
    /// script afterwards: a key the driver could not deliver or an app that stopped reporting
    /// itself idle never turns a recorded failure into "not runnable" (C2-m04-ui-11). Only a
    /// cell with nothing against it but such problems was not run. Keys that reached the
    /// reference and not the clone are not a limitation of the driver either: the clone did
    /// not act on them, and the cell fails.
    public static func status(failures: [String], driverProblems: [String]) -> (status: CellResult.Status, reason: String?) {
        let comparisons = failures.filter { !$0.hasPrefix(driverFailurePrefix) }
        if comparisons.isEmpty {
            if let stalled = driverProblems.first(where: { $0.contains(stalledMarker) }) {
                return (.notRunnable, "the script was cut short: " + stalled)
            }
            let undelivered = driverProblems.filter { $0.contains(missingKeyMarker) || $0.contains(undeliveredKeyMarker) }
            if !undelivered.isEmpty, undelivered.count == driverProblems.count {
                let sides = Set(undelivered.compactMap { problem in FieldSide.allCases.first { problem.hasPrefix("\($0.rawValue):") } })
                if sides.contains(.reference) {
                    let target = sides == [.reference] ? "the reference" : "either field"
                    return (.notRunnable, "the driver could not deliver the script's keys to \(target): " + undelivered.joined(separator: "; "))
                }
                return (.fail, "the clone did not act on a key the reference acted on: " + undelivered.joined(separator: "; "))
            }
        }
        return (failures.isEmpty ? .pass : .fail, failures.first)
    }

    /// Section 16: every modifier in the 12.3 map fires exactly once per UIKit callback. What
    /// the clone's host counted from its public modifiers, held to the callbacks the reference
    /// logged (C2-m04-ui-05, D51):
    /// - `.onEditingChanged` to `didBeginEditing` / `didEndEditing`;
    /// - `.onSubmit` to `textFieldShouldReturn`; `.onSearchCancel` to the cancel button;
    /// - `.editingPolicy` to `shouldBeginEditing` / `shouldEndEditing`;
    /// - `.onClear` to `shouldClear`;
    /// - `.textInputPolicy` to `shouldChangeCharactersIn` for a change of the text: the policy
    ///   types a change of the textual portion, so the question UIKit asks about deleting a
    ///   token (a negative location, nothing inserted) has no counterpart;
    /// - `.onSelectionChanged` to `textFieldDidChangeSelection` as the harness compares it
    ///   (`comparedReferenceLog`: below iOS 18 reduced to token-selection changes, the only
    ///   ones the clone can report there).
    public static func modifierFailures(referenceLog: [ParityEvent], comparedReferenceLog: [ParityEvent], counts: ModifierCounts) -> [String] {
        var failures: [String] = []
        let editing = referenceLog.compactMap { event -> Bool? in
            switch event {
            case .didBeginEditing: return true
            case .didEndEditing: return false
            default: return nil
            }
        }
        if counts.editingChanges != editing {
            failures.append("modifiers: onEditingChanged fired \(counts.editingChanges); the reference's didBeginEditing/didEndEditing were \(editing)")
        }
        let returns = referenceLog.filter { $0 == .shouldReturn }.count
        if counts.submitCount != returns {
            failures.append("modifiers: onSubmit fired \(counts.submitCount) time(s); the reference's textFieldShouldReturn \(returns)")
        }
        let cancels = referenceLog.filter { $0 == .cancelButtonClicked }.count
        if counts.cancelCount != cancels {
            failures.append("modifiers: onSearchCancel fired \(counts.cancelCount) time(s); the reference's cancel button was clicked \(cancels)")
        }
        let requests = referenceLog.compactMap { event -> ZTronEditingRequest? in
            switch event {
            case .shouldBeginEditing: return .begin
            case .shouldEndEditing: return .end
            default: return nil
            }
        }
        if counts.editingRequests != requests {
            failures.append("modifiers: editingPolicy was asked \(counts.editingRequests); the reference's shouldBeginEditing/shouldEndEditing were \(requests)")
        }
        let clears = referenceLog.filter { if case .shouldClear = $0 { return true } else { return false } }.count
        if counts.clearRequests != clears {
            failures.append("modifiers: onClear was asked \(counts.clearRequests) time(s); the reference's textFieldShouldClear \(clears)")
        }
        let changes = referenceLog.filter { event in
            guard case .shouldChange(let location, _, let replacement, _) = event else { return false }
            return location >= 0 || !replacement.isEmpty
        }.count
        if counts.inputPolicyChecks != changes {
            failures.append("modifiers: textInputPolicy was asked \(counts.inputPolicyChecks) time(s); the reference's shouldChangeCharactersIn for the text \(changes)")
        }
        let selections = comparedReferenceLog.filter { if case .didChangeSelection = $0 { return true } else { return false } }.count
        if counts.selectionChanges != selections {
            failures.append("modifiers: onSelectionChanged fired \(counts.selectionChanges) time(s); the reference's textFieldDidChangeSelection, as compared, \(selections)")
        }
        return failures
    }

    private func masks(_ reference: CapturedField, _ clone: CapturedField) -> (carets: [PixelRect], handles: [PixelRect]) {
        let scale = reference.scale
        // The caret blinks: wherever either field shows one is left out of both snapshots.
        let carets = [reference.capture.caret, clone.capture.caret].compactMap { $0 }.map {
            PixelRect($0.cgRect, scale: scale, margin: Int(scale.rounded(.up)))
        }
        let handles = reference.capture.selectionHandles.map { PixelRect($0.cgRect, scale: scale, margin: 1) }
        return (carets, handles)
    }

    private func compare(_ reference: CapturedField, _ clone: CapturedField) -> CheckpointResult {
        let (carets, handles) = masks(reference, clone)
        let pixels = PixelComparator.compare(reference: reference.image, clone: clone.image, masks: carets + handles).comparison
        let caretOnly = handles.isEmpty ? nil : PixelComparator.compare(reference: reference.image, clone: clone.image, masks: carets).comparison
        return CheckpointResult(
            name: reference.capture.checkpoint,
            state: StateComparison.compare(reference: reference.capture, clone: clone.capture),
            pixels: pixels, pixelsCaretOnly: caretOnly,
            metrics: MetricsComparator.compare(reference: reference.capture.metrics, clone: clone.capture.metrics),
            accessibility: AccessibilityComparator.compare(reference: reference.capture.accessibility, clone: clone.capture.accessibility),
            referenceCaret: reference.capture.caret, cloneCaret: clone.capture.caret,
            selectionHandles: reference.capture.selectionHandles,
            artifacts: []
        )
    }

    private func record(_ checkpoint: CheckpointResult, handles: Int, in result: inout CellResult) {
        let name = checkpoint.name
        for difference in checkpoint.state.differences { result.failures.append("\(name) state: \(difference)") }
        if !checkpoint.pixels.passes {
            if let mismatch = checkpoint.pixels.sizeMismatch {
                result.failures.append("\(name) pixels: snapshot sizes differ (\(mismatch))")
            } else if let note = checkpoint.pixels.note {
                result.failures.append("\(name) pixels: \(note)")
            } else {
                result.failures.append(String(
                    format: "%@ pixels: %.3f%% differ (limit %.1f%%), max ΔE %.2f (limit %.1f), %d px over the limit",
                    name, checkpoint.pixels.differingPercent, PixelComparator.maximumDifferingPercent,
                    checkpoint.pixels.maxDeltaE, PixelComparator.maximumDeltaE, checkpoint.pixels.pixelsOverThreshold
                ))
            }
        }
        if let strict = checkpoint.pixelsCaretOnly {
            result.toleratedDeviations.append(String(
                format: "12.5 range selection: %d part(s) of the reference's range-selection display (handles, their shadows, squared token corners) masked at %@; with the caret alone masked %.3f%% differ, max ΔE %.2f",
                handles, name, strict.differingPercent, strict.maxDeltaE
            ))
        }
        if !checkpoint.metrics.passes {
            for failure in checkpoint.metrics.failures.prefix(6) {
                result.failures.append(String(
                    format: "%@ metrics: %@ reference %.2f, clone %.2f, off by %.2f pt",
                    name, failure.name, failure.reference ?? .nan, failure.clone ?? .nan, failure.deviation ?? .nan
                ))
            }
            for missing in checkpoint.metrics.missing { result.failures.append("\(name) metrics: \(missing)") }
        }
        for difference in checkpoint.accessibility.differences { result.failures.append("\(name) accessibility: \(difference)") }
        if checkpoint.pixels.sizeMismatch == nil {
            result.worstPixelPercent = max(result.worstPixelPercent, checkpoint.pixels.differingPercent)
            result.worstDeltaE = max(result.worstDeltaE, checkpoint.pixels.maxDeltaE)
        }
        result.worstMetricDeviation = max(result.worstMetricDeviation, checkpoint.metrics.worstDeviation)
    }

    private func writeSnapshots(_ reference: CapturedField, _ clone: CapturedField, checkpoint: String, to directory: URL) throws -> [String] {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var written: [String] = []
        func write(_ image: PixelImage?, _ suffix: String) throws {
            guard let data = image?.pngData() else { return }
            let name = "\(checkpoint)-\(suffix).png"
            try data.write(to: directory.appendingPathComponent(name))
            written.append(name)
        }
        try write(reference.image, "reference")
        try write(clone.image, "clone")
        let (carets, handles) = masks(reference, clone)
        try write(PixelComparator.compare(reference: reference.image, clone: clone.image, masks: carets + handles).difference, "difference")
        return written
    }

    // MARK: Diagnosis

    /// The views `hitTest(_:with:)` finds along three rows of the reference's field and down
    /// the clear button's middle column, as runs: where one view's touches end and the next
    /// one's begin, to a quarter of a point, without a touch being made.
    private static func hitRuns(of bar: UIView, field: UIView, clearButton: UIView?, in stage: UIView) -> [String] {
        let frame = field.convert(field.bounds, to: stage)
        let whole = bar.convert(bar.bounds, to: stage)
        func name(at point: CGPoint) -> String {
            guard let view = bar.hitTest(stage.convert(point, to: bar), with: nil) else { return "nil" }
            var text = String(describing: type(of: view))
            if let superview = view.superview, !(view is UITextField) { text += " in \(type(of: superview))" }
            return text
        }
        func runs(from start: CGFloat, to end: CGFloat, _ point: (CGFloat) -> CGPoint) -> [String] {
            var found: [(from: CGFloat, to: CGFloat, what: String)] = []
            var value = start
            while value <= end {
                let what = name(at: point(value))
                if let last = found.last, last.what == what { found[found.count - 1].to = value } else { found.append((value, value, what)) }
                value += 0.25
            }
            return found.map { String(format: "    %.2f to %.2f: %@", $0.from, $0.to, $0.what) }
        }
        var lines = ["  field \(precise(frame)), bar \(precise(whole))"]
        for (label, y) in [("2 pt below the field's top", frame.minY + 2), ("the field's middle", frame.midY), ("2 pt above the field's bottom", frame.maxY - 2)] {
            lines.append(String(format: "  along y %.2f (%@), by x:", y, label))
            lines += runs(from: whole.minX, to: whole.maxX) { CGPoint(x: $0, y: y) }
        }
        if let clearButton, !clearButton.isHidden, clearButton.window != nil {
            let button = clearButton.convert(clearButton.bounds, to: stage)
            lines.append(String(format: "  down x %.2f (the clear button's middle), by y:", button.midX))
            lines += runs(from: whole.minY, to: whole.maxY) { CGPoint(x: button.midX, y: $0) }
        }
        return lines
    }

    private func dump(named name: String) throws {
        let reference = stage.reference
        let clone = stage.clone
        reference.noteTokens()
        var lines: [String] = []
        lines.append("== reference: text=\(ParityEvent.quoted(reference.text)) tokens=\(reference.labels) selected=\(reference.selectedLabels) editing=\(reference.textField.isEditing) observing=\(reference.isObserving) keyPresses=\(ParityWindow.keyPressCount)")
        lines.append("-- events")
        lines += reference.events.map(\.description)
        lines.append("-- trace")
        lines += reference.trace
        lines.append("== clone: text=\(ParityEvent.quoted(clone.text)) tokens=\(clone.labels) selected=\(clone.selectedLabels) focused=\(clone.isFocused) inner=\(ParityEvent.quoted(clone.innerTextField?.text ?? "nil"))")
        lines.append("-- events")
        lines += clone.events.map(\.description)
        lines.append("== slots: reference=\(RectValue(stage.slot(.reference))) clone=\(RectValue(stage.slot(.clone)))")
        for side in FieldSide.allCases {
            let metrics = side == .reference ? reference.metrics(in: stage.view, slot: stage.slot(side)) : clone.metrics(in: stage.view, slot: stage.slot(side))
            lines.append("== \(side.rawValue) metrics")
            for (key, value) in metrics.frames.sorted(by: { $0.key < $1.key }) { lines.append("  \(key) = \(value)") }
            for (key, value) in metrics.lengths.sorted(by: { $0.key < $1.key }) { lines.append("  \(key) = \(String(format: "%.2f", value))") }
        }
        // Where the driver would touch each field to give it the focus, and what each text
        // input says about its own scrolling: figures no frame in the hierarchies below shows.
        lines.append("== touches (stage coordinates)")
        for side in FieldSide.allCases {
            let state = stage.geometry(side)
            let tokens = state.tokens.sorted { $0.key < $1.key }.map { "\($0.key)=\(Self.precise($0.value.cgRect))" }.joined(separator: " ")
            lines.append("  \(side.rawValue): textPoint=\(Self.precise(state.textPoint.cgRect)) textRun=\(state.textRun.map { Self.precise($0.cgRect) } ?? "nil") clear=\(state.clearButton.map { Self.precise($0.cgRect) } ?? "nil") tokens: \(tokens)")
        }
        lines.append("== reference text input (stage coordinates)")
        lines += Self.scrolling(of: reference.textField, in: stage.view)
        lines.append("  textRect=\(Self.precise(reference.textField.convert(reference.textField.textRect(forBounds: reference.textField.bounds), to: stage.view))) editingRect=\(Self.precise(reference.textField.convert(reference.textField.editingRect(forBounds: reference.textField.bounds), to: stage.view)))")
        lines.append("== clone text input (stage coordinates)")
        if let input = clone.innerTextField { lines += Self.scrolling(of: input, in: stage.view) }
        lines.append("  field=\(clone.fieldFrame.map { Self.precise(clone.view.convert($0, to: stage.view)) } ?? "nil")")
        lines.append("== reference hit test (stage coordinates: the view UIKit's hit test finds at each place)")
        lines += Self.hitRuns(of: reference.searchBar, field: reference.textField, clearButton: reference.clearButton, in: stage.view)
        lines.append("== reference hierarchy (stage coordinates)")
        lines += ViewDump.lines(of: reference.searchBar, relativeTo: stage.view)
        lines.append("== clone hierarchy (stage coordinates)")
        lines += ViewDump.lines(of: clone.view, relativeTo: stage.view)
        // Whatever else draws where the fields are: effects hosted outside the fields' own views.
        for window in stage.view.window?.windowScene?.windows ?? [] {
            lines.append("== window \(type(of: window)) level=\(window.windowLevel.rawValue)")
            lines += ViewDump.lines(of: window, relativeTo: window, skipping: [reference.searchBar, clone.view])
        }
        try lines.joined(separator: "\n").write(to: channel.directory.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)

        let image = UIGraphicsImageRenderer(bounds: stage.view.bounds).image { _ in
            stage.view.drawHierarchy(in: stage.view.bounds, afterScreenUpdates: true)
        }
        try image.pngData()?.write(to: channel.directory.appendingPathComponent("\(name).png"))
    }

    /// A rectangle to a ten-thousandth of a point: a third of a pixel at 3x is 0.1111 pt.
    private static func precise(_ rect: CGRect) -> String {
        String(format: "(%.4f, %.4f, %.4f, %.4f)", rect.minX, rect.minY, rect.width, rect.height)
    }

    /// What a text input says about where its text is: its own frame, the rectangles of its
    /// whole text and of the caret at its end, and every scroll view in it with its offset.
    private static func scrolling(of input: UITextField, in root: UIView) -> [String] {
        var lines = ["  \(type(of: input)) frame=\(precise(input.convert(input.bounds, to: root))) editing=\(input.isEditing) font=\(input.font?.pointSize ?? 0)"]
        let drawn = input.textInputView
        if let whole = input.textRange(from: input.beginningOfDocument, to: input.endOfDocument) {
            let rect = input.firstRect(for: whole)
            if !rect.isNull, !rect.isInfinite { lines.append("  firstRect(whole)=\(precise(drawn.convert(rect, to: root)))") }
        }
        let caret = input.caretRect(for: input.endOfDocument)
        if !caret.isNull, !caret.isInfinite { lines.append("  caretRect(end)=\(precise(drawn.convert(caret, to: root)))") }
        if let selected = input.selectedTextRange {
            let caret = input.caretRect(for: selected.end)
            if !caret.isNull, !caret.isInfinite { lines.append("  caretRect(selection end)=\(precise(drawn.convert(caret, to: root)))") }
        }
        lines.append("  textInputView \(type(of: drawn)) frame=\(precise(drawn.convert(drawn.bounds, to: root)))")
        for scroll in ParityStageController.descendants(of: input, ofType: UIScrollView.self) {
            lines.append(String(
                format: "  %@ frame=%@ contentOffset=(%.4f, %.4f) contentSize=(%.4f, %.4f) inset=(%.4f, %.4f)",
                "\(type(of: scroll))", precise(scroll.convert(scroll.bounds, to: root).offsetBy(dx: -scroll.bounds.minX, dy: -scroll.bounds.minY)),
                scroll.contentOffset.x, scroll.contentOffset.y, scroll.contentSize.width, scroll.contentSize.height,
                scroll.adjustedContentInset.left, scroll.adjustedContentInset.right
            ))
            for child in scroll.subviews where child.bounds.width > 0 {
                lines.append("    \(type(of: child)) frame=\(precise(child.convert(child.bounds, to: root))) in the scroll view \(precise(child.frame))")
            }
        }
        return lines
    }
}

extension ParityStageController {
    static let referenceIdentifier = "parity.reference"
    static let cloneIdentifier = "parity.clone"

    /// Where a UI test taps on one field, in screen points.
    func geometry(_ side: FieldSide) -> FieldGeometry {
        let slot = slot(side)
        func onScreen(_ rect: CGRect, from view: UIView) -> RectValue {
            RectValue(view.convert(rect, to: nil))
        }
        let rightToLeft = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        /// A small rectangle on no token, no text and no button (4 pt clear of the clear
        /// button), on the side where the paragraph ends, so that a tap there puts the caret at
        /// the end: the middle of the widest free stretch past the content's end (left of it
        /// in a right-to-left paragraph, right of it in a left-to-right one), or of the widest
        /// free stretch anywhere when that side has less than a point. On 17 and 18 that is halfway between
        /// the content's end and the clear button, as before; on 26 and 27, whose content
        /// stands at the left under right to left, a touch right of a right-to-left paragraph
        /// would put the caret at its start (27.0: `didChangeSelection(0+0)`).
        func textPoint(from minX: CGFloat, to maxX: CGFloat, occupied: [CGRect], clear: CGRect?, paragraphRightToLeft: Bool, midY: CGFloat) -> CGRect {
            var taken = occupied.map { ($0.minX, $0.maxX) }
            if let clear { taken.append((clear.minX - 4, clear.maxX + 4)) }
            taken.sort { $0.0 < $1.0 }
            var gaps: [(CGFloat, CGFloat)] = [], start = minX
            for (low, high) in taken {
                if min(low, maxX) > start { gaps.append((start, min(low, maxX))) }
                start = max(start, high)
            }
            if maxX > start { gaps.append((start, maxX)) }
            let widest = { (candidates: [(CGFloat, CGFloat)]) in candidates.max { $0.1 - $0.0 < $1.1 - $1.0 } }
            var chosen = widest(gaps) ?? (minX, minX)
            if let contentMin = occupied.map(\.minX).min(), let contentMax = occupied.map(\.maxX).max(),
               // A sliver under a point (text ending flush with the area) is not room.
               let past = widest(gaps.filter { (paragraphRightToLeft ? $0.1 <= contentMin : $0.0 >= contentMax) && $0.1 - $0.0 >= 1 }) {
                chosen = past
            }
            return CGRect(x: (chosen.0 + chosen.1) / 2 - 1, y: midY - 1, width: 2, height: 2)
        }
        /// The direction of the paragraph a field holds: its text's first strong character's,
        /// the interface's where the text has none (rules P2 and P3).
        func paragraphIsRightToLeft(_ text: String) -> Bool {
            for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
                switch scalar.value {
                case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF: return true
                default: return false
                }
            }
            return rightToLeft
        }
        /// Where a text input lays its text out, if it says.
        func laidOut(_ input: UITextField, in target: UIView, textual: UITextRange?) -> CGRect? {
            guard let range = textual ?? input.textRange(from: input.beginningOfDocument, to: input.endOfDocument) else { return nil }
            let rect = input.firstRect(for: range)
            guard !rect.isNull, !rect.isInfinite, rect.width > 0 else { return nil }
            // A text input's geometry is in the coordinates of the view that draws its text.
            return input.textInputView.convert(rect, to: target)
        }
        func width(of text: String, in field: UITextField) -> CGFloat {
            guard let font = field.font, !text.isEmpty else { return 0 }
            return (text as NSString).size(withAttributes: [.font: font]).width
        }
        switch side {
        case .reference:
            let field = reference.textField
            let tokenRects = reference.tokenViews.mapValues { $0.convert($0.bounds, to: field) }
            let clear = reference.clearButton.map { $0.convert($0.bounds, to: field) }
            let textRect = field.isEditing ? field.editingRect(forBounds: field.bounds) : field.textRect(forBounds: field.bounds)
            var contentEnd = rightToLeft ? textRect.maxX : textRect.minX
            for rect in tokenRects.values { contentEnd = rightToLeft ? min(contentEnd, rect.minX) : max(contentEnd, rect.maxX) }
            let typed = width(of: field.text ?? "", in: field)
            let textRun = typed > 0 ? CGRect(x: rightToLeft ? contentEnd - typed : contentEnd, y: textRect.minY, width: typed, height: textRect.height) : nil
            let typedRect = typed > 0 ? (laidOut(field, in: field, textual: field.textualRange) ?? textRun) : nil
            let point = textPoint(from: textRect.minX, to: textRect.maxX, occupied: Array(tokenRects.values) + [typedRect].compactMap { $0 }, clear: clear, paragraphRightToLeft: paragraphIsRightToLeft(field.text ?? ""), midY: field.bounds.midY)
            reference.noteTokens()
            // The driver reads the accessibility tree after it asks for the geometry.
            reference.hideBarBackground()
            return FieldGeometry(
                slot: onScreen(slot, from: view),
                textPoint: onScreen(point, from: field),
                textRun: textRun.map { onScreen($0, from: field) },
                tokens: tokenRects.mapValues { onScreen($0, from: field) },
                clearButton: clear.map { onScreen($0, from: field) },
                cancelButton: reference.cancelButton.map { onScreen($0.bounds, from: $0) },
                isEditing: field.isEditing, text: reference.text, tokenLabels: reference.labels,
                selectedLabels: reference.selectedLabels, events: reference.events, isRightToLeft: rightToLeft, containerIdentifier: Self.referenceIdentifier
            )
        case .clone:
            // The same touch as on the reference: halfway between the end of the clone's own
            // content and the far end of its text area, which lies in the clone's field where
            // the reference's lies in its own.
            let host = clone.view
            let field = clone.fieldFrame ?? host.bounds
            let model = reference.textField
            let isEditing = clone.innerTextField?.isFirstResponder ?? false
            let area = isEditing ? model.editingRect(forBounds: model.bounds) : model.textRect(forBounds: model.bounds)
            let left = field.minX + area.minX, right = field.maxX - (model.bounds.maxX - area.maxX)
            var textRun: CGRect?
            if let input = clone.innerTextField {
                let frame = input.convert(input.bounds, to: host)
                let typed = width(of: clone.text, in: input)
                if typed > 0 {
                    textRun = CGRect(x: rightToLeft ? frame.maxX - typed : frame.minX, y: frame.minY, width: typed, height: frame.height)
                }
            }
            let clear = clone.clearButtonFrame
            let typedRect = textRun.flatMap { run in clone.innerTextField.flatMap { laidOut($0, in: host, textual: nil) } ?? run }
            let point = textPoint(from: left, to: right, occupied: Array(clone.tokenFrames.values) + [typedRect].compactMap { $0 }, clear: clear, paragraphRightToLeft: paragraphIsRightToLeft(clone.text), midY: field.midY)
            return FieldGeometry(
                slot: onScreen(slot, from: view),
                textPoint: onScreen(point, from: host),
                textRun: textRun.map { onScreen($0, from: host) },
                tokens: clone.tokenFrames.mapValues { onScreen($0, from: host) },
                clearButton: clone.clearButtonFrame.map { onScreen($0, from: host) },
                cancelButton: clone.cancelButtonFrame.map { onScreen($0, from: host) },
                isEditing: clone.innerTextField?.isFirstResponder ?? false, text: clone.text, tokenLabels: clone.labels,
                selectedLabels: clone.selectedLabels, events: clone.events, isRightToLeft: rightToLeft, containerIdentifier: Self.cloneIdentifier
            )
        }
    }

    static func descendants<T: UIView>(of view: UIView, ofType type: T.Type) -> [T] {
        var found: [T] = []
        for subview in view.subviews {
            if let match = subview as? T { found.append(match) }
            found += descendants(of: subview, ofType: type)
        }
        return found
    }
}
