# UI product fixes — findings of the verification of `cee4620`

Worktree branch `worktree-agent-a098da8ddba863444`, based on `1473763`. Every finding followed
the same protocol: confirm the defect in the code, write the smallest test that demonstrates it,
run it against the unfixed code and keep the failure, design the fix in steps, implement step by
step, prove it. The tests are in `Tests/ZTronSearchEngineUITests/Findings_UITests.swift` (one
method per finding, named after the id) and, for the parity host, in
`ParityHost/Tests/ZTronSearchEngineUIParityTests/FindingsParityTests.swift`.

Where a test could not fail on the audited code because the API it exercises did not exist, the
compiler's refusal is the "before" (quoted); where a finding is a documentation matter or a
device-only behaviour, the table says so. The "before" runs of the view-level and index tests
were made on an export (`git archive 1473763`) of the audited tree in the scratchpad, not on the
main checkout, which was never touched.

Machine: shared; load averages between 19 and 280 while this ran (`uptime` is quoted next to the
timings). No budget, tolerance or assertion was loosened.

Totals after the fixes of the first list: `swift build` zero warnings; `swift test --filter
ZTronSearchEngineUITests` `Executed 81 tests, with 1 test skipped and 0 failures` (61 before; the
skipped one is C1-s03-engine-api-09, see below); the whole `swift test`: 68 + 81 + 279 + 172 =
600 tests, 0 failures (load 237 at the start). The parity package: see "Parity package" below.

Totals after the second list (the D entries, further down): `swift build` zero warnings; the UI
target `Executed 106 tests, with 1 test skipped and 0 failures`; the whole `swift test`:
68 + 106 + 279 + 172 = 625 tests, 0 failures (load 8–59). The parity package: see "Parity
package, second list" at the end.

## Status table

| finding | severity | test method | failed before? | fix steps | passes after? | full target | device-only remainder | status |
|---|---|---|---|---|---|---|---|---|
| Report #7 (C1-s03-engine-api-08, C1-s04-ui-05, C2-m04-ui-02) | medium | `test_C2_m04_ui_02_pageSizeChangeRestartsTheSearchAndSurvivesReset` | yes (4 failures) | 3 | yes | 80/0 | none | fixed |
| Report #16 (C1-s04-ui-04, C2-m04-ui-09) | medium | `test_C1_s04_ui_04_smartPunctuationIsUndoneOnlyInTheTypedRange` | yes (5 failures) | 2 | yes | 80/0 | none | fixed |
| Report #18 (C1-s04-ui-10, C2-m04-ui-07) | medium | `test_C1_s04_ui_10_focusArrivingOnItsOwnRunsTheEditingPolicy` (core), `test_C1_s04_ui_10_theHostsFocusBindingBeginsEditingUnderAnEditingPolicy` (view, key window) | yes (core 4 failures; view 4 failures on the audited export) | 3 | yes | 80/0 | the software keyboard's own focus path | fixed |
| C1-s04-ui-03 | medium | `test_C1_s04_ui_03_theHostOverridesTheReturnKey` | n.a.: `cannot find type 'ZTronReturnKey' in scope`, `has no member 'searchReturnKey'` | 3 | yes | 80/0 | the key's label on a keyboard | fixed |
| C1-s04-ui-07 | medium | `test_C1_s04_ui_07_boldTextAppliesTheWeightAndKeepsTheSampledGeometry` | n.a.: `extra argument 'legibilityWeight' in call`, `has no member 'fontWeight'` | 3 | yes | 80/0 | Bold Text geometry needs a Bold Text sample (simulator with Bold Text on; sampler and generator are the parity agent's) | partial |
| C1-s04-ui-09 (with C2-m04-ui-12) | medium | `test_C1_s04_ui_09_theBuiltInLabelsFollowTheEnvironmentLocale`, `test_C1_s04_ui_09_theTokenGrowsWithTheLabelsLineHeight`; parity: `test_C1_s04_ui_09_thePackageBundleCarriesTheArabicLabels` | n.a.: `type 'ZTronSearchFieldStrings' has no member 'cancel'`, `cannot call value of non-function type 'CGFloat'` (`tokenHeight(forLabelHeight:)`) | 4 | yes | 80/0 | the Arabic labels and the token height on an Arabic simulator (RTL cells) | partial |
| C2-m04-ui-08 | medium | `test_C2_m04_ui_08_textSetWhileEditingPutsTheCaretAtTheEndOfTheNewText` | yes (3 failures) | 2 | yes | 80/0 | whether SwiftUI honours the pushed caret | fixed |
| C2-m04-ui-10 | low | `test_C2_m04_ui_10_changesAreMeasuredInScalarsNotGraphemes` | yes (12 failures) | 1 | yes | 80/0 | none | fixed |
| C2-m04-ui-14 | low | `test_C2_m04_ui_14_selectAllAndEnteringTheSameTextIsAReplacementNotABackspace` | yes (3 failures) | 2 | yes | 80/0 | below iOS 18 (no text selection) the case stays a backspace | fixed (iOS 18+) |
| C2-m04-ui-03 | low | `test_C2_m04_ui_03_endingEditingKeepsTheTokenSelected` | yes (2 failures) | 2 | yes | 80/0 | re-sample `blur-with-selected-token` | fixed |
| C2-m04-ui-04 | low | `test_C2_m04_ui_04_deselectingByATapOnTheTextReportsTheCaretOnce` | n.a.: the core's part held already; the extra reports come from the view's early read of the input's caret | 1 | yes | 80/0 | re-sample `tap-text-deselects` on iOS 18 | fixed in the view, device check pending |
| C1-s03-engine-api-09 | low | `test_C1_s03_engine_api_09_suggestionsWaitForTheServicesLexicalTimer` (skipped unless `ZTRON_RUN_ENGINE_API_09=1`) | yes (1 failure when run) | designed, not implemented | no (skipped) | 80/0 | — | not fixable here: needs the engine product |
| C1-s04-ui-13 | low | `test_C1_s04_ui_13_aStreamThatEndsWithoutAFinalSnapshotIsRunAgainOrCleared` | yes (3 failures) | 2 | yes | 80/0 | none | fixed |
| C1-s04-ui-12 | low | `test_C1_s04_ui_12_theSampledTokenCornerRadiusIsFourPointsNotACapsule` | n.a.: documentation; the sample says 4 pt | 0 | yes | 80/0 | none | documented, no change |
| C1-s04-ui-14 | low | `test_C1_s04_ui_14_theSpecsMinimalHostCompilesAndRenders` | n.a.: `generic parameter 'Schema' could not be inferred` | 2 | yes | 80/0 | none | fixed (overload); the spec's order still needs the schema spelled |
| Report #5 (C1-s04-ui-06, C1-s06-quality-10, C2-m04-ui-06) | medium | `test_C1_s04_ui_06_theAttachmentLintJudgesEachReaderByItsOwnScreenAndModel`, `test_C1_s04_ui_06_theRepositoryLintRunCoversAPassingAndAFailingSample` | yes (2 + 1 failures) | 3 | yes | 80/0 | none | fixed |
| C2-m04-ui-11 | low | parity `test_C2_m04_ui_11_aCellThatComparedAndFailedStaysAFailureWhenItsKeysWereNotDelivered` | n.a.: the decision was inline in `compare`; extracted first | 2 | see parity package | see parity package | a matrix run with the new session | fixed |
| C1-s04-ui-08 | low | parity `test_C1_s04_ui_08_theReferencesGlyphIsRecordedOnlyWhileItIsVisible` | n.a.: `isVisible` was private; made internal first | 1 | see parity package | see parity package | the accessibility-tree side (the reference still exposes the hidden glyph) | fixed (metrics); a11y remainder noted |
| C2-m04-ui-05 | medium | parity `test_C2_m04_ui_05_*` (5 methods) and `test_C2_m04_ui_05_aConversionThroughTheBindingsSelectsTheTokenLikeTextToToken` (core) | n.a.: new scripts and checks | 6 | see parity package | see parity package | the four new scripts must be run on a simulator | fixed (added); unrun on a device |
| Report #23 (C1-s04-ui-11, C2-m04-ui-12) | low | — (README) | n.a. | 1 | — | — | none | fixed |
| C2-m04-ui-13 | low | `test_C2_m04_ui_13_selectionIndicesOfEitherEncodingAreReadAndStaleOnesRefused` | yes (4 failures on the audited export) | 1 | yes | 80/0 | which encoding iOS 18 hands over (either now works) | fixed |

"80/0" is `swift test --filter ZTronSearchEngineUITests` on the fixed tree: `Executed 80 tests, with 1 test skipped and 0 failures`.

## Per-finding sections

### Report #7 — page size (C1-s03-engine-api-08, C1-s04-ui-05, C2-m04-ui-02)

Confirmed: `pageSize`'s setter wrote `query.limit` of the query in flight; every snapshot of the
stream carried the old limit and failed `snapshot.query == query`; `update` with the same text
returned early; `reset()` built `SearchQuery(text: "")` with the default limit.

Before (load 148):
```
Findings_UITests.swift:42: error: ... XCTAssertTrue failed - 20 hits after the page size changed to 5
Findings_UITests.swift:50: error: ... XCTAssertEqual failed: ("[lantern-02, ... lantern-04]") is not equal to ("[map-harbor, tip-harbor]") - the in-flight query's snapshots were dropped
Findings_UITests.swift:55: error: ... XCTAssertEqual failed: ("20") is not equal to ("7") - reset() went back to the default page size
Findings_UITests.swift:58: error: ... XCTAssertEqual failed: ("20") is not equal to ("7")
```

Steps:
1. `ZTronSearchResultsModel.swift`: store the configured size apart from the query (`pageLimit`),
   with the last trigger (`trigger`) and whether a query was started (`hasStarted`). Why: the size
   must survive `reset()` and a restart. Check: builds.
2. `pageSize`: get `pageLimit`; set clamps, stores, and when a query was started runs the current
   query again at the new size with the same trigger. Why: a stream's snapshots carry the limit
   they were started with; only a new stream publishes at the new size. Check: parts 1 and 2 of
   the test.
3. `update` takes `pageLimit`; `start` records trigger and `hasStarted`; `reset()` keeps
   `pageLimit` and clears `hasStarted`. Check: part 3; `ResultsModelTests` unchanged and green.

After: `test_C2_m04_ui_02_pageSizeChangeRestartsTheSearchAndSurvivesReset passed (0.149 seconds)`.
Regressions: none (`ResultsModelTests` 12/0). Files: `ZTronSearchResultsModel.swift`.

### Report #16 — smart punctuation (C1-s04-ui-04, C2-m04-ui-09)

Confirmed: `plain()` ran over the whole proposed text on every input change.

Before:
```
Findings_UITests.swift:69: error: ... XCTAssertEqual failed: ("it'sx") is not equal to ("it’sx") - the apostrophe the host set is kept
Findings_UITests.swift:70: error: ... ("[shouldChange(location: 2, length: 2, replacement: "\'sx", allowed: true), editingChanged(text: "it\'sx")]") is not equal to ("[shouldChange(location: 4, length: 0, replacement: "x", allowed: true), editingChanged(text: "it’sx")]")
Findings_UITests.swift:84: error: ... ("shouldChange(location: 2, length: 0, replacement: "-", ...)") is not equal to ("shouldChange(location: 1, length: 1, replacement: "--", ...)")
Findings_UITests.swift:89: error: ... ("„x"") is not equal to (""x"")
Findings_UITests.swift:92: error: ... ("«x»") is not equal to (""x"")
```

Steps:
1. `ZTronSearchFieldCore.inputChanged`: diff the old text against the stripped input, map
   `plain()` over the change's replacement only, rebuild the change if it mapped. Why: the
   keyboard substitutes in the typed range; the reference (substitution off) keeps everything
   else. Check: the test; `testSmartQuotesAndDashesAreUndone` (a whole insertion) still passes.
2. `plain()`: add the low-9 quotes (U+201A, U+201E) and the guillemets (U+00AB, U+00BB), which
   the German/Polish and French keyboards substitute (C2-m04-ui-09's half-substitution). Check:
   the German and French parts of the test.

Choice where spec and sample are silent: a pasted or long-pressed typographic character inside the
edited range is still mapped (the field cannot tell a substitution from a pick), and an em dash
still becomes two hyphens; what was already in the text is now left alone. Documented in the code.

After: `passed (0.001 seconds)`. Regressions: none. Files: `ZTronSearchFieldCore.swift`.

### Report #18 — editing policy and the host's focus binding (C1-s04-ui-10, C2-m04-ui-07)

Confirmed in the code and at run time: with a policy set the inner `TextField` was `.disabled`
while idle, only the tap gate asked the policy and enabled it; the host's `.focused` binding
reached a disabled control. On the audited export, in a key window on macOS (which does drive
SwiftUI focus; a control test without a policy began editing):
```
OldTree_Findings.swift:72: error: ... XCTAssertTrue failed - the host's focus binding must begin editing; events []
OldTree_Findings.swift:73: error: ... XCTAssertEqual failed: ("[]") is not equal to ("[shouldBeginEditing(allowed: true), didBeginEditing]")
OldTree_Findings.swift:74: error: ... XCTAssertTrue failed
OldTree_Findings.swift:82: error: ... XCTAssertEqual failed: ("[]") is not equal to ("[shouldBeginEditing(allowed: false)]")
```
Core, on the audited tree:
```
Findings_UITests.swift:104: error: ... XCTAssertFalse failed - a denied begin request must not begin editing
Findings_UITests.swift:105: error: ... ("[didBeginEditing]") is not equal to ("[shouldBeginEditing(allowed: false)]")
Findings_UITests.swift:106: error: ... XCTAssertTrue failed - the inner input gives the focus back
Findings_UITests.swift:114: error: ... ("[didChangeSelection(... 6 ...), didBeginEditing]") is not equal to ("[shouldBeginEditing(allowed: true), didChangeSelection(... 6 ...), didBeginEditing]")
```

Steps:
1. Core `focusChanged(to:policies:beginRequested:)`: a new parameter, `false` by default. Focus
   that was not requested through the gate is put to the policy by the core, which logs
   `shouldBeginEditing` and, on a denial, begins nothing and asks for the focus back
   (`resignsFocus`). Why: `becomeFirstResponder` asks `textFieldShouldBeginEditing`. Check: the
   core test.
2. `SearchFieldCoreTests`: the calls that model the tap gate pass `beginRequested: true` (the
   gate asked first). Check: the core tests pass unchanged otherwise.
3. View: the inner input is never disabled for the policy (`.disabled(!isEnabled)`); `allowsInput`
   is gone; `focusChanged(to:)` hands `beginRequested` to the core instead of logging the request
   itself; `requestFocus` (taps) still asks first, so a tap denial shows no focus flicker. Check:
   the key-window test, both halves.

After: core `passed (0.001 seconds)`; view `test_C1_s04_ui_10_theHostsFocusBindingBeginsEditingUnderAnEditingPolicy passed (1.736 seconds)`.
Device-only: the software keyboard's appearance on a denial through the binding (a brief focus is
unavoidable: SwiftUI focuses before the field can answer; the tap path has no flicker).
Regressions: none. Files: `ZTronSearchFieldCore.swift`, `ZTronSearchField.swift`,
`SearchFieldCoreTests.swift` (13 call sites, `beginRequested: true`).

### C1-s04-ui-03 — the return key

Confirmed: `.submitLabel(.search)` on the inner `TextField` beats any host value (innermost wins).
Before: `Findings_UITests.swift:229:20: error: cannot find type 'ZTronReturnKey' in scope`,
`:230: value of type 'ZTronSearchFieldConfiguration' has no member 'returnKey'`,
`:232: value of type 'ConfigurationProbe' has no member 'searchReturnKey'`.

Steps:
1. `ZTronSearchFieldTypes.swift`: `ZTronReturnKey` (search, done, go, send, join, route, return,
   next, continue) with its `SubmitLabel`. Default `.search`, the sampled bar's `returnKeyType`.
2. `ZTronSearchFieldEnvironment.swift`: `returnKey` in the configuration and `.searchReturnKey(_:)`.
3. `ZTronSearchField.swift`: `.submitLabel(configuration.returnKey.submitLabel)`.

Choice: spec 12.3 maps `returnKeyType` to SwiftUI's own `.submitLabel`, which cannot work from
outside the field; the package modifier is the override 12.1 promises. Documented on the modifier.
After: `passed (0.230 seconds)`. Device-only: the label on an actual keyboard. Files: the three above.

### C1-s04-ui-07 — Bold Text

Confirmed, as the skeptic corrected it: the clone does render bold under Bold Text; what fails is
geometry (glyph 19.33 vs 18.67 pt, clear button 1 pt higher and taller, token 0.67 pt narrower)
for which there is no sample. Before: `extra argument 'legibilityWeight' in call`,
`value of type 'ZTronSearchFieldMetrics' has no member 'fontWeight'`.

Steps:
1. `ZTronSearchFieldMetrics.swift`: `fontWeight` (default `.regular`, outside the generated
   init so the generated tables need no change) and
   `metrics(forMajorVersion:contentSize:legibilityWeight:)` which sets `.bold` under Bold Text
   and keeps every sampled length. Check: the test compares bold and regular lookups field by field.
2. `ZTronSearchField.swift`: reads `legibilityWeight`; every font (`textFont`, `tokenFont`, the
   Cancel title) is `.system(size:weight:)` with the metrics' weight. At the regular weight this
   is the font that was there, so the passing cells are untouched.
3. Documented what remains: the bold-specific geometry needs a Bold Text sample, which needs a
   simulator with Bold Text switched on in its accessibility preferences, the sampler extended
   with a weight axis and the generator (parity agent's files). Not done here.

After: `passed (0.004 seconds)`. Status: partial.

### C1-s04-ui-09 — right to left, Arabic (with C2-m04-ui-12)

Confirmed from the result files (`Results/ios-18.6/iPhone-15/light/L/rtl/*`): every RTL cell fails
on (a) the clear and Cancel labels, English on the clone while the glyph's own system label is
Arabic, and (b) `token.0.height` 26.33 vs 24.33 and `token.0.y` 5 vs 6, which is the 2 pt the brief
asks about: not padding, the system font under an Arabic interface (SF Arabic) has a 2 pt taller
line at 17 pt and UIKit's token grows with its label; the clone fixed its height from the English
sample. The committed `Localizable.xcstrings` has every Arabic string; on macOS the package bundle
builds `ar.lproj/Localizable.strings` with them (probed), and `Text("Cancel", bundle: .module)`
follows the SwiftUI environment's locale (width 23 under `ar` against 42 under `en`), where
`Bundle.module.localizedString` follows the process language, which an app that declares no Arabic
never runs in. Before: `type 'ZTronSearchFieldStrings' has no member 'cancel'`,
`cannot call value of non-function type 'CGFloat'`.

Steps:
1. `ZTronSearchField.swift`: the field's three labels (`Search`, `Cancel`, `Clear text`) become
   `Text(key, bundle: .module)` through `ZTronSearchFieldStrings`, localized by `\.locale`.
   `ZTronSearchStrings` (public, `String`) is unchanged. Check: the width test under `en`/`ar`.
2. `ZTronSearchFieldMetrics.swift`: `tokenHeight(forLabelHeight:)` and `tokenTop(forLabelHeight:)`:
   the sampled height grown by what the label's line exceeds the sampled label by (the token stays
   centered); within half a point of the sample nothing changes, so measurement noise cannot move
   the passing cells. Check: 22.33 → 26.33 and top 5; 20.33, 20.5, 19, nil → the sample.
3. `ZTronSearchField.swift`: a hidden token-label probe measures the line height in the field's
   own environment (preference `ZTronTokenLabelHeightKey`); tokens use the two functions.
4. Parity test on the simulator: the package bundle as the iOS build packages it carries the
   Arabic table with the reference's labels (`test_C1_s04_ui_09_thePackageBundleCarriesTheArabicLabels`).

Device-only: whether SwiftUI's `Text` on iOS measures 22.33 under the Arabic interface (macOS does
not switch fonts by locale: 20.0 under both, so the probe leaves the sample alone there), and the
labels in the parity host's Arabic run. Status: partial until the RTL cells are re-run.

### C2-m04-ui-08 — text set through the binding while editing

Before:
```
Findings_UITests.swift:129: error: ... ("1..<1") is not equal to ("2..<2") - the caret follows text set in code to its end
Findings_UITests.swift:135: error: ... ("1..<1") is not equal to ("0..<0")
Findings_UITests.swift:137: error: ... ("1..<3") is not equal to ("0..<3")
```
Steps: 1. Core `alignedToGrapheme`: offsets snap back to the start of the grapheme they fall in;
`placeCaret` and `textSelectionChanged` use it. 2. `adopt`: text set while editing puts the caret
at the end of the new text (UIKit's `text =`); idle text still starts at 0. After: `passed`.
Device-only: whether SwiftUI applies the pushed `TextSelection`. Files: `ZTronSearchFieldCore.swift`.

### C2-m04-ui-10 — changes measured in scalars

Before (excerpt of 12): `("3") is not equal to ("4")`, `("é") is not equal to ("́")`,
`("🇩🇪") is not equal to ("🇪")`, `shouldChange(location: 3, length: 1, replacement: "é" ...)` vs
`(location: 4, length: 0, replacement: "\u{0301}" ...)`.
Step: `ZTronTextChange.between` diffs `unicodeScalars`; a scalar is never split, so no range falls
inside a surrogate pair. No sampled entry has a non-ASCII keystroke, so the alignment is to UIKit's
documented `NSRange` (UTF-16, the inserted scalar at the caret). After: `passed`.
Files: `ZTronSearchFieldTypes.swift`.

### C2-m04-ui-14 — select all, enter the same text

Before: `("[shouldChange(location: -1, length: 1, replacement: "", ...), didChangeSelection(tokens: ["Maps"] ...)]") is not equal to ("[shouldChange(location: 0, length: 1, replacement: "a", ...), didChangeSelection(tokens: [] ... 1 ...), editingChanged(text: "a")]")`.
Steps: 1. Core: when the sentinel went and the text came back equal, a non-empty text selection
(known from iOS 18) makes it a replacement of the selected range with itself
(`replaceSelectionWithItself`: `shouldChange`, caret, `editingChanged`, `textToToken`); otherwise a
backspace at the start, as before. 2. View `inputChanged(from:to:)`: when a sentinel was lost the
core gets the input without sentinels and decides (its own `deleteBackwardAtStart` call is gone).
Choice: UIKit's own select-all spans the tokens (12.5 tolerated deviation), so what it does was
never sampled; below iOS 18 the selection is unknown and the case stays a backspace (documented).
After: `passed`. Files: `ZTronSearchFieldCore.swift`, `ZTronSearchField.swift`.

### C2-m04-ui-03 — ending editing keeps the token selected

Before: `("[]") is not equal to ("[<uuid>]") - the reference keeps the token selected after didEndEditing`;
`XCTAssertFalse failed - no textFieldDidChangeSelection: onSelectionChanged must not fire`.
Steps: 1. Core `focusChanged(to: false)` no longer clears the selection nor sets
`selectionChanged` (sampled `blur-with-selected-token`, iOS 17.5 and 18.6). 2. The core test that
enshrined the old behaviour (`testLosingFocusDropsTheTokenSelection`) is removed; the finding's test
states the sampled one. After: `passed`. Re-sample `blur-with-selected-token` to confirm.

### C2-m04-ui-04 — the tap on the text, iOS 18

The core's part held already (deselect puts the caret at the end and reports once; the input's echo
of that caret reports nothing): the test is a record, n.a. for "failed before". The two extra
reports came from the view: `tappedInput` read the input's caret right in the tap, while the input
places it in steps (touch point, then word end); each step was reported. Step: the view no longer
reads the caret in the tap; `onChange(of: inputSelectionReports)` reports once the input has
settled. Not checkable on macOS (no `TextSelection` reports from the host); the spec allows no
tolerated deviation for it (12.2 rule 12), so nothing was documented as tolerated. Re-sample
`tap-text-deselects` on iOS 18 to confirm.

### C1-s03-engine-api-09 — suggestions and the lexical timer

Confirmed and reproduced (run with `ZTRON_RUN_ENGINE_API_09=1`, load 81):
```
Findings_UITests.swift:544: error: ... XCTAssertEqual failed: ("1") is not equal to ("0") - the lexical timer (600 ms) has not fired yet
```
`ZTronSuggestionsModel` sleeps its own `debounce` (0.120); `SearchService.lexicalDebounce` lives in
the engine's internal configuration, which the UI product cannot read, and the engine product is
not mine to change. Design (not implemented): `SearchService` exposes
`public var lexicalDebounce: TimeInterval { configuration.lexicalDebounce }`; the model's `load`
awaits `service.lexicalDebounce` and sleeps that unless the host passed a `debounce`; the spec's
init keeps no debounce parameter. The test stays in the file, skipped with the reason, so the
deviation is visible and runnable. Status: not fixable here.

### C1-s04-ui-13 — a stream that ends without a final snapshot

Before:
```
Findings_UITests.swift:264: error: ... XCTAssertTrue failed - the query is run again, so the model is still loading
Findings_UITests.swift:273: error: ... XCTAssertTrue failed - the previous query's hits are not shown for this one
Findings_UITests.swift:276: error: ... XCTAssertTrue failed
```
The hook `streamEndedForTesting()` (next to `applyForTesting`) ends the current stream as the
service does on a locale change or a swallowed lexical failure.
Steps: 1. `streamEnded`: the first early end runs the query again (same trigger; `retriedAfterEarlyEnd`);
a second one clears hits, phase, degraded and paging and stops loading, so nothing stale is shown
as settled. 2. `start` resets the flag for a new query, not for the retry. Choice: no `SearchError`
case fits an incomplete stream, so `error` stays nil (documented); `submit()` remains the host's
recovery. After: `passed (3.6 seconds)`. Files: `ZTronSearchResultsModel.swift`.

### C1-s04-ui-12 — the token's corners

The sample says `tokenCornerRadius: 4`, continuous, at every content size on iOS 17 and 18; the
spec's table says "capsule". Section 12.4 makes the sample the authority. No code change; the test
pins the sampled value and that a capsule would need half the height. Status: documented.

### C1-s04-ui-14 — the spec's minimal host

Before: `Findings_UITests.swift: error: generic parameter 'Schema' could not be inferred` for the
spec's closure body written against the `View` extension.
Steps: 1. `ZTronSearchFieldEnvironment.swift`: `textToToken`, `onTokenDelete`, `tokenCopyProvider`
as methods of `ZTronSearchField` too, where `Schema` is known; applied straight to the field, the
spec's closure (`ZTronSearchToken(kind: .filter($0), ...)`) type-checks. The `View` extensions stay,
so every existing call site compiles as before. 2. The compile test: the spec's host with the
modifier on the field (inferred), and in the spec's own order after `.focused`/`.onSubmit` (where
the field's type is gone and `ZTronSearchToken<CatalogSchema>` must be spelled: the spec's sample
cannot compile verbatim in that order with Swift's inference, as the finding says). The fixtures
had no `CatalogFilter(typed:)`/`label`; the test defines them privately. After: `passed`.

### Report #5 — the attachment lint (C1-s04-ui-06, C1-s06-quality-10, C2-m04-ui-06)

Before:
```
Findings_UITests.swift:313: error: ... XCTAssertEqual failed: ("[]") is not equal to ("["Rows.swift:2"]")
Findings_UITests.swift:325: error: ... XCTAssertEqual failed: ("[]") is not equal to ("["Rows.swift"]")
Findings_UITests.swift:362: error: ... ("[]") is not equal to ("["reads ZTronSearchResultsModel without an attaching modifier", "reads ZTronChatModel without an attaching modifier"]")
```
Steps: 1. `SourceLint.unattachedEnvironmentObjects`: per reader (type declared around the
`@EnvironmentObject` line) and per model: attached when a file that shows the reader (instantiates
its type) attaches that model, with its modifier or with `.environmentObject(x)` where `x` is
declared in that file as the model or is the model itself, or when a screen declared in such a file
is attached that way (transitively); a reader nobody shows is reported. 2. `LintTests
.testThePackagesOwnScreensAttachTheModelsTheyRead` scans `ParityHost` and
`Tests/LintFixtures/Passing` and requires `Tests/LintFixtures/Failing` to fail (two findings); the
nonexistent `Examples` is gone. 3. The fixtures (`Tests/LintFixtures/{Passing,Failing}/*.swift`,
read as text, not compiled; `swift build` is quiet about them).
Limit (documented in the code): the scope is the file; an attachment on a sibling in the same file
counts for a reader shown in that file. The mutation of the finding (reader without attaching
modifier) fails the lint, with or without an unrelated `.environmentObject(`.
After: both `passed`; `LintTests` 11/0. Files: `SourceLint.swift`, `LintTests.swift`, the fixtures.

### Report #23 — README (C1-s04-ui-11, C2-m04-ui-12)

`README.md:216-224` now states what `summary.csv` supports, checked against it: light, dark,
increased-contrast and reduce-transparency groups 18 pass / 2 not runnable on iPhone 15 and
iPhone 15 Pro Max (light) at L/LTR on 17.5 and 18.6; bold-text 18 fail / 2 not runnable per
version on iPhone 15; one 18.6 iPhone 15 Pro Max cell (hardware `type`) failed with
`text: reference "mp", clone "map"`; the run predates the Arabic localization and these fixes;
the rest is outside a threshold or not runnable; iOS 15.5/16.4 cannot boot.

### C2-m04-ui-13 — the encoding of the input's selection indices

Settled by probing the standard library (scratchpad `encoding_probe*.swift`): a native string's end
is `9[utf8]`, an `NSString`-backed copy's is `7[utf16]`; an index of either encoding used on a
string of the same content gives the right UTF-16 distance (the library reconciles encodings); an
index past the string's end in its own encoding traps ("String index is out of bounds"). The
audited guard compared against an ASCII string of `utf16.count` characters, so a UTF-8 index in the
last positions was refused: on the audited export
```
OldTree_Encoding.swift:16: error: ... ("nil") is not equal to ("Optional(Range(7..<7))") - the end of a native copy
OldTree_Encoding.swift:20: error: ... ("nil") is not equal to ("Optional(Range(6..<7))")
OldTree_Encoding.swift:38: error: ... ("nil") is not equal to ("Optional(Range(5..<5))")
OldTree_Encoding.swift:41: error: ... ("nil") is not equal to ("Optional(Range(4..<4))")
```
(the function made internal there for the test; its body unchanged). The committed iOS 18.6 sample
suggests SwiftUI handed UTF-16 indices (the end of "harbor" was reported), so the impact on a
device depends on that encoding; the conversion no longer depends on it.
Step: `utf16Offsets` checks the index against an ASCII string of `utf8.count` characters (the
furthest a valid index of either encoding can be), measures it on a copy of the text padded with
ASCII to that many UTF-16 units (in bounds in both encodings, same prefix), and holds the UTF-16
offset that comes out against the text's own length. Stale indices of either encoding are still
refused; carets at the end are read. After: `passed`. Files: `ZTronSearchField.swift`.

## Parity package (ParityHost)

Changes, all additive, in `ParityScript.swift`, `ParitySession.swift`, `ReferenceField+Layout.swift`,
`Comparators/ProfileComparator.swift` (new), `Tests/*` (mine), and the minimal supporting additions
the new scripts needed in `ParityProtocol.swift` (three in-process `ScriptStep` cases),
`FieldSetup.swift` (`vetoedTokens`, `referenceAllowsDeletingTokens`), `ReferenceField.swift`
(`insertToken`, `removeToken`, `convertText`; `allowsDeletingTokens` from the setup),
`CloneField.swift` (`.onTokenDelete`, the same three host actions, the modifier counters exposed) and
one line of the app's driver `ParityRemote.swift` (the new steps are in-process, forwarded like
`setFocus`). Existing script names and behaviour are unchanged; `Tools/matrix.py` and
`Tools/summarize.py` list the four new scripts (`gate.py` imports `summarize.SPEC`, so it counts them
too). `summarize.py`'s "cells per group" becomes 1120.

### C2-m04-ui-11 — "not runnable" overriding failures

Step 1 extracted the decision into `ParitySession.status(failures:driverProblems:)` unchanged, which
the test then failed on (keys undelivered + an initial pixel failure gave `notRunnable`). Step 2: a
cell with a comparison failure stays `fail`, whatever the driver reported afterwards (keys or a
stall); only a cell with nothing else against it is not runnable; the reason names the side(s);
keys that reached the reference and not the clone fail the cell (the clone did not act on them).
Test: `test_C2_m04_ui_11_aCellThatComparedAndFailedStaysAFailureWhenItsKeysWereNotDelivered`.

### C1-s04-ui-08 — the reference's hidden glyph

`ReferenceField+Layout.metrics` records the glyph only while `isVisible` (made internal). Test:
`test_C1_s04_ui_08_theReferencesGlyphIsRecordedOnlyWhileItIsVisible` (a real `ReferenceField` in
a `UIWindow`, glyph hidden / transparent / ancestor hidden). Remainder: the reference still exposes
the hidden glyph as an accessibility element while the clone removes it; whether the clone should
keep an invisible element is a device question, not changed here.

### C2-m04-ui-05 — what the suite checks

1. Four new scripts: `binding-insert`, `binding-remove`, `deletion-veto`,
   `programmatic-conversion` (section 16's token scripts), with their setups and checkpoints.
2. The public modifiers' counts: `ParitySession.modifierFailures` holds `.onEditingChanged`,
   `.onSubmit`, `.onSearchCancel` to the reference's `didBegin/didEndEditing`, `shouldReturn`,
   `cancelButtonClicked`; a difference is a failure of the cell.
3. The sampled clone profile: `ProfileComparator` holds `cloneEventProfile`/`cloneFinalStates` to
   `eventProfile`/`finalStates` after the harness's filters, with `ParityEvent(description:)`
   (the inverse of the samples' line format, round-trip tested). The committed samples record
   exactly two divergences: `blur-with-selected-token` (state, both versions) and
   `tap-text-deselects` (log, iOS 18): the two findings fixed above (C2-m04-ui-03, C2-m04-ui-04).
   `test_C2_m04_ui_05_theCommittedSamplesRecordTheKnownDivergencesAndNoOthers` pins that list and
   is to be set to empty once the clone is re-sampled.
4. The clone's side of programmatic conversion (section 12.2 rule 4, "the same thing" as
   `textToToken`): `ZTronSearchFieldCore.adopt` returns an `Outcome`; a token appended while the
   text is cleared, while editing, selects the token where the reference does
   (`conversionSelectsToken`) and reports the selection; `synchronize` applies it. Core test:
   `test_C2_m04_ui_05_aConversionThroughTheBindingsSelectsTheTokenLikeTextToToken`.
5. The harness logs host-made token mutations on the clone's side (`tokensChanged`), as it does on
   the reference's (`noteTokens`), so the two logs can be compared.
6. The new scripts and checks compile and their package tests run on one simulator (below); they
   were not run against a simulator-driven matrix here.

### Parity package build and tests

Build (load 143): `cd ParityHost && xcodebuild build -scheme ZTronSearchEngineUIParity -destination "generic/platform=iOS Simulator" -derivedDataPath .derived/package` → `** BUILD SUCCEEDED **`, no warnings in the package's own sources.
Tests (load 237 at start, 687 during): `xcodebuild test -scheme ZTronSearchEngineUIParity -destination "platform=iOS Simulator,id=C4BF18DC-8F0C-4315-83C1-8DEE20E43083" -derivedDataPath .derived/package`
(the stock iPhone 16 Pro on iOS 18.6, by id because two carry the name; shut down afterwards with
`xcrun simctl shutdown`) →
```
ComparatorTests: Executed 19 tests, with 0 failures
FindingsParityTests: Executed 8 tests, with 0 failures (0 unexpected) in 74.510 seconds
HostCapabilityTests: Executed 1 test, with 0 failures
Executed 28 tests, with 0 failures (0 unexpected) in 77.059 (77.080) seconds
** TEST SUCCEEDED **
```
(`test_C1_s04_ui_08` took 74 s: a `UIWindow` and a real `UISearchBar` in the xctest process under
that load.) `test_C1_s04_ui_09_thePackageBundleCarriesTheArabicLabels` passed on iOS: the package's
resource bundle as the iOS build packages it has `ar.lproj/Localizable.strings` with the reference's
labels, so the English labels of the parity run are not a packaging gap of the string table.

## Second verification (TWO_LENS_VERIFICATION_2026-11-20): the entries whose primary file is the UI product

43 entries (`Verification/fixes/new-findings/ui.md`), in severity order. Tests named after the
D-id are in `Tests/ZTronSearchEngineUITests/NewFindings_UITests.swift` (root package) and
`ParityHost/Tests/ZTronSearchEngineUIParityTests/FindingsParityTests.swift` (parity). "Failed
before" for a new fix was taken on the export of `1473763` in the scratchpad
(`OldTree_NewFindings`, 10 tests, 14 failures, load 8); for an entry a fix of the first list
covers, the test is the entry's own scenario against that fix and the row says "covered by".
Nothing in the report's "Refuted findings" table was chased (A10-09, the Arabic labels: HEAD
ships them; this report's C1-s04-ui-09 is about the lookup following the environment's locale).

| D-id | severity | lens | test | failed before? | status |
|---|---|---|---|---|---|
| D34 | high | A | `test_D34_hostFocusWithAnAllowAllEditingPolicyAsksThePolicyAndBeginsEditing` | yes (the view test of C1-s04-ui-10 on the export: `events []`) | covered by Report #18 (C1-s04-ui-10) |
| D36 | high | A | `test_D36_theStandInForAnUnsampledVersionIsReportable` | n.a.: new API | partial: the stand-in is reportable (`sampledVersion(standingInFor:)`, `sampledMajorVersions`); the iOS 26/27 samples and the per-version colours are the parity agent's (`ZTronSearchColor`, the generator, not touched here) |
| D133 | high | B | `test_D133_hostTextSetWhileEditingPutsTheCaretAtTheEndOfTheNewText` (core and the real input in a key window) | yes (C2-m04-ui-08's core test: `1..<1` for `2..<2`) | covered by C2-m04-ui-08 |
| D9 | medium | both | `test_D9_backspaceWithTheCaretInFrontOfTheSentinelSelectsTheLastToken` | yes (export: no selection event after the delete) | fixed (iOS 18+/macOS 15+ clamp, hardware delete at the start; iOS 15–17 with the caret moved in front by hand remain) |
| D10 | medium | both | `test_D10_pageSizeIsTheHostsAndSurvivesResetAndAChangeInFlight` | yes (C2-m04-ui-02's test) | covered by Report #7 |
| D23 | medium | both | `test_D23_hostAndPastedPunctuationIsKeptAndOnlyATypedSubstitutionIsUndone` | yes (export: the paste came back as ASCII) | fixed: Report #16 plus the one-character rule (a paste is kept) |
| D40 | medium | A | `test_D40_droppingFocusKeepsTheTappedTokenSelected` | yes (C2-m04-ui-03's test) | covered by C2-m04-ui-03 |
| D41 | medium | A | `test_D41_boldTextAndTheLabelsLineAreModelledOverTheSampledProfile` | n.a. | partial: covered by C1-s04-ui-07 and C1-s04-ui-09; the 2x-display pixel differences are a device matter (glyph rasterization), no sample |
| D42 | medium | A | — | n.a. | not fixable here: the driver (`App/ParityHostUITests`) and the specification's cell list; C2-m04-ui-11 counts the cells honestly meanwhile |
| D51 | medium | A | parity `test_D51_everyModifierOfTheMapIsHeldToItsCallback` | n.a.: new API | fixed: every 12.3 modifier attached and counted in the clone host, held to the reference's callbacks at `finish` |
| D142 | medium | B | `test_D142_aCombiningKeystrokeIsAnInsertionAtTheCaret` | yes (C2-m04-ui-10's test) | covered by C2-m04-ui-10 |
| D143 | medium | B | `test_D143_movingTheSelectionBetweenTwoTokensWithTheSameLabelIsReported` | yes (export) | fixed |
| D144 | medium | B | `test_D144_aModelSwappedIntoTheAttachmentIsDrivenWithTheCurrentText` | yes (export: `second.query ""`) | fixed |
| D145 | medium | B | parity `test_D145_coarseOrGappySamplingFailsTheAnimationComparison` | n.a.: reproduced by the report's probe, not re-run | fixed |
| D146 | medium | B | parity `test_D146_anUnlabelledLeafIsComparedAndScaffoldingIsNot` | n.a.: reproduced by the report's probe | fixed |
| D26 | low | both | `test_D26_theImportLintSeesEverySpellingOfAnImport` | yes (export: `["Foundation"]`) | fixed |
| D27 | low | both | `test_D27_unrelatedInjectionsAndOtherScreensAttachmentsDoNotCountForAReader` | yes (Report #5's test) | covered by Report #5 |
| D65 | low | A | `test_D65_theHostsReturnKeyOverridesTheSearchKey` | n.a. (API) | covered by C1-s04-ui-03 |
| D66 | low | A | `test_D66_theGlyphIsHiddenNotRemovedAtTheAccessibilitySizesWithContent` | n.a. (the decision is pinned) | fixed in the clone (glyph hidden, not removed); the AX cells' accessibility trees are the device check |
| D67 | low | A | `test_D67_theInputTakesTheRemainingWidthUnderRightToLeftWhereTheCaretCanBeClamped` | n.a. (new function) | fixed for iOS 18+ (with D9's clamp); below iOS 18 unchanged, documented |
| D68 | low | A | (`test_C2_m04_ui_04_...`) | n.a.: device-only | covered by C2-m04-ui-04 |
| D69 | low | A | — | n.a. | documented, not changed: the sampled fill's source is the default tint (`systemBlue`); SwiftUI on iOS 15 gives the field no readable tint to follow, and `Color.accentColor` follows `.accentColor`, not `.tint`; a change here would move pixels the matrix passes on |
| D71 | low | A | (`test_C1_s03_engine_api_09_...`, skipped) | yes (when run) | not fixable here (= C1-s03-engine-api-09: the engine product) |
| D72 | low | A | — | n.a. | documented, not changed: the harness masks UIKit's range-selection handles for a single selected token too; dropping the mask fails 30 cells the clone cannot pass (the handles are UIKit's private views); a decision for the specification (list it in 12.5 or draw them) |
| D73 | low | A | — | n.a. | the parity agent's (per-version colorsets in the generator and `ZTronSearchColor`); my side: `sampledVersion(standingInFor:)` names the version to pick |
| D87 | low | A | parity `test_D87_theSuiteHasBindingVetoAndProgrammaticScripts` | n.a. | covered by C2-m04-ui-05 |
| D203 | low | B | `test_D203_twoModelsOverOneServiceDoNotStarveEachOther` | yes (export: `d.hits 20 hasMore false`) | fixed: `reset()` leaves the service alone; the starved model recovers through C1-s04-ui-13's retry or `submit()` (two models over one single-lane service still take turns, as the report says the spec does not pair them) |
| D204 | low | B | `test_D204_zeroWidthSpacesOfTheHostsTextSurviveEditing` | yes (export: the zero-width space was removed) | fixed |
| D205 | low | B | — | n.a. | info-documented: the copy modifiers' docs say they are stored, not acted on (12.5) |
| D206 | low | B | `test_D206_removingTheSelectedTokenThroughTheBindingClearsTheSelectionBinding` | yes (export: the binding kept the id) | covered by C2-m04-ui-05 (`synchronize` applies what `adopt` changed) |
| D207 | low | B | — | n.a. | fixed (the doc of `query`) |
| D208 | low | B | `test_D208_theSuggestionsModelSurvivesAnUnboundedConfiguration` | n.a.: a trap (the probe needed lldb) | fixed |
| D209 | low | B | `test_D209_theMetricsLookupsSurviveExtremeVersions` | n.a.: a trap | fixed |
| D210 | low | B | parity `test_D210_aKeyOnlyTheCloneIgnoredFailsTheCellAndAnEarlierFailureIsKept` | n.a. | covered by C2-m04-ui-11 |
| D211 | low | B | parity `test_D211_payloadsThatDifferOnlyInNormalizationAreDifferent` | n.a.: reproduced by the report's probe | fixed |
| D212 | low | B | parity `test_D212_aComparisonOfNoPixelsFails` | n.a.: reproduced by the report's probe | fixed |
| D213 | low | B | parity `test_D213_aNaNDeviationFailsTheMetrics` | n.a.: reproduced by the report's probe | fixed |
| D214 | low | B | — | n.a. | fixed (README: the mask is one point) |
| D215 | low | B | parity `HostCapabilityTests.testWhatThisBundleCanExercise` (rewritten) | n.a. | fixed: each capability pinned to its measured value (iOS 18.6: renders, no delegate, no binding, no accessibility runtime) |
| D220 | low | B | `test_D220_rawStringsAndInterpolationsAreLexedAndTheCodeAfterThemIsSeen` | yes (export: 0 findings after a raw string) | fixed |
| D221 | low | B | `test_D221_theLongestOverloadOfAModifierIsMeasured` | yes (export: `3` for `43`) | fixed |
| D123 | info | A | `test_D123_theTokenTypedModifiersOnTheFieldInferTheSchema` | n.a. | covered by C1-s04-ui-14 (a second token-typed modifier in one chain still names the schema) |
| D124 | info | A | `test_D124_theTokenCornerIsTheSampledFourPoints` | n.a. | covered by C1-s04-ui-12 (documented) |

### Entries that needed new code

**D9** (backspace with the caret in front of the sentinel). Confirmed on the export: with the
field editor's caret at 0 the delete key logged nothing after `didBeginEditing`. Steps:
1. `inputSelectionMoved` (iOS 18+/macOS 15+): a reported caret in front of the sentinel is put
   back behind it (`inputSelection` set to the position after the sentinels; the input follows),
   so the next backspace takes the sentinel. 2. `deleteKeyPressed` (the hardware key, iOS 17+):
   taken at the start of the text (no text, or the input's last report puts the caret there), so
   the input never deletes the sentinel or nothing; `deleteBackwardAtStart` runs. 3. The test
   drives the real field editor in a key window: the caret set to 0, and the Left arrow from the
   start. Remainder: iOS 15–17 with the caret moved in front by hand (no selection report, no
   key event): documented.

**D23** (the one-character rule). The first list's fix mapped the whole inserted range; the
report shows a paste of "Don’t Starve — “Shipwrecked”" coming back as ASCII. Now `plain()` runs
only when the change inserts exactly one character, which is what a keystroke's substitution
is. `testSmartQuotesAndDashesAreUndone` types its text one key at a time (its name) and asserts
the pasted form is kept; `test_C1_s04_ui_04`'s locale quotes are typed one at a time.

**D143**. The core kept the reported token selection as labels; two tokens with one label moved
nothing. It keeps the ids too (`reportedTokenIDs`) and decides `selectionChanged` on them; the
event still carries labels (below iOS 18 the harness reduces both logs to label changes, so the
entry is dropped on both sides).

**D144**. The attachments drove the model from `onChange(of: text/tokens)` and `onAppear` only.
A probe showed SwiftUI runs the action of the modifier instance *before* the change, whose
captured `results` is the old model; so the action takes the model from the value `onChange`
hands it: `ZTronIdentity(object:)`, equal by identity, for `zTronSearch` and `zTronSuggestions`.

**D203**. `reset()` called `service.cancel()` in a detached task, which bumped the service's
generation and dropped a sibling model's paging cursor (and raced a query started right after).
Cancelling the stream's task already ends the service's search for it, so the call is gone.

**D204**. Every U+200B was the sentinel. `separateSentinels(from:given:hostSentinels:)` tells
the field's own apart by place: the leading run (at most as many as were given), or, when the
user typed in front of it, the first U+200B beyond the ones the text itself holds. The view
tells the core how many sentinels it gave (`sentinelsGiven`, two when it puts the same text
back), and the core decides what a lost one was. The `textPart(of:)` of the buffer replaces
`strip` in the view. `testTheSentinelNeverReachesTheTextOrTheLog`'s pasted zero-width space is
now kept (it is the text's), asserted as such.

**D208, D209**. Clamps: debounce finite and at most an hour (NaN is the default), page size at
most 10 000, the page product saturating; the version held to 0...10 000 before the distance.

**D26, D220, D221** (the lint). `importedModule(in:)` parses attributes with arguments, access
levels, and declaration imports. `code(of:)` is a lexer: raw strings with any number of pounds
(only `\#` escapes), their multi-line form, and interpolations whose code is kept and lexed in
turn. `modifierLengths` keeps the longest overload.

**D66, D67**. The glyph at the accessibility sizes with content is drawn at opacity 0, laid out,
an accessibility element, and outside the layout metrics (its part is published only when
drawn; `glyphIsVisible` pins the decision). The input takes the remaining width under right to
left too where the caret can be clamped (`inputTakesRemainingWidth`), so a touch on the empty
part puts the caret at the start, as the reference does there.

**D36**. `ZTronSearchFieldMetrics.sampledMajorVersions` and `sampledVersion(standingInFor:)`:
the record that stands in for an unsampled version, and whether it is a stand-in. The field has
no log of its own (the UI product imports SwiftUI, Foundation and Combine only), so this is
where a host or a test sees the fallback. The colours per sampled version are being done by the
parity agent in `ZTronSearchColor` and the generator (not touched here); `sampledVersion(standingInFor:)`
gives that lookup the version to pick.

**D51** (parity). `CloneScreen` attaches `.onSelectionChanged`, `.onClear`, `.editingPolicy` and
`.textInputPolicy` (allowing everything) next to the three already counted; `CloneField
.modifierCounts` hands the counts to `ParitySession.modifierFailures`, which holds each to the
reference's callbacks: editing to `didBegin/EndEditing`, submit to `shouldReturn`, cancel to the
button, the editing policy to `shouldBegin/EndEditing`, `onClear` to `shouldClear`, the text
policy to `shouldChangeCharactersIn` for a change of the text (the question about a token's
range has no counterpart: the policy types a change of the textual portion), and
`onSelectionChanged` to `didChangeSelection` as the harness compares it (reduced below iOS 18).
Installing the policies changes the clone's tap path (the gate asks first): the field must
behave the same with an allow-all policy, which the matrix now checks.

**D145, D146, D211, D212, D213** (comparators). Animation: a median interval or a gap between
samples longer than one and a half frames fails the comparison with the note saying so (the
recordings cannot tell one frame apart). Accessibility: scaffolding types (Other, Group,
ScrollView, ...) are skipped only without content, state or actions; every leaf is compared.
Event logs are compared by their escaped descriptions, states scalar for scalar, so NFC and NFD
differ. Pixels: nothing compared fails, with a note. Metrics: a NaN deviation ranks worst and
fails.

**D215**. `HostCapabilityTests` asserts each measured capability: no application, no delegate,
no editing event, no binding, no accessibility runtime, and rendering that failed on 17.5 and
works from 18.6 (measured on the stock iPhone 16 Pro, 18.6); the README says the same.

**D214, D207, D205**: documentation (the mask is one point; what `query` is; the copy modifiers
are stored, not acted on).

### Parity package, second list

`xcodebuild test -scheme ZTronSearchEngineUIParity -destination "platform=iOS Simulator,id=C4BF18DC-8F0C-4315-83C1-8DEE20E43083" -derivedDataPath .derived/package`
(the stock iPhone 16 Pro, iOS 18.6; load 2 at the start; shut down afterwards, confirmed
`Shutdown`) →
```
ComparatorTests: Executed 19 tests, with 0 failures
FindingsParityTests: Executed 16 tests, with 0 failures (0 unexpected) in 2.248 seconds
HostCapabilityTests: Executed 1 test, with 0 failures
Executed 36 tests, with 0 failures (0 unexpected) in 4.728 (4.764) seconds
** TEST SUCCEEDED **
```
The package also builds for `generic/platform=iOS Simulator` without a warning in its sources.
The host-capability run that measured iOS 18.6 (for D215) printed `rendersSnapshots: true,
consultsTheDelegate: false, deliversEditingEvents: false, reachesSwiftUIBindings: false,
hasAccessibilityRuntime: false, hasApplication: false, canRunTheMatrix: false`.

## Parity re-run needed

Nothing here was run against a simulator-driven matrix; the parity agent's run is on the audited
code. On the merged result, these cells and runs decide the device-only remainders above:

1. `Tools/sample.sh --os 17.5,18.6` (re-sample the behavior profile): the clone's records of
   `blur-with-selected-token` (C2-m04-ui-03) and `tap-text-deselects` (C2-m04-ui-04) should now
   match the reference's; then set the expected lists in
   `FindingsParityTests.test_C2_m04_ui_05_theCommittedSamplesRecordTheKnownDivergencesAndNoOthers`
   to empty. The sample also carries the new clone (fonts with an explicit weight, the label probe).
2. Right to left, every script: `--os 17.5,18.6 --devices "iPhone 15,iPhone 15 Pro Max" --directions rtl --sizes L`
   (C1-s04-ui-09: the Arabic labels through the environment locale, the token height 26.33 and
   top 5; the accessibility labels `مسح النص`, `إلغاء`). If the labels still come out English
   there, the cause is in the host app's packaging of the package bundle, not in the lookup: the
   package test `test_C1_s04_ui_09_thePackageBundleCarriesTheArabicLabels` shows the table is
   shipped on iOS.
3. Left to right, every appearance, L, both inputs, all scripts, on iPhone 15 for 17.5 and 18.6:
   the view changed for every cell (explicit font weight, the hidden label probe, the labels as
   `Text`, the gate without `.disabled`, the deselect path), so the 18/20 passing groups must be
   seen to stay at 18/20, and bold-text to stay at 18 fail (no bold sample yet: C1-s04-ui-07).
4. The four new scripts everywhere they can run: `--scripts binding-insert,binding-remove,deletion-veto,programmatic-conversion`
   (C2-m04-ui-05). Expect `programmatic-conversion` to be the one to watch: the clone now selects
   and reports the host-made token where `conversionSelectsToken` says so; whether UIKit logs
   `didChangeSelection` for a host's `replaceTextualPortion` call made outside a callback is what
   the run will tell.
5. The accessibility-size cells with content (AX5, every script with tokens or text): the
   metrics side should no longer fail on `glyph (reference only)` (C1-s04-ui-08); the
   accessibility comparator may still report the reference's hidden glyph element.
6. The hardware-input cells with a `backspace` step: `summary.md` should now count the cells whose
   initial checkpoint failed as failures, not as not runnable (C2-m04-ui-11); `gate.py`'s verdict
   is unchanged by it.

From the second list:

7. Every cell, since the clone host now installs the editing and text policies, `onClear` and
   `onSelectionChanged` (D51): the field must behave the same with allow-all policies (the tap
   goes through the gate), and the counts must match the reference's callbacks; a failure
   line starting with `modifiers:` is new. The comparators changed too (D145, D146, D211, D212,
   D213): an animation cell under a loaded simulator may now fail with a precision note where
   it passed, an unlabelled leaf in either accessibility tree is now a difference.
8. Right to left, iOS 18.6, `clear` and every script with text (D67): the clone's input now takes
   the remaining width, so a touch on the empty part puts the caret at the start of the text
   (the reference's `0+0`); and `backspace-select` / `backspace-delete` with software input
   where the Arabic keyboard allows (D9: the clamp).
9. AX5 with content, every script (D66): the clone keeps the glyph as an accessibility element;
   the accessibility comparator should now see the same `Image` node on both sides.
10. `focus-round-trip`, `type`, `text-to-token` on iPhone 15 at L (D23, D204 touched the text
    path; D144 the attachment; none of them should move a pixel or a log entry).
