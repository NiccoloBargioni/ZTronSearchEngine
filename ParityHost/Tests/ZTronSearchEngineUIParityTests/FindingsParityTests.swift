import UIKit
import XCTest
@testable import ZTronSearchEngineUI
@testable import ZTronSearchEngineUIParity

/// The parity-host findings of the verification (Verification/REPORT.md), one test per
/// finding, named after its id.
@MainActor
final class FindingsParityTests: XCTestCase {
    // MARK: C2-m04-ui-11: "not runnable" must not hide a recorded failure

    private let referenceDelete = "reference: \(ParitySession.undeliveredKeyMarker) delete key to the reference"
    private let cloneDelete = "clone: \(ParitySession.undeliveredKeyMarker) delete key to the clone"
    private let pixels = "initial pixels: 1.992% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 1986 px over the limit"

    private func status(failures comparisons: [String], driverProblems: [String]) -> (status: CellResult.Status, reason: String?) {
        // What `compare` records: the driver's problems first, then the comparisons.
        ParitySession.status(failures: driverProblems.map { ParitySession.driverFailurePrefix + $0 } + comparisons, driverProblems: driverProblems)
    }

    func test_C2_m04_ui_11_aCellThatComparedAndFailedStaysAFailureWhenItsKeysWereNotDelivered() {
        // The finding: a failure at the initial checkpoint, then keys neither field was given.
        let hidden = status(failures: [pixels], driverProblems: [referenceDelete, cloneDelete])
        XCTAssertEqual(hidden.status, .fail)
        XCTAssertEqual(hidden.reason, ParitySession.driverFailurePrefix + referenceDelete, "the first failure recorded, as for any failing cell")

        // The same keys with nothing compared against the clone: not run.
        let notRun = status(failures: [], driverProblems: [referenceDelete, cloneDelete])
        XCTAssertEqual(notRun.status, .notRunnable)
        XCTAssertEqual(notRun.reason, "the driver could not deliver the script's keys to either field: \(referenceDelete); \(cloneDelete)")
        // Listed for one side only, the reason says so.
        let referenceOnly = status(failures: [], driverProblems: [referenceDelete])
        XCTAssertEqual(referenceOnly.status, .notRunnable)
        XCTAssertEqual(referenceOnly.reason, "the driver could not deliver the script's keys to the reference: \(referenceDelete)")
        // A key that reached the reference and not the clone is the clone's failure, not the driver's.
        let cloneOnly = status(failures: [], driverProblems: [cloneDelete])
        XCTAssertEqual(cloneOnly.status, .fail)
        XCTAssertEqual(cloneOnly.reason, "the clone did not act on a key the reference acted on: \(cloneDelete)")

        // A stalled app cuts the script short; a failure recorded before it still counts.
        let stalled = "reference: \(ParitySession.stalledMarker): XCUITest waited more than 30 s for it before type(\"map\")"
        XCTAssertEqual(status(failures: [], driverProblems: [stalled]).status, .notRunnable)
        XCTAssertEqual(status(failures: [], driverProblems: [stalled]).reason, "the script was cut short: " + stalled)
        XCTAssertEqual(status(failures: [pixels], driverProblems: [stalled]).status, .fail)

        // Any other driver problem fails the cell, as before; nothing against the cell passes it.
        let noButton = "clone: the clone shows no Cancel button to tap"
        XCTAssertEqual(status(failures: [], driverProblems: [noButton]).status, .fail)
        XCTAssertEqual(status(failures: [], driverProblems: [noButton, cloneDelete]).status, .fail)
        XCTAssertEqual(status(failures: [], driverProblems: []).status, .pass)
        XCTAssertNil(status(failures: [], driverProblems: []).reason)
    }

    // MARK: C1-s04-ui-08: the reference's hidden glyph

    func test_C1_s04_ui_08_theReferencesGlyphIsRecordedOnlyWhileItIsVisible() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 120))
        let controller = UIViewController()
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let reference = ReferenceField(setup: FieldSetup(tokens: [ParityTokenSpec("Maps", symbol: "map")]))
        reference.searchBar.frame = CGRect(x: 0, y: 20, width: 390, height: 56)
        controller.view.addSubview(reference.searchBar)
        window.layoutIfNeeded()
        let glyph = try XCTUnwrap(reference.glyphView, "the reference field has a glyph view")
        let slot = reference.searchBar.frame

        XCTAssertNotNil(reference.metrics(in: controller.view, slot: slot).frames["glyph"], "shown: recorded")
        // What UIKit does with its glyph at the accessibility sizes once there is content.
        glyph.isHidden = true
        XCTAssertNil(reference.metrics(in: controller.view, slot: slot).frames["glyph"], "hidden: not a frame to hold the clone to")
        glyph.isHidden = false
        glyph.alpha = 0
        XCTAssertNil(reference.metrics(in: controller.view, slot: slot).frames["glyph"], "transparent: not recorded either")
        glyph.alpha = 1
        XCTAssertNotNil(reference.metrics(in: controller.view, slot: slot).frames["glyph"])
        // The visibility rule itself, as the clear and Cancel buttons use it too.
        XCTAssertTrue(ReferenceField.isVisible(glyph))
        reference.searchBar.isHidden = true
        XCTAssertFalse(ReferenceField.isVisible(glyph), "an ancestor hidden hides the glyph")
        reference.searchBar.isHidden = false
        XCTAssertFalse(ReferenceField.isVisible(UIImageView()), "a view in no window is not visible")
    }

    // MARK: C2-m04-ui-05: what the suite checks

    func test_C2_m04_ui_05_theTokenScriptsOfSection16AreInTheMatrix() {
        let scripts = ParityScript.allCases.map(\.rawValue)
        for name in ["binding-insert", "binding-remove", "deletion-veto", "programmatic-conversion"] {
            XCTAssertTrue(scripts.contains(name), "\(name) is missing")
        }
        // Every one of them ends at a checkpoint, as the other scripts do.
        for script in [ParityScript.bindingInsert, .bindingRemove, .deletionVeto, .programmaticConversion] {
            guard case .checkpoint = script.actions.last else { return XCTFail("\(script.rawValue) does not end at a checkpoint") }
        }
        // The veto script: the clone vetoes its only token; the reference, which has no per-token
        // veto, turns deletion off, the one way UIKit can say the same.
        let veto = ParityScript.deletionVeto.setup
        XCTAssertEqual(veto.vetoedTokens, ["Maps"])
        XCTAssertTrue(veto.allowsDeletingTokens)
        XCTAssertFalse(veto.referenceAllowsDeletingTokens)
        XCTAssertTrue(FieldSetup(tokens: [ParityTokenSpec("Maps"), ParityTokenSpec("Tips")], vetoedTokens: ["Maps"]).referenceAllowsDeletingTokens, "a veto of some tokens leaves UIKit's deletion on")
        XCTAssertTrue(ParityScript.bindingInsert.setup.vetoedTokens.isEmpty)
        // The steps of the new scripts run inside the app, like `setFocus`.
        for step in [ScriptStep.insertToken(ParityTokenSpec("Tips"), at: 1), .removeToken(at: 0), .convertText] {
            XCTAssertTrue(step.isPerformedInProcess)
        }
        // The lists the tools run and summarize carry them too.
        let tools = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Tools")
        for tool in ["matrix.py", "summarize.py"] {
            let source = (try? String(contentsOf: tools.appendingPathComponent(tool), encoding: .utf8)) ?? ""
            for name in scripts { XCTAssertTrue(source.contains("\"\(name)\""), "\(tool) does not list \(name)") }
        }
    }

    func test_C2_m04_ui_05_thePublicModifiersAreHeldToTheReferencesCallbacks() {
        let log: [ParityEvent] = [
            .shouldBeginEditing(allowed: true), .didBeginEditing, .shouldReturn, .editingDidEndOnExit,
            .cancelButtonClicked, .tokensChanged([]), .shouldEndEditing(allowed: true), .didEndEditing,
        ]
        let matching = ModifierCounts(editingChanges: [true, false], submitCount: 1, cancelCount: 1, editingRequests: [.begin, .end])
        XCTAssertEqual(ParitySession.modifierFailures(referenceLog: log, comparedReferenceLog: log, counts: matching), [])
        let off = ModifierCounts(editingChanges: [true], submitCount: 2, cancelCount: 0, editingRequests: [.begin, .end])
        let failures = ParitySession.modifierFailures(referenceLog: log, comparedReferenceLog: log, counts: off)
        XCTAssertEqual(failures.count, 3)
        XCTAssertTrue(failures[0].hasPrefix("modifiers: onEditingChanged fired [true]"))
        XCTAssertTrue(failures[1].hasPrefix("modifiers: onSubmit fired 2 time(s)"))
        XCTAssertTrue(failures[2].hasPrefix("modifiers: onSearchCancel fired 0 time(s)"))
        XCTAssertEqual(ParitySession.modifierFailures(referenceLog: [], comparedReferenceLog: [], counts: ModifierCounts()), [])
    }

    // MARK: D51: every modifier of the 12.3 map, once per UIKit callback

    func test_D51_everyModifierOfTheMapIsHeldToItsCallback() {
        // The sampled `type-over-selected-token-before-text` on iOS 18: a tap, a token tapped,
        // "xy" typed over it; the clone host's counts as the modifiers fire for it.
        let log: [ParityEvent] = [
            .shouldBeginEditing(allowed: true), .didChangeSelection(tokens: [], textLocation: 2, textLength: 0), .didBeginEditing,
            .didChangeSelection(tokens: ["Maps"], textLocation: 0, textLength: 0),
            .shouldChange(location: -1, length: 1, replacement: "x", allowed: true),
            .didChangeSelection(tokens: [], textLocation: 2, textLength: 0), .didChangeSelection(tokens: [], textLocation: 3, textLength: 0),
            .editingChanged(text: "abx"),
            .shouldChange(location: 3, length: 0, replacement: "y", allowed: true), .didChangeSelection(tokens: [], textLocation: 4, textLength: 0),
            .editingChanged(text: "abxy"),
            .shouldClear(allowed: true),
        ]
        let counts = ModifierCounts(editingChanges: [true], selectionChanges: 5, clearRequests: 1, editingRequests: [.begin], inputPolicyChecks: 2)
        XCTAssertEqual(ParitySession.modifierFailures(referenceLog: log, comparedReferenceLog: log, counts: counts), [])

        // Below iOS 18 the harness reduces the caret moves away, and the clone reports none.
        let reduced = EventLogComparator.reducedToTokenSelection(log)
        let below18 = ModifierCounts(editingChanges: [true], selectionChanges: 2, clearRequests: 1, editingRequests: [.begin], inputPolicyChecks: 2)
        XCTAssertEqual(ParitySession.modifierFailures(referenceLog: log, comparedReferenceLog: reduced, counts: below18), [])

        // A token deleted by backspace: UIKit asks about the token's range; the text policy has
        // no counterpart and is not expected to be asked.
        let deletion: [ParityEvent] = [
            .shouldBeginEditing(allowed: true), .didBeginEditing,
            .shouldChange(location: -1, length: 1, replacement: "", allowed: true), .didChangeSelection(tokens: ["Tips"], textLocation: 0, textLength: 0),
            .shouldChange(location: -1, length: 1, replacement: "", allowed: true), .tokensChanged(["Maps"]),
            .didChangeSelection(tokens: [], textLocation: 0, textLength: 0), .editingChanged(text: ""),
        ]
        XCTAssertEqual(ParitySession.modifierFailures(
            referenceLog: deletion, comparedReferenceLog: deletion,
            counts: ModifierCounts(editingChanges: [true], selectionChanges: 2, editingRequests: [.begin], inputPolicyChecks: 0)
        ), [])

        // Each modifier that fires too often or not at all is named.
        let wrong = ModifierCounts(editingChanges: [true], selectionChanges: 1, clearRequests: 0, editingRequests: [], inputPolicyChecks: 3)
        let failures = ParitySession.modifierFailures(referenceLog: log, comparedReferenceLog: log, counts: wrong)
        XCTAssertEqual(failures.count, 4)
        XCTAssertTrue(failures.contains { $0.hasPrefix("modifiers: editingPolicy was asked []") })
        XCTAssertTrue(failures.contains { $0.hasPrefix("modifiers: onClear was asked 0 time(s)") })
        XCTAssertTrue(failures.contains { $0.hasPrefix("modifiers: textInputPolicy was asked 3 time(s)") })
        XCTAssertTrue(failures.contains { $0.hasPrefix("modifiers: onSelectionChanged fired 1 time(s)") })
        // The clone host attaches and counts every one of them.
        let counted = CloneField(setup: FieldSetup(), clearButtonMode: .whileEditing).modifierCounts
        XCTAssertEqual(counted, ModifierCounts())
    }

    // MARK: D87 (= C2-m04-ui-05): the binding, veto and programmatic scripts

    func test_D87_theSuiteHasBindingVetoAndProgrammaticScripts() {
        func steps(_ script: ParityScript) -> [ScriptStep] {
            script.actions.compactMap { if case .step(let step) = $0 { return step } else { return nil } }
        }
        XCTAssertTrue(steps(.bindingInsert).contains(.insertToken(ParityTokenSpec("Tips"), at: 1)))
        XCTAssertTrue(steps(.bindingRemove).contains(.removeToken(at: 0)))
        XCTAssertTrue(steps(.programmaticConversion).contains(.convertText))
        XCTAssertEqual(steps(.deletionVeto).filter { $0 == .backspace }.count, 2)
        XCTAssertEqual(ParityScript.deletionVeto.setup.vetoedTokens, ["Maps"])
    }

    // MARK: D210 (= C2-m04-ui-11): a key one field handled and the other ignored

    func test_D210_aKeyOnlyTheCloneIgnoredFailsTheCellAndAnEarlierFailureIsKept() {
        let returnOnlyClone = "clone: \(ParitySession.undeliveredKeyMarker) return key to the clone"
        let onlyClone = ParitySession.status(failures: [ParitySession.driverFailurePrefix + returnOnlyClone], driverProblems: [returnOnlyClone])
        XCTAssertEqual(onlyClone.status, .fail, "the reference acted on the key; the clone did not")
        XCTAssertEqual(onlyClone.reason, "the clone did not act on a key the reference acted on: \(returnOnlyClone)")
        // The reference did not get the key either, and a checkpoint had already failed.
        let both = ["reference: \(ParitySession.undeliveredKeyMarker) return key to the reference", returnOnlyClone]
        let earlier = "checkpoints: the reference reached [\"initial\"], the clone [\"initial\", \"submitted\"]"
        let kept = ParitySession.status(failures: both.map { ParitySession.driverFailurePrefix + $0 } + [earlier], driverProblems: both)
        XCTAssertEqual(kept.status, .fail)
        XCTAssertEqual(ParitySession.status(failures: both.map { ParitySession.driverFailurePrefix + $0 }, driverProblems: both).status, .notRunnable)
    }

    // MARK: D145: recordings that cannot tell one frame apart

    /// Samples an animation that changes continuously in [start, end] and is still outside.
    private func record(start: Double, end: Double, at times: [Double]) -> AnimationRecording {
        func state(_ time: Double) -> Double { min(max(time, start), end) }
        var changed: [Bool] = [false]
        for index in times.indices.dropFirst() { changed.append(state(times[index]) != state(times[index - 1])) }
        return AnimationRecording(timestamps: times, changed: changed, framePeriod: 1.0 / 60)
    }

    func test_D145_coarseOrGappySamplingFailsTheAnimationComparison() {
        // Sampled every 100 ms: 160 ms against 240 ms, five frames apart, looked the same.
        let coarse = stride(from: 0.0, through: 1.0, by: 0.1).map { $0 }
        let coarseResult = AnimationComparator.compare(reference: record(start: 0.05, end: 0.21, at: coarse), clone: record(start: 0.05, end: 0.29, at: coarse), sameFinalFrame: true)
        XCTAssertFalse(coarseResult.passes)
        XCTAssertTrue(coarseResult.precisionNote?.contains("coarser than one frame") == true, coarseResult.precisionNote ?? "nil")
        // 60 Hz with one 200 ms stall, during which both animations ended: 250 against 350 ms.
        var times: [Double] = []
        var time = 0.0
        while time <= 0.25 + 1e-9 { times.append(time); time += 1.0 / 60 }
        time = 0.45
        while time <= 0.8 + 1e-9 { times.append(time); time += 1.0 / 60 }
        let stalled = AnimationComparator.compare(reference: record(start: 0.05, end: 0.30, at: times), clone: record(start: 0.05, end: 0.40, at: times), sameFinalFrame: true)
        XCTAssertFalse(stalled.passes)
        XCTAssertTrue(stalled.precisionNote?.contains("gap of") == true, stalled.precisionNote ?? "nil")
        // Sampled every frame, both animations of the same length: a pass, with no note.
        let fine = stride(from: 0.0, through: 1.0, by: 1.0 / 60).map { $0 }
        let same = AnimationComparator.compare(reference: record(start: 0.05, end: 0.30, at: fine), clone: record(start: 0.05, end: 0.30, at: fine), sameFinalFrame: true)
        XCTAssertTrue(same.passes)
        XCTAssertNil(same.precisionNote)
    }

    // MARK: D146: unlabelled leaves are compared

    private func node(_ type: String, _ label: String, value: String? = nil, actions: [String] = [], selected: Bool = false, enabled: Bool = true) -> AccessibilityNode {
        AccessibilityNode(
            type: type, label: label, value: value, placeholder: nil, identifier: "", isSelected: selected, isEnabled: enabled,
            depth: 1, frame: RectValue(x: 0, y: 0, width: 20, height: 20), actions: actions
        )
    }

    func test_D146_anUnlabelledLeafIsComparedAndScaffoldingIsNot() {
        let reference = [node("SearchField", "Search", value: "Maps"), node("Button", "Clear text")]
        let extra = [node("SearchField", "Search", value: "Maps"), node("Button", ""), node("Button", "Clear text")]
        let first = AccessibilityComparator.compare(reference: reference, clone: extra)
        XCTAssertFalse(first.passes, "an extra unlabelled button the clone has is a difference")
        XCTAssertTrue(first.differences.contains { $0.hasPrefix("node count") })
        let scaffold = [node("SearchField", "Search"), node("Other", "")]
        let differing = [node("SearchField", "Search"), node("Button", "", actions: ["Delete"], selected: true, enabled: false)]
        let second = AccessibilityComparator.compare(reference: scaffold, clone: differing)
        XCTAssertFalse(second.passes)
        // Scaffolding with nothing to say is still skipped; one with a state or an action is not.
        XCTAssertFalse(AccessibilityComparator.isCompared(node("Other", "")))
        XCTAssertFalse(AccessibilityComparator.isCompared(node("ScrollView", "")))
        XCTAssertTrue(AccessibilityComparator.isCompared(node("Other", "", selected: true)))
        XCTAssertTrue(AccessibilityComparator.isCompared(node("Other", "", actions: ["Delete"])))
        XCTAssertTrue(AccessibilityComparator.isCompared(node("Image", "")))
        XCTAssertTrue(AccessibilityComparator.compare(reference: [node("Other", ""), node("Button", "Clear text")], clone: [node("Button", "Clear text")]).passes)
    }

    // MARK: D211: identical payloads, not canonically equivalent ones

    func test_D211_payloadsThatDifferOnlyInNormalizationAreDifferent() {
        let nfc = "caf\u{E9}", nfd = "cafe\u{301}"
        let reference: [ParityEvent] = [.shouldChange(location: 0, length: 0, replacement: "\u{E9}", allowed: true), .editingChanged(text: nfc), .tokensChanged([nfc])]
        let clone: [ParityEvent] = [.shouldChange(location: 0, length: 0, replacement: "e\u{301}", allowed: true), .editingChanged(text: nfd), .tokensChanged([nfd])]
        let log = EventLogComparator.compare(reference: reference, clone: clone, comparesTextSelection: true)
        XCTAssertFalse(log.passes)
        XCTAssertEqual(log.firstDifference, 0)
        XCTAssertTrue(EventLogComparator.compare(reference: reference, clone: reference, comparesTextSelection: true).passes)
        func capture(_ side: FieldSide, _ text: String, _ tokens: [String]) -> FieldCapture {
            FieldCapture(
                side: side, checkpoint: "typed", text: text, tokens: tokens, selectedTokens: tokens, isEditing: true,
                metrics: LayoutMetrics(), accessibility: [], caret: nil, selectionHandles: [], eventCount: 0, keyPresses: 0
            )
        }
        let state = StateComparison.compare(reference: capture(.reference, nfc, [nfc]), clone: capture(.clone, nfd, [nfd]))
        XCTAssertFalse(state.passes)
        XCTAssertEqual(state.differences.count, 3, "\(state.differences)")
        XCTAssertTrue(StateComparison.compare(reference: capture(.reference, nfc, [nfc]), clone: capture(.clone, nfc, [nfc])).passes)
    }

    // MARK: D212: nothing compared is nothing proven

    func test_D212_aComparisonOfNoPixelsFails() {
        let empty = PixelImage(width: 0, height: 0, bytes: [])
        let none = PixelComparator.compare(reference: empty, clone: empty).comparison
        XCTAssertEqual(none.comparedPixels, 0)
        XCTAssertFalse(none.passes)
        XCTAssertNotNil(none.note)
        let white = PixelImage(width: 10, height: 10, red: 255, green: 255, blue: 255)
        let black = PixelImage(width: 10, height: 10, red: 0, green: 0, blue: 0)
        let masked = PixelComparator.compare(reference: white, clone: black, masks: [PixelRect(x: 0, y: 0, width: 10, height: 10)]).comparison
        XCTAssertEqual(masked.comparedPixels, 0)
        XCTAssertFalse(masked.passes)
        XCTAssertEqual(masked.note, "no pixel was compared (10x10, 100 masked)")
        XCTAssertTrue(PixelComparator.compare(reference: white, clone: white, masks: [PixelRect(x: 0, y: 0, width: 9, height: 10)]).comparison.passes, "one column compared, identical")
    }

    // MARK: D213: a deviation that is not a number is not within tolerance

    func test_D213_aNaNDeviationFailsTheMetrics() {
        let reference = LayoutMetrics(frames: ["glyph": RectValue(x: 6, y: 8, width: 20, height: 18)], lengths: ["baseline": 24])
        let clone = LayoutMetrics(frames: ["glyph": RectValue(x: .nan, y: 8, width: 20, height: 18)], lengths: ["baseline": .nan])
        let result = MetricsComparator.compare(reference: reference, clone: clone)
        XCTAssertFalse(result.passes)
        XCTAssertEqual(result.failures.map(\.name).sorted(), ["baseline", "glyph.x"])
        XCTAssertEqual(result.worstDeviation, .infinity)
        let infinite = LayoutMetrics(frames: ["glyph": RectValue(x: .infinity, y: 8, width: 20, height: 18)], lengths: ["baseline": 24])
        XCTAssertFalse(MetricsComparator.compare(reference: infinite, clone: infinite).passes, "two equal infinities are no measurement")
    }

    func test_C2_m04_ui_05_sampledLogLinesReadBackAsTheEventsThatWroteThem() {
        let events: [ParityEvent] = [
            .shouldBeginEditing(allowed: true), .didBeginEditing, .shouldEndEditing(allowed: false), .didEndEditing,
            .shouldChange(location: -2, length: 1, replacement: "x", allowed: true),
            .shouldChange(location: 0, length: 0, replacement: "\u{200B}\"\\\n", allowed: false),
            .editingChanged(text: "ab \u{1F600}"), .editingChanged(text: ""),
            .didChangeSelection(tokens: ["Maps", "Tips"], textLocation: 0, textLength: 6),
            .didChangeSelection(tokens: [], textLocation: nil, textLength: nil),
            .shouldClear(allowed: true), .shouldReturn, .editingDidEndOnExit, .tokensChanged([]), .tokensChanged(["Maps"]),
            .cancelButtonClicked,
        ]
        for event in events {
            XCTAssertEqual(ParityEvent(description: event.description), event, event.description)
        }
        XCTAssertNil(ParityEvent(description: "didBeginEditing "))
        XCTAssertNil(ParityEvent(description: "failed: the host app did not answer"))
        XCTAssertNil(ParityEvent(description: "shouldChange(0, 0, \"a\")"))
        // The samples' own lines.
        XCTAssertEqual(ParityEvent(description: "didChangeSelection(tokens: [\"Tips\"], text: 0+0)"), .didChangeSelection(tokens: ["Tips"], textLocation: 0, textLength: 0))
        XCTAssertEqual(ParityEvent(description: "didChangeSelection(tokens: [], text: -)"), .didChangeSelection(tokens: [], textLocation: nil, textLength: nil))
        XCTAssertEqual(ParityEvent(description: "shouldChange(-1, 1, \"\", true)"), .shouldChange(location: -1, length: 1, replacement: "", allowed: true))
    }

    func test_C2_m04_ui_05_theSampledCloneProfileIsHeldToTheReferences() {
        let reference = ["type": ["shouldBeginEditing(true)", "didBeginEditing", "shouldChange(0, 0, \"a\", true)", "didChangeSelection(tokens: [], text: 1+0)", "editingChanged(\"a\")"]]
        let same = ["type": ["shouldBeginEditing(true)", "didBeginEditing", "shouldChange(0, 0, \"a\", true)", "didChangeSelection(tokens: [], text: 1+0)", "editingChanged(\"a\")"]]
        let states = ["type": "text \"a\", tokens [], selected [], editing"]
        XCTAssertEqual(ProfileComparator.differences(reference: reference, clone: same, referenceStates: states, cloneStates: states, comparesTextSelection: true), [])
        // Below iOS 18 the clone reports no text range; the reduction of 12.5 makes the logs equal.
        let tokenOnly = ["type": ["shouldBeginEditing(true)", "didBeginEditing", "shouldChange(0, 0, \"a\", true)", "editingChanged(\"a\")"]]
        XCTAssertEqual(ProfileComparator.differences(reference: reference, clone: tokenOnly, referenceStates: states, cloneStates: states, comparesTextSelection: false), [])
        XCTAssertEqual(
            ProfileComparator.differences(reference: reference, clone: tokenOnly, referenceStates: states, cloneStates: states, comparesTextSelection: true),
            [.init(action: "type", detail: "log: entry 3 is didChangeSelection(tokens: [], text: 1+0) on the reference, editingChanged(\"a\") on the clone")]
        )
        // A state that differs, an action the clone never recorded, a line that cannot be read.
        let other = ["type": "text \"a\", tokens [], selected [], not editing"]
        XCTAssertEqual(
            ProfileComparator.differences(reference: reference, clone: same, referenceStates: states, cloneStates: other, comparesTextSelection: true),
            [.init(action: "type", detail: "state: reference text \"a\", tokens [], selected [], editing, clone text \"a\", tokens [], selected [], not editing")]
        )
        XCTAssertEqual(
            ProfileComparator.differences(reference: reference, clone: [:], referenceStates: states, cloneStates: states, comparesTextSelection: true),
            [.init(action: "type", detail: "the clone's log was not recorded")]
        )
        XCTAssertEqual(
            ProfileComparator.differences(reference: reference, clone: ["type": ["failed: no answer"]], referenceStates: states, cloneStates: states, comparesTextSelection: true),
            [.init(action: "type", detail: "the clone's log holds an entry that cannot be read: failed: no answer")]
        )
    }

    /// The committed samples, as the sampler left them. Two actions differ, and they are the
    /// two findings fixed in the clone's core (C2-m04-ui-03: the blur keeps the token selected;
    /// C2-m04-ui-04: the tap on the text reports one caret move): the clone recorded here is
    /// the one before those fixes. Re-sampling with the fixed clone is expected to empty both
    /// lists, and this test is then to say so.
    func test_C2_m04_ui_05_theCommittedSamplesRecordTheKnownDivergencesAndNoOthers() throws {
        struct Behavior: Decodable {
            var eventProfile: [String: [String]]
            var cloneEventProfile: [String: [String]]
            var finalStates: [String: String]
            var cloneFinalStates: [String: String]
        }
        struct Sample: Decodable {
            var majorVersion: Int
            var behavior: Behavior
        }
        let samples = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Samples")
        var found: [Int: [String]] = [:]
        for name in ["ios-17.json", "ios-18.json"] {
            let sample = try JSONDecoder().decode(Sample.self, from: Data(contentsOf: samples.appendingPathComponent(name)))
            XCTAssertEqual(sample.behavior.eventProfile.count, 32, "\(name) records every elementary action")
            XCTAssertEqual(Set(sample.behavior.cloneEventProfile.keys), Set(sample.behavior.eventProfile.keys), "\(name) records the clone next to the reference")
            let differences = ProfileComparator.differences(
                reference: sample.behavior.eventProfile, clone: sample.behavior.cloneEventProfile,
                referenceStates: sample.behavior.finalStates, cloneStates: sample.behavior.cloneFinalStates,
                comparesTextSelection: sample.majorVersion >= 18
            )
            found[sample.majorVersion] = differences.map(\.description)
        }
        let blur = "blur-with-selected-token: state: reference text \"\", tokens [\"Maps\"], selected [\"Maps\"], not editing, clone text \"\", tokens [\"Maps\"], selected [], not editing"
        XCTAssertEqual(found[17], [blur])
        XCTAssertEqual(found[18], [
            blur,
            "tap-text-deselects: log: entry 5 is (end of log) on the reference, didChangeSelection(tokens: [], text: 4+0) on the clone",
        ])
    }

    // MARK: C1-s04-ui-09: the package's Arabic strings on iOS

    /// The strings the clone's labels come from, in the package's resource bundle as this iOS
    /// build packages it: the Arabic table is there, with the labels the reference shows.
    func test_C1_s04_ui_09_thePackageBundleCarriesTheArabicLabels() throws {
        let bundle = Bundle.module
        XCTAssertTrue(bundle.localizations.contains("ar"), "localizations: \(bundle.localizations)")
        let url = try XCTUnwrap(bundle.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: "ar"))
        let table = try XCTUnwrap(NSDictionary(contentsOf: url) as? [String: String])
        XCTAssertEqual(table["Clear text"], "\u{645}\u{633}\u{62D} \u{627}\u{644}\u{646}\u{635}")
        XCTAssertEqual(table["Cancel"], "\u{625}\u{644}\u{63A}\u{627}\u{621}")
        XCTAssertEqual(table["Search"], "\u{628}\u{62D}\u{62B}")
    }
}
