import SwiftUI
import XCTest
import ZTronSearchEngine
import ZTronSearchFixtures
@testable import ZTronSearchEngineUI

#if canImport(AppKit)
import AppKit
#endif

/// The entries of the second verification (Verification/TWO_LENS_VERIFICATION_2026-11-20.md)
/// whose primary file is the UI product, one test per entry, named after its D-id and asserting
/// the entry's own scenario. Where a fix of `Findings_UITests` covers the entry, the test here
/// is the entry's scenario against that fix; the others fail on the audited commit `1473763`.
@MainActor
final class NewFindings_UITests: XCTestCase {
    typealias Core = ZTronSearchFieldCore<CatalogSchema>
    typealias Field = ZTronSearchField<CatalogSchema>

    private func token(_ label: String, _ kind: CatalogToken.Kind = .kind(.map)) -> CatalogToken {
        CatalogToken(kind: kind, text: label, systemImage: "tag")
    }

    private func policies(_ configure: (inout Core.Policies) -> Void = { _ in }) -> Core.Policies {
        var policies = Core.Policies()
        policies.behavior = .newestSampled
        configure(&policies)
        return policies
    }

    private func idle(_ model: CatalogResults, timeout: TimeInterval = 5) async {
        let done = await eventually(timeout: timeout) { !model.isLoading }
        XCTAssertTrue(done, "the model never finished loading")
    }

    // MARK: High

    #if canImport(AppKit)
    /// D34 (= Report #18): an allow-all policy, the host's `.focused` set to true: the policy is
    /// asked, editing begins, `onEditingChanged(true)` fires. Covered by C1-s04-ui-10.
    func test_D34_hostFocusWithAnAllowAllEditingPolicyAsksThePolicyAndBeginsEditing() async {
        let host = Findings_UITests.FieldHost()
        let window = KeyWindowHost(Findings_UITests.FocusScreen(host: host, allowsEditing: true))
        await settle(0.3)
        host.wantsFocus = true
        let began = await eventually { host.editing == [true] }
        XCTAssertTrue(began, "events \(host.events)")
        XCTAssertEqual(host.events, [.shouldBeginEditing(allowed: true), .didBeginEditing])
        XCTAssertTrue(host.focused)
        window.close()
    }

    /// D133 (= C2-m04-ui-08): type "fro", the host sets "Frozen Harbor" while the field edits:
    /// the caret is at the end, in the core and in the inner input, and the next keystroke lands
    /// there. Covered by C2-m04-ui-08; the hosted half drives the real input in a key window.
    func test_D133_hostTextSetWhileEditingPutsTheCaretAtTheEndOfTheNewText() async throws {
        var policies = Core.Policies()
        policies.reportsTextSelection = true
        var core = Core()
        _ = core.focusChanged(to: true, policies: policies)
        for character in "fro" { _ = core.inputChanged(to: core.buffer + String(character), policies: policies) }
        core.adopt(text: "Frozen Harbor", tokens: [])
        XCTAssertEqual(core.textSelection, 13..<13)
        let typed = core.inputChanged(to: core.buffer + "s", policies: policies)
        XCTAssertEqual(core.text, "Frozen Harbors")
        XCTAssertEqual(typed.events.first, .shouldChange(location: 13, length: 0, replacement: "s", allowed: true))

        guard #available(macOS 15.0, *) else { throw XCTSkip("the inner input reports its selection from macOS 15") }
        let host = Findings_UITests.FieldHost()
        let window = KeyWindowHost(Findings_UITests.FocusScreen(host: host, allowsEditing: true))
        await settle(0.3)
        host.wantsFocus = true
        _ = await eventually { host.editing == [true] }
        await settle(0.2)
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView, "the field editor")
        for character in ["f", "r", "o"] {
            editor.insertText(character, replacementRange: NSRange(location: NSNotFound, length: 0))
            await settle(0.1)
        }
        XCTAssertEqual(host.text, "fro")
        host.text = "Frozen Harbor"
        let moved = await eventually { editor.selectedRange().location == (editor.string as NSString).length }
        XCTAssertTrue(moved, "caret \(editor.selectedRange()) in \((editor.string as NSString).length) units")
        window.close()
    }
    #endif

    /// D36: the field on a version that was never sampled follows the nearest sampled record;
    /// this is where that stand-in can be seen. The parity agent is adding the iOS 26 and 27
    /// samples; the colors stay one catalog (D73, the generator's).
    func test_D36_theStandInForAnUnsampledVersionIsReportable() {
        let sampled = ZTronSearchFieldMetrics.sampledMajorVersions
        XCTAssertTrue(sampled.contains(17) && sampled.contains(18))
        XCTAssertEqual(sampled, sampled.sorted())
        for version in sampled {
            let standIn = ZTronSearchFieldMetrics.sampledVersion(standingInFor: version)
            XCTAssertEqual(standIn?.version, version)
            XCTAssertEqual(standIn?.isSampled, true)
        }
        let floor = ZTronSearchFieldMetrics.sampledVersion(standingInFor: 15)
        XCTAssertEqual(floor?.version, sampled.first)
        XCTAssertEqual(floor?.isSampled, false, "iOS 15 was never sampled: the oldest record stands in")
        let future = ZTronSearchFieldMetrics.sampledVersion(standingInFor: 9_999)
        XCTAssertEqual(future?.version, sampled.last)
        XCTAssertEqual(future?.isSampled, false)
        // The field's own lookups follow the same stand-in.
        XCTAssertEqual(
            ZTronSearchFieldMetrics.metrics(forMajorVersion: 15, contentSize: .large),
            ZTronSearchFieldMetrics.metrics(forMajorVersion: sampled.first ?? 17, contentSize: .large)
        )
        XCTAssertEqual(ZTronSearchFieldBehavior.behavior(forMajorVersion: 9_999), ZTronSearchFieldBehavior.behavior(forMajorVersion: sampled.last ?? 18))
    }

    // MARK: Medium

    #if canImport(AppKit)
    /// D9: the inner input's caret in front of the sentinel (Home, the Left arrow from the start,
    /// the trackpad): a backspace there must select the last token, as it does behind the sentinel.
    func test_D9_backspaceWithTheCaretInFrontOfTheSentinelSelectsTheLastToken() async throws {
        guard #available(macOS 15.0, *) else { throw XCTSkip("the inner input reports its selection from macOS 15") }
        func deleteBackward(caretAt location: (Int) -> Int) async -> [ZTronSearchFieldEvent] {
            let host = Findings_UITests.FieldHost()
            host.tokens = [token("Maps"), token("Tips", .kind(.tip))]
            let window = KeyWindowHost(Findings_UITests.FocusScreen(host: host, allowsEditing: true))
            defer { window.close() }
            await settle(0.3)
            host.wantsFocus = true
            _ = await eventually { host.editing == [true] }
            await settle(0.2)
            guard let editor = window.firstResponder as? NSTextView else { return [.editingChanged(text: "no field editor")] }
            let length = (editor.string as NSString).length
            editor.setSelectedRange(NSRange(location: location(length), length: 0))
            await settle(0.3)
            let before = host.events.count
            (window.firstResponder as? NSTextView)?.deleteBackward(nil)
            await settle(0.4)
            return Array(host.events.dropFirst(before))
        }
        // The control: the caret behind the sentinel, where a tap leaves it.
        let behind = await deleteBackward { $0 }
        XCTAssertTrue(behind.contains(.didChangeSelection(tokens: ["Tips"], textLocation: 0, textLength: 0)), "\(behind)")
        // The finding: the caret at the start of the input, in front of the sentinel.
        let inFront = await deleteBackward { _ in 0 }
        XCTAssertTrue(inFront.contains(.didChangeSelection(tokens: ["Tips"], textLocation: 0, textLength: 0)), "\(inFront)")
        // And the Left arrow from the start of the text, which puts it there.
        let host = Findings_UITests.FieldHost()
        host.tokens = [token("Maps"), token("Tips", .kind(.tip))]
        let window = KeyWindowHost(Findings_UITests.FocusScreen(host: host, allowsEditing: true))
        defer { window.close() }
        await settle(0.3)
        host.wantsFocus = true
        _ = await eventually { host.editing == [true] }
        await settle(0.2)
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        editor.moveLeft(nil)
        await settle(0.3)
        let before = host.events.count
        (window.firstResponder as? NSTextView)?.deleteBackward(nil)
        await settle(0.4)
        XCTAssertTrue(host.events.dropFirst(before).contains(.didChangeSelection(tokens: ["Tips"], textLocation: 0, textLength: 0)), "\(host.events)")
    }
    #endif

    /// D10 (= Report #7): a page size of 50 survives `reset()`, a change in flight keeps the
    /// typed query's results, and a host that restores its text and sets the size on appear sees
    /// its results. Covered by C2-m04-ui-02.
    func test_D10_pageSizeIsTheHostsAndSurvivesResetAndAChangeInFlight() async {
        let scan = CatalogResults(scan: UIFixtures.scanIndex())
        scan.pageSize = 50
        scan.update(text: "lantern", tokens: [])
        XCTAssertEqual(scan.hits.count, 50)
        scan.reset()
        XCTAssertEqual(scan.pageSize, 50)
        scan.update(text: "lantern", tokens: [])
        XCTAssertEqual(scan.hits.count, 50)

        let model = CatalogResults(service: await UIFixtures.service(lexicalDebounce: 0.15))
        model.update(text: "harbor", tokens: [])
        await idle(model)
        model.update(text: "lantern", tokens: [])
        model.pageSize = 30
        await idle(model)
        XCTAssertEqual(model.hits.count, 30, "the typed query's hits, at the new size")
        XCTAssertTrue(model.hits.allSatisfy { $0.id.rawValue.hasPrefix("lantern") })

        struct Screen: View {
            @ObservedObject var state: Findings_UITests.FieldHost
            let results: CatalogResults
            var body: some View {
                Text(verbatim: "\(results.hits.count)")
                    .zTronSearch(results, text: $state.text, tokens: $state.tokens)
                    .onAppear { results.pageSize = 30 }
            }
        }
        let restored = CatalogResults(service: await UIFixtures.service(lexicalDebounce: 0.05))
        let state = Findings_UITests.FieldHost()
        state.text = "harbor"
        let host = HostedView(Screen(state: state, results: restored))
        let shown = await eventually { Set(restored.hits.map(\.id.rawValue)) == ["map-harbor", "tip-harbor"] && !restored.isLoading }
        XCTAssertTrue(shown, "hits \(restored.hits.map(\.id.rawValue)) loading \(restored.isLoading)")
        XCTAssertEqual(restored.pageSize, 30)
        host.close()
    }

    /// D23 (= Report #16): host text with a typographic apostrophe plus a typed space is one
    /// insertion; a paste with curly quotes and an em dash is kept as pasted (substitution is
    /// off); what the keyboard substitutes for one typed character is still put back.
    func test_D23_hostAndPastedPunctuationIsKeptAndOnlyATypedSubstitutionIsUndone() {
        var core = Core()
        core.adopt(text: "Director\u{2019}s Cut", tokens: [])
        _ = core.focusChanged(to: true, policies: policies())
        var seen: [ZTronTextChange] = []
        let watching = policies { $0.textInputPolicy = { seen.append($0); return true } }
        let outcome = core.inputChanged(to: core.buffer + " ", policies: watching)
        XCTAssertEqual(core.text, "Director\u{2019}s Cut ")
        XCTAssertEqual(outcome.events.first, .shouldChange(location: 14, length: 0, replacement: " ", allowed: true))
        XCTAssertEqual(seen.first?.utf16Range.location, 14)
        XCTAssertEqual(seen.first?.replacement, " ")

        var pasted = Core()
        let title = "Don\u{2019}t Starve \u{2014} \u{201C}Shipwrecked\u{201D}"
        _ = pasted.inputChanged(to: Core.sentinel + title, policies: policies())
        XCTAssertEqual(pasted.text, title, "a paste is kept as it came")

        var typed = Core(text: "a")
        _ = typed.inputChanged(to: Core.sentinel + "a\u{201C}", policies: policies())
        XCTAssertEqual(typed.text, "a\"", "the one character the keyboard substituted is put back")
    }

    /// D40 (= C2-m04-ui-03): tap the field, tap a token, drop focus: the token stays selected and
    /// no selection change is reported. Covered.
    func test_D40_droppingFocusKeepsTheTappedTokenSelected() {
        let chip = token("Maps")
        var core = Core(tokens: [chip])
        _ = core.focusChanged(to: true, policies: policies())
        _ = core.tapToken(chip.id, policies: policies())
        let ended = core.focusChanged(to: false, policies: policies())
        XCTAssertEqual(core.selection, [chip.id])
        XCTAssertFalse(ended.outcome.selectionChanged)
        XCTAssertEqual(ended.outcome.events, [.shouldEndEditing(allowed: true), .didEndEditing])
    }

    /// D41 (= C1-s04-ui-07 and C1-s04-ui-09): the weight follows Bold Text and the tokens follow
    /// their label's line; the 2x-display pixel differences are a device matter. Covered, partly.
    func test_D41_boldTextAndTheLabelsLineAreModelledOverTheSampledProfile() {
        let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: 18, contentSize: .large, legibilityWeight: .bold)
        XCTAssertEqual(metrics.fontWeight, .bold)
        XCTAssertEqual(metrics.tokenHeight(forLabelHeight: 22.333333), 26.333333, accuracy: 0.001)
        XCTAssertEqual(metrics.tokenTop(forLabelHeight: 22.333333), 5, accuracy: 0.001)
    }

    /// D142 (= C2-m04-ui-10): a combining keystroke after "ab" plus a base character is the
    /// insertion of one scalar at offset 3, for the log and for the policy. Covered.
    func test_D142_aCombiningKeystrokeIsAnInsertionAtTheCaret() {
        let cases: [(String, String, String)] = [
            ("\u{0E01}", "\u{0E35}", "Thai SARA II after KO KAI"),
            ("\u{0915}", "\u{093F}", "Devanagari vowel sign I after KA"),
            ("e", "\u{0301}", "Latin combining acute after e"),
            ("\u{05E9}", "\u{05B8}", "Hebrew qamats after shin"),
        ]
        for (base, mark, name) in cases {
            var core = Core(text: "ab" + base)
            var seen: [ZTronTextChange] = []
            let watching = policies { $0.textInputPolicy = { seen.append($0); return true } }
            let outcome = core.inputChanged(to: core.buffer + mark, policies: watching)
            XCTAssertEqual(outcome.events.first, .shouldChange(location: 3, length: 0, replacement: mark, allowed: true), name)
            XCTAssertEqual(seen.first?.range.isEmpty, true, name)
            XCTAssertEqual(seen.first?.replacement, mark, name)
        }
        let change = ZTronTextChange.between("\u{0E01}", "\u{0E01}\u{0E35}")
        XCTAssertEqual(change.utf16Range.location, 1)
        XCTAssertEqual(change.utf16Range.length, 0)
    }

    /// D143: below iOS 18, moving the selection from one token to another with the same label is
    /// a change the host is told of.
    func test_D143_movingTheSelectionBetweenTwoTokensWithTheSameLabelIsReported() {
        let a = token("Maps")
        let b = token("Maps", .filter(.category(.maps)))
        let below18 = policies()
        var core = Core(tokens: [a, b])
        _ = core.focusChanged(to: true, policies: below18)
        let first = core.tapToken(a.id, policies: below18)
        XCTAssertTrue(first.selectionChanged)
        let second = core.tapToken(b.id, policies: below18)
        XCTAssertEqual(core.selection, [b.id])
        XCTAssertTrue(second.selectionChanged, "onSelectionChanged must fire for the move from a to b")
        XCTAssertEqual(second.events, [.didChangeSelection(tokens: ["Maps"], textLocation: nil, textLength: nil)])
        XCTAssertEqual(core.hostSelection(policies: below18).tokens, [b.id])
        // The same token tapped again is no change.
        XCTAssertEqual(core.tapToken(b.id, policies: below18), Core.Outcome())
    }

    /// D144: a different model handed to `zTronSearch` is driven with the field's current text.
    func test_D144_aModelSwappedIntoTheAttachmentIsDrivenWithTheCurrentText() async {
        final class Swap: ObservableObject {
            @Published var text = ""
            @Published var tokens: [CatalogToken] = []
            @Published var useSecond = false
        }
        struct Screen: View {
            @ObservedObject var state: Swap
            let first: CatalogResults
            let second: CatalogResults
            var body: some View {
                Text(verbatim: state.text).zTronSearch(state.useSecond ? second : first, text: $state.text, tokens: $state.tokens)
            }
        }
        let first = CatalogResults(scan: UIFixtures.scanIndex())
        let second = CatalogResults(scan: UIFixtures.scanIndex())
        let state = Swap()
        let host = HostedView(Screen(state: state, first: first, second: second))
        await settle(0.1)
        state.text = "harbor"
        let driven = await eventually { first.query.text == "harbor" }
        XCTAssertTrue(driven)
        state.useSecond = true
        let swapped = await eventually { second.query.text == "harbor" }
        XCTAssertTrue(swapped, "second.query \(second.query.text.debugDescription) hits \(second.hits.count)")
        XCTAssertEqual(Set(second.hits.map(\.id.rawValue)), ["map-harbor", "tip-harbor"])
        host.close()
    }

    // MARK: Low

    /// D26: every spelling of an import is seen by the dependency-policy lints.
    func test_D26_theImportLintSeesEverySpellingOfAnImport() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("lint-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Imports.swift")
        try """
        internal import SwiftUI
        public import CoreML
        package import Combine
        @_exported import Network
        @_implementationOnly import CoreGraphics
        @preconcurrency import Dispatch
        @testable import ZTronSearchEngine
        import struct Foundation.Date
        #if canImport(UIKit)
        internal import UIKit
        #endif
        import os.log
        let notAnImport = "import Nothing"
        // import Commented
        """.write(to: file, atomically: true, encoding: .utf8)
        XCTAssertEqual(
            SourceLint.imports(in: [file]),
            ["SwiftUI", "CoreML", "Combine", "Network", "CoreGraphics", "Dispatch", "ZTronSearchEngine", "Foundation", "UIKit", "os"]
        )
        XCTAssertEqual(SourceLint.importedModule(in: "    @available(iOS 15, *) public import Foo.Bar"), "Foo")
        XCTAssertNil(SourceLint.importedModule(in: "let important = 1"))
        XCTAssertNil(SourceLint.importedModule(in: "import"))
    }

    /// D27 (= Report #5): an unrelated injection, or another screen's own attachment, attaches
    /// nothing for a reader. Covered.
    func test_D27_unrelatedInjectionsAndOtherScreensAttachmentsDoNotCountForAReader() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("lint-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        func write(_ name: String, _ source: String) throws -> URL {
            let file = directory.appendingPathComponent(name)
            try source.write(to: file, atomically: true, encoding: .utf8)
            return file
        }
        let transcript = try write("Transcript.swift", """
            struct Transcript: View {
                @EnvironmentObject private var chat: ZTronChatModel<CatalogSchema>
                var body: some View { Text(chat.transcript.last?.text ?? "") }
            }
            """)
        let app = try write("App.swift", """
            struct RootView: View {
                @StateObject private var settings = SettingsStore()
                var body: some View { Transcript().environmentObject(settings) }
            }
            """)
        XCTAssertEqual(SourceLint.unattachedEnvironmentObjects(in: [transcript]).count, 1)
        XCTAssertEqual(SourceLint.unattachedEnvironmentObjects(in: [transcript, app]).count, 1, "an unrelated injection attaches nothing")
        let search = try write("SearchScreen.swift", """
            struct SearchScreen: View {
                @StateObject private var results: ZTronSearchResultsModel<CatalogSchema>
                var body: some View { HostResultsList().zTronSearch(results, text: $text, tokens: $tokens) }
            }
            """)
        let history = try write("HistoryScreen.swift", """
            struct HistoryScreen: View {
                @EnvironmentObject private var results: ZTronSearchResultsModel<CatalogSchema>
                var body: some View { List(results.hits) { Text($0.id.rawValue) } }
            }
            """)
        XCTAssertEqual(SourceLint.unattachedEnvironmentObjects(in: [search, history]).map(\.file), ["HistoryScreen.swift"])
    }

    /// D65 (= C1-s04-ui-03): the host's return key reaches the inner input through the package's
    /// modifier. Covered.
    func test_D65_theHostsReturnKeyOverridesTheSearchKey() async {
        var seen: [ZTronReturnKey] = []
        let host = HostedView(Findings_UITests.ConfigurationProbe { seen.append($0.returnKey) }.searchReturnKey(.go))
        await settle(0.1)
        XCTAssertEqual(seen, [.go])
        host.close()
    }

    /// D66: at the accessibility sizes with content the glyph is not drawn but stays laid out and
    /// an accessibility element, as the reference's; whether the trees then match is a device
    /// question. The decision is pinned here.
    func test_D66_theGlyphIsHiddenNotRemovedAtTheAccessibilitySizesWithContent() {
        XCTAssertTrue(Field.glyphIsVisible(showsGlyphWithContent: true, hasContent: true, isEditing: false))
        XCTAssertTrue(Field.glyphIsVisible(showsGlyphWithContent: false, hasContent: false, isEditing: false))
        XCTAssertFalse(Field.glyphIsVisible(showsGlyphWithContent: false, hasContent: true, isEditing: false))
        let ax5 = ZTronSearchFieldMetrics.metrics(forMajorVersion: 18, contentSize: .accessibility5)
        XCTAssertFalse(ax5.showsGlyphWithContent, "the sample: UIKit hides the glyph at AX5 once there is content")
        XCTAssertTrue(ZTronSearchFieldMetrics.metrics(forMajorVersion: 18, contentSize: .large).showsGlyphWithContent)
    }

    /// D67: under right to left the input takes the remaining width wherever its caret can be put
    /// back behind the sentinel (iOS 18 and later), so a touch on the empty part puts the caret at
    /// the start of the text, as the reference does there.
    func test_D67_theInputTakesTheRemainingWidthUnderRightToLeftWhereTheCaretCanBeClamped() {
        XCTAssertTrue(Field.inputTakesRemainingWidth(layoutDirection: .leftToRight, canClampCaret: false))
        XCTAssertTrue(Field.inputTakesRemainingWidth(layoutDirection: .leftToRight, canClampCaret: true))
        XCTAssertFalse(Field.inputTakesRemainingWidth(layoutDirection: .rightToLeft, canClampCaret: false), "before iOS 18 the touch falls on the field")
        XCTAssertTrue(Field.inputTakesRemainingWidth(layoutDirection: .rightToLeft, canClampCaret: true))
        if #available(macOS 15.0, *) { XCTAssertTrue(Field.canClampCaret) }
    }

    /// D203: two models over one service, which the specification does not pair (one model per
    /// context) and whose single interactive lane serves one query at a time. The model whose
    /// stream the other cut short runs its query once more (C1-s04-ui-13) and, cut short again,
    /// shows nothing rather than another query's hits; `submit()` recovers it. `reset()` on one
    /// model no longer cancels the service, so the other keeps its paging cursor.
    func test_D203_twoModelsOverOneServiceDoNotStarveEachOther() async {
        let harbor: Set<String> = ["map-harbor", "tip-harbor"]
        let service = await UIFixtures.service(lexicalDebounce: 0.1)
        let a = CatalogResults(service: service)
        let b = CatalogResults(service: service)
        a.update(text: "harbor", tokens: [])
        await settle(0.02)
        b.update(text: "lantern", tokens: [])
        let settled = await eventually(timeout: 8) { !a.isLoading && !b.isLoading }
        XCTAssertTrue(settled)
        await settle(0.3)
        let ids = Set(a.hits.map(\.id.rawValue))
        XCTAssertTrue(ids == harbor || ids.isEmpty, "a shows its own hits or none, never another query's: \(ids)")
        XCTAssertFalse(a.isLoading)
        a.submit()
        let recovered = await eventually(timeout: 8) { Set(a.hits.map(\.id.rawValue)) == harbor && !a.isLoading }
        XCTAssertTrue(recovered, "a \(a.hits.map(\.id.rawValue)) loading \(a.isLoading)")

        let c = CatalogResults(service: service)
        let d = CatalogResults(service: service)
        d.update(text: "lantern", tokens: [])
        await idle(d)
        XCTAssertTrue(d.hasMore)
        c.reset()
        await settle(0.05)
        d.loadNextPage()
        let paged = await eventually { d.hits.count == 40 }
        XCTAssertTrue(paged, "d.hits \(d.hits.count) hasMore \(d.hasMore) error \(String(describing: d.error))")
        XCTAssertNil(d.error)
    }

    /// D204: zero-width spaces of the host's text are the text's, not the field's sentinel: they
    /// survive editing, a backspace at the start still selects the last token, and the view's two
    /// sentinels are told apart from them.
    func test_D204_zeroWidthSpacesOfTheHostsTextSurviveEditing() {
        let thai = "\u{0E2A}\u{0E27}\u{0E31}\u{0E2A}\u{0E14}\u{0E35}\u{200B}\u{0E04}\u{0E23}\u{0E31}\u{0E1A}"
        var core = Core(tokens: [token("Maps")])
        core.adopt(text: thai, tokens: core.tokens)
        _ = core.focusChanged(to: true, policies: policies())
        let typed = core.inputChanged(to: core.buffer + " ", policies: policies())
        XCTAssertEqual(core.text, thai + " ")
        XCTAssertEqual(typed.events.first, .shouldChange(location: 11, length: 0, replacement: " ", allowed: true))
        // Deleting the host's own zero-width space is an ordinary change of one unit.
        let withoutSpace = thai.replacingOccurrences(of: "\u{200B}", with: "")
        let deleted = core.inputChanged(to: Core.sentinel + withoutSpace + " ", policies: policies())
        XCTAssertEqual(core.text, withoutSpace + " ")
        XCTAssertEqual(deleted.events.first, .shouldChange(location: 6, length: 1, replacement: "", allowed: true))
        // A backspace at the start, with a zero-width space still in the text, selects the token.
        var start = Core(text: thai, tokens: [token("Maps")])
        _ = start.focusChanged(to: true, policies: policies())
        let selected = start.inputChanged(to: thai, policies: policies())
        XCTAssertEqual(selected.events.first, .shouldChange(location: -1, length: 1, replacement: "", allowed: true))
        XCTAssertEqual(start.selection.count, 1)
        XCTAssertEqual(start.text, thai)
        // The view gives two sentinels when it puts the same text back; losing one is a backspace.
        var twice = Core(text: thai, tokens: [token("Maps")])
        _ = twice.focusChanged(to: true, policies: policies())
        let fromTwo = twice.inputChanged(to: Core.sentinel + thai, sentinelsGiven: 2, policies: policies())
        XCTAssertEqual(fromTwo.events.first, .shouldChange(location: -1, length: 1, replacement: "", allowed: true))
        XCTAssertEqual(twice.inputChanged(to: Core.sentinel + Core.sentinel + thai, sentinelsGiven: 2, policies: policies()), Core.Outcome(), "nothing changed")
        // A zero-width space the user pastes is kept as well.
        var pasted = Core()
        _ = pasted.inputChanged(to: Core.sentinel + "ma\u{200B}p", policies: policies())
        XCTAssertEqual(pasted.text, "ma\u{200B}p")
        XCTAssertEqual(pasted.buffer, Core.sentinel + "ma\u{200B}p")
    }

    #if canImport(AppKit)
    /// D206 (= the `synchronize` of C2-m04-ui-05): the host removes the selected token through the
    /// binding, and the selection binding is cleared with it. Covered.
    func test_D206_removingTheSelectedTokenThroughTheBindingClearsTheSelectionBinding() async {
        final class State: ObservableObject {
            @Published var text = ""
            @Published var tokens: [CatalogToken] = []
            @Published var selection: Set<UUID> = []
        }
        struct Screen: View {
            @ObservedObject var state: State
            var body: some View {
                ZTronSearchField<CatalogSchema>(text: $state.text, tokens: $state.tokens, tokenSelection: $state.selection)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        let state = State()
        let chip = token("Maps")
        state.tokens = [chip]
        state.selection = [chip.id]
        let host = HostedView(Screen(state: state))
        await settle(0.2)
        state.tokens = []
        let cleared = await eventually { state.selection.isEmpty }
        XCTAssertTrue(cleared, "selection binding \(state.selection)")
        host.close()
    }
    #endif

    /// D208: a careless configuration never traps: an infinite or not-a-number debounce, a page
    /// size of `.max`.
    func test_D208_theSuggestionsModelSurvivesAnUnboundedConfiguration() async {
        let service = await UIFixtures.service()
        let endless = ZTronSuggestionsModel<CatalogSchema>(service: service, pageSize: .max, debounce: .infinity)
        endless.update(prefix: "lantern")
        await settle(0.1)
        XCTAssertEqual(endless.requestCount, 0, "a timer of an hour has not fired")
        let notANumber = ZTronSuggestionsModel<CatalogSchema>(service: service, pageSize: .max, debounce: .nan)
        notANumber.update(prefix: "lantern")
        let asked = await eventually { notANumber.requestCount == 1 }
        XCTAssertTrue(asked, "not a number counts as the default timer")
        // `requestCount` counts the request as it is sent; the answer lands a hop later.
        let answered = await eventually { !notANumber.suggestions.isEmpty }
        XCTAssertTrue(answered, "the request of the maximum page size is answered")
        XCTAssertFalse(notANumber.hasMore, "every suggestion fits in one page of the maximum size")
        let negative = ZTronSuggestionsModel<CatalogSchema>(service: service, pageSize: .min, debounce: -1)
        negative.update(prefix: "lantern")
        let one = await eventually { negative.requestCount == 1 }
        XCTAssertTrue(one)
        let onePage = await eventually { !negative.suggestions.isEmpty }
        XCTAssertTrue(onePage, "the request of a page size below one is answered")
        XCTAssertEqual(negative.suggestions.count, 1, "a page size below one is one")
    }

    /// D209: the metrics and behavior lookups survive any version number.
    func test_D209_theMetricsLookupsSurviveExtremeVersions() {
        let sampled = ZTronSearchFieldMetrics.sampledMajorVersions
        XCTAssertEqual(ZTronSearchFieldMetrics.metrics(forMajorVersion: Int.min, contentSize: .large), ZTronSearchFieldMetrics.metrics(forMajorVersion: sampled.first ?? 17, contentSize: .large))
        XCTAssertEqual(ZTronSearchFieldMetrics.metrics(forMajorVersion: Int.max, contentSize: .large), ZTronSearchFieldMetrics.metrics(forMajorVersion: sampled.last ?? 18, contentSize: .large))
        XCTAssertNotNil(ZTronSearchFieldBehavior.behavior(forMajorVersion: Int.min))
        XCTAssertNotNil(ZTronSearchFieldBehavior.behavior(forMajorVersion: Int.max))
        XCTAssertEqual(ZTronSearchFieldMetrics.sampledVersion(standingInFor: Int.min)?.version, sampled.first)
    }

    /// D220: raw strings and literals inside interpolations are lexed, so the code after them is
    /// still seen by every rule; the code of an interpolation is code.
    func test_D220_rawStringsAndInterpolationsAreLexedAndTheCodeAfterThemIsSeen() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("lint-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        func findings(_ source: String) throws -> [SourceLint.Finding] {
            let file = directory.appendingPathComponent("\(UUID().uuidString).swift")
            try source.write(to: file, atomically: true, encoding: .utf8)
            return SourceLint.blockingCalls(in: [file])
        }
        XCTAssertEqual(try findings("Thread.sleep(forTimeInterval: 1)\n").count, 1, "the plain case")
        XCTAssertEqual(try findings("let separator = #\"\\\"#\nThread.sleep(forTimeInterval: 1)\n").count, 1, "after a raw string holding one backslash")
        XCTAssertEqual(try findings("let joined = \"\\(names.joined(separator: \"\\\"\"))\"\nThread.sleep(forTimeInterval: 1)\n").count, 1, "after an interpolation holding a quote")
        XCTAssertEqual(try findings("let raw = ##\"a \"# b\"##\nThread.sleep(forTimeInterval: 1)\n").count, 1, "after a raw string with two pounds")
        XCTAssertEqual(try findings("let text = #\"\"\"\n Thread.sleep(forTimeInterval: 1)\n \"\"\"#\n").count, 0, "inside a multi-line raw string is a string")
        XCTAssertEqual(try findings("let text = \"\\(Thread.sleep(forTimeInterval: 1))\"\n").count, 1, "the code of an interpolation is code")
        XCTAssertEqual(try findings("let text = \"Thread.sleep(forTimeInterval: 1)\"\n").count, 0)
        XCTAssertEqual(try findings("#if DEBUG\nThread.sleep(forTimeInterval: 1)\n#endif\n").count, 1, "a directive's pound is not a string")
        // Line structure survives the lexer, so findings keep their line numbers.
        let lexed = SourceLint.code(of: "let a = #\"x\"#\n\"\"\"\nmulti\n\"\"\"\nlet b = 2\n")
        XCTAssertEqual(lexed.split(separator: "\n", omittingEmptySubsequences: false).count, 6)
        XCTAssertTrue(lexed.contains("let b = 2"))
        XCTAssertFalse(lexed.contains("multi"))
    }

    /// D221: of two overloads of a modifier the longest one is measured.
    func test_D221_theLongestOverloadOfAModifierIsMeasured() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("lint-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Modifiers.swift")
        let long = "public extension View {\n    func zTronSearch(_ a: Int) -> some View {\n" + String(repeating: "        let _ = 0\n", count: 40) + "        return self\n    }\n"
        let short = "    func zTronSearch(_ b: String) -> some View {\n        self\n    }\n}\n"
        try (long + short).write(to: file, atomically: true, encoding: .utf8)
        XCTAssertEqual(SourceLint.modifierLengths(in: file)["zTronSearch"], 43)
    }

    // MARK: Info

    /// D123 (= C1-s04-ui-14): each token-typed modifier, applied to the field itself, infers the
    /// schema from it, so the closure needs no type argument. After the first one the field's
    /// type is gone (the modifiers return `some View`), so a second token-typed modifier in the
    /// same chain still names the schema, as it does after SwiftUI's own modifiers. Covered.
    func test_D123_theTokenTypedModifiersOnTheFieldInferTheSchema() async {
        let field = ZTronSearchField(text: .constant(""), tokens: .constant([CatalogToken]()))
        let converting = field.textToToken { typed in typed == "x" ? ZTronSearchToken(kind: .kind(.map), text: "X") : nil }
        let vetoing = field.onTokenDelete { token in token.text != "Pinned" }
        let copying = field.tokenCopyProvider { token in token.text }
        let chained = field
            .textToToken { typed in typed == "x" ? ZTronSearchToken(kind: .kind(.map), text: "X") : nil }
            .onTokenDelete { (token: CatalogToken) in token.text != "Pinned" }
        let host = HostedView(VStack { converting; vetoing; copying; chained })
        await settle(0.1)
        host.close()
    }

    /// D124 (= C1-s04-ui-12): the sampled 4 pt corner is what is drawn; the table's "capsule" is
    /// the spec's wording. Covered, documented.
    func test_D124_theTokenCornerIsTheSampledFourPoints() {
        for version in ZTronSearchFieldMetrics.sampledMajorVersions {
            XCTAssertEqual(ZTronSearchFieldMetrics.metrics(forMajorVersion: version, contentSize: .large).tokenCornerRadius, 4)
        }
    }
}

#if canImport(AppKit)
extension KeyWindowHost {
    /// The window's first responder: the field editor while the inner input edits.
    var firstResponder: NSResponder? { responder }
}
#endif
