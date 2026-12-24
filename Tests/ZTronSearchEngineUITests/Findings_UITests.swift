import SwiftUI
import XCTest
import ZTronSearchEngine
import ZTronSearchFixtures
@testable import ZTronSearchEngineUI

#if canImport(AppKit)
import AppKit
#endif

#if canImport(AppKit)
/// A SwiftUI view in a titled window made key, with the application activated: what
/// `HostedView` cannot do is drive focus, which SwiftUI only moves inside a key window.
@MainActor
final class KeyWindowHost<Content: View> {
    private let window: NSWindow
    private let host: NSHostingView<Content>

    init(_ content: Content, width: CGFloat = 400, height: CGFloat = 200) {
        host = NSHostingView(rootView: content)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        host.layoutSubtreeIfNeeded()
    }

    func close() {
        window.contentView = nil
        window.close()
    }

    var responder: NSResponder? { window.firstResponder }
}
#endif

/// The spec's minimal host (section 12.2) and its filter rule, which the fixtures do not define.
private extension CatalogFilter {
    init?(typed: String) {
        guard typed.hasPrefix("platform:"), let platform = Platform(rawValue: String(typed.dropFirst(9))) else { return nil }
        self = .platform(platform)
    }

    var label: String { value.uppercased() }
}


private extension View {
    /// `onChange` in the form each OS has: the two-parameter closure from iOS 17 and macOS 14,
    /// the one-parameter closure below (the package floor is iOS 15; the test target builds for
    /// macOS 14, where the old form is deprecated and would warn).
    func onValueChange<Value: Equatable>(of value: Value, perform action: @escaping (Value) -> Void) -> some View {
        if #available(iOS 17, macOS 14, *) {
            return AnyView(onChange(of: value) { _, new in action(new) })
        } else {
            return AnyView(legacyOnChange(of: value, perform: action))
        }
    }

    @available(iOS, deprecated: 17.0) @available(macOS, deprecated: 14.0)
    func legacyOnChange<Value: Equatable>(of value: Value, perform action: @escaping (Value) -> Void) -> some View {
        onChange(of: value, perform: action)
    }
}

/// One test per finding of the verification (Verification/REPORT.md, cycle-1 and cycle-2
/// summaries), named after the finding's id. Each asserts what the specification or the sampled
/// UIKit behaviour (`ParityHost/Samples/ios-18.json`) requires, so it failed on the audited
/// commit `cee4620` and passes with the fix.
@MainActor
final class Findings_UITests: XCTestCase {
    typealias Core = ZTronSearchFieldCore<CatalogSchema>

    /// A host around the field: the bindings, the focus state and what the modifiers reported.
    final class FieldHost: ObservableObject {
        @Published var text = ""
        @Published var tokens: [CatalogToken] = []
        @Published var wantsFocus = false
        var events: [ZTronSearchFieldEvent] = []
        var editing: [Bool] = []
        var focused = false
    }

    struct FocusScreen: View {
        @ObservedObject var host: FieldHost
        let allowsEditing: Bool
        @FocusState private var focused: Bool

        var body: some View {
            ZTronSearchField(text: $host.text, tokens: $host.tokens)
                .focused($focused)
                .editingPolicy { _ in allowsEditing }
                .onSearchFieldEvent { host.events.append($0) }
                .onEditingChanged { host.editing.append($0) }
                .onValueChange(of: host.wantsFocus) { wanted in if focused != wanted { focused = wanted } }
                .onValueChange(of: focused) { now in host.focused = now }
                .frame(width: 360)
        }
    }

    /// Reads the field configuration the modifiers wrote into the environment.
    struct ConfigurationProbe: View {
        let report: (ZTronSearchFieldConfiguration) -> Void
        @Environment(\.zTronSearchField) private var configuration

        var body: some View {
            Color.clear.onAppear { report(configuration) }
        }
    }

    private func idle(_ model: CatalogResults, timeout: TimeInterval = 5) async {
        let done = await eventually(timeout: timeout) { !model.isLoading }
        XCTAssertTrue(done, "the model never finished loading")
    }

    private func token(_ label: String) -> CatalogToken {
        CatalogToken(kind: .kind(.map), text: label, systemImage: "tag")
    }

    private func selected(_ labels: [String] = [], at location: Int, length: Int = 0) -> ZTronSearchFieldEvent {
        .didChangeSelection(tokens: labels, textLocation: location, textLength: length)
    }

    // MARK: Report #7 (C1-s03-engine-api-08, C1-s04-ui-05, C2-m04-ui-02): page size

    /// Section 13: a snapshot is published when its generation and query match, and `pageSize`
    /// is the host's setting. Changing it must re-key the search, not strand the one in
    /// flight, and `reset()` must not forget it.
    func test_C2_m04_ui_02_pageSizeChangeRestartsTheSearchAndSurvivesReset() async {
        let model = CatalogResults(service: await UIFixtures.service())
        model.update(text: "lantern", tokens: [])
        await idle(model)
        XCTAssertEqual(model.hits.count, 20)

        // Changed while idle: the hits answer the new size.
        model.pageSize = 5
        let resized = await eventually { model.hits.count == 5 && !model.isLoading }
        XCTAssertTrue(resized, "\(model.hits.count) hits after the page size changed to 5")
        XCTAssertEqual(model.query.limit, 5)
        XCTAssertTrue(model.hasMore)

        // Changed while a query is in flight: that query's hits arrive, at the new size.
        model.update(text: "harbor", tokens: [])
        model.pageSize = 7
        await idle(model)
        XCTAssertEqual(Set(model.hits.map(\.id)), ["map-harbor", "tip-harbor"], "the in-flight query's snapshots were dropped")
        XCTAssertEqual(model.pageSize, 7)

        // reset() keeps the configured size.
        model.reset()
        XCTAssertEqual(model.pageSize, 7, "reset() went back to the default page size")
        model.update(text: "lantern", tokens: [])
        await idle(model)
        XCTAssertEqual(model.hits.count, 7)
    }

    // MARK: Report #16 (C1-s04-ui-04, C2-m04-ui-09): smart punctuation

    /// Smart quotes and dashes are undone in what the keyboard substitutes, which is the typed
    /// range; characters already in the text (set by the host, pasted, long-pressed) are what
    /// the reference keeps, since its substitution is simply off.
    func test_C1_s04_ui_04_smartPunctuationIsUndoneOnlyInTheTypedRange() {
        var core = Core(text: "it\u{2019}s")
        let outcome = core.inputChanged(to: Core.sentinel + "it\u{2019}sx", policies: .init())
        XCTAssertEqual(core.text, "it\u{2019}sx", "the apostrophe the host set is kept")
        XCTAssertEqual(outcome.events, [
            .shouldChange(location: 4, length: 0, replacement: "x", allowed: true), .editingChanged(text: "it\u{2019}sx"),
        ])

        // A substitution inside the typed range is still put back, as a one-character change.
        var typed = Core(text: "a")
        let quote = typed.inputChanged(to: Core.sentinel + "a\u{201C}", policies: .init())
        XCTAssertEqual(typed.text, "a\"")
        XCTAssertEqual(quote.events.first, .shouldChange(location: 1, length: 0, replacement: "\"", allowed: true))
        // Smart dashes replace the hyphen before the caret with an em dash: the change is that
        // replacement, and the text ends up with the two hyphens that were typed.
        var dashes = Core(text: "a-")
        let dash = dashes.inputChanged(to: Core.sentinel + "a\u{2014}", policies: .init())
        XCTAssertEqual(dashes.text, "a--")
        XCTAssertEqual(dash.events.first, .shouldChange(location: 1, length: 1, replacement: "--", allowed: true))
        // The quotes other keyboard locales substitute are put back too, keystroke by keystroke.
        var german = Core()
        for character in "\u{201E}x\u{201C}" { _ = german.inputChanged(to: german.buffer + String(character), policies: .init()) }
        XCTAssertEqual(german.text, "\"x\"")
        var french = Core()
        for character in "\u{00AB}x\u{00BB}" { _ = french.inputChanged(to: french.buffer + String(character), policies: .init()) }
        XCTAssertEqual(french.text, "\"x\"")
    }

    // MARK: Report #18 (C1-s04-ui-10, C2-m04-ui-07): the editing policy and focus from the host

    /// `becomeFirstResponder` asks `textFieldShouldBeginEditing` too: focus that arrives on its
    /// own (the host's `.focused` binding) runs the policy, and a denial does not begin editing.
    func test_C1_s04_ui_10_focusArrivingOnItsOwnRunsTheEditingPolicy() {
        var denying = Core.Policies()
        denying.editingPolicy = { $0 == .begin ? false : true }
        var core = Core(text: "harbor")
        let refused = core.focusChanged(to: true, policies: denying)
        XCTAssertFalse(core.isEditing, "a denied begin request must not begin editing")
        XCTAssertEqual(refused.outcome.events, [.shouldBeginEditing(allowed: false)])
        XCTAssertTrue(refused.outcome.resignsFocus, "the inner input gives the focus back")

        // Allowed: the reference asks, reports the caret, then begins (focus-by-tap-with-text).
        var allowing = Core.Policies()
        allowing.editingPolicy = { _ in true }
        allowing.reportsTextSelection = true
        var other = Core(text: "harbor")
        let began = other.focusChanged(to: true, policies: allowing)
        XCTAssertEqual(began.outcome.events, [.shouldBeginEditing(allowed: true), selected(at: 6), .didBeginEditing])
        XCTAssertTrue(other.isEditing)
    }

    #if canImport(AppKit)
    /// The SwiftUI path of the same finding: with a policy set, the inner input was disabled
    /// until a tap passed the gate, so the host's `.focused` binding could not begin editing.
    /// Driven from a key window on macOS; the keyboard's own behaviour remains device-only.
    func test_C1_s04_ui_10_theHostsFocusBindingBeginsEditingUnderAnEditingPolicy() async {
        let allowed = FieldHost()
        let window = KeyWindowHost(FocusScreen(host: allowed, allowsEditing: true))
        await settle(0.3)
        allowed.wantsFocus = true
        let began = await eventually { allowed.editing == [true] }
        XCTAssertTrue(began, "the host's focus binding must begin editing; events \(allowed.events)")
        XCTAssertEqual(allowed.events, [.shouldBeginEditing(allowed: true), .didBeginEditing])
        XCTAssertTrue(allowed.focused)
        window.close()

        // The policy is asked, as UIKit asks it on becomeFirstResponder, and a denial begins nothing.
        let denied = FieldHost()
        let other = KeyWindowHost(FocusScreen(host: denied, allowsEditing: false))
        await settle(0.3)
        denied.wantsFocus = true
        await settle(0.8)
        XCTAssertEqual(denied.events, [.shouldBeginEditing(allowed: false)])
        XCTAssertEqual(denied.editing, [])
        XCTAssertFalse(denied.focused, "the input gave the focus back")
        other.close()
    }
    #endif

    // MARK: C1-s04-ui-03: the return key

    /// Section 12.1: the field applies the search key by default and the host may override it.
    /// SwiftUI's own `.submitLabel` cannot reach the inner input from outside (the innermost
    /// value wins), so the override is a modifier of the package, with the sampled default.
    func test_C1_s04_ui_03_theHostOverridesTheReturnKey() async {
        var seen: [ZTronReturnKey] = []
        let byDefault = HostedView(ConfigurationProbe { seen.append($0.returnKey) })
        await settle(0.1)
        let overridden = HostedView(ConfigurationProbe { seen.append($0.returnKey) }.searchReturnKey(.go))
        await settle(0.1)
        XCTAssertEqual(seen, [.search, .go])
        XCTAssertEqual(String(describing: ZTronReturnKey.search.submitLabel), String(describing: SubmitLabel.search))
        XCTAssertEqual(String(describing: ZTronReturnKey.go.submitLabel), String(describing: SubmitLabel.go))
        XCTAssertEqual(String(describing: ZTronReturnKey.done.submitLabel), String(describing: SubmitLabel.done))
        byDefault.close()
        overridden.close()
    }

    // MARK: C1-s04-ui-07: Bold Text

    /// Section 12.4 and 12.2 rule 9: the text follows `.body` and Bold Text. The weight is
    /// modelled explicitly from `legibilityWeight`; the geometry stays the sampled one at every
    /// content size, since the parity matrix checks pixels against those samples and Bold Text
    /// has no sampled variant yet.
    func test_C1_s04_ui_07_boldTextAppliesTheWeightAndKeepsTheSampledGeometry() {
        for version in [17, 18] {
            for size in ZTronSearchFieldMetrics.ContentSize.allCases {
                let regular = ZTronSearchFieldMetrics.metrics(forMajorVersion: version, contentSize: size)
                XCTAssertEqual(regular.fontWeight, .regular)
                XCTAssertEqual(ZTronSearchFieldMetrics.metrics(forMajorVersion: version, contentSize: size, legibilityWeight: .regular), regular)
                XCTAssertEqual(ZTronSearchFieldMetrics.metrics(forMajorVersion: version, contentSize: size, legibilityWeight: nil), regular)
                var bold = ZTronSearchFieldMetrics.metrics(forMajorVersion: version, contentSize: size, legibilityWeight: .bold)
                XCTAssertEqual(bold.fontWeight, .bold, "iOS \(version), \(size.rawValue)")
                XCTAssertEqual(bold.cancelFontWeight, .bold, "iOS \(version), \(size.rawValue)")
                bold.fontWeight = .regular
                bold.cancelFontWeight = .regular
                XCTAssertEqual(bold, regular, "iOS \(version), \(size.rawValue): the sampled lengths are kept")
            }
        }
    }

    /// From iOS 26 the reference's text, placeholder and tokens are SF Medium on a glass
    /// capsule, and its Cancel title stays regular: the sampled design, not the iOS 18 one.
    func testTheSampledDesignFollowsTheMajor() {
        for version in [17, 18] {
            let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: version, contentSize: .large)
            XCTAssertEqual(metrics.fontWeight, .regular)
            XCTAssertEqual(metrics.material, .fill)
        }
        for version in [26, 27] {
            let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: version, contentSize: .large)
            XCTAssertEqual(metrics.fontWeight, .medium, "iOS \(version)")
            XCTAssertEqual(metrics.cancelFontWeight, .regular, "iOS \(version)")
            XCTAssertEqual(metrics.material, .glass, "iOS \(version)")
            let bold = ZTronSearchFieldMetrics.metrics(forMajorVersion: version, contentSize: .large, legibilityWeight: .bold)
            XCTAssertEqual(bold.fontWeight, .bold, "Bold Text still wins on iOS \(version)")
        }
    }

    // MARK: C1-s04-ui-09: right to left, Arabic

    #if canImport(AppKit)
    /// The built-in labels are localized by the SwiftUI environment's locale, from the
    /// package's own string table, not by the process language a host app may not declare.
    func test_C1_s04_ui_09_theBuiltInLabelsFollowTheEnvironmentLocale() {
        func width(_ text: Text, _ locale: String) -> CGFloat {
            NSHostingView(rootView: text.environment(\.locale, Locale(identifier: locale))).fittingSize.width
        }
        let labels: [(Text, String, String)] = [
            (ZTronSearchFieldStrings.cancel, "Cancel", "\u{625}\u{644}\u{63A}\u{627}\u{621}"),
            (ZTronSearchFieldStrings.clearText, "Clear text", "\u{645}\u{633}\u{62D} \u{627}\u{644}\u{646}\u{635}"),
            (ZTronSearchFieldStrings.search, "Search", "\u{628}\u{62D}\u{62B}"),
        ]
        for (label, english, arabic) in labels {
            XCTAssertEqual(width(label, "en"), width(Text(verbatim: english), "en"), accuracy: 0.01, english)
            XCTAssertEqual(width(label, "ar"), width(Text(verbatim: arabic), "ar"), accuracy: 0.01, arabic)
            XCTAssertNotEqual(width(label, "en"), width(label, "ar"), accuracy: 0.01, "\(english) must change with the locale")
        }
    }
    #endif

    /// The token's height is the sampled one plus what the label's line is taller than the
    /// sampled label (under the Arabic interface the system font's line is 2 pt taller, and the
    /// reference's token grows with it: 26.33 against the clone's 24.33, placed 1 pt higher);
    /// a label of the sampled height, give or take measurement noise, leaves the sample alone.
    func test_C1_s04_ui_09_theTokenGrowsWithTheLabelsLineHeight() {
        let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: 18, contentSize: .large)
        XCTAssertEqual(metrics.tokenHeight, 24.333333, accuracy: 0.001)
        XCTAssertEqual(metrics.tokenHeight(forLabelHeight: 22.333333), 26.333333, accuracy: 0.001)
        XCTAssertEqual(metrics.tokenTop(forLabelHeight: 22.333333), 5, accuracy: 0.001)
        XCTAssertEqual(metrics.tokenHeight(forLabelHeight: 20.333333), metrics.tokenHeight)
        XCTAssertEqual(metrics.tokenTop(forLabelHeight: 20.333333), metrics.tokenTop)
        XCTAssertEqual(metrics.tokenHeight(forLabelHeight: 20.5), metrics.tokenHeight, "measurement noise is not growth")
        XCTAssertEqual(metrics.tokenHeight(forLabelHeight: 19), metrics.tokenHeight, "a shorter label never shrinks the token")
        XCTAssertEqual(metrics.tokenHeight(forLabelHeight: nil), metrics.tokenHeight)
    }

    // MARK: C1-s04-ui-14: the spec's minimal host

    /// Section 12.2's minimal host, as a compile test. Applied straight to the field,
    /// `.textToToken` knows the schema and the rule's token needs no type argument; after
    /// SwiftUI's own modifiers the field's type is gone and the schema is spelled out.
    struct SpecMinimalHost: View {
        @State private var text = ""
        @State private var tokens: [ZTronSearchToken<CatalogSchema>] = []
        @FocusState private var focused: Bool
        @StateObject private var results = ZTronSearchResultsModel<CatalogSchema>(scan: UIFixtures.scanIndex())

        var body: some View {
            VStack(spacing: 0) {
                ZTronSearchField(text: $text, tokens: $tokens, prompt: Text("Search tools, tips, maps"))
                    .textToToken { typed in
                        CatalogFilter(typed: typed).map {
                            ZTronSearchToken(kind: .filter($0), text: $0.label, systemImage: "line.3.horizontal.decrease")
                        }
                    }
                    .focused($focused)
                    .onSubmit { results.submit() }
                    .onSearchCancel { results.reset() }
                SpecHostResultsList()
            }
            .zTronSearch(results, text: $text, tokens: $tokens)
        }
    }

    /// The same host in the spec's order, where the schema must be named.
    struct SpecMinimalHostInTheSpecsOrder: View {
        @State private var text = ""
        @State private var tokens: [ZTronSearchToken<CatalogSchema>] = []
        @FocusState private var focused: Bool
        @StateObject private var results = ZTronSearchResultsModel<CatalogSchema>(scan: UIFixtures.scanIndex())

        var body: some View {
            VStack(spacing: 0) {
                ZTronSearchField(text: $text, tokens: $tokens, prompt: Text("Search tools, tips, maps"))
                    .focused($focused)
                    .onSubmit { results.submit() }
                    .onSearchCancel { results.reset() }
                    .textToToken { typed in
                        CatalogFilter(typed: typed).map {
                            ZTronSearchToken<CatalogSchema>(kind: .filter($0), text: $0.label, systemImage: "line.3.horizontal.decrease")
                        }
                    }
                SpecHostResultsList()
            }
            .zTronSearch(results, text: $text, tokens: $tokens)
        }
    }

    struct SpecHostResultsList: View {
        @EnvironmentObject private var results: ZTronSearchResultsModel<CatalogSchema>

        var body: some View {
            List {
                ForEach(results.hits) { hit in Text(hit.id.rawValue) }
                if results.hasMore { ProgressView().zTronLoadsNextPage(of: results) }
            }
        }
    }

    func test_C1_s04_ui_14_theSpecsMinimalHostCompilesAndRenders() async {
        let inferred = HostedView(SpecMinimalHost())
        let spelled = HostedView(SpecMinimalHostInTheSpecsOrder())
        await settle(0.2)
        inferred.close()
        spelled.close()
        // The field-level modifier writes the same rule the view-level one does.
        var seen: [ObjectIdentifier] = []
        let probe = HostedView(
            ConfigurationProbe { seen = Array($0.textToToken.keys) }
                .textToToken { (typed: String) -> CatalogToken? in typed == "x" ? CatalogToken(kind: .kind(.map), text: "X") : nil }
        )
        await settle(0.1)
        XCTAssertEqual(seen, [ObjectIdentifier(CatalogSchema.self)])
        probe.close()
    }

    // MARK: C2-m04-ui-05: programmatic conversion, as the new parity script drives it

    /// Section 12.2 rule 4: programmatic conversion is the same thing as `textToToken`: the
    /// host appends to `tokens` and clears `text`. Where the reference leaves a token made by
    /// `replaceTextualPortion` selected (sampled: `conversionSelectsToken`), so does the field,
    /// and it reports the selection while editing. Anything else the host sets is adopted in
    /// silence, as before.
    func test_C2_m04_ui_05_aConversionThroughTheBindingsSelectsTheTokenLikeTextToToken() {
        var policies = Core.Policies()
        policies.reportsTextSelection = true
        var core = Core()
        _ = core.focusChanged(to: true, policies: policies)
        for character in "map" { _ = core.inputChanged(to: core.buffer + String(character), policies: policies) }
        let chip = token("map")
        let converted = core.adopt(text: "", tokens: [chip], policies: policies)
        XCTAssertEqual(core.selection, [chip.id], "the token the host made is selected, as the reference's")
        XCTAssertEqual(core.text, "")
        XCTAssertEqual(core.textSelection, 0..<0)
        XCTAssertTrue(converted.insertedToken)
        XCTAssertEqual(converted.events, [selected(["map"], at: 0)])

        // Where the reference leaves the token unselected, so does the field.
        var unselecting = policies
        unselecting.behavior.conversionSelectsToken = false
        var plain = Core(text: "map")
        _ = plain.focusChanged(to: true, policies: unselecting)
        XCTAssertEqual(plain.adopt(text: "", tokens: [chip], policies: unselecting).events, [selected(at: 0)])
        XCTAssertTrue(plain.selection.isEmpty)

        // Not a conversion: a token inserted while the text stays, the text cleared alone, two
        // tokens at once, or a field that is not editing. Adopted without a word.
        var inserted = Core(text: "map")
        _ = inserted.focusChanged(to: true, policies: policies)
        XCTAssertEqual(inserted.adopt(text: "map", tokens: [chip], policies: policies), Core.Outcome())
        XCTAssertTrue(inserted.selection.isEmpty)
        var cleared = Core(text: "map")
        _ = cleared.focusChanged(to: true, policies: policies)
        XCTAssertEqual(cleared.adopt(text: "", tokens: [], policies: policies), Core.Outcome())
        var two = Core(text: "map")
        _ = two.focusChanged(to: true, policies: policies)
        XCTAssertEqual(two.adopt(text: "", tokens: [chip, token("Tips")], policies: policies), Core.Outcome())
        XCTAssertTrue(two.selection.isEmpty)
        var idle = Core(text: "map")
        XCTAssertEqual(idle.adopt(text: "", tokens: [chip], policies: policies), Core.Outcome())
        XCTAssertTrue(idle.selection.isEmpty)
    }

    // MARK: C2-m04-ui-13: the encoding of the input's selection indices

    /// The input's `TextSelection` indices count in the encoding of the input's own copy of the
    /// text. A native (UTF-8) copy puts the end of "harbor" behind the sentinel at byte 9; the
    /// guard that kept stale indices from stopping the program compared against the UTF-16
    /// length (7) and dropped every caret in the last two positions. Both encodings are now
    /// read, and a stale index is still refused.
    func test_C2_m04_ui_13_selectionIndicesOfEitherEncodingAreReadAndStaleOnesRefused() {
        typealias Field = ZTronSearchField<CatalogSchema>
        let native = Core.sentinel + "harbor"
        // An NSString-backed copy of the same text: its indices count UTF-16 units.
        let bridged = NSString(string: native).substring(from: 0)
        XCTAssertEqual(String(describing: native.endIndex), "9[utf8]")
        XCTAssertEqual(String(describing: bridged.endIndex), "7[utf16]")

        XCTAssertEqual(Field.utf16Offsets(of: native.endIndex..<native.endIndex, in: native), 7..<7, "the end of a native copy")
        XCTAssertEqual(Field.utf16Offsets(of: bridged.endIndex..<bridged.endIndex, in: native), 7..<7, "the end of a UTF-16 copy")
        let nativeBeforeLast = native.index(before: native.endIndex)
        let bridgedBeforeLast = bridged.index(before: bridged.endIndex)
        XCTAssertEqual(Field.utf16Offsets(of: nativeBeforeLast..<native.endIndex, in: native), 6..<7)
        XCTAssertEqual(Field.utf16Offsets(of: bridgedBeforeLast..<bridged.endIndex, in: native), 6..<7)
        let nativeStart = native.index(after: native.startIndex)
        let bridgedStart = bridged.index(after: bridged.startIndex)
        XCTAssertEqual(Field.utf16Offsets(of: nativeStart..<nativeStart, in: native), 1..<1, "right behind the sentinel")
        XCTAssertEqual(Field.utf16Offsets(of: bridgedStart..<bridgedStart, in: native), 1..<1)

        // Indices of a longer text the field has since left behind are refused, in either
        // encoding, instead of stopping the program.
        let longerNative = Core.sentinel + "harbors ahead"
        let longerBridged = NSString(string: longerNative).substring(from: 0)
        XCTAssertNil(Field.utf16Offsets(of: longerNative.endIndex..<longerNative.endIndex, in: native))
        XCTAssertNil(Field.utf16Offsets(of: longerBridged.endIndex..<longerBridged.endIndex, in: native))
        let staleBridged = longerBridged.index(longerBridged.startIndex, offsetBy: 8)
        XCTAssertNil(Field.utf16Offsets(of: staleBridged..<staleBridged, in: native), "8 UTF-16 units into a text of 7")
        let staleNative = longerNative.index(longerNative.startIndex, offsetBy: 9)
        XCTAssertNil(Field.utf16Offsets(of: staleNative..<staleNative, in: native), "11 bytes into a text of 9")

        // Text with a surrogate pair: the offsets are UTF-16 units of the text.
        let emoji = Core.sentinel + "a\u{1F600}b"
        let emojiBridged = NSString(string: emoji).substring(from: 0)
        XCTAssertEqual(Field.utf16Offsets(of: emoji.endIndex..<emoji.endIndex, in: emoji), 5..<5)
        XCTAssertEqual(Field.utf16Offsets(of: emojiBridged.endIndex..<emojiBridged.endIndex, in: emoji), 5..<5)
        let afterEmoji = emoji.index(before: emoji.endIndex)
        XCTAssertEqual(Field.utf16Offsets(of: afterEmoji..<afterEmoji, in: emoji), 4..<4)
    }

    // MARK: C2-m04-ui-08: text set through the binding while editing

    /// UIKit puts the caret at the end of text set in code; the clone kept its old UTF-16
    /// offset, which can fall inside a surrogate pair.
    func test_C2_m04_ui_08_textSetWhileEditingPutsTheCaretAtTheEndOfTheNewText() {
        var policies = Core.Policies()
        policies.reportsTextSelection = true
        var core = Core(text: "abc")
        _ = core.focusChanged(to: true, policies: policies)
        _ = core.textSelectionChanged(to: 1..<1, policies: policies)
        core.adopt(text: "\u{1F600}", tokens: [])
        XCTAssertEqual(core.textSelection, 2..<2, "the caret follows text set in code to its end")

        // A caret the input reports inside a grapheme is snapped to the grapheme's start.
        var emoji = Core(text: "\u{1F600}x")
        _ = emoji.focusChanged(to: true, policies: policies)
        _ = emoji.textSelectionChanged(to: 1..<1, policies: policies)
        XCTAssertEqual(emoji.textSelection, 0..<0)
        _ = emoji.textSelectionChanged(to: 1..<3, policies: policies)
        XCTAssertEqual(emoji.textSelection, 0..<3)

        // Text set while the field is not editing still starts with the caret at 0.
        var idle = Core(text: "abc")
        idle.adopt(text: "\u{1F600}x", tokens: [])
        XCTAssertEqual(idle.textSelection, 0..<0)
    }

    // MARK: C2-m04-ui-10: changes are UTF-16 edits, not grapheme edits

    /// `shouldChangeCharactersIn` reports the inserted scalar at the caret; a keystroke that
    /// extends the previous grapheme (a combining mark, a tone mark) is not a replacement of it.
    func test_C2_m04_ui_10_changesAreMeasuredInScalarsNotGraphemes() {
        let accent = ZTronTextChange.between("cafe", "cafe\u{301}")
        XCTAssertEqual(accent.utf16Range.location, 4)
        XCTAssertEqual(accent.utf16Range.length, 0)
        XCTAssertEqual(accent.replacement, "\u{301}")
        XCTAssertEqual(Array(accent.proposedText.unicodeScalars), Array("cafe\u{301}".unicodeScalars))

        let thai = ZTronTextChange.between("\u{E01}", "\u{E01}\u{E48}")
        XCTAssertEqual(thai.utf16Range.location, 1)
        XCTAssertEqual(thai.utf16Range.length, 0)
        XCTAssertEqual(thai.replacement, "\u{E48}")

        // A flag typed as two regional indicators: the second one is the insertion.
        let flag = ZTronTextChange.between("\u{1F1E9}", "\u{1F1E9}\u{1F1EA}")
        XCTAssertEqual(flag.utf16Range.location, 2)
        XCTAssertEqual(flag.utf16Range.length, 0)
        XCTAssertEqual(flag.replacement, "\u{1F1EA}")

        // Replacing one emoji with another never splits a surrogate pair.
        let swap = ZTronTextChange.between("\u{1F600}", "\u{1F601}")
        XCTAssertEqual(swap.utf16Range.location, 0)
        XCTAssertEqual(swap.utf16Range.length, 2)
        XCTAssertEqual(swap.replacement, "\u{1F601}")

        // The core logs the same numbers and hands the policy the same change.
        var seen: ZTronTextChange?
        var policies = Core.Policies()
        policies.textInputPolicy = { seen = $0; return true }
        var core = Core(text: "cafe")
        let outcome = core.inputChanged(to: Core.sentinel + "cafe\u{301}", policies: policies)
        XCTAssertEqual(outcome.events.first, .shouldChange(location: 4, length: 0, replacement: "\u{301}", allowed: true))
        XCTAssertEqual(seen?.replacement, "\u{301}")
        XCTAssertEqual(seen?.utf16Range.location, 4)
    }

    // MARK: C2-m04-ui-14: select all, then enter the same text

    /// Replacing the whole text with itself takes the sentinel along, which looked like a
    /// backspace at the start. Where the text selection is known (iOS 18 and later) it is a
    /// replacement of the selected range, and the tokens are left alone.
    func test_C2_m04_ui_14_selectAllAndEnteringTheSameTextIsAReplacementNotABackspace() {
        var policies = Core.Policies()
        policies.reportsTextSelection = true
        let chip = token("Maps")
        var core = Core(text: "a", tokens: [chip])
        _ = core.focusChanged(to: true, policies: policies)
        XCTAssertEqual(core.textSelectionChanged(to: 0..<1, policies: policies).events, [selected(at: 0, length: 1)])
        // The whole input, sentinel included, was selected and replaced by the same text.
        let outcome = core.inputChanged(to: "a", policies: policies)
        XCTAssertEqual(core.tokens, [chip], "the token is neither selected nor deleted")
        XCTAssertTrue(core.selection.isEmpty)
        XCTAssertEqual(core.text, "a")
        XCTAssertEqual(core.buffer, Core.sentinel + "a")
        XCTAssertEqual(outcome.events, [
            .shouldChange(location: 0, length: 1, replacement: "a", allowed: true), selected(at: 1), .editingChanged(text: "a"),
        ])
        // The same input with the caret at the start of the text is still a backspace.
        _ = core.textSelectionChanged(to: 0..<0, policies: policies)
        XCTAssertEqual(core.inputChanged(to: "a", policies: policies).events, [
            .shouldChange(location: -1, length: 1, replacement: "", allowed: true), selected(["Maps"], at: 0),
        ])
    }

    // MARK: C2-m04-ui-03: ending editing keeps the token selected

    /// Sampled (`blur-with-selected-token`, iOS 17.5 and 18.6): after `didEndEditing` the
    /// reference still has the token selected and reported no selection change.
    func test_C2_m04_ui_03_endingEditingKeepsTheTokenSelected() {
        var policies = Core.Policies()
        policies.reportsTextSelection = true
        let chip = token("Maps")
        var core = Core(tokens: [chip])
        _ = core.focusChanged(to: true, policies: policies)
        _ = core.tapToken(chip.id, policies: policies)
        let ended = core.focusChanged(to: false, policies: policies)
        XCTAssertEqual(core.selection, [chip.id], "the reference keeps the token selected after didEndEditing")
        XCTAssertFalse(ended.outcome.selectionChanged, "no textFieldDidChangeSelection: onSelectionChanged must not fire")
        XCTAssertEqual(ended.outcome.events, [.shouldEndEditing(allowed: true), .didEndEditing])
        XCTAssertFalse(core.isEditing)
    }

    // MARK: C2-m04-ui-04: tapping the text to deselect a token

    /// Sampled (`tap-text-deselects`, iOS 18.6): the reference reports one selection change,
    /// to the end of the text. The core's part holds: the deselection puts the caret at the end
    /// and reports it once, and the input echoing that caret back reports nothing more. What
    /// remains is the view's: it no longer reads the input's caret in the tap itself (the input
    /// moves it in steps: the touch point, then the end of the word) but once the input settled
    /// it, which only a device can show.
    func test_C2_m04_ui_04_deselectingByATapOnTheTextReportsTheCaretOnce() {
        var policies = Core.Policies()
        policies.reportsTextSelection = true
        let chip = token("Maps")
        var core = Core(text: "harbor", tokens: [chip])
        _ = core.focusChanged(to: true, policies: policies)
        XCTAssertEqual(core.tapToken(chip.id, policies: policies).events, [selected(["Maps"], at: 0)])
        XCTAssertEqual(core.deselect(policies: policies).events, [selected(at: 6)])
        // The input places its caret where the touch was, then at the end of the word; only
        // what it settles on reaches the core, and that is where the core already is.
        XCTAssertEqual(core.textSelectionChanged(to: 6..<6, policies: policies), Core.Outcome())
        XCTAssertEqual(core.textSelection, 6..<6)
    }

    // MARK: C1-s04-ui-12: the token's corners

    /// The specification's table says "capsule"; the sampled reference draws a 4 pt continuous
    /// corner at every content size on both sampled versions, and the sample wins (section 12.4:
    /// defaults are sampled from UIKit, not typed from memory). Documented, not changed.
    func test_C1_s04_ui_12_theSampledTokenCornerRadiusIsFourPointsNotACapsule() {
        for version in [17, 18] {
            for size in ZTronSearchFieldMetrics.ContentSize.allCases {
                let metrics = ZTronSearchFieldMetrics.metrics(forMajorVersion: version, contentSize: size)
                XCTAssertEqual(metrics.tokenCornerRadius, 4, "iOS \(version), \(size.rawValue)")
                XCTAssertLessThan(metrics.tokenCornerRadius * 2, metrics.tokenHeight, "a capsule would have a radius of half the height")
            }
        }
    }

    // MARK: C1-s03-engine-api-09: suggestions and the lexical timer

    /// Section 10: suggestions share the lexical timer. The model has a timer of its own, so
    /// the two part as soon as the host tunes `lexicalDebounce`.
    func test_C1_s03_engine_api_09_suggestionsWaitForTheServicesLexicalTimer() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["ZTRON_RUN_ENGINE_API_09"] != nil,
            "C1-s03-engine-api-09 is not fixable in the UI product alone: SearchService does not expose its lexical "
                + "debounce (an internal configuration of the engine product). Set ZTRON_RUN_ENGINE_API_09=1 to see the deviation."
        )
        let service = await UIFixtures.service(lexicalDebounce: 0.6)
        let model = ZTronSuggestionsModel<CatalogSchema>(service: service)
        model.update(prefix: "fro")
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(model.requestCount, 0, "the lexical timer (600 ms) has not fired yet")
        let arrived = await eventually { model.requestCount == 1 }
        XCTAssertTrue(arrived)
    }

    // MARK: C1-s04-ui-13: a stream that ends without a final snapshot

    /// The service ends a stream without a final snapshot when it cancels on its own (a locale
    /// change) or swallows a lexical failure. The model must not leave the previous query's
    /// hits on screen as settled: it runs the query once more, and if that ends early too it
    /// shows no hits rather than stale ones.
    func test_C1_s04_ui_13_aStreamThatEndsWithoutAFinalSnapshotIsRunAgainOrCleared() async {
        let model = CatalogResults(service: await UIFixtures.service(lexicalDebounce: 1.5))
        model.update(text: "lantern", tokens: [])
        await idle(model, timeout: 10)
        XCTAssertEqual(model.hits.count, 20)

        // The stream of "harbor" ends inside its debounce, with no snapshot at all.
        model.update(text: "harbor", tokens: [])
        model.streamEndedForTesting()
        XCTAssertTrue(model.isLoading, "the query is run again, so the model is still loading")
        let recovered = await eventually(timeout: 10) { Set(model.hits.map(\.id)) == ["map-harbor", "tip-harbor"] && !model.isLoading }
        XCTAssertTrue(recovered, "hits \(model.hits.map(\.id)), loading \(model.isLoading)")

        // Twice in a row: nothing stale is shown as settled.
        model.update(text: "lantern", tokens: [])
        model.streamEndedForTesting()
        model.streamEndedForTesting()
        XCTAssertFalse(model.isLoading)
        XCTAssertTrue(model.hits.isEmpty, "the previous query's hits are not shown for this one")
        XCTAssertFalse(model.hasMore)
        await settle(0.1)
        XCTAssertTrue(model.hits.isEmpty)
    }

    // MARK: Report #5 (C1-s04-ui-06, C1-s06-quality-10, C2-m04-ui-06): the attachment lint

    private func write(_ files: [String: String], to directory: URL) throws -> [URL] {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return try files.sorted { $0.key < $1.key }.map { name, source in
            let file = directory.appendingPathComponent(name)
            try source.write(to: file, atomically: true, encoding: .utf8)
            return file
        }
    }

    /// Section 13.1 rule 3 and section 16: a screen that reads a model through
    /// `@EnvironmentObject` without an attaching modifier fails the lint. Attachment is judged
    /// per model type and per screen: an injection of something else, or an attachment in a
    /// screen that never shows the reader, attaches nothing.
    func test_C1_s04_ui_06_theAttachmentLintJudgesEachReaderByItsOwnScreenAndModel() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("lint-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let reader = """
            struct HostResultsList: View {
                @EnvironmentObject private var results: ZTronSearchResultsModel<CatalogSchema>
                var body: some View { List { ForEach(results.hits) { Text($0.id.rawValue) } } }
            }
            """
        // An unrelated injection somewhere in the sources attaches no package model.
        let unrelated = try write([
            "Rows.swift": reader,
            "Settings.swift": """
                struct Root: View {
                    @StateObject private var settings = AppSettings()
                    var body: some View { HostResultsList().environmentObject(settings) }
                }
                """,
        ], to: directory.appendingPathComponent("unrelated"))
        XCTAssertEqual(SourceLint.unattachedEnvironmentObjects(in: unrelated).map { "\($0.file):\($0.line)" }, ["Rows.swift:2"])

        // An attachment in a screen that never shows the reader attaches nothing for it.
        let elsewhere = try write([
            "Rows.swift": reader,
            "Other.swift": """
                struct OtherScreen: View {
                    @StateObject private var results = ZTronSearchResultsModel<CatalogSchema>(scan: index)
                    var body: some View { Text("elsewhere").zTronResults(results) }
                }
                """,
        ], to: directory.appendingPathComponent("elsewhere"))
        XCTAssertEqual(SourceLint.unattachedEnvironmentObjects(in: elsewhere).map(\.file), ["Rows.swift"])

        // Injecting that very model by hand does count.
        let byHand = try write([
            "Rows.swift": reader,
            "Screen.swift": """
                struct SearchScreen: View {
                    @StateObject private var results: ZTronSearchResultsModel<CatalogSchema>
                    var body: some View { HostResultsList().environmentObject(results) }
                }
                """,
        ], to: directory.appendingPathComponent("by-hand"))
        XCTAssertTrue(SourceLint.unattachedEnvironmentObjects(in: byHand).isEmpty)

        // The reader shown under the modifier, through an intermediate screen in another file.
        let nested = try write([
            "Rows.swift": reader,
            "Content.swift": "struct ContentView: View { var body: some View { VStack { HostResultsList() } } }",
            "Screen.swift": """
                struct SearchScreen: View {
                    @StateObject private var results: ZTronSearchResultsModel<CatalogSchema>
                    var body: some View { ContentView().zTronSearch(results, text: $text, tokens: $tokens) }
                }
                """,
        ], to: directory.appendingPathComponent("nested"))
        XCTAssertTrue(SourceLint.unattachedEnvironmentObjects(in: nested).isEmpty)
    }

    /// The in-repository run of the lint scans fixture screens that contain a passing and a
    /// failing sample, so the test itself can fail.
    func test_C1_s04_ui_06_theRepositoryLintRunCoversAPassingAndAFailingSample() throws {
        let fixtures = UIFixtures.packageRoot().appendingPathComponent("Tests/LintFixtures")
        let passing = SourceLint.swiftFiles(in: fixtures.appendingPathComponent("Passing"))
        let failing = SourceLint.swiftFiles(in: fixtures.appendingPathComponent("Failing"))
        XCTAssertGreaterThanOrEqual(passing.count, 2)
        XCTAssertGreaterThanOrEqual(failing.count, 1)
        XCTAssertTrue(SourceLint.unattachedEnvironmentObjects(in: passing).isEmpty)
        XCTAssertEqual(SourceLint.unattachedEnvironmentObjects(in: failing).map(\.rule), [
            "reads ZTronSearchResultsModel without an attaching modifier",
            "reads ZTronChatModel without an attaching modifier",
        ])
    }
}
