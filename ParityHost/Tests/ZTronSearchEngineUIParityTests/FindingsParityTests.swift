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
        XCTAssertEqual(ParitySession.modifierFailures(referenceLog: log, editingChanges: [true, false], submitCount: 1, cancelCount: 1), [])
        let failures = ParitySession.modifierFailures(referenceLog: log, editingChanges: [true], submitCount: 2, cancelCount: 0)
        XCTAssertEqual(failures.count, 3)
        XCTAssertTrue(failures[0].hasPrefix("modifiers: onEditingChanged fired [true]"))
        XCTAssertTrue(failures[1].hasPrefix("modifiers: onSubmit fired 2 time(s)"))
        XCTAssertTrue(failures[2].hasPrefix("modifiers: onSearchCancel fired 0 time(s)"))
        XCTAssertEqual(ParitySession.modifierFailures(referenceLog: [], editingChanges: [], submitCount: 0, cancelCount: 0), [])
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
