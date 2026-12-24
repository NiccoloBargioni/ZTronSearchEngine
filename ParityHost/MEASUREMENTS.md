# Parity measurements on every bootable iOS simulator runtime

Measured on 2026-11-19 in a git worktree of this repository, on the code of commit `1473763`
(`cee4620` plus the defects audit). This file records what the parity host measured, in the
order it was measured, so that a reader who did not watch can tell what ran, what could not,
and what the numbers were before and after the one fix made here (the iOS 26 and 27 samples).
Per-cell results live under `Results/ios-<version>/...` (gitignored); the committed evidence is
`Results/summary.md` and `Results/summary.csv`, which this run rewrote.

Durations are wall-clock, each with the load average (`uptime`, 1/5/15 min) at the time, because
other agents were building Swift on the same Mac throughout and the load, not the work, set most
of the durations.

## 1. Environment

| Item | Value |
|---|---|
| Mac | Apple M3, 24 GB, macOS 27.0 (26A428) |
| Xcode | 27.0 (27A266a), Swift 6.4 (swiftlang-6.4.0.34.1) |
| iOS runtimes that do not boot | 15.0 (19A339): "not supported on hosts after macOS 14.99.0"; 15.5 (19F70) and 16.0 (20A360): "not supported on hosts after macOS 26.99.99" |
| iOS runtimes that boot | 17.5 (21F79), 18.0 (22A3351), 18.2 (22C150), 18.4 (22E238), 18.5 (22F77), 18.6 (22G86), 26.0.1 (23A8464), 26.1 (23B86), 26.2 (23C54), 26.5 (23F77), 27.0 (24A434) |
| Spec matrix (12.5) | 15.5, 16.4, 17.5, latest 18.x (18.6), current beta (27.0): 15.5 and 16.4 cannot run on this Mac, 16.4 is not even installed (16.0 is, and does not boot either) |
| Device types used | iPhone 15 (3x, all versions), iPhone SE (3rd generation) and iPad (10th generation) (spec versions only); `matrix.py` creates `ztron-parity-<os>-<device>` simulators |
| Simulators booted at once | at most 2 (`--jobs 2`), every simulator shut down after its step |
| Load before the first step | 1.71 1.77 3.27 |

Not measured here, with the reason: iOS 15.5 and 16.4 (runtime does not boot; `matrix.py`
writes their 6,400 cells as `not-runnable` with the runtime's message, unchanged from the
committed results); physical devices (none attached; the host is simulator-only); the full
16,000-cell matrix (at the rates below one appearance and content size of 40 cells takes
several minutes, so 400 configurations would take days on this shared Mac); `--record-reference`
snapshots (not asked for).

## 2. Host app build

`xcodebuild build-for-testing -project ParityHost/App/ParityHost.xcodeproj -scheme ParityHost
-destination "generic/platform=iOS Simulator" -derivedDataPath ParityHost/.derived/app`, the
command `Tools/matrix.py` runs, into a fresh derived-data directory of the worktree.

| Measure | Value |
|---|---|
| Wall time | 21 s (load 2.72 1.98 3.19 before, 5.64 2.67 3.41 after) |
| Compile steps in the log | 234 |
| Result | `** TEST BUILD SUCCEEDED **`, products `ParityHostApp.app`, `ParityHostUITests-Runner.app`, `ParityHost_iphonesimulator27.0-arm64-x86_64.xctestrun` |
| Warnings | 8 lines: 3 distinct `ld: warning: building for iOS-simulator-15.0, but linking with dylib ... which was built for newer version 17.0` (XCTest, XCUIAutomation, libXCTestSwiftSupport; each printed twice, once per architecture) for the `ParityHostUITests` target, the deployment-target warning the README notes; 2 `appintentsmetadataprocessor ... Metadata extraction skipped, no AppIntents.framework dependency found` |

21 s is not a cold compile of the three packages and the app: Xcode 27 keeps a compilation
cache (`CompilationCache.noindex`) and the same sources had been built in the main checkout
earlier in the day, so most steps were cache hits. The log is `ParityHost/.derived/matrix/build.log`
(not committed).

## 3. Parity package tests per iOS major

`cd ParityHost && xcodebuild test -scheme ZTronSearchEngineUIParity -destination
"platform=iOS Simulator,id=<udid>" -derivedDataPath .derived/package`, on a stock simulator
of each major (not the `ztron-parity-*` ones, which were sampling at the same time), run one
after the other, each simulator shut down afterwards. The first run built the package; the
others reused the build. `TEST_RUNNER_ZTRON_PARITY_RESULTS` was set so `HostCapabilityTests`
also wrote `host-capabilities-ios-<version>.json` (kept under `ParityHost/.derived/package-results/`).

| iOS | Simulator | Tests | Result | `HostCapabilityTests` duration | Wall time (build + boot + test) | Load before / after |
|---|---|---:|---|---:|---:|---|
| 17.5 | iPhone 15 | 20 (19 `ComparatorTests` + 1 `HostCapabilityTests`) | 20 passed, 0 failed | 3.6 s | 33 s | 4.96 3.89 3.83 / 106.75 26.86 12.05 |
| 18.6 | iPhone 16 | 20 | 20 passed, 0 failed | 9.3 s | 31 s | 106.75 26.86 12.05 / 259.93 73.12 29.45 |
| 26.5 | iPhone 17 | 20 | 20 passed, 0 failed | 43.9 s | 71 s | 259.93 73.12 29.45 / 238.60 111.19 47.61 |
| 27.0 | iPhone 17 | 20 | 20 passed, 0 failed | 19.0 s | 59 s | 238.60 111.19 47.61 / 286.52 142.98 63.49 |

The load averages above 100 are the first boots of the iOS 26.5 and 27.0 simulators (their
daemons, `diskimagesiod` mounting the runtime) on top of the sampling simulator and other
agents' builds; `vm.swapusage` stayed at 86 MB used of 1 GB throughout, so nothing swapped.
The 26.5 log carries 54 `CHHapticPattern ... hapticpatternlibrary.plist` errors from
`UIKBFeedbackGenerator` (the keyboard's haptics have no pattern library in an `xctest`
process); no other version printed them, and no run printed a compiler warning.

What a host-less bundle can do, per `host-capabilities-ios-<version>.json`, is the same on all
four versions:

| Capability | 17.5 | 18.6 | 26.5 | 27.0 |
|---|---|---|---|---|
| `hasApplication` | no | no | no | no |
| `rendersSnapshots` (`drawHierarchy` produced non-white pixels) | yes | yes | yes | yes |
| `becomesFirstResponder` | yes | yes | yes | yes |
| `deliversEditingEvents` (`insertText` raised `editingChanged`) | no | no | no | no |
| `consultsTheDelegate` (`shouldChangeCharactersIn` asked) | no | no | no | no |
| `reachesSwiftUIBindings` | no | no | no | no |
| `hasAccessibilityRuntime` | no | no | no | no |
| `canRunTheMatrix` | no | no | no | no |

Two things are worth noting against the README's account of the host-less bundle. First,
`rendersSnapshots` is `true` on every version including 17.5, where the README says
`drawHierarchy` fails with "Render server returned error". Every log does print
`[Snapshotting] Rendering a view (UIWindow) that has not been committed to render server is
not supported` once, but the image still held non-white pixels, so with Xcode 27's `xctest`
the fallback renderer draws something; whether it draws what the render server would is not
something this test checks, and the keyboard and accessibility findings alone still keep the
matrix in the app. Second, nothing differs between the four majors: the toolchain pin the
test exists for has not moved between iOS 17 and 27. The test passes on every version because
it asserts consistency, not any particular value.

## 4. Sampling UIKit on every runtime that boots

`Tools/sample.sh --os <version> --device "iPhone 15" --skip-build`, one version per run because
`sample.py` writes one file per major (`Samples/ios-<major>.json`); after each run the file was
copied to `ParityHost/.derived/samples-by-version/ios-<version>.json` and the committed
`ios-17.json` / `ios-18.json` were restored before the generator was used again. One sampling
run is 16 launches of the sampler test (12 content sizes, 3 further appearances, the behavior
profile of 32 elementary actions on both fields) and took 8 to 10.5 minutes per version on
this loaded Mac.

| iOS | Wall time | Load before / after | Outcome |
|---|---:|---|---|
| 17.5 | 489 s | 4.96 3.89 3.83 / 599.63 354.27 173.81 | sampled |
| 18.0 | 593 s | 599.63 354.27 173.81 / 894.02 975.33 577.86 | sampled; see the note on lost keys below |
| 18.2 | 508 s | 894.02 975.33 577.86 / 63.84 262.34 380.73 | sampled |
| 18.4 | 521 s | 63.84 262.34 380.73 / 61.23 193.74 320.39 | sampled |
| 18.5 | 504 s | 61.23 193.74 320.39 / 176.42 132.79 232.80 | sampled |
| 18.6 | 629 s | 176.42 132.79 232.80 / 135.11 303.98 310.97 | sampled |
| 26.0.1, 26.1, 26.2, 26.5, 27.0 (first attempt, committed sampler) | 56–236 s each | up to 800.45 966.75 560.58 | **failed** at the first content size: `the host app answered sample with: the reference field has no rounded background view` (`ReferenceSampler.swift:86`) |
| 26.5, 27.0 (second attempt, sampler changed, see 4.3) | see 4.3 | | sampled |

The load averages of 500 to 1000 between 15:34 and 15:50 were caused by this step itself:
`sample.py` exits with `sys.exit` when the sampler writes nothing, *before* the line that shuts
the simulator down, so the five failed 26.x/27.0 attempts left five freshly booted simulators
running next to the two that were working (seven at once). They were shut down by hand at
15:47, and `sample.py` now shuts the simulator down before it exits on a failure (the `fail`
helper in `sample_version`; it is one of the three tool changes of this run, all listed in 4.3).
Swap stayed at 86 MB used, but the 18.0 sampling, which ran during the spike, lost keystrokes.

### 4.1 iOS 17.5 and the five 18.x minors: identical to the committed samples

At the default content size every length, every color and every behavior flag is the same on
17.5, 18.0, 18.2, 18.4, 18.5 and 18.6, and the same as in the committed `ios-17.json` and
`ios-18.json`. The only values that move between runs are the two frame-counted durations:

| Metric (L, iPhone 15) | 17.5 | 18.0 | 18.2 | 18.4 | 18.5 | 18.6 | committed 17 / 18 |
|---|---:|---:|---:|---:|---:|---:|---:|
| Token insertion (s) | 0.017 | 0.017 | 0.033 | 0.05 | 0.033 | 0.05 | 0 / 0.017 |
| Cancel animation (s) | 0.25 | 0.233 | 0.233 | 0.233 | 0.233 | 0.233 | 0.25 / 0.233 |

Those are one to two frames of jitter in the display-link recording (`tokenInsertionRecording`
reads "2 changed of 89 frames" one run and "3 changed of 88" the next); the generator takes the
median over the twelve content sizes rounded to whole frames, which is the same in every run.
Every other difference between a fresh sample and its committed counterpart is an object
address in a `tokenSelectedFillSource` description string, or, in the 18.x behavior profiles,
a lost keystroke (below). The behavior flags are the same everywhere: `clearRemovesTokens`
yes, `clearBeginsEditing` yes, `typingReplacesSelectedTokens` no, `submitKeepsEditing` yes,
`conversionSelectsToken` yes.

What the CI `sample` job would see (`python3 Scripts/generate_ui_assets.py --check` with the
fresh sample standing in for the committed one of its major):

| Fresh sample in place of | `--check` | Generated difference |
|---|---|---|
| 17.5 → `ios-17.json` | exit 0 | none |
| 18.6 → `ios-18.json` | exit 0 | none |
| 18.0, 18.2, 18.4, 18.5 → `ios-18.json` | exit 1 | only the comment `/// Sampled on iOS 18.x (iPhone 15).` (no metric, flag or color changes) |

So the drift check holds on 17.5 and 18.6, and the four other 18.x minors differ from 18.6 in
nothing the product reads. Metrics worth having in the record, identical across all six
(default content size, iPhone 15 at 3x): field 36 pt high, corner radius 10 (continuous),
glyph at (6, 8.33) 20.33 x 18.67 pt, text leading 31.33, text trailing 7 (34.67 with the clear
button), first baseline 24.33, clear button 19.67 x 19 at y 8.67 trailing 5.67, token 24.33 pt
high at y 6 with radius 4, horizontal padding 4, icon spacing 4, label top 2, font 17, token
spacing 3, leading inset 1.67, token-to-text spacing 2.67, width limit 157 pt, overflow fade
50 pt, Cancel 53 x 30 at y 2 spaced 11 pt with a 17 pt title at y 6.67. Field height by
content size (xS → AX5): 31, 32.67, 34.33, 36, 39.33, 42.67, 47.33, 55.67, 65.33, 78.67,
91.67, 101.33.

Lost keys during the load spike: in the 18.0 behavior profile (sampled while the load average
was 600 to 900) the actions `type`, `tap-token-after-typing` and the five backspace actions
record "the software keyboard delivered nothing to the reference for type("ab")" or logs that
stop after `didBeginEditing`, on the reference and on the clone alike. The five flags were
unaffected (they are derived from other actions), and the per-action event profile is not an
input of the generator, but the 18.0 profile should not be used as evidence of anything. The
18.2 to 18.6 profiles, sampled after the spike, are complete.

### 4.2 iOS 26.5 and 27.0: a different control (never sampled before)

The committed sampler cannot sample iOS 26 or 27 at all. On both, `UISearchBar`'s text field
is Liquid Glass: a `DiagnosticsUITests` dump on 26.5 (`ParityHost/.derived/dump-26.5/`)
shows no subview of the `UISearchBarTextField` with `layer.cornerRadius > 0`; the background
is a `_GlassGroupView` → `GlassGroupLayerView` → `_UIMaterialDefinitionView` →
`UISDFBackdropView` (`CABackdropLayer` with a `glassBackground` filter) and `UISDFView`
(`CASDFLayer`, a signed-distance-field shape) stack whose layers sit in the field's layer
tree without being subviews, and the capsule comes from the field's own corner
configuration (`UIView.cornerConfiguration`, new in iOS 26; `effectiveRadius(corner:)`
answers 22 at the default size). `ReferenceSampler.sampleEmptyField` therefore threw
"the reference field has no rounded background view" on every 26.x and on 27.0. With the
sampler change of 4.3 both versions were sampled (26.5: 577 s, load 217.61 316.57 317.16
before; 27.0: 661 s, load 69.14 165.84 241.53 before; both second attempts with the final
sampler build, a first pair of attempts with an intermediate build having been discarded
because its symbol identification was wrong, see 4.3).

What differs from iOS 18 at the default content size, iPhone 15, light (`*` = differs
between 26.5 and 27.0 as well):

| Metric (L) | 18.6 (committed) | 26.5 | 27.0 |
|---|---:|---:|---:|
| Field height | 36 | 44 | 44 |
| Corner radius / curve | 10 continuous (layer) | 22 continuous (corner configuration: a capsule) | 22 |
| Bar height / field inset in bar | 56 / (8, 10) | 64 / (8, 10) | 64 / (8, 10) |
| Glyph frame | (6, 8.33) 20.33 x 18.67 | (12, 12) 20.67 x 19.33 | (12, 12) 20.67 x 19.33 |
| Glyph image | `magnifyingglass` 17 pt medium scale regular weight, tint `secondaryLabel` | same symbol, shown at the medium weight, tint **black** (`otherColors.glyph` light (0, 0, 0, 1), through a `vibrantColorMatrix` filter) | same; the image's own height is 19.33 instead of 18.67 and its insets changed (SF Symbols 8) |
| Text / content leading | 31.33 | 39.67 | 39.67 |
| Text trailing (plain / with clear button) | 7 / 34.67 | 7 / 44 | 7 / 44 |
| Text rect / editing rect | (31.33, 2, 338.67, 32) | (39.67, 2, 330.33, 40) | same as 26.5 |
| Placeholder rect | (31.33, 8, 53.33, 20.33) | (39.67, 12, 54.67, 20.33) | same |
| First baseline | 24.33 | 28.33 | 28.33 |
| Text, placeholder and token font | `.SFUI-Regular 17` | `.SFUI-Medium 17` (weight 0.23) | same |
| Clear button | 19.67 x 19 at y 8.67, trailing 5.67, `xmark.circle.fill` 17 pt medium scale regular weight | 20 x 20 at y 11.67, trailing 14.33, `xmark.circle.fill` 17 pt medium scale **medium weight** (`textStyle=Body, weight=Medium, scale=Medium`), drawn opaque black (`clearGlyph` light (0, 0, 0, 1)) instead of 60% `secondaryLabel` | same |
| Token | 24.33 high at y 6, radius 4, paddings 4 / 4, label y 2, font 17, spacing 3, leading inset 1.67, to text 2.67 | 24.33 high at **y 10**, otherwise identical | same |
| Token icon | 17 pt small scale regular weight | 17 pt small scale **medium weight** | same |
| Token fills | opaque | `tokenFill` and `tokenSelectedFill` resolve to the same `UIColor`s, but the pixels show them translucent (light `tokenFill` drawn as (0.52, 0.52, 0.54, 0.94) on 26.5, (0.41, 0.41, 0.44, 0.76) on 27.0): glass tokens | * |
| `searchFieldFill` | `tertiarySystemFill` (0.463, 0.463, 0.502, 0.12) | no `UIColor` at all; solved from pixels: light (0.99, 0.99, 0.99, 0.87), dark (0.10, 0.10, 0.10, 0.75) | * light (0.98, 0.98, 0.98, 0.54), dark (0.35, 0.35, 0.35, 0.41): the glass is more transparent on 27 |
| `tokenSelectedFill` light | (0, 0.478, 1, 1) | (0, 0.533, 1, 1) (`systemBlue` moved) | same |
| `placeholderText` | (0.235, 0.235, 0.263, 0.6) | same | same |
| Cancel button | 53 x 30 at y 2, title at y 6.67 | **44 x 44 at y 0**, spacing 11, title 17 pt at y -10 (a round glass button; the title label's frame is above the button's bounds as UIKit lays it out) | same |
| Token insertion | 0.017 s | 0.033 s | 0.033 s |
| Cancel animation | 0.233 s | 0.383 s | 0.4 s * |
| Overflow fade | 50 pt | 50 pt | 50 pt at 9 sizes, **0 at xLarge, AX1 and AX5** * |
| Behavior flags | yes / yes / no / yes / yes | identical | identical |
| Field height by size (xS → AX5) | 31 … 101.33 | 38, 40, 42, 44, 48, 52, 58, 68, 80, 96, 112, 124 | same as 26.5 |

The five behavior flags and the whole behavior profile (32 actions) are the same as on 17
and 18. Token geometry is unchanged except that the field around it is 8 pt taller and the
token moved down 4 pt with it. Everything about the chrome changed: a 44 pt capsule of glass
with no fill color, medium-weight text and symbols, a black glyph and clear button, a round
44 pt Cancel button, slower Cancel animation. The three 27.0 content sizes whose overflow
fade reads 0 (xLarge, AX1, AX5) are sizes where the sampler read the clipped token's
gradient mask with its stops at `[0, 0, 0, 1, 1, 1]`, a fade of no length, where the other
nine sizes and all twelve of 26.5 read `[0, 0, 0, -0.14, 0.26, 1]` over a 125.67 pt frame,
i.e. 50 pt (the raw per-size samples under `ParityHost/.derived/samples/27.0/` keep the
stops). The degenerate stops look like a mask read before UIKit had laid the fade out rather
than a change of the fade at three unrelated sizes, but it was left as sampled: the
generator writes it into the 27 table as a 0 pt fade at those three sizes, and a re-sample
would be the way to settle it.

The generator takes both samples (`python3 Scripts/generate_ui_assets.py --samples <dir>
--check` with 17, 18, 26 and 27 exits 1 for drift to apply, not 2 for an invalid sample),
with this warning, which matters for section 6:

    note: the colors sampled on iOS [17, 18, 26] differ from those of iOS 27, which the catalog carries

The asset catalog has no variant per OS version, so once iOS 27 is the newest sample its
colors become the colors of every version: `searchFieldFill` turns from a 12% grey into a
54% near-white, `clearGlyph` from 60% `secondaryLabel` into opaque black, on iOS 17 and 18
too. (That was the generator as committed; 6.2 replaced the single catalog with one colorset
per color and sampled major.)

### 4.3 Changes made to the tools in this run (not to the product)

1. `ParityHost/Sources/ZTronSearchEngineUIParity/ReferenceSampler.swift`: the background is
   now looked for in three places: the first subview with `layer.cornerRadius > 0` (as
   before), else the first owner of a layer in the field's layer tree that rounds its corners,
   else the field itself; "rounds its corners" means `layer.cornerRadius > 0` or, from iOS 26,
   `effectiveRadius(corner: .allCorners) > 0` (`ReferenceSampler.cornerRadius(of:)`, also used
   for the token's radius). The background rect is converted through the layer tree. A note
   is written when the radius came from a corner configuration. On 26.5 and 27.0 the match
   is the `UISearchBarTextField` itself.
2. Same file, `identifySymbol`: the search for the symbol configuration that reproduces an
   image's size now also tries the medium and semibold weights (iOS 26 draws the clear button,
   the token icon and the glyph at the medium weight; their images are a little larger than
   the regular ones, so no regular configuration had their size and `clearPointSize`,
   `glyphShownPointSize` and `tokenIconShownPointSize` were missing or wrong, which the
   generator rejects: "clearPointSize is 18 at xSmall, not the font size 14"). Among the
   matches, the one at the font's point size is preferred, then the medium scale, then the
   earlier weight; a weight other than regular is recorded in `<key>SymbolWeight` /
   `<key>ShownSymbolWeight`. On 17.5 and 18.6 the result is unchanged: both were sampled
   again with the final build as a control (16:47 to 17:01), and at all twelve content sizes
   every metric other than the two frame-counted durations is identical to the committed
   sample, including every symbol point size and scale (`ParityHost/.derived/samples/18.6/`
   and `17.5/`, compared size by size). Those two control runs stopped at the behavior
   profile ("the behavior sampler wrote nothing", see below), so they wrote no merged file;
   the appearance and metrics samples are complete.
3. `ParityHost/Sources/ZTronSearchEngineUIParity/Diagnostics.swift`: the view and layer
   dumps print `effectiveRadius=` on iOS 26+ when a view rounds its corners through its
   corner configuration only.
4. `ParityHost/Tools/sample.py`: a failed sampler run shuts its simulator down before
   exiting (the `fail` helper); and a color "drawn" with an opacity above 1, which the
   two-background solve produces when glass changes what is behind it, is no longer taken as
   the drawn color (the resolved `UIColor` is kept and a note says why). Without the second
   change the 26.5 `tokenSelectedFill` dark variant would have been written as
   (0.152, 0.677, 0.923, **1.084**).

5. `ParityHost/App/ParityHostUITests/ParityRemote.swift` and `ParityMatrixUITests.swift`
   (made during step 5, see 5.2): before the first hardware cell of every app process the
   driver types one hardware key into a focused field of a throwaway setup under an expected
   failure (`absorbHardwareKeyboardAnnouncement`). On iOS 26.0 and 26.5 the simulator's
   "keyboard detected" announcement (`Tastiera inglese (Stati Uniti) rilevata`, an alert of
   SpringBoard) came at the first hardware key of the matrix's app although
   `testPrepareHardwareKeyboard` had run on that simulator; the alert vanished within two
   seconds, XCUITest's interruption handling failed to find it ("Failed to get matching
   snapshot: No matches found for Descendants matching type Alert") and the whole test
   method ended, leaving 30 of 40 cells unreached. Runs started after 17:04 use this build;
   it changes nothing about what a cell measures.

Nothing in `Sources/ZTronSearchEngineUI` (the product) was changed by hand; section 6 covers
what the generator wrote.

## 5. Baseline matrix on the committed code

`Tools/run-matrix.sh --results ParityHost/Results --skip-build` with the host app built in
step 2 (the clone is the committed `ZTronSearchEngineUI`; the sampler changes of 4.3 do not
touch anything a cell measures), one or two simulators at a time. A run of one appearance and
content size is 40 cells: both directions, both inputs, the ten scripts. The committed
`Results/summary.md` of commit `cee4620` was copied to `ParityHost/.derived/summary-before.md`
first; its numbers for the same configurations are quoted as "before".

Per-cell timing: the median cell took 5.2 to 6.7 s; a 40-cell configuration took 267 to
330 s of wall time plus the boot of its simulator and the one-off hardware-keyboard
preparation test.

### 5.1 iPhone 15, light, L: 17.5 and every 18.x

| iOS | Pass | Fail | Not runnable | Pixels | Metrics | Event log | Accessibility | Animation | State | Worst px % | Worst ΔE | Worst metric (pt) | Wall time | Load at start | Before (`cee4620`) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---|
| 17.5 | 17 | 14 | 9 | 17/31 | 21/31 | 30/31 | 30/31 | 2/3 | 30/31 | 20.654 | 100.00 | 50.00 | 267 s | 140.69 585.03 506.96 | 18 pass, 13 fail, 9 n/r |
| 18.0 | 17 | 14 | 9 | 17/31 | 21/31 | 28/31 | 30/31 | 2/3 | 30/31 | 20.623 | 100.00 | 50.00 | 295 s | (same run) | not in the matrix |
| 18.2 | 15 | 16 | 9 | 18/31 | 21/31 | 28/31 | 31/31 | 0/3 | 31/31 | 20.623 | 100.00 | 50.00 | 330 s (second attempt) | 83.38 275.32 300.34 | not in the matrix |
| 18.4 | 16 | 15 | 9 | 17/31 | 21/31 | 28/31 | 30/31 | 1/3 | 30/31 | 20.623 | 100.00 | 50.00 | 289 s | (same run) | not in the matrix |
| 18.5 | 17 | 14 | 9 | 17/31 | 21/31 | 28/31 | 30/31 | 2/3 | 30/31 | 20.623 | 100.00 | 50.00 | 305 s | (same run) | not in the matrix |
| 18.6 | 17 | 14 | 9 | 17/31 | 21/31 | 28/31 | 30/31 | 2/3 | 30/31 | 20.623 | 100.00 | 50.00 | 282 s | (same run) | 18 pass, 13 fail, 9 n/r |

The first attempt at 18.2 (16:01, in the same `matrix.py` run as 17.5 and 18.0) died in 6 s
with `ParityHostUITests-Runner ... Early unexpected exit, operation never finished
bootstrapping ... The test runner crashed before establishing connection`, right after the
hardware-keyboard preparation test had succeeded on the same simulator; `matrix.py` wrote its
40 cells as not-runnable with that message and the configuration was run again 20 minutes
later without incident. The crash happened while the load average was above 250.

What the 40 cells are, on every one of these six versions:

- The 9 not-runnable cells are the harness's known limits, not the clone's: 4 hardware
  `backspace-select` / `backspace-delete` cells (both directions; XCUITest does not deliver the
  delete key to either field), 4 RTL software cells whose script types "map" (the Arabic
  on-screen keyboard has no "m" key: `type`, `cancel`, `submit`, `text-to-token`) and 1 RTL
  software cell that types "x" (`token-overflow`). Seven of the nine had already failed the
  pixel or metrics comparison at their initial checkpoint before the driver gave up (the
  result files keep those failures under `checkpoints`), which is the overwrite of finding
  C2-m04-ui-11: the counts below understate the RTL failures by those seven cells.
- The 17 passes are every LTR cell except one. That one, `ltr/hardware/type`, fails on five
  of the six versions with `typed state: text: reference "mp", clone "map"`: the reference
  lost the hardware "a" (its log has `shouldChange(1, 0, "p")` where the clone's has
  `shouldChange(1, 0, "a")`), the flake the cycle-1 verification already saw on 18.6 Pro Max.
  On 18.2 the same cell passed and two other LTR cells failed instead: `text-to-token` in
  both inputs on the animation comparator (`reference 17 ms (2 changed frames), clone 50 ms
  (2), difference 33.3 ms, final frame same`: the clone's two changed frames were 33 ms apart
  under load, where the threshold is one frame) and `software/token-overflow` because the
  on-screen keyboard delivered nothing for "x" to the reference. 18.4 had one such animation
  failure. Those are load flakes of the driver and the display link; the same cells pass on
  the other versions.
- The 13 failures that are the same on every version are all 13 RTL cells that ran, and
  they fail at the **initial** checkpoint, before any input. Two defects of the clone under
  the Arabic right-to-left interface:
  1. With content (`clear`, `tap-select`, `type`, `text-to-token`, `token-overflow`,
     `cancel`, `submit`): `initial metrics: token.0.x reference 222.67, clone 272.67, off by
     50.00 pt` and `token.0.height reference 26.33, clone 24.33, off by 2.00 pt`,
     `token.0.y reference 5.00, clone 6.00`. The reference lays the token out to the left of
     the text ("[Maps] harbor" reading towards the glyph on the right); the clone puts the
     text to the left of the token ("harbor [Maps]"), 50 pt is the width of "harbor" plus
     the spacing. And under the Arabic locale the reference's token is 26.33 pt tall and
     starts at y 5 (the label's line height follows the locale's font metrics), while the
     clone keeps the 24.33 pt sampled under en-US. Pixels: 3.4 to 20.7% differ, ΔE up to
     100 (white text over blue selection where the other field has background).
  2. Without content (`focus-round-trip`, `clear` after clearing): `initial pixels: 1.081%
     differ (limit 0.5%), max ΔE 28.74`, metrics within 0.33 pt. The difference image shows
     the whole placeholder "Search" and the glyph outline: the clone's placeholder sits a
     fraction of a point off the reference's under RTL. The same cells pass under LTR.

So at the default content size, light appearance, iPhone 15, the clone matches UIKit on
iOS 17.5 through 18.6 for left-to-right interfaces and does not match for right-to-left ones;
nothing distinguishes the five 18.x minors from each other or from 17.5 apart from flakes.
Compared with the committed results (18 pass, 13 fail, 9 not-runnable on 17.5 and 18.6) the
one extra failure per version is the dropped-key flake.

### 5.2 iPhone 15, light, L: every 26.x and 27.0 (never in the committed results except 27.0)

| iOS | Pass | Fail | Not runnable | Pixels | Metrics | Event log | Accessibility | Animation | State | Worst px % | Worst ΔE | Worst metric (pt) | Wall time | Load at start | Before (`cee4620`) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---|
| 26.0.1 | 0 | 35 | 5 | 0/35 | 0/35 | 26/35 | 29/35 | 0/3 | 29/35 | 98.528 | 100.00 | 39965.67 | 246 s (second attempt) | 6.52 62.10 103.84 | not in the matrix |
| 26.1 | 0 | 30 | 10 | 0/30 | 0/30 | 21/30 | 20/30 | 0/3 | 22/30 | 98.528 | 100.00 | 39965.67 | 328 s | 20.16 120.89 194.67 (run start) | not in the matrix |
| 26.2 | 0 | 31 | 9 | 0/31 | 0/31 | 22/31 | 20/31 | 0/3 | 23/31 | 98.530 | 100.00 | 39965.67 | 267 s | (same run) | not in the matrix |
| 26.5 | 0 | 31 | 9 | 0/31 | 0/31 | 23/31 | 21/31 | 0/3 | 24/31 | 98.532 | 99.30 | 39965.67 | 275 s (second attempt) | (same run) | not in the matrix |
| 27.0 | 0 | 31 | 9 | 0/31 | 0/31 | 23/31 | 0/31 | 0/3 | 24/31 | 98.357 | 99.38 | 889.67 | 442 s | (same run) | 0 pass, 31 fail, 9 n/r |

The first attempts at 26.0 (16:48) and 26.5 (17:02) ended after their ten LTR software cells
with XCUITest's `Failed to get matching snapshot: No matches found for Descendants matching
type Alert`: the simulator's "keyboard detected" announcement had come at the first hardware
key of the matrix's app (see 4.3, item 5). The two were run again at 17:11 with the driver
warm-up; the rows above are those re-runs. The ten LTR software cells of the first attempts
had the same outcome as in the re-runs.

On every 26.x and on 27.0 no cell passes and every cell that ran fails at its **initial**
checkpoint on pixels and metrics, in both directions, because the clone still draws the
iOS 18 field (36 pt grey rounded rectangle) where the reference is the 44 pt glass capsule
of section 4.2. Representative first failures (`ltr/software/focus-round-trip`, the empty
field, identical on 26.1, 26.2, 26.5 and 27.0 to the point):

    initial pixels: 98.357% differ (limit 0.5%), max ΔE 92.46 (limit 2.0), 121134 px over the limit
    initial metrics: field.height reference 44.00, clone 36.00, off by 8.00 pt
    initial metrics: glyph.x reference 12.00, clone 6.00, off by 6.00 pt
    initial metrics: baseline reference 28.33, clone 24.33, off by 4.00 pt
    initial metrics: glyph.y reference 12.00, clone 8.33, off by 3.67 pt
    initial metrics: glyph.height reference 19.33, clone 18.67, off by 0.67 pt

and with content (`ltr/software/clear`): `clearButton.x reference 342.67, clone 351.67, off
by 9.00 pt`, `token.0.x reference 41.33, clone 33.00, off by 8.33 pt`, `token.0.y reference
10.00, clone 6.00, off by 4.00 pt`. The 98% of differing pixels are the whole slot: the
clone's grey fill against the reference's white glass over the stage, so even the background
pixels disagree. These are exactly the sampled differences of 4.2 (field height +8, glyph
+6/+3.67, baseline +4, clear button 9 pt further in, token 8.33 pt further in and 4 pt down),
which is what section 6 feeds the clone.

Beyond the geometry, per version:

- **Accessibility, 27.0 only**: all 31 cells fail the accessibility comparator, 20 of them on
  nothing else but pixels and metrics. The reference's tree on iOS 27 lists the search field
  first and the glyph image second (`node 0 type: reference SearchField, clone Image`,
  `node 1 type: reference Image, clone SearchField`); the clone, and the reference on 17
  through 26, list the glyph first. On 26.1 and 26.2 the accessibility comparator passes
  20 of 30 cells (the 10 failures are RTL cells and the cells with selection, where the
  value strings differ: `node 0 value: reference "Maps, Tips, \u{FFFC}\u{FFFC}", clone nil`).
- **Event log and state, 26.x and 27.0**: 21 to 24 of 31 cells pass both; the 7 to 9 that
  fail are the RTL cells where the reference lost its content on the first tap (below) and
  the `text-to-token` cells.
- **Animation**: 0 of 3 on every version. `text-to-token`: the clone's two changed frames are
  33 to 50 ms apart against the reference's 17 ms, with the same final frame. On 17/18 the
  same comparator passes 2 of 3; on 26/27 the reference's animation itself may have changed
  (its `tokenInsertionDuration` sampled 0.033 s instead of 0.017 s) and the clone did not
  have that value yet.
- **RTL on 26.x and 27.0**: `token.0.x reference 45.67, clone 272.67, off by 227.00 pt` and
  `glyph.x reference 344.33, clone 350.67`, `clearButton.x reference 14.33, clone 5.67`: on
  these versions the reference lays the token out at the far left of the right-to-left field
  (45.67 pt from the leading edge of the slot) where on 17/18 it was at 222.67. In the two
  `clear` cells the reference reached the `editing` checkpoint with `text: reference "",
  tokens: reference []` against the clone's `"harbor"`, `["Maps"]`, and the driver then found
  "no clear button to tap" on the reference: the tap meant to focus the field (at the
  reference's reported text point) cleared it instead, which means the reference's clear
  button sits under that point on 27 in RTL, so those two cells say nothing about the clone.
  On 26.1 and 26.2 the worst metric of the run, 39,965.67 pt, is `token.0.x` of the
  reference's second token at the `converted` checkpoint of `rtl/hardware/text-to-token`:
  UIKit parks the view of a token it has scrolled out of the line far off to the left, and
  the capture reports that frame as the token's.
- On 26.0.1 four more cells ran than usual because the driver's checks came out differently
  in RTL: the four RTL `backspace-*` cells and the RTL `cancel` and `type` cells failed with
  `driver: reference: the reference does not have keyboard focus for backspace` (or did not
  reach the "m" check), the reference having lost focus after the focusing tap, the same
  tap-hits-the-clear-button geometry as on 27.0; they count as failures, not as not-runnable.
- Not runnable: the same 9 driver limits as on 17/18 (4 hardware backspace, 4 "m", 1 "x"),
  plus on 26.1 one `rtl/hardware/cancel` cell cut short because the reference's app stopped
  reporting itself idle, and on 27.0 one `rtl/software/tap-select` cut short for the clone's
  app, the known stall of the README.

Compared with the committed results for 27.0 (0 pass, 31 fail, 9 not-runnable, worst pixel
98.357%, worst metric 889.67 pt), the picture is unchanged, and 26.0.1 through 26.5 behave
like 27.0 apart from the accessibility order, which only 27 changed.

### 5.3 The spec versions that boot (17.5, 18.6, 27.0): dark, bold text, AX5, iPhone SE, iPad

Each row is one configuration of 40 cells on the committed clone (iPhone 15 unless named):

| os | device | appearance | contentSize | Cells | Pass | Fail | Not runnable | pixels | metrics | eventLog | accessibility | animation | state | Worst px % | Worst ΔE | Worst metric pt | Median s/cell |
|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 17.5 | iPad (10th generation) | light | L | 40 | 0 | 31 | 9 | 0/31 | 19/31 | 21/31 | 27/31 | 0/3 | 27/31 | 26.164 | 100.00 | 254.50 | 5.8 |
| 17.5 | iPhone 15 | bold-text | L | 40 | 0 | 31 | 9 | 0/31 | 0/31 | 31/31 | 31/31 | 0/3 | 31/31 | 22.308 | 100.00 | 52.33 | 5.2 |
| 17.5 | iPhone 15 | dark | L | 40 | 18 | 13 | 9 | 18/31 | 21/31 | 31/31 | 31/31 | 2/3 | 31/31 | 20.217 | 84.66 | 50.00 | 5.7 |
| 17.5 | iPhone 15 | light | AX5 | 40 | 0 | 31 | 9 | 0/31 | 2/31 | 29/31 | 4/31 | 0/3 | 29/31 | 55.394 | 100.00 | 154.67 | 7.1 |
| 17.5 | iPhone SE (3rd generation) | light | L | 40 | 0 | 31 | 9 | 0/30 | 20/30 | 30/30 | 30/30 | 0/3 | 30/30 | 21.752 | 100.00 | 50.50 | 5.1 |
| 18.6 | iPad (10th generation) | light | L | 40 | 0 | 31 | 9 | 0/31 | 21/31 | 29/31 | 31/31 | 0/3 | 31/31 | 17.297 | 100.00 | 50.50 | 5.3 |
| 18.6 | iPhone 15 | bold-text | L | 40 | 0 | 31 | 9 | 0/31 | 0/31 | 29/31 | 31/31 | 0/3 | 31/31 | 22.302 | 100.00 | 52.33 | 5.4 |
| 18.6 | iPhone 15 | dark | L | 40 | 18 | 13 | 9 | 18/31 | 21/31 | 29/31 | 31/31 | 2/3 | 31/31 | 20.182 | 84.66 | 50.00 | 5.1 |
| 18.6 | iPhone 15 | light | AX5 | 40 | 0 | 31 | 9 | 0/31 | 2/31 | 27/31 | 4/31 | 0/3 | 29/31 | 55.317 | 100.00 | 154.67 | 6.5 |
| 18.6 | iPhone SE (3rd generation) | light | L | 40 | 0 | 31 | 9 | 0/31 | 21/31 | 28/31 | 31/31 | 0/3 | 31/31 | 21.665 | 100.00 | 50.50 | 5.2 |
| 27.0 | iPad (10th generation) | light | L | 40 | 0 | 14 | 26 | 0/14 | 0/14 | 11/14 | 0/14 | 0/2 | 12/14 | 97.739 | 100.00 | 890.00 | 7.0 |
| 27.0 | iPhone 15 | bold-text | L | 40 | 0 | 31 | 9 | 0/31 | 0/31 | 23/31 | 0/31 | 0/3 | 24/31 | 98.357 | 100.00 | 929.33 | 6.2 |
| 27.0 | iPhone 15 | dark | L | 40 | 0 | 31 | 9 | 0/31 | 0/31 | 23/31 | 0/31 | 0/3 | 24/31 | 98.600 | 100.00 | 889.67 | 6.1 |
| 27.0 | iPhone 15 | light | AX5 | 40 | 0 | 33 | 7 | 0/33 | 0/33 | 23/33 | 4/33 | 0/3 | 28/33 | 99.563 | 100.00 | 1698.67 | 6.9 |
| 27.0 | iPhone SE (3rd generation) | light | L | 40 | 0 | 31 | 9 | 0/31 | 0/31 | 22/31 | 0/31 | 0/3 | 24/31 | 97.753 | 99.38 | 890.00 | 4.9 |

- **Dark, L (17.5 and 18.6)**: the same picture as light: 18 pass, 13 fail, 9 not runnable
  on both, every LTR cell passing (the dropped-key flake did not recur) and every RTL cell
  failing at the initial checkpoint on the token order and height (`token.0.x` off by 50 pt,
  height 26.33 against 24.33) or, empty, on the placeholder pixels (ΔE up to 43.89 in dark).
  Nothing is specific to dark: the sampled dark colors match.
- **Bold text, L (17.5 and 18.6)**: nothing passes; all 28 to 31 cells that ran fail on
  pixels and metrics at the initial checkpoint, LTR included, and on nothing else (event log,
  accessibility and state pass in all but two 18.6 cells). The clone does not follow Bold
  Text for its symbols: `glyph.height reference 19.33, clone 18.67, off by 0.67 pt` in every
  cell, `clearButton.y reference 7.67, clone 8.67` and `clearButton.height reference 20.00,
  clone 19.00` with content, `token.0.width reference 73.00, clone 73.67` (the bold token
  label is wider in the clone than in the reference by 0.67 pt); pixels 1.5% (empty) to
  4% (with content) differ at ΔE up to 91.90, which is bold text drawn over regular, or the
  reverse. The committed results had the same 31 failures per version.
- **Light AX5 (17.5 and 18.6, iPhone 15)**: nothing passes (0 of 31 on both; before: 0 of
  31). Two things, both already named by the cycle-1 verification: (1) finding C1-s04-ui-08,
  `initial metrics: glyph (reference only)` in 21 cells and, with it, `initial accessibility:
  node count: reference 4, clone 3` / `reference only: Button label="Clear text"` / `node 1
  identifier: reference "magnifyingglass", clone ""`: at accessibility sizes UIKit keeps its
  (hidden) glyph image view and a clear button in the tree and the metrics capture records
  them, while the clone removes its glyph; (2) with tokens, `token.0.height` and `token.0.y`
  differ (18 cells), and pixels differ by 6.8% to 34.8% at ΔE up to 92.46. The empty field
  at AX5 is within the pixel threshold while idle (0.189% at ΔE 7.37, over the ΔE limit only)
  and fails once focused (8.98%). In the two `clear` cells the reference reached `editing`
  with `text: reference "", tokens: reference []`: at AX5 the tap meant to focus it hit its
  clear button, as on 27.0 in RTL, so those two say nothing about the clone.
- **Light L on iPhone SE (3rd generation) and iPad (10th generation), 17.5 and 18.6**: both
  2x devices; nothing passes (0 of 31 on each; before: 0 of 31, 0 of 20 on 18.6 iPad). Every
  cell fails on pixels, 14 to 19 per group on pixels alone with metrics within 0.5 pt (14 on the
  17.5 iPad, whose hardware cells that type also fail on the focus drop below): the
  empty field differs by 1.70% (SE) / 0.76% (iPad) at ΔE 28.74 at the initial checkpoint,
  with content by 2 to 4.4% at ΔE 92.46. On a 2x screen the clone's placeholder and text land
  one device pixel (0.5 pt) away from the reference's, which the 3x iPhone 15 does not show;
  in the cells that fail on pixels alone the worst metric is 0.50 pt, exactly the threshold, so
  the metrics comparator passes and only the pixels fail (section 13.2). Device-specific on top
  of that: on 17.5 iPad the two hardware `cancel` cells fail with `driver: clone: the clone
  shows no Cancel button to tap` (`editing metrics: field.width reference 740.00, clone 804.00,
  off by 64.00 pt` left to right, 763.00 against 804.00 right to left; `cancelButton (reference
  only)`): under hardware input on the 17.5 iPad the clone began editing, then ended it at the
  first typed key (`shouldEndEditing`, `didEndEditing` right after the first character), so its
  Cancel button was gone when the driver looked for it (section 13.3). It ended editing early in 14
  of that group's hardware cells: the ten that type and the four backspace cells, whose delete key
  that driver also sent with `typeKey`; in the one software `cancel` cell that ran (left to
  right: the right-to-left one found no "m" key), and in the three `cancel` cells that ran on the
  18.6 iPad, it kept editing. One 17.5 SE cell (`ltr/hardware/type`) failed with
  `the host app did not answer finish within 30 s` (a stalled app, the README's known case)
  and one 18.6 SE cell with a software key that did not arrive, both driver flakes.
- **27.0 (dark, bold text, AX5, SE, iPad)**: as light/L on 27.0, nothing passes and every
  cell fails at its initial checkpoint on the glass geometry (98% of pixels; metrics off by
  8 to 1698 pt) plus the accessibility order. The iPad 27.0 run stalled: `the app stopped
  reporting itself idle: XCUITest waited more than 30 s` on three cells, and the 15-minute
  configuration timeout cut it at 14 cells compared (22 recorded as not reached). Run again
  on 2026-11-20 at 09:05 it did the same: 14 cells compared in 905 s, two cut short by
  `the app stopped reporting itself idle: XCUITest waited more than 30 s for it before
  tapField` on the reference, then the timeout. On the 27.0 iPad the reference's app
  process stalls reproducibly (the README's known stall, which elsewhere hit one cell in
  forty), so that configuration has 14 compared cells, all failing on the glass geometry,
  and 26 not runnable.


### 5.4 Step 7: 18.6, iPhone 15, light, all four content sizes

With AX5 from 5.3 and L from 5.1, the light appearance on 18.6 iPhone 15 is now measured at
every content size of the matrix (XS and XXXL run on 2026-11-20 at 09:05, on the committed
clone's build):

| os | device | appearance | contentSize | Cells | Pass | Fail | Not runnable | pixels | metrics | eventLog | accessibility | animation | state | Worst px % | Worst ΔE | Worst metric pt | Median s/cell |
|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 18.6 | iPhone 15 | light | AX5 | 40 | 0 | 31 | 9 | 0/31 | 2/31 | 27/31 | 4/31 | 0/3 | 29/31 | 55.317 | 100.00 | 154.67 | 6.5 |
| 18.6 | iPhone 15 | light | L | 40 | 17 | 14 | 9 | 17/31 | 21/31 | 28/31 | 30/31 | 2/3 | 30/31 | 20.623 | 100.00 | 50.00 | 5.3 |
| 18.6 | iPhone 15 | light | XS | 40 | 0 | 31 | 9 | 0/31 | 19/31 | 29/31 | 31/31 | 0/3 | 31/31 | 17.797 | 100.00 | 42.00 | 5.7 |
| 18.6 | iPhone 15 | light | XXXL | 40 | 0 | 30 | 10 | 0/30 | 15/30 | 28/30 | 30/30 | 0/3 | 30/30 | 26.290 | 100.00 | 65.00 | 5.3 |

- **XS**: nothing passes (before: 0 of 31). The empty field differs by 0.233% of pixels at
  ΔE 6.09, under the count limit but over the ΔE limit, and the difference image outlines
  the magnifying glass only (the finding D35 example): at 14 pt the clone's glyph is not
  rasterized as UIKit's. With content 2.7% at ΔE 91.77. Metrics pass in 19 of 31 cells; the
  12 that fail are the RTL cells (token order and height, worst 42 pt).
- **XXXL**: nothing passes (before: 0 of 31), but the clone is closest here: the empty field
  differs by 0.236% at ΔE 7.09 and the field with a token and text by 0.385% at ΔE 7.50,
  both under the 0.5% count limit and over the ΔE 2 limit, again the glyph's edge pixels.
  Metrics pass in 15 of 30 (RTL again, worst 65 pt). One `rtl/hardware/cancel` cell was cut
  short by a stalled reference app.
- Together with L (17 of 31 pass) and AX5 (0 of 31): the clone matches UIKit at the default
  size and nowhere else on the Dynamic Type axis, for reasons that differ by size: glyph
  rasterization at XS and XXXL, the hidden-glyph capture and token heights at AX5.

## 6. The fix for the sampling gap: iOS 26 and 27 samples installed

Finding C2-m04-ui-01 / C1-s04-ui-02: `sampledVersions` was `[17, 18]` and iOS 26 and 27 were
given iOS 18's metrics and behavior through `nearestSampledVersion`. The 26.5 and 27.0
samples of section 4 are now `Samples/ios-26.json` and `Samples/ios-27.json` (the freshest
minor of each major; 26.0.1, 26.1 and 26.2 were not sampled, see 4.2), and
`python3 Scripts/generate_ui_assets.py` wrote 9 files from them without any change to the
generator: the two samples pass its validation as they are (after the sampler changes of 4.3;
with the committed sampler there would have been no sample at all).

| Step | Result |
|---|---|
| `python3 Scripts/generate_ui_assets.py` | `wrote 9 files from samples of iOS [17, 18, 26, 27]`, plus the note `the colors sampled on iOS [17, 18, 26] differ from those of iOS 27, which the catalog carries` |
| `ZTronSearchFieldMetrics+Sampled.swift` | `sampledVersions` is `[17, 18, 26, 27]`; tables `sampled26` ("Sampled on iOS 26.5 (iPhone 15)") and `sampled27` ("Sampled on iOS 27.0") added, `fallback` and `newestSampled` now come from 27; the 17 and 18 tables are unchanged (372 lines added, none of the old values changed) |
| `Colors.xcassets` | `searchFieldFill`, `tokenFill` (dark high contrast), `tokenSelectedFill` and `clearGlyph` rewritten with iOS 27's values; `tokenText`, `tokenSelectedText`, `placeholderText` unchanged (the state measured in 6.1; superseded by the per-major colorsets of 6.2) |
| `nearestSampledVersion` | 15 → 17, 16 → 17 (unchanged), 26 → 26, 27 → 27 |
| `swift build` (root package) | exit 0, 29 s, 0 warnings (load 167.90 146.29 140.72 at start) |
| `swift test --filter ZTronSearchEngineUITests` | exit 0, 27 s, `ZTronSearchEngineUITests.xctest`: 61 tests, 0 failures, 0 warnings |
| Host app rebuild | see below |

The catalog's colors deserve a sentence before the numbers: the generator carries the colors
of the newest sampled version in the single asset catalog, so with iOS 27 installed every
iOS version now gets a near-white 54% `searchFieldFill` (iOS 27's glass, solved from pixels)
instead of the 12% grey of `tertiarySystemFill`, an opaque black `clearGlyph` instead of 60%
`secondaryLabel`, and so on. That is what the 18.6 control run measures.

| Host app rebuild (regenerated assets) | 47 s, `** TEST BUILD SUCCEEDED **`, the same 8 warning lines as in step 2 (load 607 at the end: two simulators were booting) |

### 6.1 Before and after, iPhone 15, light, L

"Before" is the baseline of section 5 (the committed clone, `Results/`); "after" is the same
40 cells run with the regenerated metrics and colors (`ParityHost/.derived/results-after/`,
its own `summary.md`), one simulator at a time, on 2026-11-20 starting at 09:19.

| iOS | | Pass | Fail | Not runnable | Pixels | Metrics | Event log | Accessibility | Animation | State | Worst px % | Worst ΔE | Worst metric (pt) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 26.5 | before | 0 | 31 | 9 | 0/31 | 0/31 | 23/31 | 21/31 | 0/3 | 24/31 | 98.532 | 99.30 | 39965.67 |
| 26.5 | after | 0 | 31 | 9 | 0/31 | 4/31 | 21/31 | 21/31 | 0/3 | 21/31 | 99.965 | 99.30 | 39957.33 |
| 27.0 | before | 0 | 31 | 9 | 0/31 | 0/31 | 23/31 | 0/31 | 0/3 | 24/31 | 98.357 | 99.38 | 889.67 |
| 27.0 | after | 0 | 30 | 10 | 0/30 | 4/30 | 21/30 | 0/30 | 0/3 | 21/30 | 92.977 | 99.38 | 898.00 |
| 18.6 | before | 17 | 14 | 9 | 17/31 | 21/31 | 28/31 | 30/31 | 2/3 | 30/31 | 20.623 | 100.00 | 50.00 |
| 18.6 | after | 0 | 31 | 9 | 0/31 | 21/31 | 29/31 | 31/31 | 0/3 | 31/31 | 99.424 | 100.00 | 50.00 |

First failures after the change (count x text, numbers as written in the result files):

- **26.5 after**:
  - 29x `initial pixels: 97.867% differ (limit 0.5%), max ΔE 98.14 (limit 2.0), 3544 px over the limit`
  - 2x `driver: reference: the reference shows no clear button to tap`
- **27.0 after**:
  - 28x `initial pixels: 89.887% differ (limit 0.5%), max ΔE 98.14 (limit 2.0), 3826 px over the limit`
  - 2x `driver: reference: the reference shows no clear button to tap`
- **18.6 after**:
  - 31x `initial pixels: 86.816% differ (limit 0.5%), max ΔE 41.88 (limit 2.0), 105246 px over the limit`

What changed, per comparator:

- **Metrics on 26.5 and 27.0: fixed where the sample reaches.** Before, 0 of 31 cells passed
  the metrics comparator on either version and every cell started with `field.height
  reference 44.00, clone 36.00`, `glyph.x 12.00 / 6.00`, `baseline 28.33 / 24.33`,
  `glyph.y 12.00 / 8.33`, `clearButton.x 342.67 / 351.67`, `token.0.x 41.33 / 33.00`,
  `token.0.y 10.00 / 6.00`. After, none of those lines appears in any LTR cell: the empty
  field's four LTR cells (`focus-round-trip`, `submit` in both inputs) pass the metrics
  comparator outright (4/31 and 4/30), and every LTR cell with a token is left with exactly
  one metric line, `token.0.width reference 72.33, clone 71.33, off by 1.00 pt`: UIKit's token
  label is `.SFUI-Medium` on iOS 26 and 27 (4.2) and the medium weight is 1 pt wider than the
  regular weight the clone draws. The RTL cells keep their 27.0-style token placement failure
  (`token.0.x` off by about 227 pt) and the clear-on-focus-tap problem, as before. The worst
  metric of 26.5, 39,957 pt, is again the parked offscreen token of `rtl/hardware/text-to-token`.
- **Pixels on 26.5 and 27.0: no cell passes, but the difference changed nature.** Before,
  113,000 to 121,000 pixels per checkpoint were over the ΔE 2 limit (the grey 36 pt box
  against the white 44 pt capsule). After, 3,300 to 7,000 are: the difference image of the
  empty 26.5 field is a uniform faint wash over the whole capsule (the flat 54%-white fill
  against the glass, every pixel differing by a little, which is why 99.96% of pixels still
  count as different) plus the glyph and the placeholder, which the clone still draws in
  60% `secondaryLabel` grey at the regular weight where UIKit draws them black at the medium
  weight (ΔE 98). On 27.0 the worst pixel percentage fell from 98.4% to 92.98% for the same
  reason. The pixel threshold of 15.7 (0.5% of pixels, any channel) cannot be met by a flat
  fill against glass, whatever its color.
- **Accessibility, event log, state, animation**: unchanged in kind. 27.0 still fails every
  accessibility comparison on the node order; 26.5 passes 21 of 31 as before; the event log
  and state pass the same LTR cells; the animation comparator still fails its three cells
  (the clone's conversion animation is now 33 ms, the sample's `tokenInsertionDuration` for
  26/27, against the reference's 17 ms measured in the cell).
- **18.6, the control: 17 passes before, 0 after.** Every one of the 17 LTR cells that passed
  on the committed clone now fails on pixels and on pixels alone (metrics 21/31, event log
  29/31, accessibility 31/31 and state 31/31 are what they were): the empty field by 99.42%
  of pixels at ΔE 2.95 (`searchFieldFill` is now iOS 27's near-white instead of the 12% grey
  of `tertiarySystemFill`), the field with content by 85.8% at ΔE 41.88 (the clear button's
  `clearGlyph` is now opaque black instead of 60% `secondaryLabel`). The snapshots show a white
  field with a black clear button beside UIKit's grey field with a grey one. This is the
  catalog consequence announced in 4.2 and 6: the generator carries the newest sample's colors
  in the single asset catalog, so installing iOS 27's sample takes iOS 17 and 18 from
  matching UIKit at the default size to not matching it, while giving iOS 26 and 27 their
  geometry but not their look.

What this means for the fix of C2-m04-ui-01 / D36: the sampling gap is closed for metrics
and behavior (iOS 26 and 27 now use their own tables, and the measured geometry follows), and
it cannot be closed for colors with the current one-catalog design: colors need a per-version
table like the metrics (or the catalog pinned to the newest version whose colors are
`UIColor`s rather than glass solved from pixels), and the glass itself needs a drawing the
clone does not have (`glassEffect` on iOS 26+, with medium-weight text and symbols). The
regeneration of 6.1 was committed as asked with this regression recorded; 6.2 then removed
the regression by making colors per sampled major, and the rows of 6.2 are the final
after-state of this branch.

### 6.2 Fixing the regression: colors per sampled iOS major

The 6.1 control showed that a single asset catalog cannot carry iOS 27's glass colors
without taking iOS 17 and 18 from 17 passes to 0. The fix makes colors per sampled major,
chosen with the same `nearestSampledVersion` rule the metrics and behavior use (finding D36
named the single iOS 18 catalog as the gap).

Steps, in the order they were done:

1. **Failing test first**: `Tests/ZTronSearchEngineUITests/Findings_ParityColorsTests.swift`
   (new). For every `ParityHost/Samples/ios-<major>.json` it requires a colorset
   `<color>-<major>` for each of the seven catalog colors whose light, dark and high-contrast
   components equal the sample's (both read from the repository, as `LintTests` reads the
   sources); it holds the `-17` and `-18` colorsets to the values of `main`'s catalog
   (`git show main:...Colors.xcassets/<color>.colorset/Contents.json`, hard-coded in the test,
   so a regeneration cannot move them silently); and it checks that the product's lookup
   follows the rule (15 → 17, 16 → 17, 17, 18, 26, 27, 28 → 27) and that the generated
   `sampledColorVersions` is the list of samples. Before the fix the file does not compile
   (`type 'ZTronSearchFieldMetrics' has no member 'sampledColorVersions'`, `value of type
   'ZTronSearchColor' has no member 'assetName'`); with that one test disabled the other two
   fail on every color: `Executed 2 tests, with 210 failures`, every line of the form `tokenText-27 light: missing` (7 colors x 4 majors x 4 appearances, plus the 28 missing-colorset assertions, plus the 70 of the main-values test).
2. **Generator** (`Scripts/generate_ui_assets.py`): one colorset per color and sampled
   major, named `<color>-<major>`; the unsuffixed colorsets are no longer generated and are
   removed as "not generated" (`--check` reports them as drift until they are gone); the note
   that the catalog carries the newest version's colors is gone with the behavior it
   described; `ZTronSearchFieldMetrics+Sampled.swift` gains
   `static let sampledColorVersions: [Int]`, the same list as `sampledVersions`, written next
   to it so the two cannot drift apart; `--check` compares every generated file as before.
3. **Lookup** (`ZTronSearchColor` in `Sources/ZTronSearchEngineUI/ZTronSearchFieldMetrics.swift`,
   the enum only): `assetName(forMajorVersion:)` is `"<rawValue>-<nearest sampled version>"`
   and `.color` resolves it for `ZTronSearchFieldMetrics.runningMajorVersion`, the same
   `ProcessInfo` major the metrics use on every platform (on this Mac's macOS 27 the tests
   resolve `-27`; on an iOS 15 or 16 device `-17`). There is no unsuffixed fallback: every
   sampled major has every color, and the generator and the test keep it so.
4. **Proof**: `python3 Scripts/generate_ui_assets.py` wrote 30 files (28 colorsets, the catalog's
   `Contents.json`, the metrics source) and removed the 7 unsuffixed colorsets;
   `--check` exits 0. `swift build`: 0 warnings. `swift test --filter ZTronSearchEngineUITests`:
   64 tests, 0 failures, 0 warnings (the 61 of before plus the 3 new ones; `LintTests` still
   finds no UIKit and only SwiftUI, Foundation, Combine and ZTronSearchEngine imports in the
   product). Host app rebuilt (11 s, the same 8 warning lines), then iPhone 15 light/L on
   18.6, 26.5 and 27.0 with two simulators at once (`--jobs 2`), results under
   `ParityHost/.derived/results-after2/`, simulators shut down afterwards:

| iOS | Clone | Pass | Fail | Not runnable | Pixels | Metrics | Event log | Accessibility | Animation | State | Worst px % | Worst ΔE | Worst metric (pt) |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 18.6 | committed clone (before) | 17 | 14 | 9 | 17/31 | 21/31 | 28/31 | 30/31 | 2/3 | 30/31 | 20.623 | 100.00 | 50.00 |
| 18.6 | single catalog (6.1) | 0 | 31 | 9 | 0/31 | 21/31 | 29/31 | 31/31 | 0/3 | 31/31 | 99.424 | 100.00 | 50.00 |
| 18.6 | per-major catalog (final) | 18 | 13 | 9 | 18/31 | 21/31 | 29/31 | 31/31 | 2/3 | 31/31 | 20.623 | 100.00 | 50.00 |
| 26.5 | committed clone (before) | 0 | 31 | 9 | 0/31 | 0/31 | 23/31 | 21/31 | 0/3 | 24/31 | 98.532 | 99.30 | 39965.67 |
| 26.5 | single catalog (6.1) | 0 | 31 | 9 | 0/31 | 4/31 | 21/31 | 21/31 | 0/3 | 21/31 | 99.965 | 99.30 | 39957.33 |
| 26.5 | per-major catalog (final) | 0 | 31 | 9 | 0/31 | 4/31 | 21/31 | 21/31 | 0/3 | 21/31 | 57.225 | 99.30 | 39957.33 |
| 27.0 | committed clone (before) | 0 | 31 | 9 | 0/31 | 0/31 | 23/31 | 0/31 | 0/3 | 24/31 | 98.357 | 99.38 | 889.67 |
| 27.0 | single catalog (6.1) | 0 | 30 | 10 | 0/30 | 4/30 | 21/30 | 0/30 | 0/3 | 21/30 | 92.977 | 99.38 | 898.00 |
| 27.0 | per-major catalog (final) | 0 | 31 | 9 | 0/31 | 4/31 | 21/31 | 0/31 | 0/3 | 21/31 | 92.977 | 99.38 | 898.00 |

- **18.6 final**: 13x `initial pixels: 3.391% differ (limit 0.5%), max ΔE 28.53 (limit 2.0), 3766 px over the limit`
- **26.5 final**: 29x `initial pixels: 30.280% differ (limit 0.5%), max ΔE 98.49 (limit 2.0), 3545 px over the limit`; 2x `driver: reference: the reference shows no clear button to tap`
- **27.0 final**: 29x `initial pixels: 89.887% differ (limit 0.5%), max ΔE 98.14 (limit 2.0), 3826 px over the limit`; 2x `driver: reference: the reference shows no clear button to tap`

   The regression is gone: 18.6 is back at the committed clone's level, 18 passes against 17
   before (the one difference is the dropped-hardware-key flake of `ltr/hardware/type`, which
   did not recur this time), with every comparator fraction equal to or better than the
   baseline's (pixels 18/31, metrics 21/31, event log 29/31, accessibility 31/31, animation
   2/3, state 31/31) and the same 13 RTL failures with the same first failure (`initial
   pixels: 3.391% differ ... max ΔE 28.53`, `token.0.x` off by 50 pt); its colorsets are
   `-18`, the values of `main`. 26.5 and 27.0 keep the metric gains of 6.1 (4/31 and 4/30 to
   4/31 cells passing metrics, the empty-field cells; token cells still off by the 1 pt of the
   medium-weight label) and now draw their own sampled colors: on 26.5 the differing pixels
   fell from 99.97% (single catalog, iOS 27's colors) and 98.5% (committed clone) to 57.2% at
   most, 30.3% in the content cells, because the 26.5 `searchFieldFill` solved from its own
   pixels (0.99, 0.99, 0.99, 0.87) is closer to that version's glass than iOS 27's (0.98,
   0.98, 0.98, 0.54); on 27.0 the pixel figures are those of 6.1 (92.98% at most) since its
   colors are the same ones. Nothing passes on 26 or 27, as before: a flat fill, medium-weight
   text and symbols and the accessibility order on 27 remain (6.1). Event log, state,
   animation and accessibility are unchanged on all three versions.

   Colors are now exactly what the samples say per major, and a new sample can no longer
   change what an already sampled version draws: the `-17` and `-18` colorsets are held to
   `main`'s values by the test, and `generate_ui_assets.py --check` holds every colorset to its
   sample. The two simulators of the run were shut down by `matrix.py`; none is booted.

## 7. The gate (`Tools/gate.py`) on the new results

`gate.py` (as fixed in section 8: only a readable result with status `pass` counts) on
`Results/`, per iOS version of the specification's matrix and per device, after every run of
this file. The matrix has 800 cells per version and device; what was not run is "missing".

| iOS | Devices | Cells | Verdict | Counts |
|---|---|---:|---|---|
| 15.5 | all four | 3200 | closed | 3200 cells: 3200 not-runnable |
| 16.4 | all four | 3200 | closed | 3200 cells: 3200 not-runnable |
| 17.5 | all four | 3200 | closed | 3200 cells: 2960 missing, 151 fail, 54 not-runnable, 35 pass |
| 18.6 | all four | 3200 | closed | 3200 cells: 2880 missing, 212 fail, 73 not-runnable, 35 pass |
| 27.0 | all four | 3200 | closed | 3200 cells: 2960 missing, 171 fail, 69 not-runnable |
| 17.5 | iPhone 15 | 800 | closed | 800 cells: 640 missing, 89 fail, 36 not-runnable, 35 pass |
| 18.0 | iPhone 15 | 800 | closed | 800 cells: 760 missing, 17 pass, 14 fail, 9 not-runnable |
| 18.2 | iPhone 15 | 800 | closed | 800 cells: 760 missing, 16 fail, 15 pass, 9 not-runnable |
| 18.4 | iPhone 15 | 800 | closed | 800 cells: 760 missing, 16 pass, 15 fail, 9 not-runnable |
| 18.5 | iPhone 15 | 800 | closed | 800 cells: 760 missing, 17 pass, 14 fail, 9 not-runnable |
| 18.6 | iPhone 15 | 800 | closed | 800 cells: 560 missing, 150 fail, 55 not-runnable, 35 pass |
| 26.0 | iPhone 15 | 800 | closed | 800 cells: 760 missing, 35 fail, 5 not-runnable |
| 26.1 | iPhone 15 | 800 | closed | 800 cells: 760 missing, 30 fail, 10 not-runnable |
| 26.2 | iPhone 15 | 800 | closed | 800 cells: 760 missing, 31 fail, 9 not-runnable |
| 26.5 | iPhone 15 | 800 | closed | 800 cells: 760 missing, 31 fail, 9 not-runnable |
| 27.0 | iPhone 15 | 800 | closed | 800 cells: 640 missing, 126 fail, 34 not-runnable |
| whole 12.5 matrix | all four | 16000 | closed | 16000 cells: 8800 missing, 6596 not-runnable, 534 fail, 70 pass |

The gate is closed on every version and device, for the reasons sections 5 and 6 give cell by
cell: on 17.5 and 18.x the RTL cells, Bold Text, the other content sizes and the 2x devices;
on 26.x and 27.0 every cell; on 15.5 and 16.4 every cell is not runnable here; and on every
version 9 of 40 cells cannot run under the harness (hardware delete key, Arabic keyboard).
No cell of the spec matrix was run on iPhone 15 Pro Max in this run, and most configurations
of the other devices were not attempted, so "missing" dominates each 3,200-cell row. This is
the answer to finding D35: the thresholds of 15.7 are not met on the 12.5 matrix, and the
committed `Results/summary.md` and this file now say so with the current code on the current
runtimes rather than with results of an earlier build.

## 8. Findings of Verification/TWO_LENS_VERIFICATION_2026-11-20.md that concern the parity host

| Finding | What was done | Proof |
|---|---|---|
| D35 (high): the recorded run does not meet 15.7 on the 12.5 matrix | Measured again on every bootable runtime (sections 5 to 7); the gate stays closed and the per-version verdicts are in section 7. The clone defects behind it are named per axis: RTL token order and height (5.1), Bold Text symbols (5.3), glyph rasterization at XS/XXXL (5.4), the AX5 glyph capture and token heights (5.3), one-device-pixel (0.5 pt) placement on 2x devices (5.3, 13.2), the whole iOS 26/27 chrome (5.2, 6) | `Tools/gate.py ParityHost/Results --os <v>` rows of section 7; `Results/summary.md` |
| D36 (high): no UIKit sample for iOS 15, 16, 26, 27 | iOS 26 (26.5) and 27 (27.0) sampled and installed, `sampledVersions` is `[17, 18, 26, 27]`, so 26 and 27 no longer fall back to 18. iOS 15 and 16 still fall back to 17 and cannot be sampled here (their simulator runtimes do not boot on macOS 27). 26.0.1, 26.1 and 26.2 run with the 26.5 sample and 18.0 to 18.5 with the 18.6 sample: for 18.x that is exact (4.1: every metric, color and flag identical across the five minors); for 26.0 to 26.2 it is unverified, since the sampler could sample them only after its change and only 26.5 and 27.0 were re-sampled; the matrix (5.2) shows 26.0 to 26.2 failing on the same geometry as 26.5. The glass colors differ between 26.5 and 27.0 (4.2); the catalog now carries every sampled major's colors as `<color>-<major>` and the product picks the nearest sampled major's, so iOS 17/18 keep theirs (6.2) | 6.1 and 6.2 before/after cells; `Findings_ParityColorsTests` (3 tests); `generate_ui_assets.py --check` exit 0 on the committed tree |
| D28 (low): the gate decided with a deny-list | `gate.py` whitelists `pass`, validates each result (readable JSON, a `cell` that describes the path, a string status among the four), accepts `not-applicable` only for scripts the specification excludes (none), and closes on an empty `--os`/device selection | `python3 ParityHost/Tools/test_gate.py`: 7 tests, each of the four cases of the finding's probe (status `error`, `null`, `passed`, `not-applicable` on `type` cells) closes the gate, plus unreadable, misplaced, missing, empty selection; all-pass opens it |
| D147 (medium): an interrupted run kept earlier results | `matrix.py` deletes the configuration's result files before launching it, and when the bundle stops early it writes every cell not dated at or after the run's start as not runnable (`keep_from`) | `python3 ParityHost/Tools/test_matrix.py`: 3 tests (an older pass is overwritten and this run's result kept; undated or unreadable results are overwritten; without `keep_from` every cell is written with its own identity) |
| D226 (low): `summarize.py` skipped unreadable results silently | Collected and listed in a section of `summary.md`, counted in the first line, warned on stderr, exit 1 | run on `Results/` after the baseline: 0 such files |
| D227 (low): `gate.py` not executable | `git update-index --chmod=+x`; README invocation unchanged and now works | `Tools/gate.py ParityHost/Results --os 18.6 --device "iPhone 15"` runs (section 7) |

Not touched: the "Refuted findings" table of the report, and D41/D42/D66/D210/D225 (clone and
harness design findings outside this measurement task; several are described, not fixed,
in sections 5.1, 5.3 and 5.4).

## 9. Durations and load, and what did not run

| Run | Wall time | Load before → after (1/5/15 min) |
|---|---:|---|
| `matrix-p1-17.5-18.0-18.2` (exit 0) | 11 min 7 s, ended 16:02:02 | → 89.00 264.98 362.84 |
| `matrix-p2-18.2-18.4-18.5-18.6` (exit 0) | 22 min 50 s, ended 16:46:20 | → 28.49 131.06 200.34 |
| `matrix-p3-26.x-27.0` (exit 0) | 23 min 55 s, ended 17:10:44 | → 6.82 64.04 105.01 |
| `matrix-p4-rerun-26.0-26.5` (exit 0) | 9 min 51 s, ended 17:20:44 | → 14.65 34.06 68.12 |
| `extras-17.5-18.6-dark-bold-L` (exit 0) | 19 min 26 s, ended 17:22:16 | → 261.08 96.91 87.96 |
| `extras-17.5-18.6-light-AX5` (exit 0) | 11 min 36 s, ended 17:33:52 | → 14.15 87.43 103.10 |
| `extras-27.0-dark-bold-L` (exit 0) | 14 min 6 s, ended 17:35:06 | → 148.35 114.06 111.95 |
| `extras-27.0-light-AX5` (exit 0) | 7 min 0 s, ended 17:42:06 | → 40.87 96.47 112.24 |
| `extras-17.5-18.6-SE-iPad-light-L` (exit 0) | 24 min 14 s, ended 17:58:07 | → 8.14 119.36 157.00 |
| `extras-27.0-SE-iPad-light-L` (exit 0) | 23 min 6 s, ended 18:05:13 | → 2.11 30.58 96.22 |
| `matrix-p6-18.6-XS-XXXL` (exit 0) | 13 min 28 s, ended 09:19:13 | → 39.27 79.87 96.80 |
| `matrix-p5-27.0-iPad-retry` (exit 0) | 16 min 49 s, ended 09:22:34 | → 35.68 76.30 93.29 |
| `matrix-p7-after-26.5-27.0-18.6` (exit 0) | 19 min 42 s, ended 09:39:05 | → 6.61 23.97 55.51 |
| `matrix-p8-after2-18.6-26.5-27.0` (exit 0) | 11 min 37 s, ended 09:59:40 | → 19.41 61.09 62.34 |

Sampling runs: 8 to 10.5 minutes each (table in section 4). Package tests: 31 to 71 s per
version (section 3). Host app builds: 21 s, 10 s, 18 s, 18 s, 13 s, 47 s. Root package build
29 s, UI unit tests 27 s. Every simulator the runs booted was shut down by `matrix.py` or
`sample.py` at the end of its device run, or by hand after the sampler failures of 4; none is
left booted (`xcrun simctl list devices booted`).

Not run, and why: iOS 15.5 and 16.4 (no bootable runtime: all 6,400 cells recorded as
not-runnable with the runtime's message); physical devices (none); iPhone 15 Pro Max (not in
the asked-for subset); the remaining configurations of the 16,000-cell matrix (at 5 to 7 s a
cell and one or two simulators, the 400 configurations would take about two days on this
shared Mac); `--record-reference`; a re-sample of 26.0.1, 26.1, 26.2 with the fixed sampler.

## 10. Re-run on the merged UI fixes (2026-11-20, `findings-fixes` merged at `a2b0f3e`)

The branch `findings-fixes` (the UI owner's field changes, the four new parity scripts
`binding-insert`, `binding-remove`, `deletion-veto`, `programmatic-conversion`, the
`ProfileComparator`, `ParitySession.status` keeping failures over not-runnable, the
hidden-glyph capture fix, the comparator changes D145/D146/D211/D212/D213, and this
branch's per-major colors) was merged into this branch and the host app rebuilt from it
(`matrix.py` without `--skip-build`, 7.5 min including the UI tests, the same 8 warning
lines). The cells of `Verification/fixes/ui.md`, "Parity re-run needed", were run in the
order the coordinator gave, two simulators at most, each shut down after its run. "Before"
is the final after-state of section 6.2 for 18.6 and the 5.1 baseline for 17.5 (the 10
scripts of then; the matrix now has 14, so a configuration is 56 cells, and a cell the
driver could not run now counts as a failure when a comparison had already failed, which
is why "not runnable" reads 0).

### 10.1 Step 1: iPhone 15, light, L, both directions and inputs, all 14 scripts, 17.5 and 18.6

| iOS | State | Cells | Pass | Fail | Not runnable | Pixels | Metrics | Event log | Accessibility | Animation | State | Worst px % | Worst ΔE | Worst metric (pt) | Wall time |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 17.5 | before (5.1, committed clone) | 40 | 17 | 14 | 9 | 17/31 | 21/31 | 30/31 | 30/31 | 2/3 | 30/31 | 20.654 | 100.00 | 50.00 | 267 s |
| 17.5 | merged | 56 | **0** | 56 | 0 | 28/56 | 34/56 | 56/56 | **0/56** | 0/6 | 56/56 | 20.654 | 100.00 | 50.00 | 389 s |
| 18.6 | before (6.2 final) | 40 | 18 | 13 | 9 | 18/31 | 21/31 | 29/31 | 31/31 | 2/3 | 31/31 | 20.623 | 100.00 | 50.00 | 268 s |
| 18.6 | merged | 56 | **0** | 56 | 0 | 28/56 | 34/56 | 46/56 | **0/56** | 0/6 | 56/56 | 20.623 | 100.00 | 50.00 | 391 s |

The same cells by direction and script subset (merged code):

| iOS | Direction | Scripts | Cells | Pass | Pixels | Metrics | Event log | Accessibility | Animation | State | Fail on accessibility alone | Driver limits (now failures) |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 17.5 | LTR | the ten of 5.1 | 20 | 0 | 20/20 | 20/20 | 20/20 | 0/20 | 0/2 | 20/20 | 16 | 2 |
| 17.5 | LTR | all fourteen | 28 | 0 | 28/28 | 28/28 | 28/28 | 0/28 | 0/4 | 28/28 | 21 | 3 |
| 17.5 | RTL | all fourteen | 28 | 0 | 0/28 | 6/28 | 28/28 | 0/28 | 0/2 | 28/28 | 0 | 9 |
| 18.6 | LTR | the ten of 5.1 | 20 | 0 | 20/20 | 20/20 | 20/20 | 0/20 | 0/2 | 20/20 | 16 | 2 |
| 18.6 | LTR | all fourteen | 28 | 0 | 28/28 | 28/28 | 24/28 | 0/28 | 0/4 | 28/28 | 17 | 3 |
| 18.6 | RTL | all fourteen | 28 | 0 | 0/28 | 6/28 | 22/28 | 0/28 | 0/2 | 28/28 | 0 | 9 |

What the merged code does, cell by cell:

- **The 18/20 LTR groups did not stay at 18: they are at 0, and the cause is one comparator
  change, not the field.** Every LTR cell on both versions passes pixels, metrics and state
  exactly as before (20/20 of the ten scripts on each), and fails the accessibility comparator
  with the same first line, `initial accessibility: node count: reference 3, clone 2` (empty
  field) or `reference 5, clone 4` (with a token). The reference's tree, as the merged
  `AccessibilityComparator` now reads it, is `[Image label="", SearchField label="Search"
  placeholder="Search", Image label="Search" identifier="magnifyingglass"]`; the clone's is
  `[SearchField ..., Image ... "magnifyingglass"]`, which is also what the reference's tree
  was in every earlier run of this file: the unlabelled `Image` leaf that UIKit's search
  field exposes was skipped before the merge and is counted now (`ui.md` item 7: "an
  unlabelled leaf in either accessibility tree is now a difference"). With that one node the
  two trees are offset by one and every following node is reported as a type and label
  mismatch. 16 of the 20 LTR cells of the ten scripts (21 and 17 of the 28 of fourteen) fail
  on the accessibility comparator alone; with the pre-merge comparator they would pass, so
  the field's LTR parity at the default size is intact and the regression is in the harness's
  reading of UIKit's tree (or, if that leaf is meant to be mirrored, a new requirement on the
  clone to expose an unlabelled image element, which the UI owner should decide).
- **RTL did not improve.** The reference's tokens are still 26.33 pt tall at y 5 against the
  clone's 24.33 at y 6 (`initial metrics: token.0.height reference 26.33, clone 24.33`,
  `token.0.y reference 5.00, clone 6.00`) and `token.0.x reference 222.67, clone 272.67` is
  unchanged, so pixels fail in all 28 RTL cells (first lines identical to 5.1: `initial
  pixels: 3.391% differ ... max ΔE 28.53` and `20.623% ... ΔE 100.00` with content). The
  Arabic labels did arrive on the clone's glyph (`clone "\u{628}\u{62D}\u{62B}"` where the
  reference's `Image` also reads `\u{628}\u{62D}\u{62B}`), so C1-s04-ui-09's label part is
  fixed, but the clone's `SearchField` node is still labelled `"Search"` under the Arabic
  interface. The caret-at-start (D67) and backspace clamp (D9) cells on 18.6 cannot be told
  apart from the token-height failure that precedes them at the initial checkpoint.
- **The four new scripts** run on both versions and both inputs (16 cells per version):
  pixels, metrics and state pass in all of them; they fail accessibility like every other
  cell; on 18.6 the event log fails in 4 of them (see the listing below) where on 17.5 it
  passes in all; `programmatic-conversion`'s animation comparator fails on both versions (the
  conversion's two changed frames are 33 to 50 ms apart in the clone, 17 ms in the reference,
  the same shape as `text-to-token`).
- **Driver limits are failures now** (C2-m04-ui-11 fixed as intended): the 4 hardware
  backspace cells, the 4 Arabic-keyboard "m" cells and the "x" cell of each version are
  counted as failures with their `driver:` line first, after the comparisons their initial
  checkpoints had already failed; 12 per version.

The four new scripts, cell by cell (18.6; 17.5 is the same except that its event logs all pass):

| Script | LTR software | LTR hardware | RTL software | RTL hardware |
|---|---|---|---|---|
| `binding-insert` | accessibility + event log | accessibility + event log | pixels, metrics, event log, accessibility | same |
| `binding-remove` | accessibility + event log | accessibility + event log | pixels, metrics, event log, accessibility | same |
| `deletion-veto` | accessibility | driver: hardware delete key not delivered | pixels, metrics, accessibility | driver: delete key |
| `programmatic-conversion` | accessibility + animation | accessibility + animation | driver: no "m" key | pixels, metrics, accessibility, animation |

The event-log line of `binding-insert` / `binding-remove` on 18.6 is new and is the field's:
`event log: entry 3 is didChangeSelection(tokens: [], text: 0+0) on the reference, (end of
log) on the clone` together with `modifiers: onSelectionChanged fired 0 time(s); the
reference's textFieldDidChangeSelection, as compared, 1`: when the host inserts or removes a
token through the binding, UIKit reports one selection change and the clone reports none
(iOS 18 compares text selection; on 17.5 the entry is filtered and the logs agree). The
`programmatic-conversion` cells answer `ui.md`'s question the other way round: the event logs
agree on both versions (UIKit does log the selection of a host-made `replaceTextualPortion`
token the way the clone now does), and only the animation timing differs.


### 10.2 Step 2: 18.6, iPhone 15: dark/L, bold-text/L, light/AX5 (all 14 scripts)

| Configuration | State | Cells | Pass | Fail | Not runnable | Pixels | Metrics | Event log | Accessibility | Animation | State | Worst px % | Worst ΔE | Worst metric (pt) | Wall time |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| dark / L | before (5.3) | 40 | 18 | 13 | 9 | 18/31 | 21/31 | 29/31 | 31/31 | 2/3 | 31/31 | 20.182 | 84.66 | 50.00 | 274 s |
| dark / L | merged | 56 | 0 | 56 | 0 | 28/56 | 34/56 | 46/56 | 0/56 | 0/6 | 56/56 | 20.18 | 100.00 | 50.00 | 357 s |
| bold-text / L | before (5.3) | 40 | 0 | 31 | 9 | 0/31 | 0/31 | 29/31 | 31/31 | 0/3 | 31/31 | 22.302 | 100.00 | 52.33 | 289 s |
| bold-text / L | merged | 56 | 0 | 56 | 0 | 0/56 | 0/56 | 46/56 | 0/56 | 0/6 | 56/56 | 22.30 | 100.00 | 52.33 | 363 s |
| light / AX5 | before (5.3) | 40 | 0 | 31 | 9 | 0/31 | 2/31 | 27/31 | 4/31 | 0/3 | 29/31 | 55.317 | 100.00 | 154.67 | 306 s |
| light / AX5 | merged | 56 | 0 | 56 | 0 | 0/56 | **24/56** | 46/56 | 0/56 | 0/6 | 54/56 | 55.32 | 100.00 | 154.67 | 392 s |

By direction (merged): dark/L LTR 28/28 pixels, 28/28 metrics, 24/28 event log, 0/28
accessibility (17 cells fail on accessibility alone); dark/L RTL 0/28 pixels, 6/28 metrics.
bold-text/L: 0 pixels and 0 metrics in both directions. light/AX5 LTR: 0/28 pixels, 24/28
metrics, 22/28 event log; RTL 0/28 pixels, 0/28 metrics.

- **Dark** is the light result over again: every LTR cell passes pixels, metrics and state
  and fails only the accessibility leaf of 10.1 (17 of 28 on accessibility alone, the rest
  driver limits or the `binding-*` event-log line); every RTL cell fails on the token height
  and placement, first line `initial pixels: 3.393% differ (limit 0.5%), max ΔE 43.89`.
- **Bold Text stays failing, as expected** (no Bold Text sample yet, C1-s04-ui-07): 44 of 56
  cells open with `initial pixels: 4.866% differ (limit 0.5%), max ΔE 28.75`, every cell
  fails metrics on `token.N.x` (58 lines; before the merge it was `glyph.height 19.33 /
  18.67` and the clear button's 20 / 19 pt, so the explicit font weight the field now sets
  moved the bold difference from the symbols to the token positions), and the 12 driver
  limits are failures. Before: 0 of 31 passed, so nothing changed in outcome.
- **AX5 no longer fails on the hidden-glyph capture** (C1-s04-ui-08 fixed): `glyph
  (reference only)` appears in 0 of the 56 result files (21 of 40 before), and the metrics
  comparator passes 24 of 28 LTR cells where it passed 2 of 31 cells before; the 4 LTR
  metric failures are RTL-independent token cells (`token.N.height`), and RTL metrics fail
  as at every size. Pixels still fail in every cell (`initial pixels: 6.808% differ ... max
  ΔE 28.53` with a token, 0.189% at ΔE 7.37 empty), the accessibility comparator fails
  everywhere (the unlabelled leaf of 10.1, plus the reference's hidden glyph element and
  `Clear text` button that the clone's tree does not have at this size: `node count:
  reference 5, clone 4` and `reference only: Button label="Clear text"`), and the two `clear`
  cells still lose the reference's content to the focusing tap (`the reference shows no
  clear button to tap`).

## 11. Completing the parity on the bootable runtimes (2026-11-21)

Starting point: section 10, every cell of 17.5 and 18.6 (iPhone 15, light, L) failing, 0 of
56 each. Results end at runs m (L), o (XS, XXXL) and p (AX5); their tables are in 11.2. Each run below is `Tools/matrix.py` rebuilding the host app from the working tree
(iPhone 15, both directions, both inputs, all 14 scripts, `--jobs 2` or `3`). Another
project's `xcodebuild` ran on the same Mac throughout, which matters for the animation
comparator (below).

### 11.1 What changed, and why

In the harness (not the product):

- **The reference bar's background image** (D146) was still in the reference's accessibility
  tree on 18.6 as an unlabelled `Image`: hiding it once in `viewDidLayoutSubviews` did not
  survive the bar's own layout passes. `ReferenceSearchBar` (a `UISearchBar` subclass) hides
  its background image views on every layout pass and on moving to a window, and the session
  hides it again right before it reads the reference's geometry.
- **The Arabic keyboard.** A `-AppleKeyboards` launch argument never reached the keyboard, so
  RTL software typing found no Arabic keys. `matrix.py` (and `.derived/diag.sh`) now write the
  simulator's global `AppleKeyboards` (`en_US` QWERTY and `ar` Arabic) before a run.
- **Hardware keys** fall back from a key event to `typeText` when the delete key is not
  delivered (`ParityRemote.pressHardwareKey`).
- `DiagnosticsUITests` writes each side's accessibility tree with frames next to its dump.

In the product (`ZTronSearchEngineUI`):

| Failure seen | Cause found | Change |
|---|---|---|
| RTL token height 24.33 vs 26.33, placeholder 1 px low (every RTL cell) | UIKit's labels use the body text style, whose line follows the preferred language: under Arabic 22.33 pt (ascender 16.85, descender 5.44) vs 20.33, even with English strings. Measured on 18.6: fixed-size fonts keep 20.33 in UIKit and SwiftUI alike; `.body` grows in both; `typesettingLanguage` and the environment locale change nothing | The line probes measure a `.body` line at the environment's Dynamic Type size; tokens grow by it, the text baseline moves by it, and a grown token keeps its label on the taller line's ascender instead of centring it |
| RTL `clear`: token 50 pt off, `[Maps] harbor` vs `harbor [Maps]` | UIKit lays the content out as one paragraph: host-set text takes its natural direction (first strong character), typed text the keyboard's | The row runs in the host text's paragraph direction (`ZTronBidi`, rules P2/P3), typed text in the interface's; a touch on the empty part before the paragraph puts the caret at the start of the text, as the reference logs (`didChangeSelection(0+0)`) |
| `onSelectionChanged` fired once less than `textFieldDidChangeSelection` (cancel, clear, text-to-token on 18.6; clear on 17.5) | One core outcome can report two selections (Cancel moves the caret, then empties the field); the host was told once per outcome | `Outcome.reportedSelections`: the host is told of every selection the log has |
| 18.6 `binding-insert` / `binding-remove`: reference logs `didChangeSelection(0+0)`, clone nothing | A token the host inserts or removes while editing moves the caret in UIKit's document | `adopt(..., reportsTokenMoves: true)` from `synchronize` reports it (iOS 18 compares text selection; the token-only log of 17 is unchanged) |
| `programmatic-conversion`: clone animates 350–370 ms, reference 0–17 ms | The host converts inside `withAnimation` (spec 12.2 rule 4), and that transaction animated the field | In the update that shows a conversion made through the bindings, the field's own transaction (the sampled insertion duration, or none below 0.1 s) replaces the host's |
| iOS 26/27: ~90% of pixels differ, glyph grey, tokens 1 pt narrow | Liquid Glass: a glass capsule, SF Medium text/placeholder/tokens, glyph in the label colour, tokens drawn translucent over the glass | Sampled design per major (`ZTronSearchFieldDesign`: font weights from `defaults.textFont`/`cancelFont`, `backgroundMaterial`); the background is `glassEffect` on glass majors; a `glyph` colorset from the sampled tint; on glass majors the colorsets take the sampler's `renderedColors` (the tokenFill composited over the glass gives the reference's 140 exactly) |
| iOS 26/27 Cancel: clear button 9 pt off | The Cancel button is a 44 pt glass circle with an xmark (body size, Medium, Large scale), labelled "Close" | `cancelIsSymbol` (the sampled Cancel title is empty) draws it; "Close" added to the string table |
| iOS 26/27 RTL: content 175–218 pt off | The tokens and text stand against the left edge under RTL (26.1 and 27.0 references), the placeholder still at the right | `rightToLeftContentAlignment` per major (right for 17/18, left for 26/27), added to the samples from these results (the sampler does not record it yet) |
| 17.5/18.6 RTL `backspace-delete`: remaining token 236 pt off | After the delete key removes a token under RTL, UIKit puts what remains against the left edge, still right to left | Modelled for that case, until the host sets the content again or the field empties |
| 17.5/18.6/27.0 RTL: every token 1 px left of the reference, 17/18's clear button 1 px right (26 of 28 RTL cells at L) | Under right to left UIKit does not mirror two insets. On 18.6 (L) the clear button is at x 5.33 where the mirror of its LTR place gives 5.67, the first token at 273.00 where the mirror gives 272.67. Each token keeps its 1.67 pt left inset inside its 74.33 pt slot in both directions, and the clear image keeps the left side of a slot as wide as the image rounded up to whole points (19.67 pt in 20; on 26/27 the image is 20 pt and nothing moves) | `tokenShift` (2 × `tokenLeadingInset` − `tokenSpacing`, moved from the first token's leading padding to the input's, so the text stays) and `clearButtonShift` (whole-point slot minus the image width), right to left only, and not at the accessibility sizes: at AX5 the reference's clear button stands ⅓ pt right of the mirror (x 5.33, a 49.33 pt image) where the slot would put it ⅔ pt left (run o: 0 of 28 RTL AX5 cells passed metrics, 24 of 28 after) |
| 17.5/18.6 RTL `backspace-delete` "deleted" and `token-overflow` "initial": every token ⅔ pt right (token.0.x 36.33 vs 37.00) | `caretRoomAfterToken` (2.0 pt) is sampled from an editing field scrolled to its row's end; a row that stands at the edge by alignment, or a field that is not editing, ends at the last token's slot (1.33 pt), so the token sits `tokenLeadingInset` from the edge | `roomAfterContent`: the caret room only while editing and not moved left by a deletion, the slot's end otherwise |
| 17.5/18.6 RTL `clear`: token 2 pt left (222.67 vs 220.67) with host-set Latin text | The token's slot insets follow the interface's direction, not the paragraph's: in `[Maps] harbor` under RTL, 3.00 pt before the token and 1.33 pt after it; the text ends flush with the area (no caret room) | `tokenShift` takes the interface's direction and the row's; `roomAfterContent` gives a paragraph that runs against the interface no room |
| 18.6 RTL `submit` (and the "typed" checkpoint of `text-to-token`, `programmatic-conversion`): typed "map" 277 pt off | On iOS 18 a paragraph begun in an empty field takes the keyboard's direction: Latin typed on the US keyboard under RTL stands against the left edge; 17.5 keeps the interface's | `typedParagraphFollowsKeyboard` (18 only, from these results, in the samples' defaults): the typed paragraph takes its first strong character's direction while it is the only content |
| 27.0 RTL: event log, state and accessibility failures of 8 scripts | The harness's `tapField` point falls 0.83 pt left of the leftmost token, inside its slot; from iOS 26 a touch anywhere in a token's slot selects it | `tokenTouchSelectsAnywhere` (26/27, from these results): the token's touch area is its slot (`tokenLeadingInset` left, `tokenSpacing − tokenLeadingInset` right) |
| 18.6 accessibility order (27.0 orders by geometry) | | Explicit `accessibilitySortPriority`: input, glyph, tokens in order, clear button |
| 17.5/18.6 RTL `token-overflow` "typed": every token 685.85 pt off | After an x typed behind the tokens under right to left, UIKit draws the caret at the row's start (x 344.67, next to the first token) and scrolls there; 27.0 keeps the caret after the x (x 52) and shows the end | `caretAfterOppositeRunAtRowStart` (17/18): for text with no right-to-left letter ending in a Latin letter or a digit, behind tokens in a right-to-left row, an overflowing row shows its start while editing |
| 27.0 RTL `token-overflow` "initial": first token 245.18 vs 979.67 | A field that is not editing shows an overflowing row of tokens from its paragraph's start (Maps, Tips, Tools in view); 17.5/18.6 show its left end. The tokens past the area are piled at its left edge (x 45.67), overlapping, one label wrapped to a second line | `idleRowShowsStart` (26/27): the same tokens in view; the pile-up is not modelled |

The samples gained `defaults.backgroundMaterial` (recorded by `ReferenceSampler` from now on:
a `Glass` layer delegate under the field) and `defaults.rightToLeftContentAlignment`
(from these results); the generator validates both and writes `ZTronSearchFieldDesign.sampled`.
`python3 Scripts/generate_ui_assets.py --check` passes.

Tried and taken back: drawing the search glyph at the 17 pt image's size and scaling it to its box
at the other content sizes (the reference's glyph view holds the 17 pt image at every size).
Flattened and scaled (`drawingGroup`), it was far softer than the reference (18.6 XXXL: 678 px
over ΔE 2 at ΔE 23.6, against 88 px at 7.1 drawn at the box's size); scaled as a vector, 709 px at
ΔE 27. Drawing the symbol at the box's size, as before, is the closest of the three.

An independent review of the product changes (four reviewers, every finding put to two skeptics)
confirmed nine defects, all fixed: in the field, a caret flag left set by a denied focus, the typed
paragraph's direction read from a neutral first character, a host paragraph's direction kept after
the user replaced its text, the token slot's touch area applied before its widening, an overflowing
row of another direction than the interface showing its start while editing, and a touch above the
text taken for one on the empty part (the field's tap now has its location, iOS 16, and the row's
frame); in the chain, the host's own writes put through the policies under `.searchable` (the bar
now writes a state of the chain's, and only what the rules let through reaches the host's bindings),
the veto keeping every removed token where one is vetoed (now per token), and a denied keystroke on
a `TextField` host reaching the results for one update (the results follow the accepted text).

Harness, after the first rerun: the `tapField` point was halfway between the content's end and
the far end of the text area, which assumes the content stands against the trailing edge. On
26/27 under right to left it stands at the left, next to the clear button, and in `clear`
(host-set Latin, a left-to-right paragraph) the point fell on the reference's clear button
("the reference shows no clear button to tap": the focusing tap emptied the reference). A first
fix, the middle of the widest free stretch, moved 27.0 RTL's event log from 26/28 to 11/28: a
touch right of a right-to-left paragraph puts the reference's caret at its start
(`didChangeSelection(0+0)`). `ParitySession.geometry` now taps the middle of the widest free
stretch on the side where the paragraph ends (left of the content for a right-to-left paragraph,
right of it for a left-to-right one, by the text's first strong character), free of tokens, the
typed text (its `firstRect`, converted from the text input view) and the clear button with 4 pt
around it, and the widest free stretch anywhere when that side has less than a point. On 17/18
that is the point it was.

Found and not modelled (modelled since, by experiment A: section 12.1): after typed text in a
right-to-left row the reference puts the token at
the text's advance as it is (CoreText: "map" 33.2529 pt, "x" 8.4834 pt), where the clone's
input is as wide as a hidden copy of the text, laid out to the pixel: the token 0.0804 pt
(`type`) and 0.1833 pt (`token-overflow`) right of the reference's, which is what is left of the
800–1222 px at ΔE 8.52 of RTL `type` "typed". Moving the token by the difference was built and
taken back: SwiftUI places views on the pixel grid (padding and `offset` alike, checked with
`ImageRenderer` at 3×), so a sub-pixel place cannot be drawn, and the correction measured the
wrong font under Bold Text. On 27.0 the same token is 0.90 pt off (81.10 vs 82.00), of which
0.23 is that rounding (Medium, 34.1037 pt) and 0.67 is not explained.

A second review (three reviewers, two skeptics per finding) of the last changes confirmed four
findings, all fixed: the rounding correction under Bold Text (removed with the correction), the
caret-at-start rule taken from the last strong character (a trailing space or punctuation mark,
or right-to-left text before the Latin, now leave the row showing its end, as nothing measured
otherwise), and the tap point's text rectangle converted from the text field instead of its text
input view. Two findings on the tap point's degenerate cases were refuted (no script reaches
them).

### 11.2 Results

Cells passed per run (iPhone 15, L, both directions and inputs, 14 scripts: 56 cells per
configuration). The runs differ by the changes of 11.1 in the order listed there; runs f to j
also carried the line probes, paragraph direction, selection reports and glass design of its
first rows.

| Run (local time) | What it ran on | 17.5 light | 18.6 light | 27.0 light | 17.5 dark | 18.6 dark | 27.0 dark |
|---|---|---:|---:|---:|---:|---:|---:|
| section 10 (2026-11-20) | the merged fixes | 0 | 0 | — | — | — | — |
| f (18:27) | the first rows of 11.1 | 26 | 26 | 0 | — | — | — |
| g (18:59) | + the RTL slot shifts | 38 | 36 | 0 | — | — | — |
| i (19:46) | + caret room, mixed paragraph, 18's typed paragraph, 26/27 token slot, the first review's fixes | 40 | 42 | 0 | — | — | — |
| j (20:01) | the same | 40 | 42 | 0 | 40 | 42 | 0 |
| k (20:29) | + shown end of an overflowing row, the rounding shift, widest-stretch tap | 39 | 42 | 0 | — | — | — |
| l (20:38) | rounding shift removed, caret rule narrowed | 39 | 42 | 0 | 40 | 42 | 0 |
| m (20:55) | end-side tap point (final at L) | 39 | 42 | 0 | 39 | 41 | 0 |

Run m, by direction (final at L):

| iOS | Appearance | Size | Direction | Cells | Pass | Pixels | Metrics | Event log | Accessibility | Animation | State | Worst px % | Worst ΔE | Worst metric (pt) |
|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 17.5 | dark | L | ltr | 28 | **23** | 28/28 | 28/28 | 27/28 | 28/28 | 0/4 | 28/28 | 0.270 | 0.95 | 0.00 |
| 17.5 | dark | L | rtl | 28 | **16** | 20/28 | 28/28 | 28/28 | 28/28 | 0/4 | 28/28 | 6.796 | 84.66 | 0.18 |
| 17.5 | light | L | ltr | 28 | **23** | 28/28 | 28/28 | 27/28 | 28/28 | 0/4 | 28/28 | 0.233 | 0.72 | 0.00 |
| 17.5 | light | L | rtl | 28 | **16** | 20/28 | 28/28 | 27/28 | 27/28 | 0/4 | 27/28 | 6.779 | 92.46 | 0.18 |
| 18.6 | dark | L | ltr | 28 | **23** | 27/28 | 28/28 | 27/28 | 27/28 | 0/4 | 27/28 | 1.120 | 84.66 | 0.00 |
| 18.6 | dark | L | rtl | 28 | **18** | 22/28 | 28/28 | 28/28 | 28/28 | 0/4 | 28/28 | 9.360 | 47.40 | 0.33 |
| 18.6 | light | L | ltr | 28 | **24** | 28/28 | 28/28 | 28/28 | 28/28 | 0/4 | 28/28 | 0.186 | 1.21 | 0.00 |
| 18.6 | light | L | rtl | 28 | **18** | 22/28 | 28/28 | 28/28 | 28/28 | 0/4 | 28/28 | 8.609 | 41.94 | 0.33 |
| 27.0 | dark | L | ltr | 28 | **0** | 0/28 | 25/28 | 26/28 | 25/28 | 0/4 | 27/28 | 38.194 | 81.69 | 919.33 |
| 27.0 | dark | L | rtl | 28 | **0** | 0/28 | 14/28 | 25/28 | 24/28 | 0/4 | 26/28 | 52.162 | 82.45 | 716.00 |
| 27.0 | light | L | ltr | 28 | **0** | 0/28 | 25/28 | 26/28 | 25/28 | 0/4 | 27/28 | 36.054 | 99.38 | 919.33 |
| 27.0 | light | L | rtl | 28 | **0** | 0/28 | 14/28 | 27/28 | 25/28 | 0/4 | 27/28 | 52.677 | 99.38 | 716.00 |

The other content sizes, light (runs o and p, the final code; XS and XXXL from o, AX5 of 17.5
and 18.6 from p, after the accessibility-size change to `clearButtonShift`, 27.0 AX5 from o):

| iOS | Appearance | Size | Direction | Cells | Pass | Pixels | Metrics | Event log | Accessibility | Animation | State | Worst px % | Worst ΔE | Worst metric (pt) |
|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 17.5 | light | AX5 | ltr | 28 | **0** | 0/28 | 24/28 | 25/28 | 27/28 | 0/4 | 25/28 | 18.182 | 92.46 | 7.67 |
| 17.5 | light | AX5 | rtl | 28 | **0** | 0/28 | 24/28 | 26/28 | 26/28 | 0/4 | 26/28 | 33.381 | 92.46 | 7.00 |
| 17.5 | light | XS | ltr | 28 | **0** | 0/28 | 26/28 | 28/28 | 28/28 | 0/4 | 28/28 | 10.993 | 91.77 | 0.67 |
| 17.5 | light | XS | rtl | 28 | **0** | 0/28 | 25/28 | 27/28 | 27/28 | 0/4 | 27/28 | 10.712 | 92.46 | 12.00 |
| 17.5 | light | XXXL | ltr | 28 | **0** | 0/28 | 26/28 | 27/28 | 28/28 | 0/4 | 28/28 | 4.859 | 28.02 | 1.33 |
| 17.5 | light | XXXL | rtl | 28 | **0** | 0/28 | 25/28 | 26/28 | 26/28 | 0/4 | 26/28 | 10.930 | 92.46 | 19.00 |
| 18.6 | light | AX5 | ltr | 28 | **0** | 0/28 | 24/28 | 26/28 | 28/28 | 0/4 | 26/28 | 17.909 | 92.46 | 7.67 |
| 18.6 | light | AX5 | rtl | 28 | **0** | 0/28 | 24/28 | 26/28 | 26/28 | 0/4 | 26/28 | 33.285 | 92.46 | 7.00 |
| 18.6 | light | XS | ltr | 28 | **0** | 0/28 | 26/28 | 28/28 | 28/28 | 0/4 | 28/28 | 9.789 | 91.77 | 0.67 |
| 18.6 | light | XS | rtl | 28 | **0** | 0/28 | 26/28 | 28/28 | 28/28 | 0/4 | 28/28 | 9.781 | 92.46 | 0.52 |
| 18.6 | light | XXXL | ltr | 28 | **0** | 0/28 | 26/28 | 28/28 | 28/28 | 0/4 | 28/28 | 4.542 | 28.02 | 1.33 |
| 18.6 | light | XXXL | rtl | 28 | **0** | 0/28 | 26/28 | 28/28 | 28/28 | 0/4 | 28/28 | 10.296 | 41.94 | 1.33 |
| 27.0 | light | AX5 | ltr | 28 | **0** | 0/28 | 6/28 | 24/28 | 24/28 | 0/4 | 24/28 | 46.888 | 100.00 | 1709.67 |
| 27.0 | light | AX5 | rtl | 28 | **0** | 0/28 | 0/28 | 26/28 | 26/28 | 0/4 | 26/28 | 50.214 | 99.64 | 1585.33 |
| 27.0 | light | XS | ltr | 28 | **0** | 0/28 | 8/28 | 27/28 | 26/28 | 0/4 | 28/28 | 43.860 | 99.38 | 799.67 |
| 27.0 | light | XS | rtl | 28 | **0** | 0/28 | 0/28 | 27/28 | 25/28 | 0/4 | 27/28 | 52.784 | 99.38 | 577.33 |
| 27.0 | light | XXXL | ltr | 28 | **0** | 0/28 | 7/28 | 27/28 | 25/28 | 0/4 | 27/28 | 38.403 | 99.38 | 1162.33 |
| 27.0 | light | XXXL | rtl | 28 | **0** | 0/28 | 0/28 | 28/28 | 26/28 | 0/4 | 28/28 | 47.791 | 99.38 | 991.00 |

What fails, and why:

- **17.5 and 18.6, L, left to right: every cell passes but the animation cells** (4 per
  direction) and, run to run, one or two cells where the hardware keyboard drops a key on one
  side (`typed state: text: reference "ap", clone "map"`, `the hardware keyboard delivered
  nothing to the clone`): a different cell in each run (17.5 light LTR passed 24 in l, 23 in m;
  18.6 dark LTR 24 in l, 23 in m), the field is not involved.
- **Animation, 0 of 4 per direction everywhere.** In every cell where both sides recorded a
  change the durations agree within one frame (difference 0 or 16.7 ms); the comparator fails
  them because the recording has a gap longer than one frame between two samples (38 to 508 ms).
  Run n ran the two animation scripts alone on 18.6 (one simulator, no build, load ≈ 10): the
  same gaps (38 to 68 ms), so it is the recorder on these simulators, not only load. In
  `programmatic-conversion` with the software keyboard the clone records no change at all (it
  applies the conversion in the frame the host makes it, before the recorder's first sample),
  the reference two frames 17 ms apart. Section 10 had this comparator at 0 of 6 too.
- **17.5 and 18.6, L, right to left**: 16 to 18 of 28 pass; metrics pass in all 28. Pixels fail in
  `type` "typed" (the token at the unrounded advance, above, 800 to 1236 px at ΔE 8.5 to 10),
  `cancel` "editing" (ΔE 41.9 to 47.4, 966 to 1403 px: the token after RTL text and the Cancel
  title), `clear` "editing" on 17.5 (ΔE 84.7 to 92.5, 1633 px) and `token-overflow` (17.5:
  0.59 to 3.5 % differing at ΔE ≤ 1.48, the fade; 18.6: the whole row ⅓ pt off in "focused",
  6456 px at ΔE 28.2, and "typed", 5873 px at ΔE 25.4; not explained: the result keeps only the
  failing values).
- **27.0**: no cell passes: pixels fail everywhere on Liquid Glass (the vibrancy of the text and
  symbols over the glass is not modelled; ΔE up to 99). Metrics pass 25 of 28 LTR and 14 of 28
  RTL: the clone's baseline is ⅔ pt lower in the RTL cells with typed text (28.00 vs 27.33), the overflowing
  row's tokens 1.5 pt off, and the reference's idle overflow piles tokens at the left edge
  (above). Event log 25–27 of 28 per direction, state 26–27.
- **XS, XXXL, AX5: no cell passes on any version.** Pixels fail in every cell on the glyph and the
  clear symbol: UIKit draws the 17 pt image scaled into the box, SwiftUI draws the symbol at the
  box's size (the experiment of 11.1); the worst LTR cells differ by 4.5 to 18 %. Metrics now pass
  24 to 26 of 28 per direction on 17.5 and 18.6 at every size (run f: 8 to 26, worst metric 545 to
  1592 pt under RTL; now 19 pt at most); what fails is `token-overflow` (token widths ⅓ pt apart at XS and XXXL, ⅔ to 1⅓ pt along the
  row), AX5 `clear` "editing" (the token 7.67 pt off, not diagnosed) and on 17.5 the `text-to-token` "converted"
  token caught mid-width (24 vs 36 pt). On 27.0 metrics pass 0 to 8 of 28 (glass metrics).

Checks on the final tree: `swift build` with 0 warnings; `swift test`: 134 UI tests with one
failure, the pre-existing `LintTests.testNothingBlocksTheCooperativePool` (a `DispatchGroup`
wait in the service module, not in this work), 219 engine tests passing, the semantic tests
passing; `python3 Scripts/generate_ui_assets.py --check` passes.

Not run: iOS 15.5 and 16.4 (15.5's runtime is not supported on this Mac and 16.4's is not installed; the installed 16.0 is not supported either), the iPhone SE and iPad
devices, increased contrast, reduce transparency and Bold Text at the final code (no Bold Text
sample exists, C1-s04-ui-07), and 26.x other than through 27.0's samples.

## 12. Three rendering experiments, and the run on their merge (2026-11-22)

Section 11 left three failures it called not modellable: the token a fraction of a pixel off after
typed text under right to left, the search glyph at every content size but L, and every pixel of
iOS 27.0's Liquid Glass. Each was put to an experiment in its own copy of the tree, on its own
simulator: an in-app lab (the `SymbolLab` pattern) that hosts the reference and SwiftUI
candidates side by side on the same backdrop, a crop of each region compared with the
harness's `PixelComparator` (differing pixels / pixels over ΔE 2 / worst ΔE), then the best
candidate put into the product and the experiment's matrix cells run. A skeptic re-read each
report against its files; their corrections are folded in below. The experiments' outputs, their
reports and reviews, and the merged diff are kept in `.derived/experiments-2026-11-22/`.

### 12.1 Experiment A: a token at a sub-pixel place (17.5, iPhone 15, light, L, rtl)

The cause, confirmed: after typed text in a right-to-left row UIKit puts the tokens at the text's
advance as CoreText sets it ("map" 33.2529 pt, the token at 272.9196), where the clone's input
is as wide as its hidden copy of the text, which SwiftUI lays out to whole pixels (33.3333 pt, the
token at 273.00): 0.0804 pt in `type`, 0.1833 pt in `token-overflow` ("x" 8.4834 against 8.6667).

The `type` "typed" token slot (a 227 × 92 px crop, 19960 px compared after the harness's caret
masks):

| Candidate | Differ | Over ΔE 2 | Worst ΔE |
|---|---:|---:|---:|
| none (the product before) | 1377 | 800 | 8.52 |
| `offset`, padding, `alignmentGuide`, `position`, `compositingGroup`, `geometryGroup` by the fraction | 1377 | 800 | 8.52 (snapped: identical to none) |
| `drawingGroup` (at any shift) | 2401 | 1241 | 8.52 |
| a `Canvas` chip at the fraction | 2783 | 1687 | 27.96 |
| the whole chip by `transformEffect` / `projectionEffect` / `visualEffect` (= transforming its CA layers directly) | 932 | 487 | 8.48 |
| the label only, by `transformEffect` | 158 | 56 | 6.72 |
| label and fill by `transformEffect`, the fill antialiased (SwiftUI's default) | 257 | 10 | 2.47 |
| the same with the icon moved too | 874 | 432 | 8.48 |
| **label and fill by `transformEffect`, the fill without edge antialiasing, the icon on its pixel** | **14** | **0** | **0.63** |

In `token-overflow` "typed" (1039 × 92 px, 94956 compared) the shift is 0.55 px: moving it all as a
fraction gives 2240 / 1759 / 28.53 (none: 8216 / 6028 / 28.53); moving the whole pixel with
`offset` and the remaining −0.1500 pt as above gives 340 / 0 / 0.63. So UIKit draws a token at a
fractional x with its label and fill resampled there, the fill's edges unantialiased, and the icon
on the nearest pixel. Section 11.1's "a sub-pixel place cannot be drawn" holds for `offset`,
padding and the other placement modifiers (`alignmentGuide`, `position`, `compositingGroup`,
`geometryGroup`), not for `transformEffect`, `projectionEffect` or `visualEffect`.

In the product: `ZTronTextAdvance` measures the advance with CoreText; the hidden copy of the
text reports the width the layout gave it (`ZTronPlacedTextKey`); the tokens move back by the
difference when it is between 0 and a pixel, under a right-to-left interface and row, with tokens
and text, without Bold Text (SwiftUI applies the legibility weight on top of the font's), and only
while the width belongs to the text now in the field. The merge review's arithmetic on 27.0 (12.4; Medium,
"map" 34.1037 pt): the reference's 81.10 against the clone's 82.00 is this 0.2296 pt and two whole
pixels, so the "0.67 not explained" of section 11.1 is a whole-pixel matter.

### 12.2 Experiment B: the search glyph and the clear symbol (18.6, iPhone 15, light, ltr)

A `UIImageView` given the reference's own image in the lab draws it 0 / 0 / 0.00 against the
reference at every size, so the lab's backdrop and crop are exact. The glyph, before (SwiftUI's
`Image(systemName:)` at the box's size): XXXL 375 / 88 / 7.09 (8455 px compared), XS 217 / 36 /
6.09 (3780), AX5 646 / 120 / 7.37 (25116), L 0 / 0 / 0. Scaling the 17 pt symbol (vector
`scaleEffect` 1138 / 795 / 27.36, `drawingGroup` then scaled 1092 / 717 / 23.65, an
`ImageRenderer` bitmap made resizable 696 / 572 / 28.55), a `Canvas` (521 / 412 / 19.71), the
best of a 1/12 pt grid of sub-pixel offsets (427 / 150 / 5.68) and a font-size sweep (no size
better than before) all fail.

What UIKit does, from its layer: the glyph view shows a bitmap as large as the symbol's ink rounded
up to whole pixels, with the ink's bottom-left corner on a pixel boundary (a y-up Core Graphics
context), centred in the view with the remainder rounded down. `ImageRenderer.render` hands Core
Graphics the symbol's vector path, so the same rasteriser at the same phase reproduces it:
`ZTronSymbolRaster` finds the ink at 32 × the screen scale, refines its bottom edge at 512 ×, and
draws the mask the size of the box, shown as a template image in the glyph colour. With it: XXXL
65 / 0 / 0.64, XS 27 / 0 / 0.64, AX5 96 / 0 / 0.65 (L keeps SwiftUI's drawing, which was already
exact there). The first version drew the mask in a hidden overlay, which the reference's
accessibility tree does not have (an extra unlabelled image in 68 cells); it is drawn with
`accessibilityRepresentation` of the symbol instead.

The clear symbol (`xmark.circle.fill`) is not fixed: the best candidate keeps ΔE 7.18 at XXXL (33
px, 22 over), because the X's end caps, knocked out of the filled circle, differ by 36 to 59 in
alpha; the product keeps its drawing.

### 12.3 Experiment C: Liquid Glass (27.0, iPhone 15, light, L, ltr)

The glass itself already matches: the product's `.regular` glass in a continuous rounded rect
differs from the reference in 0 of 101326 interior pixels, 0 of 2780 outside and 1 edge pixel at ΔE
0.56; the glyph, typed text and clear button are identical too. What fails is vibrancy: UIKit draws
the placeholder, the token fill, the selected token and the Cancel xmark through a
`vibrantColorMatrix` filter that computes each pixel from the glass beneath it. Its values cannot
be read (the filter's attributes are opaque), so they were fitted to pixels over glass of about
251, 252, 253: placeholder = glass − 102/255; token = glass · (142, 142, 147)/255; selected token ≈
¼ glass + (0, 72, 191)/255 with red at 0; xmark ≈ ¼ glass − 48/255, its image view ⅓ pt left of
the circle's middle.

| Region (px compared) | Before (sampled colours) | Chosen | Notes |
|---|---|---|---|
| placeholder (11390) | 2652 / 2105 / 5.47 | **0 / 0 / 0.00**: white 0.6 with `.blendMode(.plusDarker)` (= max(0, glass − 0.4)) | `.secondary` drawn as the content of a `glassEffect` is exact too; outside the glass it is not |
| token fill (5572) | 4283 / 0 / 1.45 | 168 / 0 / 1.08: (0, 0, 0.0436) at 113/255 | as a formula, glass · (142, 142, 147)/255 in red and green and within a level of it in blue over this glass; the 168 px left are mostly one level off, most often in green |
| selected token fill (5572) | 4304 / 4297 / 3.76 | 1910 / 0 / 1.31: opaque (0, 135, 254) | a two-layer blend fits closer (700 px) but the token's edge-fade mask isolates blend modes |
| Cancel xmark (5180) | 1109 / 1020 / 75.61 | 172 / 0 / 1.20: opaque grey 15, ⅓ pt left | the position error dominated before |

In the experiment's own matrix (27.0, iPhone 15, light, L, ltr) 7 of 28 cells passed (0 before);
42 of 78 checkpoints passed their pixel check (5 of 77). The glass has a two-state ±1 dither on a
few rows (about 760 px) that falls on the reference or the clone at random and moves a checkpoint
from 0.34 % to 0.85 %, past the limit; without it about 10 cells would pass.

### 12.4 The merge

The three changes went into the worktree together (`ZTronSearchField.swift` merged three ways),
with these changes to what the experiments wrote, from their reviews and a second review of the
merge (three reviewers, a skeptic each):

- **C's token colours** went into the default entry of the `tokenFill-27` and `tokenSelectedFill-27`
  colorsets, which also serves Reduce Transparency, Bold Text, the plain style and every major
  that 27 stands in for. They are code constants (`ZTronGlassVibrancy`) instead, drawn only where the
  placeholder's blend is: the native style, a major whose glass was fitted (a new sampled design
  flag, `lightGlassVibrancy`, true for 27 only: 26 was not measured), light, standard contrast,
  transparency on. The colorsets and the samples' colours are as before.
- **C's xmark offset** applied to every symbol Cancel button. It is a sampled design value now
  (`cancelSymbolOffset`, −⅓ pt for 27, 0 elsewhere), applied only left to right, at L, without
  Bold Text, at 3x. The dark references of 2026-11-21 have the xmark one pixel left too.
- **B's ink search** drew the whole symbol at 32 × the screen scale: some 5000 px square at AX5,
  about 100 MB, on the main actor. `inkBounds` draws it at 2 × and then only strips of the 32 ×
  bitmap around each edge, on that bitmap's own pixel grid; `SymbolRasterTests` holds it equal to
  the scan of the whole bitmap (8 cases, AX5 among them). B's gate (any size but L, fill design,
  iOS 16 and later) is narrowed to a 3x screen without Bold Text, the only ones measured.
- Docs and tests: A's test class runs on the main actor; the CoreText test checks that the advance
  is off the pixel grid; the raster test checks the mask's placement rule (and on iOS the 18.6
  bitmaps); numbers quoted in comments were corrected where the reviews found them misquoted.

The second review refuted, with numbers, that A's shift is wrong outside 17.5: it is the text
layout's rule, and 27.0's recorded offset is that shift and two whole pixels.

### 12.5 Results

Run q (00:38 to 01:16, the merged code before the review's doc and gate fixes, which change no
iPhone 15 cell: the glyph gate's new terms are 3x and no Bold Text, and the xmark offset has the
same value and gate): iPhone 15, both directions and inputs, all 14 scripts; light at L, XS, XXXL
and AX5 and dark at L, on 17.5, 18.6 and 27.0 (`--jobs 3`; another project's simulator was booted
throughout, so four simulators at most). Against the results it replaced (runs m, o and p of
section 11, the same configurations):

| iOS | Appearance | Size | Direction | Cells | Pass before | Pass after | fail→pass | pass→fail | Worst px % before → after | Worst ΔE before → after |
|---|---|---|---|---:|---:|---:|---:|---:|---|---|
| 17.5 | light | L | ltr | 28 | 23 | **24** | 1 | 0 | 0.233 → 0.233 | 0.72 → 0.72 |
| 17.5 | light | L | rtl | 28 | 16 | **18** | 2 | 0 | 6.779 → 2.444 | 92.46 → 92.46 |
| 17.5 | dark | L | ltr | 28 | 23 | **22** | 1 | 2 | 0.270 → 1.120 | 0.95 → 84.66 |
| 17.5 | dark | L | rtl | 28 | 16 | **18** | 2 | 0 | 6.796 → 3.463 | 84.66 → 84.66 |
| 17.5 | light | XS | ltr / rtl | 56 | 0 | **4** | 4 | 0 | 10.993 → 10.698 / 10.712 → 12.158 | 91.77 → 91.77 / 92.46 → 92.46 |
| 17.5 | light | XXXL | ltr / rtl | 56 | 0 | **4** | 4 | 0 | 4.859 → 4.568 / 10.930 → 9.948 | 28.02 / 92.46 unchanged |
| 17.5 | light | AX5 | ltr / rtl | 56 | 0 | **0** | 0 | 0 | unchanged | unchanged |
| 18.6 | light | L | ltr | 28 | 24 | **24** | 0 | 0 | 0.186 → 0.186 | 1.21 → 1.21 |
| 18.6 | light | L | rtl | 28 | 18 | **18** | 0 | 0 | 8.609 → 8.609 | 41.94 → 41.94 |
| 18.6 | dark | L | ltr | 28 | 23 | **24** | 1 | 0 | 1.120 → 0.248 | 84.66 → 0.79 |
| 18.6 | dark | L | rtl | 28 | 18 | **18** | 0 | 0 | 9.360 → 9.360 | 47.40 → 47.40 |
| 18.6 | light | XS | ltr / rtl | 56 | 0 | **4** | 4 | 0 | 9.789 → 9.608 / 9.781 → 11.366 | 91.77 / 92.46 unchanged |
| 18.6 | light | XXXL | ltr / rtl | 56 | 0 | **4** | 4 | 0 | 4.542 → 4.349 / 10.296 → 9.970 | 28.02 / 41.94 unchanged |
| 18.6 | light | AX5 | ltr / rtl | 56 | 0 | **0** | 0 | 0 | unchanged | unchanged |
| 27.0 | light | L | ltr | 28 | 0 | **7** | 7 | 0 | 36.054 → 6.483 | 99.38 → 99.38 |
| 27.0 | light | L | rtl | 28 | 0 | **0** | 0 | 0 | 52.677 → 37.721 | 99.38 → 100.00 |
| 27.0 | dark | L | ltr / rtl | 56 | 0 | **0** | 0 | 0 | 38.194 → 38.188 / 52.162 → 52.160 | 81.69 → 50.44 / 82.45 → 82.45 |
| 27.0 | light | XS | ltr / rtl | 56 | 0 | **0** | 0 | 0 | 43.860 → 28.209 / 52.784 → 39.992 | 99.38 → 99.38 / 99.38 → 100.00 |
| 27.0 | light | XXXL | ltr / rtl | 56 | 0 | **0** | 0 | 0 | 38.403 → 28.447 / 47.791 → 38.307 | 99.38 → 99.64 / 99.38 → 99.38 |
| 27.0 | light | AX5 | ltr / rtl | 56 | 0 | **0** | 0 | 0 | 46.888 → 43.659 / 50.214 → 35.414 | 100.00 / 99.64 unchanged |

Over these 30 configurations, 161 cells passed before and 189 after. The two that went from pass to
fail (17.5 dark LTR hardware `cancel` and `type`) dropped a key on the reference's side
(`text: reference "ap", clone "map"`). Of the 16 hardware cells that went the other way, three had
dropped a key before and pass now with no fix behind them (17.5 light and dark L LTR
`token-overflow`, 18.6 dark L LTR `type`); the other 13 had failed on pixels only and were fixed by
A, B or C. Run q by direction:

| iOS | Appearance | Size | Direction | Cells | Pass | Pixels | Metrics | Event log | Accessibility | Animation | State | Worst px % | Worst ΔE | Worst metric (pt) |
|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 17.5 | dark | L | ltr | 28 | **22** | 26/28 | 28/28 | 26/28 | 26/28 | 0/4 | 26/28 | 1.120 | 84.66 | 0.00 |
| 17.5 | dark | L | rtl | 28 | **18** | 21/28 | 27/28 | 27/28 | 27/28 | 0/4 | 27/28 | 3.463 | 84.66 | 14.33 |
| 17.5 | light | AX5 | ltr | 28 | **0** | 0/28 | 24/28 | 26/28 | 28/28 | 0/4 | 26/28 | 18.182 | 92.46 | 7.67 |
| 17.5 | light | AX5 | rtl | 28 | **0** | 0/28 | 24/28 | 26/28 | 26/28 | 0/4 | 26/28 | 33.381 | 92.46 | 7.00 |
| 17.5 | light | L | ltr | 28 | **24** | 28/28 | 28/28 | 28/28 | 28/28 | 0/4 | 28/28 | 0.233 | 0.72 | 0.00 |
| 17.5 | light | L | rtl | 28 | **18** | 22/28 | 28/28 | 28/28 | 28/28 | 0/4 | 28/28 | 2.444 | 92.46 | 0.15 |
| 17.5 | light | XS | ltr | 28 | **2** | 2/28 | 26/28 | 28/28 | 28/28 | 0/4 | 28/28 | 10.698 | 91.77 | 0.67 |
| 17.5 | light | XS | rtl | 28 | **2** | 2/28 | 26/28 | 28/28 | 28/28 | 0/4 | 28/28 | 12.158 | 92.46 | 0.52 |
| 17.5 | light | XXXL | ltr | 28 | **2** | 2/28 | 26/28 | 28/28 | 28/28 | 0/4 | 28/28 | 4.568 | 28.02 | 1.33 |
| 17.5 | light | XXXL | rtl | 28 | **2** | 2/28 | 26/28 | 28/28 | 28/28 | 0/4 | 28/28 | 9.948 | 92.46 | 1.42 |
| 18.6 | dark | L | ltr | 28 | **24** | 28/28 | 28/28 | 28/28 | 28/28 | 0/4 | 28/28 | 0.248 | 0.79 | 0.00 |
| 18.6 | dark | L | rtl | 28 | **18** | 22/27 | 27/27 | 27/28 | 27/27 | 0/4 | 27/27 | 9.360 | 47.40 | 0.33 |
| 18.6 | light | AX5 | ltr | 28 | **0** | 0/28 | 24/28 | 26/28 | 28/28 | 0/4 | 26/28 | 17.909 | 92.46 | 7.67 |
| 18.6 | light | AX5 | rtl | 28 | **0** | 0/28 | 24/28 | 26/28 | 26/28 | 0/4 | 26/28 | 33.285 | 92.46 | 7.00 |
| 18.6 | light | L | ltr | 28 | **24** | 28/28 | 28/28 | 28/28 | 28/28 | 0/4 | 28/28 | 0.186 | 1.21 | 0.00 |
| 18.6 | light | L | rtl | 28 | **18** | 22/28 | 28/28 | 28/28 | 28/28 | 0/4 | 28/28 | 8.609 | 41.94 | 0.33 |
| 18.6 | light | XS | ltr | 28 | **2** | 2/28 | 26/28 | 28/28 | 28/28 | 0/4 | 28/28 | 9.608 | 91.77 | 0.67 |
| 18.6 | light | XS | rtl | 28 | **2** | 2/28 | 26/28 | 28/28 | 28/28 | 0/4 | 28/28 | 11.366 | 92.46 | 0.52 |
| 18.6 | light | XXXL | ltr | 28 | **2** | 2/28 | 26/28 | 28/28 | 28/28 | 0/4 | 28/28 | 4.349 | 28.02 | 1.33 |
| 18.6 | light | XXXL | rtl | 28 | **2** | 2/28 | 26/28 | 28/28 | 28/28 | 0/4 | 28/28 | 9.970 | 41.94 | 1.33 |
| 27.0 | dark | L | ltr | 28 | **0** | 0/28 | 26/28 | 28/28 | 26/28 | 0/4 | 28/28 | 38.188 | 50.44 | 919.33 |
| 27.0 | dark | L | rtl | 28 | **0** | 0/28 | 14/28 | 26/28 | 24/28 | 0/4 | 26/28 | 52.160 | 82.45 | 716.00 |
| 27.0 | light | AX5 | ltr | 28 | **0** | 0/28 | 6/28 | 23/28 | 23/28 | 0/4 | 23/28 | 43.659 | 100.00 | 1709.67 |
| 27.0 | light | AX5 | rtl | 28 | **0** | 0/28 | 0/28 | 25/28 | 25/28 | 0/4 | 25/28 | 35.414 | 99.64 | 1585.33 |
| 27.0 | light | L | ltr | 28 | **7** | 7/28 | 25/28 | 26/28 | 24/28 | 0/4 | 26/28 | 6.483 | 99.38 | 919.33 |
| 27.0 | light | L | rtl | 28 | **0** | 0/28 | 14/28 | 26/28 | 24/28 | 0/4 | 26/28 | 37.721 | 100.00 | 716.00 |
| 27.0 | light | XS | ltr | 28 | **0** | 0/28 | 8/28 | 28/28 | 26/28 | 0/4 | 28/28 | 28.209 | 99.38 | 799.67 |
| 27.0 | light | XS | rtl | 28 | **0** | 0/28 | 0/28 | 25/28 | 24/28 | 0/4 | 26/28 | 39.992 | 100.00 | 577.33 |
| 27.0 | light | XXXL | ltr | 28 | **0** | 0/28 | 8/28 | 27/28 | 26/28 | 0/4 | 28/28 | 28.447 | 99.64 | 1162.33 |
| 27.0 | light | XXXL | rtl | 28 | **0** | 0/28 | 0/28 | 26/28 | 25/28 | 0/4 | 27/28 | 38.307 | 99.38 | 991.00 |

Checkpoint by checkpoint (the pixel comparison of each checkpoint against the same checkpoint
before), what moved and why:

- **The sub-pixel token (A).** 17.5 L RTL `type` "typed": 1379 px / 800 over ΔE 2 / ΔE 8.52 → 16 / 0 /
  0.63, and the cell passes with both inputs, light and dark. 17.5 L RTL `token-overflow` "typed":
  8216 / 6028 → 340 / 0 (the cell still fails on its "initial" and "focused" checkpoints: the fade).
  On 18.6 the same "typed" checkpoint went from 1955 / 1222 / 8.52 (1.625 %) to 631 / 422 / 8.48
  (0.524 %), just over the limit: what is left is the token's right end (x 960 to 1040 px), where the
  icon stands under right to left. On 17.5 UIKit keeps the icon on its pixel (12.1); on 18.6 it seems
  to move it with the token. Not measured. At XXXL the `type` "typed" checkpoint improved too (17.5:
  5136 / 3971 → 3461 / 2241). At XS (`token-overflow` "typed", +1510 px on 17.5, +1654 on 18.6) and
  AX5 (`type` "typed" and `cancel` "editing", +150 on 17.5, +321 on 18.6) it got worse, in already
  failing cells: the new differences are in the labels' rows. On 17.5 the fill's left edge at AX5
  now matches (201 px more match); on 18.6 that edge differed in only 31 px before, hence the larger
  net loss there. At XS the reference's tokens stand 0.52 pt from the clone's before and after (the
  token widths of section 11.2), and there the label moved by a remainder that is a small fraction of
  a pixel. Whether UIKit draws a label that close to a pixel without resampling it (text positions
  quantized to a fraction of a pixel, for instance) was not measured.
- **The glyph (B).** At XS and XXXL every checkpoint of an empty field (the glyph and the
  placeholder: `focus-round-trip` throughout, the "initial" of `submit`, `text-to-token` and
  `programmatic-conversion`, `cancel` "cancelled", `clear` "cleared") now passes its pixel check on
  17.5 and 18.6, in both directions: 16 of 78 per direction and size, 0 before. `focus-round-trip`
  has nothing else, so it passes, with both inputs. AX5: 12 of 78 left-to-right checkpoints
  pass (0 before). The right-to-left ones improved in 18 checkpoints but still fail: the empty
  field's 12 on the placeholder text (about 3940 px, unchanged; the glyph's region is down to about
  100 px), the rest on the clear symbol and the tokens. B measured left to right only; right to left behaves the same. 17.5 had not been
  measured; it behaves as 18.6.
- **Liquid Glass (C).** 27.0 light L LTR: 7 cells pass (the experiment's 7, not the same ones: the
  dither and a dropped key decide which), 41 of 78 pixel checkpoints (5 of 77 before: the earlier
  run lacks hardware `token-overflow` "typed"). Under right to left the pixels improved in 68 of 78
  checkpoints but no cell passes, and metrics pass 14 of 28: the baseline is ⅔ pt low whenever the
  field holds no token (empty, or with typed text only), the first token is 0.56 pt off in `type`
  and `cancel` (81.10 against 81.67, 136.10 against 136.67), and the overflowing row is off (section
  11.2). At XS, XXXL and AX5 no cell passes: pixels fail in every cell, and the glass metrics of
  section 11.2 fail in 20 to 22 of 28 cells left to right and in all 28 right to left. Still, fewer
  pixels differ in 51 to 71 of the 77 or 78 checkpoints per direction (AX5 right to left: 51 better,
  27 worse; fewer over ΔE 2 in 38 checkpoints and more in 40, though 27 % fewer in all). Dark keeps
  the sampled colours (by the gate). Its xmark moved with the offset (27.0 dark LTR `cancel`
  "editing" ΔE 71.89 → 3.97); the configuration's worst ΔE, 81.69 → 50.44, is the earlier run's
  dropped key going away. Its "initial" checkpoints gained or lost about 336 px below ΔE 2, with the
  same count over it: the glass's dither.
- **Harness.** The hardware keyboard dropped a key on one side in 17 of the 420 hardware cells
  (`text: reference "ap", clone "map"` or the reverse, or, in three `token-overflow` cells, nothing
  delivered to the clone for its "x"). 14 of them are on 27.0, where all but one change no verdict:
  27.0 light L LTR `submit` fails only on its dropped key. The other three are 17.5 dark LTR `cancel`
  and `type` and dark RTL `text-to-token`. Once, on 18.6 dark RTL software `cancel`, the reference's
  app stopped reporting itself idle ("XCUITest waited more than 30 s"). Animation: 0 of 4 per direction, as in section 11.

Checks on the final tree (after the review's fixes): `swift build` with no warnings; `swift test`: 144 UI tests, 1 skipped, one failure, the
pre-existing `LintTests.testNothingBlocksTheCooperativePool` (a `DispatchGroup` wait in the service
module); 415 engine tests (31 skipped), 219 semantic tests (3 skipped) and 68 fixture tests (1
skipped) passing; the new `SubpixelShiftTests`, `SymbolRasterTests` and `GlassVibrancyTests` pass;
`python3 Scripts/generate_ui_assets.py --check` passes.

Not run: iOS 26.x (the vibrancy flag is off there: nothing of C reaches it), the iPhone SE and iPad
(2x and the iPad's size: B's glyph mask and C's xmark offset are held off at 2x, while A's sub-pixel
token shift applies at any scale; the iPad was run afterwards, section 13), Bold Text,
increased contrast and Reduce Transparency, dark at the content sizes other than L, and iOS 15.5 and
16.4 (15.5's runtime is not supported on this Mac and 16.4's is not installed; the installed 16.0 is not supported either).

Left open, each needing a lab of its own: the 18.6 token icon after typed text under right to left;
whether UIKit resamples a label a few hundredths of a pixel off the grid (XS, AX5); the
placeholder text at AX5 under right to left (about 3940 px, the same before and after); the clear
symbol's end caps (B); the selected token's two-layer blend, which needs the token's edge-fade mask
restructured (C); the glass's dither (C), which no drawing can match.

## 13. iPad (10th generation) (2026-11-22 and 2026-12-15)

The device axis of specification 12.5 includes the iPad (10th generation): a 2x screen, 820 × 1180
pt, regular width, which the host runs full screen in portrait. Section 5.3 ran it light at L on
the committed code (0 of 31 on 17.5 and 18.6; 27.0 cut short at 14 cells, twice). Run r ran it on
the tree of sections 11 and 12: both directions and inputs, all 14 scripts, light at L, XS, XXXL
and AX5 and dark at L, on 17.5, 18.6 and 27.0 (02:29 to 04:44, `--jobs 3`, `--timeout 30`; another
project's simulator was booted throughout). 27.0 light AX5 ran into the timeout and was run again
alone (13.6). Two reviews read what run r found, a skeptic re-reading each claim:

- an audit of what iPadOS does that the matrix does not test, from the specification, Apple's
  documentation and the code (60 gaps, G01 to G60);
- a diagnosis of every failure at L, in four lenses (the 2x layout, the 27.0 iPad, the 17.5
  hardware-keyboard focus, and a tally of causes per cell), which pins each cause on pixels or
  code (X1 to X23 below) and estimates what would pass were it fixed.

Their reports, working files and the tally scripts are in `.derived/ipad-2026-11-22/`
(`audit.json`, `diagnosis.json`, `lenses/`, `tally.py`, `sizes.py` and its output
`sizes_bands.json`).

### 13.1 Results

No iPad cell passes: 0 of 840. On the iPhone 15 the same configurations pass 189 of 840 (section
12.5). The 40 cells per configuration of section 5.3's run are all among these; none passes in
either run.

| iOS | Appearance | Size | Direction | Cells | Pass | Pixels | Metrics | Event log | Accessibility | Animation | State | Only pixels | Worst px % | Worst ΔE | Worst metric (pt) |
|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 17.5 | dark | L | ltr | 28 | **0** | 0/28 | 26/28 | 22/28 | 25/28 | 0/4 | 26/28 | 20 | 26.188 | 84.66 | 254.50 |
| 17.5 | dark | L | rtl | 28 | **0** | 0/28 | 23/28 | 22/28 | 26/28 | 0/4 | 26/28 | 17 | 15.428 | 84.66 | 41.00 |
| 17.5 | light | AX5 | ltr | 28 | **0** | 0/28 | 22/28 | 22/28 | 26/28 | 0/4 | 26/28 | 16 | 23.368 | 96.18 | 1165.00 |
| 17.5 | light | AX5 | rtl | 28 | **0** | 0/28 | 22/28 | 22/28 | 26/28 | 0/4 | 26/28 | 16 | 24.222 | 96.18 | 1165.37 |
| 17.5 | light | L | ltr | 28 | **0** | 0/28 | 26/28 | 22/28 | 26/28 | 0/4 | 26/28 | 20 | 26.164 | 94.06 | 254.50 |
| 17.5 | light | L | rtl | 28 | **0** | 0/27 | 22/27 | 22/28 | 25/27 | 0/4 | 25/27 | 17 | 25.879 | 93.52 | 254.52 |
| 17.5 | light | XS | ltr | 28 | **0** | 0/27 | 2/27 | 22/28 | 24/27 | 0/4 | 24/27 | 2 | 28.670 | 100.00 | 121.00 |
| 17.5 | light | XS | rtl | 28 | **0** | 0/28 | 23/28 | 22/28 | 26/28 | 0/4 | 26/28 | 17 | 31.695 | 93.56 | 121.31 |
| 17.5 | light | XXXL | ltr | 28 | **0** | 0/28 | 26/28 | 22/28 | 26/28 | 0/4 | 26/28 | 20 | 24.586 | 94.10 | 524.50 |
| 17.5 | light | XXXL | rtl | 28 | **0** | 0/28 | 25/28 | 22/28 | 25/28 | 0/4 | 25/28 | 20 | 27.172 | 94.10 | 523.91 |
| 18.6 | dark | L | ltr | 28 | **0** | 0/28 | 28/28 | 28/28 | 28/28 | 0/4 | 28/28 | 24 | 15.994 | 84.66 | 0.50 |
| 18.6 | dark | L | rtl | 28 | **0** | 0/27 | 22/27 | 28/28 | 27/27 | 0/4 | 27/27 | 18 | 15.212 | 84.66 | 0.75 |
| 18.6 | light | AX5 | ltr | 28 | **0** | 0/28 | 24/28 | 28/28 | 28/28 | 0/4 | 28/28 | 20 | 14.599 | 82.35 | 0.50 |
| 18.6 | light | AX5 | rtl | 28 | **0** | 0/28 | 24/28 | 28/28 | 28/28 | 0/4 | 28/28 | 20 | 14.826 | 91.48 | 0.50 |
| 18.6 | light | L | ltr | 28 | **0** | 0/28 | 28/28 | 28/28 | 28/28 | 0/4 | 28/28 | 24 | 15.941 | 92.46 | 0.50 |
| 18.6 | light | L | rtl | 28 | **0** | 0/28 | 22/28 | 28/28 | 28/28 | 0/4 | 28/28 | 18 | 15.050 | 92.46 | 0.75 |
| 18.6 | light | XS | ltr | 28 | **0** | 0/28 | 2/28 | 28/28 | 28/28 | 0/4 | 28/28 | 2 | 16.174 | 92.46 | 1.00 |
| 18.6 | light | XS | rtl | 28 | **0** | 0/28 | 24/28 | 26/28 | 28/28 | 0/4 | 28/28 | 18 | 21.047 | 92.46 | 1.00 |
| 18.6 | light | XXXL | ltr | 28 | **0** | 0/28 | 28/28 | 28/28 | 28/28 | 0/4 | 28/28 | 24 | 12.356 | 92.46 | 0.50 |
| 18.6 | light | XXXL | rtl | 28 | **0** | 0/28 | 28/28 | 26/28 | 28/28 | 0/4 | 28/28 | 22 | 13.236 | 92.46 | 0.50 |
| 27.0 | dark | L | ltr | 28 | **0** | 0/23 | 21/23 | 25/28 | 21/23 | 0/2 | 21/23 | 17 | 48.992 | 82.45 | 918.50 |
| 27.0 | dark | L | rtl | 28 | **0** | 0/25 | 15/25 | 22/28 | 21/25 | 0/3 | 23/25 | 13 | 55.624 | 100.00 | 675.00 |
| 27.0 | light | AX5 | ltr | 28 | **0** | 0/27 | 0/27 | 24/28 | 23/27 | 0/3 | 25/27 | 0 | 27.213 | 100.00 | 1709.50 |
| 27.0 | light | AX5 | rtl | 28 | **0** | 0/26 | 0/26 | 24/28 | 24/26 | 0/3 | 24/26 | 0 | 40.400 | 100.00 | 1158.00 |
| 27.0 | light | L | ltr | 28 | **0** | 0/24 | 20/24 | 24/28 | 20/24 | 0/2 | 22/24 | 16 | 24.458 | 99.38 | 918.50 |
| 27.0 | light | L | rtl | 28 | **0** | 0/26 | 16/26 | 25/28 | 23/26 | 0/4 | 24/26 | 14 | 31.442 | 100.00 | 675.00 |
| 27.0 | light | XS | ltr | 28 | **0** | 0/27 | 3/27 | 23/28 | 23/27 | 0/3 | 25/27 | 2 | 16.148 | 99.38 | 802.50 |
| 27.0 | light | XS | rtl | 28 | **0** | 0/24 | 5/24 | 22/28 | 21/24 | 0/4 | 22/24 | 4 | 25.511 | 100.00 | 687.00 |
| 27.0 | light | XXXL | ltr | 28 | **0** | 0/26 | 7/26 | 24/28 | 22/26 | 0/3 | 24/26 | 4 | 24.729 | 100.00 | 1160.50 |
| 27.0 | light | XXXL | rtl | 28 | **0** | 0/27 | 2/27 | 24/28 | 23/27 | 0/4 | 25/27 | 2 | 34.587 | 100.00 | 650.00 |

27.0 light AX5 is the rerun of 13.6 (2026-12-15, the tree of 13.9, whose changes are gated to
iOS 17); every other row is run r.

- **Pixels decide most of it.** On 18.6 at L, 24 of 28 left-to-right cells fail on pixels alone,
  light and dark: metrics within 0.5 pt, event log, accessibility and state identical. The other
  four are the `text-to-token` and `programmatic-conversion` cells, whose animation fails as on
  the iPhone 15 (0 of 4 per direction there too). "Only pixels" counts the cells whose one
  failure is the pixels.
- **The worst metrics.** 0.50 pt on 18.6 is the device pixel of 13.2. The 0.75 at L right to left
  is `token.0.x` 699.75 against 700.50 (X4); the 1.00 at XS is the clear button left to right and
  the tokens right to left (`token.0.x` 827.50 against 828.50 in `token-overflow` "initial").
  17.5's 254.50 pt (L), 121.00 (XS), 524.50 (XXXL) and 1165 (AX5) are the overflow row of the
  hardware `token-overflow` cells after the clone loses focus; dark L right to left's 41.00 is the
  hardware `cancel` cell, whose Cancel button the clone has hidden (`field.width` 763.00 against
  804.00); both in 13.3. 27.0's are the overflow row (`token.11.x` in `token-overflow` "initial",
  section 11.2) left to right at every size and right to left at AX5; right to left at L, XS and
  XXXL they are the converted token standing at the other end (`token.0.x` 720.50 against 45.50 at
  L, X18). Both fail the same way on the iPhone.
- **Driver.** 30 cells stopped reporting themselves idle for more than 30 s, all hardware
  cells, 27 of them on 27.0; the harness records what follows a stall as failures, not as not
  runnable (X20). In every configuration the right-to-left software `text-to-token` finds no space
  key (13.3).

### 13.2 The 2x screen

Every sample was taken on a 3x iPhone 15 (`sampledOn`; the audit's G07), and the product picks its
values by iOS major only. The clone lays out the sampled places; on a 2x screen SwiftUI rounds them
to the nearest device pixel, half a point, where UIKit rounds its own unrounded layout. The two
land a device pixel apart, 0.5 pt, which is the metric limit, so the metrics pass and the pixels
fail: the worst metric is exactly 0.50 pt in 797 of the 873 checkpoints at L (`baseline` in 353,
all on 17.5 and 18.6; `clearButton.width` in 403, 186 of them on 27.0; `glyph.y` in 27, on 27.0;
`token.0.x` in 14). Section 8's "half-pixel placement on 2x devices", the wording 5.3 had when
committed, was this whole device pixel. It concerns every 2x screen, not this iPad alone: every iPad
simulator profile here that declares a scale (40 of 43) declares 2x, and section 5.3's iPhone SE (3rd generation) cells show the
same 0.5 pt baseline and caret. Section 12's 3x gates hold B's glyph mask and C's xmark offset off
at 2x; A's sub-pixel token shift applies at any scale.

- **The text baseline (X1).** The placeholder and the typed text are a pixel lower in the clone, in
  both directions and on every OS. So is the caret's top left to right (7.0 against 7.5 pt); right
  to left the clone's caret is shorter and its top 1.5 pt lower (6.0 against 7.5; 6.0 against
  6.667 on the iPhone 15). The harness masks the caret. In 17.5 light L LTR software
  `focus-round-trip` "initial" (882 px differ, 733 over ΔE 2, ΔE 28.74) the placeholder's ink is in
  rows 23 to 48 in the reference and 24 to 49 in the clone; moved up a pixel, the clone's
  placeholder differs in no pixel. The same holds for all 123 failing empty-field checkpoints at L
  on 17.5 and 18.6; on 27.0 the moved placeholder still leaves 0.29 to 0.72 % at ΔE 1.42 at most.
  The clone aligns its text to the sampled baseline, 24.333 pt on 17 and 18 (28.333 on 27), which
  falls at 24.5 (28.5) at 2x. By a formula from the font's ascender and line height and the text
  rect, UIKit's baseline before rounding is about 24.19 left to right on 17 and 18, which falls at
  24.0; the formula reproduces all 12 sampled 3x baselines of 17 and 18 (1 of 12 on 26 and on 27).
  On 27 it is about 28.2 left to right and 27.8 right to left, fitted to four measured positions,
  and both fall at 28.0. At XS under right to left (17.5 and 18.6, light) the clone's text is a
  pixel high instead. Not tried in the app.
- **A token left to right (X2).** UIKit does not snap the chip. On 17.5 and 18.6 at 2x it spans
  about 5.67 to 30.0 pt, its top edge antialiased, its bottom crisp, its label resampled ⅔ px up;
  on 27.0 it spans 9.69 to 34.0. The clone's chip is snapped to 6.0 to 30.5 (10.0 to 34.5 on
  27.0). That UIKit hangs it 18.333 pt above its rounded baseline is inferred. Every left-to-right
  checkpoint with a token fails on it: 94 cells on 17.5 and 18.6, 40 on 27.0. The way of 12.1
  (whole pixels by `offset`, the rest by `transformEffect`) applies. Simulated, it passes none of
  the 222 left-to-right token checkpoints: it leaves 0.42 to 1.33 % outside `token-overflow` (a
  skeptic's simulation, 0.67 to 0.83 %), so it is not shown to pass.
- **Horizontal places left to right (X3).** Text after a token stands a pixel left in the clone: it
  starts at 106.667 pt, 213.33 px, drawn at 213 px against UIKit's 214. Right-anchored overflow chips
  stand a pixel right, and so does 27.0's first chip (41.333 px drawn at 41.5, against 41.0). No one
  rounding rule fits L, XS and XXXL.
- **Right to left on 17.5 and 18.6 (X4, X5).** The row's anchor, 700.333 pt, is drawn at 700.5, and
  the sub-pixel shift of 12.1 (0.2471 pt) is taken from that; UIKit's place is that shift taken
  from the anchor rounded down, 699.7529. The tokens and the typed text land a pixel right.
  `token.0.x` reads 699.75 against 700.50 (the audit's G05) because the clone's frame leaves out the
  0.2471 pt its chip is drawn left by: the drawn places are 699.75 and 700.25. The clear button
  stands a pixel left: `clearButtonShift`, ⅓ pt measured at 3x, where it is one pixel, has no scale
  gate and at 2x moves the symbol a whole pixel, where UIKit's 2x clear symbol is the mirror of its
  left-to-right one (section 5.3's clone, without the shift, matched there). The two decide 48
  right-to-left cells between them.
- **27.0 right to left (X6).** What stands at the field's left edge (the chip, the clear image,
  typed Latin text, the caret) is up to a pixel left in the clone, while the glyph, and the
  placeholder's x, at the right are exact (the placeholder stands a pixel low, X1). The clear
  button's frame matches (`clearButton.x` 14.50) but its image is drawn left. Cause not established.
- **The 18.6 token icon (X7).** On 18 UIKit resamples the token's icon with its label at the
  fractional place (in x under right to left, in y left to right); 17 keeps it on its pixel, which is
  what 12.1 measured. This is the 18.6 icon section 12.5 left open: the iPhone 15's 18.6
  right-to-left `type` fails on it too.
- **The clear button at XS.** Left to right at XS it is 16.00 pt wide in the reference and 17.00 in
  the clone (`clearButton.x` 782.50 against 781.50) on 17.5 and 18.6: the sampled width is 16.667
  pt. A whole point, it fails the metrics in 25 of 27 left-to-right cells at XS on 17.5 and 26 of 28
  on 18.6. On 27.0 at XS `clearButton.x` is a point off too (773.50 against 772.50, 24 of 27 cells);
  the iPhone 15 shows neither. (From the tally of run r; the diagnosis read XS for the baseline
  only.)

The other sizes, at which the lenses looked only at the baseline: with the diagnosis's band script,
every band of differing columns in a failing checkpoint was moved by up to two pixels each way to
its best place (light only). On 18.6 at XS and XXXL left to right that removes 98 to 99 % of the
pixels over ΔE 2, almost all by a pixel sideways (at XXXL also the glyph and the clear symbol, which
stand a pixel low in the clone); what is left is the glyph and the clear symbol at the field's two
ends (B's mask is held off at 2x). Right to left at XS and XXXL, and on 17.5, it removes 29 to 77 %;
at AX5 6 to 14 % (AX5 passes nothing on the iPhone 15 either, 12.5). At light L: 40 to 44 % left to
right (the chip's fractional place is not a whole-pixel move), and 75 % (17.5) and 99 % (18.6)
right to left.

### 13.3 What the iPad does differently

- **27.0: no Cancel button (X11; the audit's G01).** The reference shows no Cancel button while
  editing, though the host turns it on. Apple's documentation of `showsCancelButton` says it is
  ignored on iPad; the 17.5 and 18.6 iPads and the 27.0 iPhone 15 show it all the same. The clone
  shows its glass "Close" button whenever `cancelButtonMode` is `.automatic` and it is editing, with
  no device or OS input: at L `field.width` 804.00 against 749.00 and `clearButton.x` 769.50 against
  714.50 (the clone's field is 755, 735 and 669 pt at XS, XXXL and AX5), `Button label="Close"` in
  the clone's tree only. By its code the harness would also fail a `cancel` cell in which neither
  side had the button: the driver records `the <side> shows no Cancel button to tap` as a driver
  line, and any driver line other than a stall or an undelivered key fails the cell
  (`ParitySession.swift:257-279`). No such cell has run, the clone always showing its button.
- **27.0: clear acts as Cancel (X12; G02).** The `clear` script asks for no Cancel button, yet a tap
  of the reference's clear button makes UIKit call `searchBarCancelButtonClicked` after
  `shouldClear`, and the host's handler (what every UIKit host writes: empty the field, resign) ends
  editing: `cleared state: editing: reference false, clone true`, `onSearchCancel fired 0 time(s);
  the reference's cancel button was clicked 1`. Every 27.0 `clear` cell; not on the 17.5 and 18.6
  iPads or the 27.0 iPhone 15. Apple does not document it. Developer-forum reports date both
  behaviours to iPadOS 26, and 26.5 does both (13.7); whether UIKit keys them on the device or on the
  width is unknown: no compact-width window was run (G08).
- **17.5: a hardware key drops the clone's focus (X9; G03).** On the 17.5 iPad, with XCUITest's
  hardware keys, SwiftUI sets the field's `@FocusState` false at the first typed key of every focus
  session, sometimes again later, while the inner text field stays first responder (at the instants
  measured) and takes the keys. Before the fix (13.9), in `ltr/hardware/cancel` the clone logged
  `shouldEndEditing`, `didEndEditing` right after "m", and its Cancel button was gone when the
  driver looked for it (`field.width` 740.00 against 804.00). The clone took editing from the focus
  state alone, so its Cancel hid, submit ended with it not editing, the overflow row did not scroll
  (the large metrics of 13.1), conversion selected nothing, and begin and end were reported extra
  times. It ended editing before the reference in every hardware cell that types characters
  (`cancel`, `type`, `submit`, `text-to-token`, `programmatic-conversion`, `token-overflow`, both
  directions) less any that stalled: 12 of 28 in dark L, light XXXL and light AX5, 11 in light L and
  light XS. Never on 18.6 or 27.0, nor on the iPhone 15; the committed results have it too.

  The cause, from an instrumented copy of the tree (`.derived/g03-lab` and its README; light L, one
  run of each variant). On iPad, UIKit's keyboard-focus system (`UIFocusSystem.focusSystem(for:)`,
  nil on the iPhone) exists in a window while a hardware keyboard is attached. On 17.5 SwiftUI sets a
  `TextField`'s focus state false when that system's focused item goes from the field to nil, and
  true again once the system holds the field long enough (holds of up to 3 ms never did; every hold
  of 16 ms or more did, 5 to 26 ms after it began; none fell between); the UIKit text field never
  ends editing. XCUITest's `typeKey` creates and removes the window's focus
  system around every key, even a key that never arrives, and an app it launches starts with none. In
  all 29 drops traced under `typeKey`, `didUpdate field -> nil` came 6 to 43 ms before the clone's
  `shouldEndEditing` (30 ms or less in 28 of them), with no touch, key-window, scene or `GCKeyboard`
  change; the flaps that hold are the extra begin and end reports. On the 18.6 iPad the same updates
  arrive (20 of them field to nil while editing, in `runs/ctl2-18.6-ipad` and again in
  `runs/v-legacyinit2-18.6-ipad`) and the focus state stays, with the iOS 18
  `TextField(text:selection:prompt:)` and with the iOS 17 `TextField(_:text:prompt:)`: 17's SwiftUI,
  not the initializer. Taking out the host's outer `.focused` binding, the delete-key handler or both
  changes nothing. `typeText` does not drop, but it sends no key press and makes no focus system: it
  is not a hardware path.

  A real keyboard. With the app launched alone, focused by code, and keys sent through SimulatorKit's
  HID client (the path Simulator.app uses for the Mac's keyboard), the focus system stays on the field
  through "m", "a", "p" and nothing drops. Switching the simulator's hardware keyboard off mid-edit
  (`-[SimDevice setHardwareKeyboardEnabled:keyboardType:error:]`) gives `field -> nil` and, before the
  fix, the clone's `shouldEndEditing`, `didEndEditing`, its inner field still first responder;
  switching it on gives `shouldBeginEditing`, `didBeginEditing`. In between, by its code, the clone
  hid its Cancel and its clear button (`.whileEditing`) while UIKit was still editing. On 18.6 the
  same switch gives no clone event. So the matrix's drops come from how XCUITest sends keys, but a
  person on iPadOS 17 whose keyboard goes away mid-edit would get the same end: inferred from the
  simulator, no device run, nor the reference under the switch. The legacy
  `TextField(_:text:onEditingChanged:)` callback follows UIKit instead: `true` at begin, silent at
  every drop (under `typeKey` and under the switch), `false` at the search key, at teardown and,
  once the fix kept the button, 20 ms after a Cancel tap (one trace).

  The driver's checks would not notice it on their own (X10): `requireFocus`
  asks the clone only whether its inner text field is first responder, and `pressHardwareKey` takes
  any new log entry, a focus flip included, as the key arriving. In this run that changes no cell's
  outcome; in section 5.3's run it let the clone reach its checkpoints in four hardware backspace
  cells.
- **The Arabic keyboard (X21; G18).** On the iPad's Arabic on-screen keyboard the driver finds no key
  named "space", on either side, in every configuration, so the right-to-left software
  `text-to-token` never reaches "converted" (15 cells). A matter for the driver.

Shared with the iPhone 15, and failing there the same way: 27.0's idle overflow collapse (X13), its
glass dither and the unselected token fill a level off (X14), the opaque selected fill (X15), dark
vibrancy not fitted (X16, so 27.0 dark passes nothing on either device), the reference's
right-to-left `firstBaselineAnchor` standing above its drawn text (X17, a matter of what the harness
measures), the side a converted token goes to under right to left (X18), the animation recorder's
gaps and a 33 ms difference in duration (17 ms in the reference, 50 ms in the clone) that a
gap-free recorder is not shown to remove (X19), the "غ" of the Arabic Cancel title (X8), a first
hardware key dropped (X22), and on 17.5 the right-to-left Latin paragraph standing left of the
reference's (X23: a pixel on the iPad, two on the iPhone 15).

### 13.4 What fixing it would buy (estimates, not runs)

The diagnosis listed, for each cell at L, the causes it fails on, and so what passes once they are
fixed, assuming each fix makes its element exact. Out of 56 cells per configuration; 0 passed in run r
(the first column was then built and run: 13.10):

| Configuration | Whole-pixel fixes: X1, X4, X5 (27.0: part of X6) | Also X2, X3, X7 and the rest of X6 | Also everything else proposed |
|---|---:|---:|---:|
| 17.5 light L | 18 | 34 | 48 |
| 17.5 dark L | 18 | 35 | 51 |
| 18.6 light L | 22 (24 with X7) | 42 | 52 |
| 18.6 dark L | 22 (24 with X7) | 42 | 52 |
| 27.0 light L | 5 | 10 (14 if the fill's residual is 3 %) | 45 to 54 |
| 27.0 dark L | 0 | 0 | 0 while dark vibrancy is not fitted |

- 69 of the middle column's cells on 17.5 and 18.6 hang on the fractional chip (X2), which the
  simulation does not show passing. Without it the middle column reads 18, 18, 24, 24 and the last
  28, 28, 30, 30.
- The last column adds everything else the diagnosis proposes. On the 27.0 iPad: the clone's Cancel
  hidden and clear acting as Cancel, with Cancel absent on both sides taken as a match (X11, X12).
  Harness changes: the drawn baseline measured under right to left (X17), a gap-free animation
  recorder (X19), stalls rerun and recorded as not runnable (X20), the Arabic space key (X21) and
  the first hardware key retried (X22). G03 (X9), now fixed in the product (13.9). Fixes that wait
  on experiments: the Arabic Cancel title (X8), the 27 overflow collapse (X13), the unselected and
  selected glass fills (X14, X15) and the converted token's side (X18). On 27.0 light it is 45 if
  the unselected fill cannot be refit and 54 if it can. Stalled cells count there as passes when the
  stall is their only recorded cause (5 on 27.0 light, 1 on 18.6 dark), their needs read from their
  software twins.
- Still failing on 17.5 and 18.6 with everything fixed: 14 `token-overflow` cells (0.6 to 3.3 %
  faint residual near the fade), 8 with X23, and the two 17.5 right-to-left software `type` cells
  (22 px over ΔE 26 to 36 after the best shift).
- On 27.0 the figures are less firm: there the moved text is not pixel-exact (0.29 to 0.72 % at ΔE
  1.42 at most, 13.2), and synthetic shifts leave 743 to 1376 px a level off. The two 27.0
  right-to-left `cancel` cells are not modelled.

### 13.5 What the matrix does not test on iPad (the audit)

- **Windows**: only full screen in portrait runs (the host declares both, though by the audit's
  reading of TN3192 the full-screen key no longer stops an iPadOS 27 window being resized when built
  with the iOS 27 SDK; the host records the screen's size, not the window's, and no size class, so a
  resized window would go unnoticed, G17). Split View, Slide Over, Stage Manager and the resizable
  windows of iPadOS 26 and 27, where an iPad is compact width, and landscape (1180 pt) are never run
  (G08, G09). The token width limit (157 pt) was fitted at text areas of 233 to 311 pt; the iPad's,
  about 770 pt, was not measured (G10).
- **iPadOS versions**: the specification's OS axis skips 26 (G14; 13.7 runs 26.5). iPadOS at the
  floor neither: on this Mac 15.5's runtime is not supported and 16.4's is not installed (16.0, installed
  on 2026-11-22, was not supported either; by 2026-12-15 it was gone), and the iPad (10th generation) needs 16.1 at least, so
  15.5 on it is impossible anywhere. The iPad (9th generation), minimum 15.0, would cover 15 on a Mac
  that can boot an iOS 15 runtime (none can here), as a change to the specification's device axis
  (G15).
- **Pointer** (G23 to G25, G59): in UIKit the whole field is one text input; in the clone only the
  inner text field is, its tokens and glyph being views with tap gestures. The clone sets no hover
  effect: its tokens and glyph have none, and what iPadOS gives its plain-style clear and Cancel
  buttons was not observed. Clicking tokens is untested. The clone has no scroll view or drag
  gesture, so its overflowing row cannot be scrolled by hand, by trackpad or by touch; whether
  UIKit's can is unknown.
- **Apple Pencil Scribble** (G26 to G28): the clone's only text input is its inner text field, so
  (inferred, not run) its glyph and tokens are no Scribble target, tokens cannot be scratched out,
  and its placeholder, an overlay, would stay under the strokes. XCUITest has no Pencil.
- **Keyboard** (G29 to G34, G38, G39, G60): Command-A, C, X, V and Z, Shift-arrows, Delete or Cut of
  selected tokens, Escape, Tab, Command-period, the Edit menu of iPadOS 26's menu bar, the shortcuts
  bar and the keyboard's dismiss key are untested. Left arrow, Home or Command-Left at the start of
  the text would differ: UIKit's header says the last token is selected instead of a caret before
  it, while the clone selects nothing (from 18 it puts the caret back behind its sentinel; on 15 and
  16 Backspace then deletes nothing; inferred, not run). The clone registers no undo, so Undo cannot
  bring back a deleted token, which UISearchTextField's header says UIKit's field can (neither run).
  On iOS 15 to 17 Select All then Copy would put the clone's U+200B sentinel on the pasteboard with
  the text, and pasted back it would reach the text binding, which specification 12.2 rules out
  (read from the code, not run; a unit test of `separateSentinels` with a leading U+200B needs no
  simulator). A hardware keyboard's focus halo would go round the clone's inner field, not its
  capsule (G60).
- **Drag and drop, context menu** (G35 to G37): tokens can never be copied or dragged out of the
  clone (`tokenCopying` and `tokenCopyProvider` are stored and never read). The reference here
  cannot either, its delegate supplying no item provider, so the two match; the specification's
  reason (D205, no UIKit-free pasteboard API) no longer holds, with `onDrag` from 13.4 and
  `draggable` from 16 (G35). Text drag and secondary click are untested.
- **The chainable API** (G42 to G57): nothing exercises it on iPad. Under `.searchable` the system
  places the field and its suggestions there. The chain offers no programmatic activation (no
  `searchFocused` option, no key command), so Option-Command-F cannot be wired through it on 17;
  whether a host's own `.searchFocused` reaches it on 18 and later is unverified. Whether its state
  survives a size-class change is untested. On a `TextField` host a hardware-keyboard backspace on
  empty text (iOS 17 and later) deletes the last token at once where UIKit selects it first: by
  design, and the documentation does not say so (read from the code; no test or cell drives it).
- **Smart punctuation** (G58): the reference turns smart quotes, smart dashes and spell checking
  off, which SwiftUI cannot. The clone puts back what the keyboard substitutes for a typed character
  (`ZTronSearchFieldCore.plain`), so G58's curly quotes in the clone only are not what the code
  does; spell checking is not turned off. Untested: the scripts type only "map".
- **An external display** at 1x (G41).

Not checked at run time, because the matrix held every simulator slot: the pointer, hover, drag, key
commands and menu bar; whether UIKit's iPad rules follow the device or the width; the cause of the
17.5 focus drop. Pencil and Scribble could not be: XCUITest has no Pencil, and there is no test
device. The specification has no pointer, Pencil, key-command or drag axis (G20), and keys every
UIKit record by iOS version only (G21): a decision there comes before the product picks values by
device or scale.

### 13.6 A harness fault found on the way: a cut-short run lost its results

27.0 light AX5 ran into the 30-minute timeout with 43 of its 56 cells compared, and `matrix.py`
then recorded all 56 as not runnable ("the UI test bundle stopped before it reached this cell
(xcodebuild exit -15)"). `write_not_runnable(..., keep_from=started)` is meant to keep what the run
compared, but `written_since` read the result's date with `datetime.fromisoformat`, which before
Python 3.11 refuses the "Z" the host writes ("2026-11-22T02:58:14Z"; this Mac's `python3` is
3.10.12), so it kept nothing. The test (`test_matrix.py`) dated its results with Python's own
`isoformat`, "+00:00", and so did not see it. Fixed in `written_since`; a new test dates a result as
the host does, fails on the committed `matrix.py` and passes now. It concerns no other configuration
of the run (none else ran into the timeout). 27.0 light AX5 was run again alone (`--jobs 1
--timeout 60`, 2026-12-15, 871 s): all 56 cells compared, none passes; 3 of them stalled.

### 13.7 iPadOS 26

The 26.x runtimes were installed here on 2026-11-22 (26.0, 26.1, 26.2 and 26.5), so what G14 left to forum reports
was run: the iPad, light L, all 14 scripts on 26.5 (451 s); `cancel` and `clear` on 26.0 could not
be.

- **26.5**: 0 of 56 pass. The reference shows no Cancel button (all four `cancel` cells: `the
  reference shows no Cancel button to tap`, `field.width` 804.00 against 749.00, under right to left
  `field.x` 0.00 against 55.00), and its clear button sends Cancel (all four `clear` cells: `cleared
  state: editing: reference false, clone true`), as on 27.0. The iPhone 15 on 26.5 shows its Cancel
  button and its clear sends none (run of 2026-11-19, on older code: the reference's `cancel` log has
  `cancelButtonClicked`, its `clear` log has none).
- The rest fails as 27.0 did before section 12's vibrancy, which the sampled `lightGlassVibrancy`
  flag gives to 27 only: no checkpoint passes its pixels (the empty field 1.341 % at ΔE 37.10,
  against 0.617 % at ΔE 25.26 on the 27.0 iPad); under right to left the reference's baseline metric
  reads 27.00 against the clone's 28.50 in 8 cells (as X17 on 27.0); in right-to-left `tap-select`
  the reference selects "Tips" instead of "Maps" and then reports its tokens at x −39189.50 pt, as
  the iPhone 15 on 26.5 did (−39616.67).
- **26.0**: not run. The first attempt (2026-11-22) stopped after 11 s when the disk filled
  (`No space left on device`); on 2026-12-15 the 26.0 runtime, with 26.1 and 26.2, was no
  longer installed on this Mac (`matrix.py`: "no iOS 26.0 simulator runtime is installed"), and
  installing one is a download.

So X11 and X12 belong to the iPad from 26.5 at least, not from 27 alone; whether 26.0 to 26.4
have them is not known here.

### 13.8 What would close it

1. **Sample the reference on the 2x iPad** (`sample.py --device "iPad (10th generation)"` at every
   size, in a copy of ParityHost: it builds into `.derived/samples` and rewrites
   `Samples/ios-<major>.json` whatever the device) and compare with the 3x samples. The 2x samples
   give the 2x places for X2 and X3 directly; for X1 the sampler must also record UIKit's unrounded
   baseline (it records the laid-out `firstBaseline`, `ReferenceSampler.swift:169-170`). The product
   would then pick its values by screen scale as well as major.
2. **The whole-pixel fixes**: `clearButtonShift` in whole device pixels (none at 2x), the
   right-to-left anchor rounded down, the baseline rounded from UIKit's unrounded value. Built and
   run on 2026-12-15 (13.10): the iPad at light L passes 22 and 20 cells on 17.5 and 18.6, the
   iPhone 15 keeps its cells. The baseline formula is gated to 17 and 18; 27 needs a model of its
   own, so far a hypothesis.
3. **The fractional chip at 2x**, in a lab as in 12.1.
4. **The iPad's Cancel**: hide it, and make clear act as Cancel, on iPad from 26.5 at least (13.7). First a
   compact-width run, to learn whether UIKit keys on the device or the width:
   XCUITest cannot resize a window, so through a trait override (`traitOverrides.horizontalSizeClass`,
   iOS 17 and later) with a narrower stage, or a window set up by hand. The UI target imports no UIKit
   and SwiftUI gives it the size class but no idiom, so a rule on the device then needs a way for the
   clone to know it.
5. **G03** (13.3, 13.9). The product fix is built: on iOS 17 the inner input is the legacy
   `TextField(_:text:onEditingChanged:)`, and a focus-state loss ends editing only once the callback
   confirms it. Setting the focus state back when it drops does not work: a programmatic true did
   not take while UIKit's text field was first responder and the window had no focus system (the
   fix's first version, 13.9; no trace separates the two). What the fix leaves: a host's `Text`
   prompt is not the accessibility placeholder on iOS 17 (a `String` or key prompt is, and the
   parity host now passes a `String`); with no prompt, the placeholder follows the app's language
   there and the label the environment's locale; after a drop a host's `.focused` binding reads
   false and setting it false ends nothing, as before the fix; the chain on a host's own `TextField`
   (`zTronSearchBehavior`) still reports editing from the focus state, so on iPadOS 17 it can report
   an end mid-edit (by the same mechanism; not run). In the driver, send hardware keys from the Mac
   through SimulatorKit's HID client (the lab's `tools/hidtype`), which keeps the focus system as a
   real keyboard does, or record the 17.5 iPad's hardware drops as the driver's; and X10 (item 6).
   Not run: the 17.0 to 17.4 and 18.0 to 18.5 iPads (the 18.0, 18.2, 18.4 and 18.5 runtimes are
   installed; 18.1 and 18.3 are not), iPadOS 15 and 16, Mac Catalyst and iPad apps on a Mac, a
   physical iPad and keyboard; through the HID client, focus by a tap, Tab and arrow moves, Full
   Keyboard Access and a second window; and the reference under the keyboard switch.
6. **The driver**: the Arabic space key; stalls recorded as not runnable, the hardware-keyboard
   warm-up timed outside the cell, and the stalled cells rerun alone; a `cancel` cell with no Cancel
   button on either side taken as a match; `requireFocus` failing when the clone's focus state and
   first responder disagree, and a hardware key counted only when it changes text, selection or
   tokens (X10); a gap-free animation recorder (X19).
7. **What 13.5 lists**: XCUITest has `hover`, `rightClick`, click-and-drag, `scroll(byDeltaX:deltaY:)`
   and `typeKey(_:modifierFlags:)` from iOS 15 (G19), and sets landscape through
   `XCUIDevice.shared.orientation` (G09), so the pointer, key-command, drag and landscape rows can be
   scripted; the sentinel leak needs only a unit test. Only Pencil and Scribble cannot be driven.

### 13.9 The G03 fix (2026-11-22, afternoon)

What was built, in `Sources/ZTronSearchEngineUI`:

- **The gate**, `ZTronSearchField.takesEditingFromInput`: true on iOS 17 under `os(iOS)`, which takes
  in Mac Catalyst and iPad apps on a Mac or on visionOS with iOS 17 availability; false on 15 and 16
  and on 18 and later, whose input and focus handling are as before (by the code: on 18 the iOS 18
  `TextField(text:selection:prompt:)` is taken first, `inputResigning` is never set, and a resign
  is `isFocused = false` as before).
- **The input on iOS 17** is `TextField(_:text:onEditingChanged:)`, its title the prompt as a key or
  a string (`ZTronPromptTitle`), one view whatever the prompt (by the code, a prompt that changes
  mid-edit keeps the input's identity and so its `UITextField`; not run).
- **`ZTronInputFocus`** decides from both signals. Begin comes from the focus state, as before. A
  focus-state loss while the callback still says editing ends nothing. With the focus state held,
  its loss reports the end, 6 to 22 ms after UIKit's. An end UIKit reports while the focus state is
  already lost is reported one main-actor turn later, after `onSubmit`, which decides whether focus
  comes back.
- **The field's own resign** (Cancel, a refused begin) with the focus state lost disables the input
  until UIKit ends editing, 20 ms in the one trace of it, 0.5 s at most; each disable's time limit
  ends only that disable.
- **New initializers**, `prompt: LocalizedStringKey` and `prompt: some StringProtocol` (disfavoured),
  beside `prompt: Text?`. The parity host now passes its prompt as a `String`
  (`ZTronSearchEngineUIParity/CloneField.swift`).
- **Unit tests**: `InputFocusTests`, 10: nine over the sequences, traced ones and four no trace
  shows, and one over the gate. The deferred end, the search key's restore and the disable's time
  limit live in the view and have no unit test.

The first version set the focus state true again 100 ms after a loss. It never took (no focus
system, UIKit's text field first responder), and at a Cancel tap it tried the restore again, which
did not take either: UIKit stayed editing (the lab's `runs/fix-17.5-ipad`). The disable replaced it.
That setting a lost focus state false would change nothing is taken, not traced: it is false
already.

Results at L on 17.5: the per-cell baseline in `Results/ios-17.5` (gitignored, so not in the
repository; the iPad's from run r, 2026-11-22, the iPhone 15's from 2026-11-21) against
`.derived/g03-final`, built from the final code (later edits are to comments and a unit test only).
"G03 cells" are the 12 hardware cells that type characters:

| Configuration | Cells | Passing | G03 cells failing on events | state | checkpoints | accessibility | driver |
|---|---:|---:|---:|---:|---:|---:|---:|
| iPad light | 56 | 0 → 0 | 12 → 1 | 4 → 1 | 3 → 0 | 4 → 1 | 3 → 0 |
| iPad dark, hardware cells | 28 | 0 → 0 | 12 → 0 | 4 → 0 | 3 → 0 | 5 → 0 | 3 → 0 |
| iPhone 15 light | 56 | 42 → 41 | 0 → 2 | 0 → 2 | 0 | 0 → 2 | 0 |

- **On the iPad** the 12 cells keep their Cancel, end once, submit while editing and scroll the
  overflow row. What they still fail on: pixels in every cell (the 2x screen, 13.2), the animation
  recorder (X19) in `text-to-token` and `programmatic-conversion`, and `token.0.x` 699.75 against
  700.50 (0.52 in `token-overflow`) in three right-to-left cells, as in their software twins (X4,
  X5). The cell left on events is light `rtl/hardware/programmatic-conversion`: the clone lost its
  first key, "m" (below). The fix passes no iPad cell by itself; 13.4's estimates, which count G03
  as fixed, stand.
- **On the iPhone 15**, which has no focus system, the code path is new but the events are the
  same. The two cells that changed are first-key drops: the clone's in `rtl/hardware/text-to-token`,
  the reference's in `rtl/hardware/type`.
- **The first key (X22)**, alternated against a copy of the tree without the fix, 17.5 iPhone 15,
  light L, right to left, hardware, 16 rounds: 10 with the final code (`.derived/g03-final/ab`), 6
  earlier ones with the fix before the review's edits (kept outside the tree; the edits leave the
  typing path as it was). In `cancel` the clone lost "m" in 5 rounds without the fix and 4 with it
  (final code: 5 and 3 of 10); in `type` it lost none either way, and the reference lost "m" in 0
  rounds without and 3 with it (final code: 0 and 2 of 10). The rate moves with the sitting (without
  the fix 0 of 6 in the first, 5 of 10 in the second), so only rounds run side by side compare. In
  the matrices, each result counted once (the `.derived/results-*` folders repeat cells): before the
  fix the clone lost it in 4 of 202 right-to-left hardware cells at L on the iPhone 15 (10 of 366 at
  all sizes), with it in 2 of 28 in the two light L runs and 2 of 6 in reruns of `cancel` and
  `type`; on the iPad in none of 76 before and 1 of 112 with it. The reference lost it in 1 of 38
  left-to-right iPad cells at L before the fix. The A/B, whose two sides ran alike, shows no
  difference; the matrices, run at other times, are too few to show one.
- **Where the key goes.** In all 18 clone drops at L (distinct cells, with the fix and without), the
  app's window counted every key press on both sides (`ParityWindow.keyPressCount`: 3 of 3, or 4 of
  4), and the clone logs no `shouldChange` for "m": the key reached the app and was lost before the
  field saw a change. The reference loses it the same way, inside UIKit, in all 12 of its first-key
  drops at L. Whether the clone's begin, which follows the focus state and comes after UIKit's, has
  a part in the clone's drops is not known: no traced run dropped the key.
- **The keyboard switch** (`manual/detach-fix2-17.5-ipad`, the version before the review's edits,
  which leave that path as it was): the switch off drops the focus state and nothing else, no clone
  event, first responder throughout; the switch on gives the focus state back, and a key typed
  after it is taken.

Not run with the fix: XS, XXXL and AX5; 18.6 and 27.0, the same code by the gate; 15, 16, 17.0 to
17.4; Mac Catalyst and iPad apps on a Mac; a physical iPad. What it leaves is in 13.8, item 5.

### 13.10 The whole-pixel fixes (2026-12-15)

Item 2 of 13.8, built in `Sources/ZTronSearchEngineUI` and run on the iPad at light L on 17.5 and
18.6:

- **X5, the clear button.** `clearButtonShift` is taken in whole device pixels, rounded down:
  ⅓ pt at 3x, none at 2x.
- **X4, the right-to-left row.** A new sampled design flag, `rightToLeftRowFloorsToPixels`
  (true on 17 and 18; false on 26, not measured, and on 27, whose row already stands up to a pixel
  left, X6). Under a right-to-left interface, with tokens and the content against the right
  edge, the row moves left by the fraction of a device pixel its first token is laid out past
  one, so it stands where UIKit's floored line origin puts it (`rowPixelOffset`). A right-to-left
  row moves whole; a left-to-right (host-set Latin) row moves its tokens only, its text already
  matching. The first token reports its global place with the offset added back: the first
  version read it inside the offset, the two chased each other, and the host app hung in every
  right-to-left cell with tokens (18 per OS, `the host app did not answer begin within 30 s`). The
  second version, which floored right-to-left rows at either edge, passed 15 and 12
  right-to-left cells and failed `backspace-delete` (a row a deletion moved against the left edge,
  where SwiftUI's rounding was right and the floor put the chips a pixel left) and `clear` (the
  Latin row: its chip a pixel right, its text exact); the edge gate and the tokens-only move are
  from those two.
- **X1, the baseline.** A new sampled flag, `textBaselineFromFontLine` (17 and 18): the
  baseline is UIKit's line-origin rule at the running scale, `r(r(2 + (fieldHeight − 4 − line) / 2)
  + ascender)` to the nearest device pixel, on the system font's line from CoreText (SF's 1950 and
  2444 of 2048) grown by the interface language's line as the field's probes measure it. A unit
  test (`TwoTimesScreenTests`) checks that the rule gives every sampled 3x baseline of 17 and 18,
  all 12 sizes, so 3x does not move. 26 and 27 keep the sampled baseline.

The language's line. A probe binary on the 17.5 simulator: the body text style's font under
Arabic has ascender 16.89 and line 22.29 pt at L (English 16.19 and 20.29), 13.97 and 18.43 at XS,
22.80 and 30.08 at XXXL; CoreText's system font, with or without a language, keeps the English
line, so only UIKit's text style carries it, and the product imports no UIKit. At 2x the field's
SwiftUI probes read the Arabic line 22.5 against 20.5 (growth 2.0, as UIKit's) and its baseline
16.75 against 15.75 (growth 1.0, where UIKit's is 0.71). At L both give 24.0 and the right-to-left
`focus-round-trip` passes; at XS, XXXL and AX5 under right to left at 2x the probes' growth could
round the other way: not run.

Results (`.derived/results-2x-fix`; left to right from run e, right to left from run f, the final
code; against run r):

| Configuration | Cells | Passing | Failing on metrics |
|---|---:|---:|---:|
| iPad 17.5 light L | 56 | 0 → 22 (left to right 4, right to left 18) | 7 → 1 |
| iPad 18.6 light L | 56 | 0 → 20 (4, 16) | 6 → 0 |
| iPhone 15 17.5 light L | 56 | 42 → 42, the same cells | 0 |
| iPhone 15 18.6 light L | 56 | 42 → 41 | 0 |

- **What passes.** Left to right `focus-round-trip` and `submit` (X1). Right to left
  `backspace-delete`, `backspace-select`, `binding-insert`, `binding-remove`, `deletion-veto`,
  `focus-round-trip`, `tap-select` both inputs on both OSs, `clear` on 18.6, `submit` and `type`
  on 17.5. 13.4 estimated 18 and 22 for these three fixes; 17.5 passes four more than estimated
  (its right-to-left `submit` and `type`), 18.6 two fewer.
- **The iPhone 15**, at 3x, ran the second version of X4, which there moves nothing either (every
  laid-out place is on the grid). The 18.6 cell lost is `ltr/software/token-overflow`, a driver
  flake: `the software keyboard delivered nothing to the reference for type("x")`.
- **Left at L.** Left to right, every cell with a token fails on pixels: the fractional chip (X2)
  and the text after it (X3), 20 cells per OS that fail on pixels alone. Right to left: the
  overflow row (`token-overflow`, 11 to 12 %), the 18.6 token icon (X7, `type`), 18.6's typed
  Latin at the left edge a pixel left of the reference's (`submit`, `programmatic-conversion`,
  `text-to-token`, 555 px; a one-pixel move leaves 192, so it is not the row's rule), 17.5's
  host-set Latin (X23, `clear` 776 px), the Cancel title (X8, `cancel`), the animation recorder
  (X19) and the Arabic space key (X21). One flake: the reference lost its first key (X22) in
  17.5's left-to-right hardware `programmatic-conversion`, the one cell failing on metrics.
- **Not run.** XS, XXXL, AX5 and dark on the iPad; 27.0, where neither flag is on; the iPhone
  SE (3rd generation), the matrix's other 2x device, which the fixes now reach too; 15 and 16.

## 14. The token's place, and a second table per screen scale (2026-12-23)

Items 1 and 3 of 13.8 (the 2x sample and the token off the pixel grid), and the configurations
13.10 left unrun. The Mac was loaded throughout by other projects' builds and simulators (load
average 600 to 900, swap 7.8 of 9.2 GB): `simctl list devices booted` took 4 min 36 s to answer at
14:10, and XCUITest runs failed in ways they do not on an idle machine (14.5).

### 14.1 Dark at L on the iPad (the code of 13.10)

`.derived/results-2x-rest`, `--jobs 1 --timeout 60`:

| Configuration | Cells | Passing | Failing on metrics |
|---|---:|---:|---:|
| iPad 18.6 dark L | 56 | 20 (left to right 4, right to left 16) | 0 |
| iPad 17.5 dark L | 26 of 56 run | 4 of the 26 (all left to right) | 0 |

18.6 dark passes the cells 18.6 light passes (13.10: 20, the same split). On 17.5 the host app
crashed once in the left-to-right column (`EXC_BAD_ACCESS` in XCTest's
`runtime_issue_os_log_fault_callback`, called from UIKit's
`UITextInputSessionActionAnalytics setSessionIdentifier:` as the scene came back to the front: not
the product's code), the next event timed out (`Timed out while synthesizing event`) and the test
bundle stopped: two left-to-right hardware cells and the whole right-to-left column were not run.

### 14.2 Where UIKit puts a token (X2)

**Measured.** A lab build of the host (a copy of the tree, never merged) dumped the reference's
view frames and layers at 2x (17.5, iPad, light, L, left to right, `binding-insert` "initial").
The token's view (`_UISearchAtomBackgroundView`) is at y 5.6865 pt in the field, 24.5 pt tall
(bottom 30.1865); its label (`_UISearchTokenLayoutView`) at 7.6865, 20.5 tall; the text's baseline
at 24.0. The background is a Core Animation layer with a continuous corner radius of 4, the icon
and the label layers with contents: all three 0.373 px below a whole pixel, so the compositor
resamples them. The clone's chip was at 6.0 to 30.5.

**The rule.** With the font's line from CoreText (SF: ascender 1950 and line 2444 of 2048 units
per em), `r` the nearest device pixel and `c` the next pixel up:

    origin    = r(2 + (fieldHeight − 4 − lineHeight) / 2)        the line's origin, as in X1
    baseline  = origin + ascender                                not rounded
    label top = max(baseline, r(baseline)) − c(ascender)
    token top = label top − 2,   token height = c(lineHeight) + 4

The token hangs from the baseline by the ascender rounded up to a pixel. Where the baseline rounds
up to a pixel it hangs from that pixel, and so stands at the line's origin, on the grid; where it
rounds down it hangs from the unrounded baseline and stands a fraction of a pixel above the
origin: 1 − f pixels, f the fraction of a pixel the ascender has over a whole one. That is the
case whenever f < ½: at 2x at L (16.1865 pt, 32.37 px: the token 0.627 px above 6.0, at 5.6865),
and at 3x at XL, AX2, AX3, AX4 and AX5.

It reproduces, to the fourth decimal:

- every sampled `tokenTop` and `tokenHeight` of 17, 18, 26 and 27 at the twelve content sizes (48
  and 48 values, all sampled at 3x; five of the twelve tops are off the grid at 3x, and were
  sampled so: 6.0908, 10.7542, 13.0859, 15.4176, 16.7972 on 17 and 18);
- the lab's 5.6865 at 2x L on 17.5, and the sampler's 5.0 (XS) and 5.5 (S) on the 17.5 iPad;
- 27.0's 2x chip, which 13.2 read off pixels as 9.69 to 34.0: 9.6865.

13.2's "18.333 pt above its rounded baseline" was 3x's L only.

**How SwiftUI can draw it.** The lab moved the clone's chip by the measured −0.3135 pt in eight
ways and compared each with the reference (the chip's surroundings, 150 × 58 px; ΔE 2 is the
limit):

| The clone's chip | Differing px | Over ΔE 2 | Largest ΔE |
|---|---:|---:|---:|
| as it was (6.0 to 30.5) | 1247 | 1009 | 27.58 |
| moved a whole pixel up | 867 | 609 | 12.65 |
| nearest pixel by `offset`, the rest by `transformEffect` on label and fill, fill antialiased | 217 | 0 | 1.75 |
| **the same, the fill not antialiased** | **108** | **0** | **0.63** |
| the same, the icon moved by the rest too | 335 | 154 | 12.38 |
| the fill as a path moved by the rest (`Shape.offset`), four variants | 217 | 0 | 1.75 |
| the three token layers moved in Core Animation (`CATransform3D`) | 606 | 284 | 12.38 |

The same drawing as 12.1's in x, to the same largest ΔE (0.63): the chip laid out on the nearest
pixel, its label and its fill (without edge antialiasing) moved by what is left through
`transformEffect`, the icon left on its pixel. With the icon moved too, 444 px differ at the
measured place and 905 and 919 a hundredth of a point either side of it. On 17.5 the icon stays
on the pixel.

18.6's icon is resampled with the label (X7: 0.62 to 0.63 px in the saved snapshots of 13.10).
The same lab on the 18.6 iPad (same cell; the token again at 5.6865, as are all twelve of
`token-overflow`):

| The clone's chip on 18.6 | Differing px | Over ΔE 2 | Largest ΔE |
|---|---:|---:|---:|
| as it was | 1230 | 993 | 25.38 |
| label and fill moved by the rest, the icon on its pixel | 335 | 154 | 12.12 |
| **label, fill and icon moved by the rest** | **112** | **0** | **0.63** |
| the same a hundredth of a point lower or higher | 838 | 0 | 1.27, 0.97 |
| the three token layers moved in Core Animation | 250 | 130 | 8.18 |

So which layers are resampled is the major's: a sampled design flag,
`tokenIconResampledWithLabel` (18 true; 17 false; 26 and 27 false, not measured: added to the
samples by hand, like 13.10's flags, since the sampler does not record it).

**Built** (`ZTronSearchField.tokenLabelTop`, `tokenPlace`, `ZTronTokenPlace`): the token's top and
height come from the rule at the running scale on every major (it gives every sampled value, so
3x moves only where the sampled top was already off the grid: there the chip was drawn on the
nearest pixel, up to 0.39 px off at AX5). The chip is laid out at the top's nearest pixel and its
label and fill drawn the rest lower, at most half a pixel. Without a font line or a scale the
sampled place stands. Under a language whose text style has a taller line (Arabic) the token is
as tall as that line and stands at the line's origin: whether the baseline rounds up takes the
ascender to a hundredth of a point, and the field knows the language's line only from layout, to
a pixel (13.10). UIKit's Arabic line rounds up at XS and L at both scales and at XXXL at 2x; at
XXXL at 3x it does not, and the token there is 0.2 pt above the origin in UIKit: not modelled.
`TwoTimesScreenTests` checks the rule against the 96 sampled values, the 2x places above, the
taller line and the fallback.

**On the iPad** (light, L; `.derived/results-2x-token` against 13.10's `.derived/results-2x-fix`):

| Configuration | 13.10 | With the rule | Left to right | Right to left |
|---|---:|---:|---:|---:|
| iPad 17.5 light L | 22 | 29 | 4 → 12 | 18 → 17 |
| iPad 18.6 light L | 20 | 30 | 4 → 12 | 16 → 18 |

The eight cells gained left to right are the same on both: `backspace-delete`, `binding-insert`,
`binding-remove` and `deletion-veto`, with either keyboard: the cells that show an unselected
token and nothing after it. 18.6 gained `type` right to left with either keyboard. 17.5 lost
`submit` right to left with hardware keys to a first key the reference dropped ("ap" for "map",
X22; the same drop on the clone's side fails `programmatic-conversion` beside it). No cell fails
on a length. 17.5's first run stopped at launch (the app did not answer for 30 s twice, then
could not be terminated: the load of 14.5) and was run again.

What still fails left to right, the same sixteen cells on both:

- `type`, `cancel`, `clear` (6): the text typed after a token, 555 px of it over the limit: X3,
  for the table of 14.3.
- `backspace-select`, `tap-select` (4): the top pixel row of the selected token, 10 and 71 px at
  ΔE 13.5. A selected token's fill is on the grid in the reference: its top row is covered whole
  (0, 122, 255) where an unselected token's is covered by 63 % (178, 178, 182 between the fill's
  142 and the field's 239), on 17.5 and 18.6 alike; nothing else of the token moves (the label
  between the handles' masks is as in the clone). The range selection's highlight is a layer of
  its own, laid out on whole pixels: 14.4.
- `token-overflow` (2): 2.44 % and 2.50 % of the pixels differ, none by more than ΔE 0.71. It
  is the lab's best drawing to the pixel (2896 px on 18.6). 1625 of them are the trailing fade,
  38 px wide, where the clone is one or two levels of 255 darker; 1271 are on the twelve labels
  and icons, one level of 255 each: the resampled glyphs, a hundred pixels a token (a single
  token is 112 px of the slot's 115776, under the 0.5 % limit; twelve are not).
- `programmatic-conversion`, `text-to-token` (4): the animation recorder's gaps between samples
  (60 to 124 ms: X19, worse under this load).

Neither bottom row is drawn, the reference's or the clone's: a token from 5.6865 to 30.1865 pt
would cover 37 % of the pixel row under 30.0, and both leave it the field's color, cut at the
token's laid-out frame.

### 14.3 A second table per screen scale (X3, the clear button at XS)

**Measured.** The sampler on the 17.5 iPad (2x), at XS and S, against the 3x sample
(`.derived/sample-2x/out/first-try`); every other metric is equal:

| Metric (pt) | XS at 3x | XS at 2x | S at 3x | S at 2x |
|---|---:|---:|---:|---:|
| `fieldHeight` | 31.0 | 31.0 | 32.667 | 32.5 |
| `glyphTop` | 7.333 | 7.5 | 7.667 | 7.5 |
| `glyphWidth` | 17.0 | 16.5 | 17.667 | 17.5 |
| `glyphHeight` | 15.667 | 15.5 | 16.667 | 16.5 |
| `textLeading`, `contentLeading` | 28.0 | 27.5 | 28.667 | 28.5 |
| `textTrailingWithClearButton` | 31.667 | 31.0 | 32.667 | 33.0 |
| `baseline` | 20.333 | 20.5 | 21.667 | 22.0 |
| `clearButtonWidth` | 16.667 | 16.0 | 17.667 | 18.0 |
| `clearButtonTop` | 7.667 | 7.5 | 7.667 | 7.5 |
| `clearButtonTrailing` | 5.667 | 5.5 | 5.667 | 5.5 |
| `tokenTop` | 5.0 | 5.0 | 5.333 | 5.5 |
| `tokenLeadingInset` | 1.667 | 1.5 | 1.667 | 1.5 |
| `tokenToTextSpacing` | 2.667 | 3.0 | 2.667 | 3.0 |
| `caretRoomAfterToken` | 1.667 | 2.0 | 2.0 | 1.5 |
| `caretRoomAfterText` | 0.667 | 0.5 | 0.667 | 0.5 |
| `cancelTitleTop` | 4.667 | 4.5 | 4.667 | 4.5 |

No rounding of the 3x value gives the 2x one: the glyph is 17.0 pt wide at 3x and 16.5 at 2x, the
clear button 16.667 against 16.0 at XS and 17.667 against 18.0 at S. These are X3 (the text after
a token starts 3.0 pt after it at 2x, 2.667 at 3x: the pixel of 13.2) and the clear button at XS
(16.0 against the clone's 17.0). UIKit lays the field out on the screen's pixels; the lengths have
to be sampled per scale.

**The whole 17.5 sample at 2x** (`Samples/ios-17@2x.json`, the twelve content sizes on the iPad
(10th generation), 15:52). At L, against the 3x sample (pt; besides these, the sizes and insets
of the three images and the token label's height differ by the same sixths of a point, and the
long token's widths with the screen's width; everything else is equal):

| Metric | 3x | 2x | Metric | 3x | 2x |
|---|---:|---:|---|---:|---:|
| `textLeading`, `contentLeading` | 31.333 | 31.5 | `glyphTop` | 8.333 | 8.5 |
| `tokenToTextSpacing` | 2.667 | 3.0 | `glyphWidth` | 20.333 | 20.5 |
| `tokenLeadingInset` | 1.667 | 1.5 | `glyphHeight` | 18.667 | 18.5 |
| `tokenTrailingInset` | 2.667 | 3.0 | `clearButtonWidth` | 19.667 | 20.0 |
| `tokenTop` | 6.0 | 5.687 | `clearButtonTop` | 8.667 | 8.5 |
| `tokenHeight` | 24.333 | 24.5 | `clearButtonTrailing` | 5.667 | 5.5 |
| `tokenIconTop` | 5.0 | 4.5 | `textTrailingWithClearButton`, `overflowFadeTrailing` | 34.667 | 35.0 |
| `tokenIconWidth` | 17.333 | 17.0 | `cancelTitleTop` | 6.667 | 6.5 |
| `tokenIconScale` | 0.812 | 0.791 | `caretHeight` | 22.333 | 22.5 |
| `baseline` | 24.333 | 24.0 | `caretRoomAfterText` | 0.667 | 0.5 |

The rules of 14.2 and of X1 give the sample's `tokenTop`, `tokenHeight` and `baseline` at all
twelve sizes (36 values, none off by 0.0001 pt). Five of the twelve tops are off the grid at 2x:
5.2344 (M), 5.6865 (L), 6.0908 (XL), 8.6602 (AX1) and 13.0859 (AX3). 18.6 at 2x, at the three
sizes sampled before its simulator gave out (XS, S, M; 14.5), has 17.5's 2x lengths, every one.

**Built.**

- `Tools/sample.py --metrics-only` samples the twelve content sizes alone and writes
  `Samples/ios-<major>@<scale>x.json` (`metricsByContentSize`, the rectangles they were read from,
  where they were sampled). A sampler run that writes nothing is tried again, three times in all
  (`The test runner hung before establishing connection` stopped the first attempt at its third
  content size). `--resume` keeps the content sizes a stopped run of the same simulator sampled;
  the sizes of one table must come from one OS version, device and scale, which is checked.
- A scale's table takes its two measured durations (`tokenInsertionDuration`,
  `cancelAnimationDuration`) from the major's full sample: they are timings, not lengths, and the
  two samples of one animation differ by the run (0.25 against 0.2667 s).
- `Scripts/generate_ui_assets.py` reads those files beside the full samples, checks each (the
  major has a full sample at another scale; every metric is there; the font sizes and symbol
  scales are the full sample's) and writes a second table per major and scale
  (`sampled(forMajorVersion:scale:)`, `sampledScales`).
- `ZTronSearchFieldMetrics.metrics(forMajorVersion:contentSize:displayScale:)` takes the table of
  the screen's scale where the major has one and the full sample's elsewhere; the field passes its
  environment's `displayScale`. The colors, the behavior record and the design flags are the
  major's, whatever the screen. `TwoTimesScreenTests` checks, for every scale table there is, that
  the lookup returns its lengths with the major's flags and that the rules give its token and
  baseline.

### 14.4 The 2x table and the selected token, run

**The selected token.** The first version drew every selected fill on whole pixels. On the 17.5
iPad it gained `backspace-select` and `tap-select` and lost `deletion-veto` (188 px over the limit,
ΔE 15.9) and the "converted" checkpoint of both conversions (129 px): there the reference's
selected token has its top pixel row covered by the token's own 63 % ((90, 166, 249) between the
fill's blue and the field), not whole. What tells the two apart is the range selection. The
reference shows one, with its handles (ten parts in the harness's count), in `backspace-select` and
`tap-select`, and none after a conversion or with `allowsDeletingTokens` off, on 17.5 and on 18.6
(the result files of 14.2's runs). Under a range selection UIKit covers the selected tokens with a
highlight of its own, laid out on whole pixels; without one it recolors the token where it stands.

Built: `ZTronSearchFieldCore.showsRangeSelection` (a token is selected, deletion is on, and the
selection is not the one a conversion left: `selectionFromConversion`, reset by any other change of
the selection) and `ZTronSearchField.tokenFillRise` (under a range selection the selected fill
does not take the token's rise; its label and icon do). The field draws no highlight and no
handles (12.5): its selected fill stands in for the highlight.

A second version also took a host's veto (`onTokenDelete`) for deletion off, which is what the
`deletion-veto` cell's reference is (12.3). The iPhone SE's run showed it wrong: the parity host
attaches every modifier, a veto that allows everything among them, and the field must then be as it
is without them (D51); under that rule no cell had a range selection. The veto is out of the rule.
So `deletion-veto` now differs from its reference wherever the token is off the grid (left to
right at 2x: M, L, XL, AX1, AX3): the clone cannot know before the delete key that the host will
refuse, and draws the selection UIKit draws with deletion on, where the reference, with deletion
off, shows none. Not tried: a reference that keeps deletion on and refuses the token's range in
`shouldChangeCharactersIn`, which UIKit asks about a token's deletion (the samples' event
profile); it would be a change to the specification's 12.3.

**Results at light L on 17.5.** `.derived/results-2x-scale` is the 2x table with the first version
of the selected fill, `.derived/results-2x-range` the final rule; 56 cells each:

| Configuration | 13.10 | Token rule (14.2) | 2x table | Final rule | Left to right | Right to left |
|---|---:|---:|---:|---:|---:|---:|
| iPad (10th generation) | 22 | 29 | 39 | 38 | 18 | 20 |
| iPhone SE (3rd generation) | not run | not run | not run | 41 | 21 | 20 |
| iPhone 15 (3x) | 42 | not run | 40 | not run | 22 | 18 |

- **What the table gained on the iPad** (29 → 39): left to right `cancel`, `clear` and the software
  `type` (X3: the text after a token); right to left both `token-overflow` (its tokens stood half a
  point left, 14.2) and the hardware `submit` (X22 did not recur). With the first selected fill,
  `backspace-select` and `tap-select` for `deletion-veto` (above). No cell fails on a length.
- **The final rule on the iPad** (38): `backspace-select` and `tap-select` pass, the conversions'
  "converted" checkpoint matches again, the hardware `type` ran. The two left-to-right `cancel`
  cells stalled (`the app stopped reporting itself idle: XCUITest waited more than 30 s`, X20);
  they passed an hour before on the build that differs from this one in the selected fill alone.
- **What fails in the final run, left to right** (10 on the iPad, 7 on the iPhone SE):
  `deletion-veto` (2, above); the conversions (4: the animation recorder's gaps, 45 to 266 ms,
  X19); on the iPad `token-overflow` (2) and the two stalled `cancel`; on the iPhone SE the
  hardware `type`, whose reference lost its first key ("ap", X22).
- **`token-overflow` left to right on the iPad**: 1.024 % of the pixels differ (2.44 % before the
  table), none by more than ΔE 0.63: 1186 px, every one a single level of 255 on the labels of the
  twelve tokens (rows 36 to 47 of the slot's 72). The trailing fade, 1625 px in 14.2, matches: its
  inset is the table's 35.0 pt. The iPhone SE's narrower field shows fewer tokens and passes.
- **Right to left, the same eight on both devices**: `cancel` (2, X8: 110 px on the Cancel title's
  first letter), `clear` (2, X23, below), the conversions (3, X19) and the software `text-to-token`
  (X21 on the iPad; X19 on the iPhone SE, whose keyboard has the key).
- **X23 explained.** At `clear`'s "editing" checkpoint (a host-set "harbor" after a token, under
  right to left) the reference's caret stands at the text's start, by the token (x 721.5 on the
  iPad, 294.33 on the iPhone 15), and the clone's at its end (770.5, 344.0): the tap lands left of
  the text, and UIKit takes the nearest position. The clone's text stands left of the reference's
  by the room the inner field editor keeps for a caret at the text's end: `caretRoomAfterText`, a
  pixel at 2x (0.5 pt) and two at 3x (0.667 pt), which are X23's offsets. On 18.6 the clone moves
  its caret to the text's start (`caretToTextStart`, through the selection of iOS 18's
  `TextField`; 722.0 against 721.5) and the cell passes. iOS 17's SwiftUI gives no way to place
  the caret.
- **The iPhone 15** (3x, where neither the table nor the fill's rule moves anything at L): 40 of
  the 42 of 13.10. The two cells lost are the left-to-right `type`: the hardware one to the host
  app's crash in XCTest's fault callback, the software one to a reference that showed no clear
  button in the run's first cell (both 14.5). 18.6 was not runnable (14.5).

**The glyph at 2x.** At XS on the 17.5 iPad, on its table, no cell fails on a length and all 56
fail on pixels (`.derived/results-2x-range-before-glyph`): the glyph (151 px differ, 22 over the
limit, ΔE 6.09: 12.2's figure for SwiftUI's own drawing at 3x), the clear symbol where one shows
(177 px, 71 over, its disc's top and bottom rows and the X) and nothing else (the tokens: 50 px,
one level of 255 each). `ZTronSymbolRaster` was held to 3x because the glyph's box was sampled
there; it now runs wherever the major's lengths were sampled at the screen's scale
(`ZTronSearchFieldMetrics.isSampled(forMajorVersion:displayScale:)`: the full sample's scale and
every scale with a table). A probe of three cells per size, left to right
(`.derived/results-2x-glyph`), the empty field's "initial":

| Content size | SwiftUI's drawing | The mask |
|---|---|---|
| XS | 0.151 % differ, ΔE 6.09 | 0.004 %, ΔE 0.60 |
| XXXL | 0.263 %, ΔE 22.71 | 0.032 %, ΔE 0.59 |
| AX5 | not run | 0.024 %, ΔE 0.64 |

`focus-round-trip` passes at XS and XXXL. At AX5 its "focused" checkpoint failed as it does on the
iPhone 15 (`glyph (clone only)`: the reference hides the glyph of a focused field at that size),
and every cell that shows the clear button failed on the clear symbol, which kept SwiftUI's
drawing (12.2): `submit` 0.182 % at ΔE 8.41 at XS. Both are taken up in 14.6.

### 14.5 The machine

Everything in this section ran on a Mac that other projects were loading at the same time (load
average 300 to 1000, swap 6 to 8 GB, four or five simulators of theirs booted). What that did,
and what the tools now do about it:

- **13:44 to 15:00, no `simctl` call answered**, for any process on the Mac (`simctl list devices
  booted` took 4 min 36 s at 14:10, then nothing came back at all). The callers were blocked in
  `open()` on the iOS 17.5 runtime's disk image (`sample` of a waiting `simctl`:
  `-[SimProfileBundle initWithURL:]` → `_CFBundleReadDirectory` → `__open_nocancel`; a timed `ls`
  of `iOS 17.5.simruntime/Contents` hung, the other runtimes' did not); the simulator service
  itself was idle. Seven simulators were booted, three of them this work's, two of those idle
  (the lab's, and one a matrix run had left behind when its own `simctl` calls timed out).
  Terminating the two idle ones' `launchd_sim` released every caller within seconds.
  `Tools/matrix.py` now waits 600 s for a `simctl` call (180 before), and the runs of this
  section were chained one simulator at a time.
- **A sampler run that never reaches the host app** ("The test runner hung before establishing
  connection"): tried again, three times in all (14.3).
- **The 18.6 iPad simulator shut down under the sampler**, first at 16:07 after eight content
  sizes (`simctl ui … appearance` exit 149, "Unable to lookup in current state: Shutdown"), then
  after every size of the next run (16:24, 16:27, 16:32, 16:33, 16:35). Each time the
  simulator's render server crashed (`SimRenderServer`, `EXC_BREAKPOINT`, with a `backboardd`
  report beside it, in `~/Library/Logs/DiagnosticReports`) within seconds of a sampler test's
  end, and CoreSimulator booted the device out (`bootout initiated by: com.apple.CoreS`). The
  matrix run on the same simulator an hour before (14.2) had none. The sampler now boots its
  simulator before every content size, and `--resume` keeps the sizes a stopped run sampled.
  It is the runtime, not the device: at 17:25 the 18.6 iPhone 15 simulator went the same way
  two minutes after its boot (`SimRenderingServices reported a critical error … Connection
  reset by peer` in CoreSimulator's log, the device shut down two seconds later, and the
  matrix's `simctl ui … appearance` exit 149: 56 cells not runnable). All ten reports of the day
  stop at the same instruction of `SimRenderServer`; one (17:21) was another project's 18.6
  simulator. The 17.5 simulators ran through them.

  2026-12-24: it is the end of a test run that takes these simulators down, every time, with
  no load on the Mac. The 18.6 iPad, the 18.6 iPhone 15 and the 27.0 iPhone 15 were each
  "Shutting Down" within the second `xcodebuild test-without-building` returned (27.0, by hand:
  the preparation test passed at 11:54:09 and `simctl ui … appearance` failed with 405, "Unable
  to lookup in current state: Shutting Down", in the same second; the same again with a
  `simctl io … recordVideo` client attached through the test's end). The crash report of the
  moment is `backboardd`'s, `EXC_BREAKPOINT` in SimFramebuffer's `__SFBConnectionConnect_block_invoke_2`.
  A matrix run types its hardware key in a test run of its own before the cells (above), so
  its next call found the simulator gone: all 56 cells of 27.0 and of both 18.6 devices not
  runnable on build Q (14.7). `Tools/matrix.py` now looks at the simulator after that first
  run; where it went down, every configuration boots it again (`settled_state` waits out a
  shutdown) and the cells' own run types the key first (`ZTRON_PARITY_PREPARE_KEYBOARD`,
  `ParityMatrixUITests.testMatrix`), since a key typed in an earlier boot does not count (the
  keyboard paragraph below). A dump or a map on these runtimes needs a boot of its own each.
- **The 17.5 iPad simulator stopped booting** at 16:03 (booted then from outside these tools: a
  `notifyutil` watcher of the desktop app's simulator panel was attached to it, and booted it
  again within two minutes of each shutdown): `simctl bootstatus` stayed at "Waiting on System
  App", for fifteen minutes the first time. SpringBoard's main thread waited on a LaunchServices
  lock whose holder waited on the simulator's `lsd`, which waited on its `containermanagerd`,
  which crashed at every start in `+[MCMSQLiteDB openDBWithURL:queue:error:]` (25 reports): the
  device's container database no longer opened, after a shutdown at 15:52 under this load. The
  matrix run that came next waited on it. `matrix.boot` now shuts down and boots again a
  simulator that is not ready after 300 s, three times in all, and then says what to look for;
  the simulator was erased (`simctl erase`) and booted again.
- **XCUITest under this load**: launches that do not answer for 30 s (17.5's first run of 14.2),
  `Timed out while synthesizing event` (14.1), first keys dropped (X22), and the animation
  recorder's samples 60 to 124 ms apart (X19): the animation cells of 14.2 fail on the gap, not
  on the clone.
- **The host app crashes once a run on 17.5**, at the first hardware cell (`ltr/hardware/type`:
  `the host app did not answer finish within 30 s`, on the iPad at 17:03 and on the iPhone 15 at
  17:16, and the crash of 14.1). Its crash report is the same each time: `EXC_BAD_ACCESS` in
  `strcmp`, called by XCTest's `runtime_issue_os_log_fault_callback` (XCTAutomationSupport, loaded
  into an app under test) for a fault UIKit logs in `-[UITextInputSessionActionAnalytics
  setSessionIdentifier:]` as the scene becomes active again. Not the product's code, nor the
  host's; the driver launches the app again and the cells after it run.
- **A test runner refused at launch** (17:29, the 17.5 iPad: `The request was denied by service
  delegate (SBMainWorkspace) for reason: Busy`, the runner "is installing or uninstalling", and
  all 56 cells not runnable after 23 s). `Tools/matrix.py` now runs a configuration again when
  its log shows that the runner was never launched and nothing was compared, three times in all.
- **A reference without its clear button** in the first cell of a run (the iPhone 15 on 17.5,
  `ltr/software/type`, "initial" and "focused": 1910 px, the button's disc; present at "typed").
  Once in the day's runs.
- **A run cut short** (19:04, the 17.5 iPad at AX5, on the build of 14.6's first three causes):
  `the UI test bundle stopped before it finished (779 s)`, with the cells it had reached kept and
  the rest not run. Run again whole on the final build (14.7).
- **A cell that stalls** (X20): `the app stopped reporting itself idle: XCUITest waited more than
  30 s`, before the first tap or between two checkpoints, on either side, in one or two cells of
  a 56-cell run (19:45, the 17.5 iPad at XXXL, `ltr/hardware/binding-insert`; 20:18, at AX5,
  `ltr/software/clear`). The same cell passed when run again.
- **No on-screen keyboard in a run of the software input alone.** On the erased 17.5 iPad
  simulator a run with `--inputs software` types nothing: `the on-screen keyboard shows no "m"
  key`, on both sides, in every typing cell. A run with both inputs, which starts with the
  driver's `testPrepareHardwareKeyboard`, types in its software cells as before.

  Explained that evening, on the 17.5 iPhone 15: the keyboard is there and below the screen. A
  simulator whose `com.apple.keyboard.preferences` say `HardwareKeyboardLastSeen = 1` boots with
  the on-screen keyboard put away, as a device with a hardware keyboard attached does: the "m"
  key was at y 990 pt on a screen 852 pt tall, 291 pt below its place (699 pt in a run that
  types), and every tap on it missed (`the software keyboard delivered nothing`, 4 of 4 cells
  and every typing script of the dumps). One hardware key typed in that boot brings the
  keyboard back, which is what the driver's first test does. `Tools/matrix.py` now runs it
  before the cells of every run, whatever its inputs, and the driver reports a key that is off
  the screen as what it is (`the keyboard is put away`, a cell that could not run, where it
  was a failed one). After that: 3 of 4 of the same cells pass, the fourth on its pixels (14.6,
  13). Simulator.app took no part: it was not running. (The first explanation tried, keys read
  while the keyboard still slides in, was wrong: waiting for the key to stand still changed
  nothing.)

### 14.6 The other content sizes: symbols, cut labels and the language's line

Until here only the large size passed anywhere but in `focus-round-trip`: the 17.5 iPad had 0 of
56 at XS, XXXL and AX5 (13.1), the 17.5 iPhone 15 4, 4 and 0 (12.5). Sixteen causes, each found in
a snapshot or a map of touches, modelled, and run; the runs are in 14.7. Causes 9 to 12 were found
on the 3x iPhone 15 once 1 to 8 were built, and went into one build of their own (build D). Cause
13 and the three of behaviour, 14 to 16, which no script's taps reach, came on 2026-12-24 (builds
F to R).

**1. The clear symbol** (every cell with a clear button, at every size but L, at 2x and 3x).
12.2 left it as UIKit's own: the X's end caps differed by 36 to 59 in alpha. They are not UIKit's
but `ImageRenderer`'s. It hands Core Graphics `xmark.circle.fill` as one outline, the disc with
the X as a hole in it; the system draws the symbol's two layers, the disc, then the X erased from
it, each antialiased on its own. On the Mac, at 23 pt and 2x, against AppKit's drawing of the
symbol:

| Drawing | Worst alpha difference from AppKit's (of 255) |
|---|---:|
| The outline (`ImageRenderer` of the symbol) | 51 |
| The disc with the X erased from it (the two palette layers) | 7 |

The two drawings differ from each other by 19 to 33 levels along the X and by 42 to 55 at its end
caps, which is 12.2's figure. `ZTronSymbolRaster` draws a symbol with `erasesPrimaryLayer` as its
two layers: the palette `(clear, black)` is the disc, `(black, clear)` the X, and the X is drawn
over the disc with `destinationOut`. The field's clear button uses that mask where it uses the
glyph's (not at L, where SwiftUI's own drawing is exact, 0 px; fill material; no Bold Text; a
sampled scale). A probe on the 17.5 iPad, left to right (`.derived/results-2x-clear`):
`binding-insert` 58 px differ, none over the limit, ΔE 0.6 at XS (177 / 71 / 8.4 before), 442 /
0 / 1.3 at XXXL (170 over, ΔE 12.4 before), and at AX5 the symbol's 498 px over the limit are
gone (ΔE 19.7 before). A unit test holds the two figures of the table where AppKit is at hand
(`SymbolRasterTests`).

**2. A token cut at the width limit** (AX5, 2x and 3x). The clone centred "M…" and its icon in
the token; the reference's label fills the token and draws from its own start: 9 pt from the
token's leading edge and 23 pt from its trailing one, where the clone had 17 and 15. The token's
content is aligned to its leading edge (`tokenContentAlignment`).

**3. The glyph of an edited field** (AX5). The reference hides the glyph while the field is
edited, empty or not, and the placeholder starts where content does (`contentLeading`: 11 pt at
2x, where `textLeading` is 60); the glyph comes back when an empty field loses focus. Seen at AX5
on 17.5, 18.6 and 27.0, on the iPhone 15 and the iPad. The samples' `glyphShownWithContent` is 0
at AX1 to AX5 on every major; with focus alone only AX5 was looked at. `glyphIsVisible` takes the
field's editing state, and `rowLeading` follows it. After 2 and 3 the AX5 iPad went from 10242 px
over the limit in a token cell and 13763 in the focused empty field to 722 (the two items below
and the clear symbol) and 0.

**4. The ellipsis of a cut label** (AX5: 224 px over the limit in every token cell, ΔE 28.5). The
reference's ellipsis stood 2 px left of the clone's at 2x (the dots' centroids 243.89 and 245.89
px; the "M" and the icon identical). It is UIKit's tightening for truncation: before a label is
cut its letters are set closer together, and the letters it keeps stay so. On the Mac, TextKit 1
(a layout manager, and string drawing, which agree) against the line Core Text cuts, "Maps" in
the system font:

| Size | Core Text's cut line, ellipsis at | TextKit, tightening on | off | Per kept letter |
|---:|---:|---:|---:|---:|
| 17 pt, "M…" | 14.427 | 14.194 | 14.427 | 0.232 |
| 23 pt, "M…" | 19.110 | 18.694 | 19.110 | 0.416 |
| 53 pt, "M…" | 43.580 | 42.868 | 43.580 | 0.712 |
| 53 pt, "Ma…" | 70.494 | 69.071 | 70.494 | 0.712 |

(0.191 pt a letter at 14 pt, 0.272 at 19, 0.328 at 21, 0.383 at 28, 0.439 at 33, 0.547 at 40,
0.631 at 47.) Core Graphics puts a glyph's origin on the device pixel below it where sub-pixel
positioning is off (the same Mac drawing at 16x: 70.494 drawn at 70.4375), so at 2x the two
ellipses are at 42.5 and 43.5 pt: the 2 px. SwiftUI cuts as Core Text does unless the text
`allowsTightening`; the token's label now does (`tokenLabelTightens`). The 17.5 iPad, left to
right `binding-insert` (`.derived/results-2x-tightening`): AX5 688 px differ, none over the
limit, ΔE 1.3 (952 / 224 / 28.5 before); XXXL 442 / 0 / 1.3 and L, where the label fits, as
before. Not measured: labels other than "Maps", and a label a few percent too wide, which
tightening fits whole.

**5. The text's baseline under a taller line** (right to left, 2x: every cell at XS and AX5).
13.10 left it open: the baseline rule rounds twice, the field's probes know the Arabic line to a
pixel, and at XS and AX5 they rounded the other way (the text rows 20 to 39 where the reference's
are 21 to 40). The line is in CoreText after all. A probe binary on the 17.5 simulator
(`simctl spawn … -AppleLanguages "(ar)"`), UIKit's `preferredFont(forTextStyle: .body)` at each
content size against CoreText fonts made from a descriptor:

| | XS | L | XXXL | AX5 |
|---|---|---|---|---|
| UIKit's body font, Arabic: ascender, descender | 13.9740, 4.4603 | 16.8946, 5.3926 | 22.8046, 7.2790 | 52.2173, 16.6672 |
| Its line (the two) | 18.4343 | 22.2871 | 30.0836 | 68.8844 |
| The system font (UIKit's and CoreText's, with or without a language) | 13.3301, 3.3770 | 16.1865, 4.1006 | 21.8994, 5.5479 | 50.4639, 12.7842 |
| CoreText: the text style, the content size as a number, the point size | 13.9740, 4.4603 | 16.8946, 5.3926 | 22.8046, 7.2790 | 52.2173, 16.6672 |

The last row is UIKit's to the fourth decimal at all twelve sizes, under Arabic and under English
(where it is the system font's line). With the text style and the point size alone, or with the
content size as UIKit's string for it, CoreText gives UIKit's line at L only (13.9132 and 4.4409
at XS, 18.8822 and 6.0270 at XL, where UIKit has 18.8416 and 6.0140). The descriptor is the one
UIKit's font carries:
`NSCTFontUIUsageAttribute` = `UICTFontTextStyleBody` (the raw values of UIKit's public
`UIFontDescriptor.AttributeName.textStyle` and `UIFont.TextStyle.body`) and
`NSCTFontSizeCategoryAttribute` = the content size's place among the twelve, 0 for extra small
to 11 for AX5, a number UIKit sets under a name it publishes nowhere. Without the number CoreText
scales the large size's line. (What UIKit's Arabic line is, for the record: the system font's
line plus an eleventh of the text style's own line height, 19, 22, 29 and 62 pt at these four
sizes, with 0.758 of it above the baseline.)

Built: `ZTronTextAdvance.bodyStyleLine` (CoreText; the product still imports no UIKit) and
`ZTronSearchField.languageLine`: where the probes read a taller line than the system font's, the
baseline rule runs on the style's line, provided it is the line laid out (within a pixel of the
probes' height and two of their baseline; otherwise the probes' line as before, which is what a
system that does not read the descriptor this way gets). An English field does not ask for it.
The rule on UIKit's Arabic line at 2x: 20.5 pt at XS, 24.0 at L, 31.5 at XXXL, 68.5 at AX5.
The 17.5 iPad under right to left (`.derived/results-2x-baseline`): XS `binding-insert` 56 px
differ, none over the limit, ΔE 0.6, and `focus-round-trip` 4 / 0 / 0.6, where every cell failed
on the text a pixel high; AX5 `focus-round-trip` 77 / 0 / 0.6.

**6. The token under a taller line** (right to left, AX5 at 2x: 2422 px over the limit, ΔE
28.2, once the baseline was right). 14.2 put such a token at the line's origin, which is where
the token rule puts it when the line's baseline rounds up to a pixel, and could not tell when it
does not. On the style's line it can: at AX5 at 2x the rule gives the label's top 0.28 pt above
the origin (16.2173 against 16.5), and at XXXL at 3x 0.20 pt above it, which is the 0.2 pt UIKit
showed there (14.2). `tokenPlace` runs the rule on the style's line where `languageLine` uses
it. The 17.5 iPad under right to left (`.derived/results-2x-styleline`): AX5 `binding-insert`
167 px differ, none over the limit, ΔE 0.8; XS as in 5.

**7. The Cancel title's line** (X8: right to left, `cancel`, 110 px over the limit at every
content size, ΔE 39.7). The letter that differs, the "غ", is the reference's own glyph one pixel
to the right: the column sums of the two snapshots are the same from the letter's first column
on, one column apart, and every other letter stands where the reference's does. The Arabic
title's line is 29.8911 pt in a 30 pt box, which leaves it 0.218 px of room at 2x, and its medial
ain starts 23.956 px into the line: the one letter that the room takes over a pixel boundary
(Core Graphics puts each glyph on the pixel below its place). SwiftUI ends a right-to-left line
at its box's right edge, so the clone's started 0.218 px in. UIKit's button does not. A probe on
the 17.5 simulator, under Arabic, drew nine titles in a plain `UILabel` and in a `UIButton`, both
right to left, and looked for the offsets, in steps of 0.02 px, at which Core Text's line has
the same columns exactly:

| Title | Line at 2x, px | Room up to a whole pixel, px | A label's line starts at, px | A button's title starts at, px |
|---|---:|---:|---|---|
| إلغاء | 59.782 | 0.218 | 0.06 to 0.30 | 0.00 to 0.04 |
| ביטול | 75.006 | 0.994 | 0.58 to 0.98 | 0.00 to 0.38 |
| لغو | 43.762 | 0.238 | 0.24 to 0.84 | 0.00 to 0.22 |
| منسوخ | 93.118 | 0.882 | 0.70 to 0.98 | 0.00 |
| بحث | 65.211 | 0.789 | 0.36 to 0.84 | 0.00 to 0.34 |
| Cancel | 104.806 | 0.194 | 0.00 to 0.48 | 0.00 to 0.48 |
| Annulla | 112.343 | 0.657 | 0.56 to 0.94 | 0.00 |
| Abbrechen | 167.078 | 0.922 | 0.92 | 0.00 to 0.32 |
| Sair | 58.321 | 0.679 | 0.32 to 0.76 | 0.00 to 0.18 |

(A range is as wide as the title's glyphs leave it: the offsets between two pixel boundaries
that some glyph crosses.) A label is its line's width rounded up to a whole pixel and ends the
line at its right edge, whatever the script: the line starts the room in. A button's title label
is the line's width rounded up to a whole point (53 pt for "Cancel", 52.4028 pt, where the plain
label is 52.5; 30 for "Sair", where it is 29.5), which is the width the clone's title already
had, and its line starts at the label's left edge, under both scripts. (The probe's own search
bar was not localized, a process without an app: its "Cancel" title label is 53 pt wide and its
line starts at the label's left edge too.)

In SwiftUI the text's alignment says where the line stands in the text's own box. On the Mac, an
`ImageRenderer` at 2x of the Arabic title at 17 pt: under a right-to-left layout the ain is in
the column the clone's snapshot has it in; with `.multilineTextAlignment(.trailing)`, and under
a left-to-right layout, it is one column left, where the reference's is.

Built: `ZTronSearchField.titleLineEdge`: under a right-to-left layout the Cancel title's text
and its frame are both aligned to the trailing edge, which is the left one; under a
left-to-right layout nothing changes.

**8. The placeholder is a label** (right to left at 3x: every cell at XS and AX5 on the 17.5
iPhone 15, the placeholder one pixel low; the two snapshots are equal once the clone's is moved
up a row). It came with 5: the baseline on the style's line is right for typed text (`submit`'s
"submitted" at XS: 0.09 % differ, ΔE 0.65) and the clone drew its placeholder on the same
baseline. UIKit does not. A `UISearchBar` in a probe binary on the 17.5 simulators, under Arabic,
the content size a trait override, at XS at 3x (a field of 93 px):

| View | Top, px | Height, px |
|---|---:|---:|
| `_UITextLayoutCanvasView`, the typed text's | 6 | 81 |
| `_UITextLayoutFragmentView` in it, the line | 19 | 57 |
| `UISearchBarTextFieldLabel`, the placeholder | 18 | 56 |

The label is the line's height rounded up to whole pixels, and it is centred as a box: its top is
not the typed line's. The twelve sizes at 3x under Arabic (the baseline read by matching the
label's drawing against Core Text's line, row for row):

| Size | Field, px | Label, px | Half the difference | Label's top | Its baseline | The text's (5) |
|---|---:|---:|---:|---:|---:|---:|
| XS | 93 | 56 | 18.5 | 18 | 60 | 61 |
| S | 98 | 60 | 19 | 19 | 64 | 64 |
| M | 103 | 64 | 19.5 | 20 | 68 | 68 |
| L | 108 | 67 | 20.5 | 21 | 72 | 72 |
| XL | 118 | 75 | 21.5 | 22 | 79 | 79 |
| XXL | 128 | 83 | 22.5 | 22 | 84 | 85 |
| XXXL | 142 | 91 | 25.5 | 26 | 94 | 94 |
| AX1 | 167 | 110 | 28.5 | 29 | 112 | 112 |
| AX2 | 196 | 130 | 33 | 33 | 131 | 131 |
| AX3 | 236 | 157 | 39.5 | 40 | 158 | 158 |
| AX4 | 275 | 184 | 45.5 | 46 | not read | 185 |
| AX5 | 304 | 207 | 48.5 | 48 | 205 (the matrix) | 206 |

(At AX4 and AX5 the probe's Core Text line did not match the label's drawing, so its baseline
there is not a reading; the label's top is.) Ten of the twelve are halves, and they go both
ways. To see what settles a half, a second probe gave a `UISearchTextField` every height from
its label's plus 1 px to plus 121 px, at the twelve content sizes: 61 halves each, 732 in all, at
3x under Arabic, and again at 2x under Arabic and under English. Where the difference is even
the label is at the exact half every time (720 of 720). The halves, against candidate orders of
the same sum in double precision:

| Rule | 3x, Arabic | 2x, Arabic | 2x, English |
|---|---:|---:|---:|
| (field − label) / 2, nearest pixel, a half up | 660 of 732 | 684 | 684 |
| … the offset inside the text rectangle (the field less 2 pt above and below) rounded, a half away from zero | 712 | | |
| … that rectangle's height on whole pixels | 713 | | |
| … its two edges each on the nearest pixel, the height their difference | 732 | 732 | 732 |

At 2x every operand is a binary fraction and only the second line matters: a label taller than
the rectangle has a negative offset, and a half of it rounds down the screen (a field of 35 to
41 px around SF's extra-small label of 34 px: 0, 1, 2, 3; from 43 px: 5, 6). At 3x a third is no
binary fraction and the last bit of the sum decides (the AX5 line, whose label is exactly 69 pt,
in fields of 70, 72, 74 and 76 pt, every operand exact: 1, 4, 8 and 11 px), and the misses of the
shorter rules sat where the field's height, then the rectangle's bottom edge, had just passed 32
or 64 pt, which is how the last two lines were found. The baseline is the font's ascender below
the label's top, on the nearest pixel (0.48 px rounds down at AX3, 0.52 up at XL).

On the system font's line the label's rule and the text's give one baseline at all twelve sizes,
the sampled one, on 17 and 18 at 3x and on 17 at 2x (36 of 36), and so they do under Arabic at
2x. Under Arabic at 3x they are a pixel apart at XS, XXL and AX5: UIKit's placeholder there
stands one pixel above the text that replaces it.

Built: `ZTronSearchField.placeholderLabelOrigin` (the rule's steps in UIKit's order, in double
precision), `placeholderLabelBaseline` and `placeholderBaseline`: the placeholder is drawn on its
own baseline where the major follows the font's line (17 and 18), on the line `languageLine`
gives; elsewhere, and for typed text, nothing changes. Unit tests hold the twelve tops at 3x and
at 2x, the baselines read, the 36 sampled baselines and sixteen of the sweep's halves
(`TwoTimesScreenTests`).

**9. The token icon's box** (XS at 3x, both directions: 48 of 56 cells; the only pixels that
differ in `type` "initial" are the label's and the token's right edge, 1089 px). The token is one
pixel wider and its label starts one pixel later (column 161 against 160); the icon is where the
reference's is. The clone draws the icon as a `Text` of the symbol, and its box is that text's
width. The widths for "map" at the small scale, the twelve sizes, px at 3x:

| | XS | S | M | L | XL | XXL | XXXL | AX1 | AX2 | AX3 | AX4 | AX5 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| UIKit's image (the sampled `tokenIconWidth`) | 43 | 45 | 49 | 52 | 59 | 64 | 70 | 85 | 101 | 122 | 143 | 162 |
| SwiftUI, `Text(Image(systemName:))` | 44 | 45 | 49 | 52 | 60 | 64 | 70 | 85 | 101 | 122 | 143 | 162 |
| SwiftUI, `Image(systemName:)` | 44 | 46 | 49 | 52 | 59 | 64 | 70 | 86 | 101 | 122 | 143 | 163 |

For twelve symbols at the twelve sizes in three weights (432), the text is UIKit's width in 278,
one pixel wider in 154 and never narrower; the image is UIKit's in 244. Neither is a rule. The
widths are not a rounding of one width for both screens either (S: 15.0 pt at 3x, 15.5 at 2x), so
no table of the font's size gives them, and a table for "map" would be a table for the test's
symbol. What does give them is the text's own advance: 32 copies of the symbol in one text are
458.67 pt at XS, 1376 px, 32 times 43, where one copy alone is laid out 44 px wide; at XL 629.67
pt, 32 times 59 and one pixel. The advance is UIKit's width, and a text of one symbol is that
width rounded up to a pixel after floating-point noise (14.333334 pt is 43.000002 px). The
nearest pixel of a copy's share of the line is UIKit's width in 432 of 432 at 3x and in 432 of
432 at 2x, where the lone text is already UIKit's width in all 432. (A text measured under a
finer `displayScale` in the environment does not show the advance: it changes which rendition of
the symbol is measured.)

Built: `ZTronSymbolAdvance` and `ZTronSymbolAdvanceLayout`, a layout whose box is the advance
read from a line of eight copies that is never shown, with the drawn symbol at the box's leading
edge on its own baseline; `tokenIcon` uses it from iOS 16, and the text's own box before. A probe
of the layout in a row with a label: the box is UIKit's width in 24 of 24 at 3x ("map", both
directions) and 288 of 288 at 2x (the twelve symbols, both directions), and the label and the
symbol keep their vertical places in all of them. At 2x nothing changes.

The line of copies is placed in no room. As first built (build D) it was of fixed size and
placed at its own width from the box's origin, hidden: 432 pt at AX5, over everything right of
the token. With that, `tap-select` at AX5 left to right lost its "deselected" checkpoint with
both keyboards (it passed on build C): the touch on the field right of the tokens did nothing
in the clone, and "Maps" stayed selected. The line is now only measured (`sizeThatFits`) and
placed with a zero proposal, and it takes no touches; on that build (E) both cells pass. A
probe of a hidden, fixed-size line over a `UITextField` did not reproduce the lost touch in
UIKit's own hit test (the text field is found under it in every variant), so the build's two
runs are what this rests on. The probe of the layout as changed: UIKit's width in 288 of 288
at 3x, the vertical places kept in 288, and the line inside the box in all of them.

**10. The clear button's slot under right to left** (AX5 at 3x: one pixel in every right-to-left
cell with a clear button, 953 px over the limit in `submit`'s "submitted"). 11.1 had the image at
the left of a slot as wide as the image rounded up to whole points, up to XXXL, and the mirror of
the left-to-right place at the accessibility sizes. A `UISearchBar` in a probe binary on the 17.5
simulators, forced each way, the image's distance from the field's edge in px:

| | XS | S | M | L | XL | XXL | XXXL | AX1 | AX2 | AX3 | AX4 | AX5 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 3x: the image's width | 50 | 53 | 56 | 59 | 67 | 75 | 81 | 98 | 117 | 111 | 132 | 148 |
| 3x: left to right, from the right | 17 | 17 | 17 | 17 | 15 | 16 | 16 | 17 | 16 | 16 | 16 | 15 |
| 3x: right to left, from the left | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 | 16 |
| 2x: the image's width | 32 | 36 | 38 | 40 | 44 | 50 | 54 | 66 | 78 | 74 | 87 | 98 |
| 2x: left to right, from the right | 11 | 11 | 11 | 11 | 11 | 11 | 11 | 11 | 11 | 11 | 10 | 11 |
| 2x: right to left, from the left | 11 | 11 | 11 | 11 | 11 | 11 | 11 | 11 | 11 | 11 | 11 | 11 |

The slot is the image's width rounded to the nearest whole point, a half down (AX4 at 2x: 43.5 pt
in 43), 5⅓ pt from the trailing edge at 3x and 5.5 pt at 2x, and the image is at its left under
both directions: under right to left it stands at one distance from the left edge at every size.
The old rule was right where it was run (XS to L, XXL, XXXL) and wrong at XL (two pixels left of
the mirror where the reference is one right), AX1 (none where one) and AX5 (none where one right).
The sampled left-to-right places of 26 and 27 follow the same slot at all twelve sizes (14⅓ pt
from the trailing edge); their right-to-left places were measured at L only.

Built: `clearButtonShift` is the slot's width less the image's, in whole pixels toward none, at
every size; the `accessibilitySize` exception is gone.

**11. The label's line in a token that grew** (AX5 at 3x right to left: the label and the icon
one pixel low in a token whose box matches, 2649 px over the limit in `type` "initial"; the
token's rows are 43 to 261 in both, the M's ink 94 to 205 in the reference and 95 to 206 in the
clone). 6 put the token on the style's line; the label inside it was still centred and moved by
what the field's probes read. The reference's `UILabel` in a token, in a probe binary on the 17.5
simulators: the row of an "H"'s baseline below the label's top, which is 2 pt inside the token:

| | XS | S | M | L | XL | XXL | XXXL | AX1 | AX2 | AX3 | AX4 | AX5 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 3x, Arabic | 42 | 45 | 48 | 51 | 57 | 62 | 68 | 83 | 98 | 118 | 139 | 157 |
| 3x, English | 40 | 43 | 46 | 49 | 54 | 60 | 66 | 80 | 94 | 114 | 134 | 151 |
| 2x, Arabic | 28 | 30 | 32 | 34 | 38 | 42 | 46 | 55 | 65 | 79 | 93 | 104 |
| 2x, English | 27 | 29 | 30 | 32 | 36 | 40 | 44 | 53 | 63 | 76 | 90 | 101 |

Each is the label's font's ascender on the nearest pixel (48 of 48; the label is not centred on
its line first: at XXL at 3x that would give 63). The icon stands lower under Arabic by the same
number of pixels at every size. The clone draws the label on the system font's line, whose
baseline is that line's ascender on the nearest pixel below its top, so under Arabic the line has
to start the difference of the two rows below the label's top: 2 to 6 px at 3x, 1 to 3 at 2x.
Centred, a line an odd number of pixels shorter than the label's room starts on a half pixel (190
px in 207 at AX5 at 3x, 8.5 px), and that drew it a pixel low.

Built: `labelLineDrop` and `ZTronTokenPlace.labelLineTop`; where the style's line is the one laid
out the label and the icon are placed from the token's top on whole pixels, elsewhere centred as
before. Unit tests hold the 48 rows.

**12. Text that the area's edge cuts** (AX5 at 3x, `clear` "initial", both directions: 5309 px
over the limit left to right). A token cut at the width limit and "harbor" do not fit the 301.67
pt area; the clone clipped the text at the area's edge, the reference fades it out. In the
reference's snapshot the text's opacity falls in a straight line over 49.96 pt to nothing at
312.48 pt, the area's right edge (the canvas from 11 pt, 301.67 wide): the tokens' fade
(`overflowFadeLength`, 50 pt). The reference's layer tree has a `CAGradientLayer` mask on a cut
token's `_UISearchTokenLayoutView` and none on the text, so the text's own drawing fades; it does
so while the field is not editing, which is the only state it was seen in.

Built: `fadesCutText` and `isCut`. While the field is not editing and an edge cuts the text, a
copy of the text is drawn with the tokens' fade and the input's own text is not drawn; the input
stays in place, so a touch on the text still lands on it. Nothing changes while editing or where
the text fits. The cell still fails at "editing" for the harness's reason below.

The copy is always in the view tree, empty and clear while nothing fades. As first built
(build D) it stood inside a condition (`if fades { … }` in the overlay's closure) with its
alignment guide on the text, and on iOS 17.5 a guide set on a view inside a condition is not
applied: the copy stood at the field's top, 56 px above its line at AX5 at 3x (24 550 px over
the limit where build C had 5309), and it showed up as a second accessibility element, a
static text "harbor". A probe on the 17.5 simulator, a 53 pt text in an overlay with a guide
at its baseline: top at 19.5 pt in every variant without a condition (mask before or after the
guide, fixed size or not), at the cell's top in the three variants inside one. The copy now
carries the placeholder's order of modifiers and its `accessibilityRepresentation` of nothing.
Build E, AX5 at 3x, `clear` "initial": 3038 px differ left to right and 3054 right to left
(0.88 and 0.89 %), none over the limit, the largest ΔE 0.99; all of it is in the faded letters,
one to three levels (the grain of the fade, below).

**13. The width of a row that scrolls to its end** (AX5 at 3x, `cancel` "editing": 5477 px over
the limit, the row one pixel left of the reference's; with it any content but the sampler's).
While the field is editing, a row wider than the text area shows its end, and the tables carried
the room UIKit leaves after it: `caretRoomAfterToken` and `caretRoomAfterText`, sampled at each
size with one content, twelve tokens and then an "x". In `cancel` at AX5 another content scrolls,
a cut token and "map" beside the Cancel button.

The reference's field editor, dumped on 17.5 (iPhone 15 at 3x, typed on the on-screen keyboard;
`.derived/diag-e2-*`):

| Cell | The content, pt | The editor's content size, pt | The area, pt | Scrolled by, pt |
|---|---:|---:|---:|---:|
| AX5 `cancel` "editing": a token and "map" | 260.67 | 261 | 237.67 | 23.33 |
| XS `token-overflow` "focused": twelve tokens | 853.67 | 854 | 317.33 | 536.67 |
| XS "typed": and an "x" | 862.33 | 863 | 317.33 | 545.67 |
| L "focused" | 981.33 | 982 | 311.00 | 671.00 |
| L "typed" | 991.00 | 992 | 311.00 | 681.00 |
| XXXL "focused" | 1234.67 | 1235 | 296.67 | 938.33 |
| XXXL "typed" | 1247.00 | 1248 | 296.67 | 951.33 |
| AX5 "focused" | 1866.67 | 1867 | 301.67 | 1565.33 |
| AX5 "typed" | 1893.00 | 1894 | 301.67 | 1592.33 |

The content is the text layout's rectangle of the whole content, from the first token's slot to
the last one's (1.33 pt past the last token: 981.33 for twelve tokens whose last ends at 980.00)
or to the end of the text, which UIKit reports to the nearest pixel (L "typed": 982.67 pt to the
text and 8.4834 pt of "x" are 991.15, reported as 991.00). The editor makes its content the next
whole point and scrolls by that less the area's width. The content keeps its start in it, so
what is left of the last point lies between the content's end and the area's edge, on the side
the paragraph ends: the left one under right to left (AX5, twelve tokens: the content from 72.67
pt in an editor that starts at 72.33).

It is the exact width that is rounded up, and in these rows a whole one is left alone (not in
every row: a row of tokens alone that ends on a whole point is a point wider where UIKit's own
sum of it lands above that point, found on 2026-12-24, 14.7). The sampled tables say
so: at every one of their 60 entries (17 at 3x and at 2x, 18, 26 and 27, twelve sizes each) the
room after the last token says how far past a whole point the twelve tokens end, the rule gives
the room after the "x" from that and from the advance of "x" in the size's font, and it is the
sampled room; the rooms of nothing at all (after a token at M, XXL, AX1 and AX4 on 17) are
contents that end on a whole point. So the two sampled columns are this rule's values for one
content, and for any other they are off by up to a point: one pixel in `cancel` at AX5, where
the rule gives 0.33 pt and the table 0.67.

Built: `ZTronRowWidth` (the rule) and `ZTronRowLayout`, the row's own layout, which knows the
content's width as it lays the row out and gives the room to the input, so that the text field
ends where the reference's editor does. The clone's content is as wide as its views, the text
rounded up to whole pixels, and that rounds up to the same whole point as the exact width (a
whole point is a whole pixel at 2x and 3x). A row that does not scroll to its end keeps the
sampled room, which matters only where its end stands at an edge by alignment. Custom layouts
are iOS 16's: before that a stack lays the row out with the sampled room, as it did, and no iOS
15 simulator runs here to look at it (14.5). Unit tests hold the nine rows' rule and the 60
entries. Not measured: a content within a point of the area's width, which by the rule scrolls
by less than a point. From build T the layout also adds a row of tokens up as UIKit does
(14.7).

Run (build F2, AX5 at 3x, `cancel`, `type`, `token-overflow` and `clear`, both directions and
inputs, 16 cells): the token of `cancel` "editing" stood where the reference's does and the
typed text still one pixel left of it (2661 px over the limit, from 5477). The clone's input
was 99.67 pt wide, the rule's width, and the text field SwiftUI puts in it has an editor of its
own, which makes its content a whole number of points too: 100 pt, a third wider than its
frame, so it scrolled its own text by that third. The text field now reaches 1 pt past the
input's frame on its trailing side (`inputEditorSlack`; the row's layout is not changed by it),
so that its editor's content fits. Build G, the same 16 cells: 12 pass where builds D, E and F2
had 10; `cancel` left to right passes with both inputs, and what fails is `clear`, in both
directions and with both inputs, on the text's fade (3038 and 3054 px, 0.884 and 0.888 %, none
over the limit; the grain of a fade, below).

**14. Where a touch selects a token** (behaviour; no script taps there, the driver taps a token
a quarter in). A touch map (`ZTRON_PARITY_TOUCHMAP` on the driver's dump test: one real touch at
each of 16 places across the first token and the room on both sides of it, every touch on a
fresh field, at rest and while editing, on both fields; 17.5, the iPhone 15, L and AX5, both
directions, `tap-select` and `clear`) against the reference's view tree:

| The reference at L, left to right (`tap-select`: Maps, Tips) | Stage x, pt | A touch there |
|---|---|---|
| The glyph's side of the text canvas | to 39.33 | begins editing, selects nothing |
| The first token's layout view (chip 41.00 to 112.33), its left half | 39.33 to about 76.5 | selects Maps (and begins editing) |
| Its right half, the 1.33 pt after the chip included | about 76.5 to 113.67 | nothing: no selection, and no editing begins |
| The second token's layout view (chip from 115.33) | from 113.67 | selects Tips |

Touches at 38.50 and 39.80 fall on the two sides of the first line, at 74.67 and 78.67 of the
second, at 113.33 and 114.33 of the third; the same at AX5 (19.47 selects, 18.17 does not).
UIKit's target is the token's `_UISearchTokenLayoutView`, the slot the text layout gives the
attachment: the chip, `tokenLeadingInset` (1.67 pt) before it on the left and `tokenSpacing`
less that (1.33 pt) after it on the right, in both directions (right to left the views stand
the same way round: 306.33 for a chip at 308.00), and where text follows the token the slot
ends where the text starts (`clear` left to right: 114.33 does nothing, 115.83 places the caret;
in a host-set Latin row under right to left 3.00 pt before the chip and 1.33 after). The half
of the slot toward the row's start selects, the other half swallows the touch. The halves
follow the row's paragraph, not the interface: right to left with two tokens the right half
selects (318.67 to 353.33 for a chip from 281.00 to 352.33); right to left with "harbor" typed
(a left-to-right row, set from the right) the left half does.

The clone's halves were the chip's own and followed the interface: under right to left with
Latin text it selected from the wrong half; the room after a chip began editing where the
reference does nothing; and left of the first token, where the reference only begins editing,
the clone selected the token. That last one is SwiftUI's: a touch that lands on no child of a
stack is given to a nearby child's gesture when there is one, before the container's own
(between two tokens, where two children are as near, the container's gesture won).

Built: `tokenSlotInsets` (the slot of each token of a row, in both directions, with and without
text after it), the token's touch area laid over the whole slot with its halves in the row's
direction, and the field's own touch view under the row (`fieldTouchArea`), so that a touch
beside the tokens is the field's.

Run (17.5, the iPhone 15; builds F2 and G), the same maps and an edge map
(`ZTRON_PARITY_EDGEMAP`: 22 touches from the bar's leading edge inward, 3 pt apart, at rest and
editing), every touch compared for what it selects, whether editing begins and whether the
caret moves:

| Map | Touches | Differ |
|---|---:|---|
| L left to right, across the token: `tap-select`, `clear` (F2) | 32, 32 | 3 and 5, the caret only |
| L left to right, from the edge: `tap-select`, `focus-round-trip`, `clear` (F2) | 44, 44, 44 | 10, 0 and 10, the caret only |
| L right to left, across the token: `tap-select` (G), `clear` (F2) | 32, 32 | 0; 5, the caret only |
| AX5 right to left, across the token: `tap-select` (G) | 32 | 0 |
| L right to left, from the edge: `tap-select` (G), `focus-round-trip` (F2, at rest only) | 44, 22 | 0, 0 |
| L right to left, from the edge: `clear` (G) | 44 | 10 at rest (cause 15), 1 the caret only |

"The caret only" is a touch on the editing field that moves the reference's caret, which it
logs as a selection change, and selects and begins nothing on either field: the clone's text
field places its caret too, but on 17.5 the clone cannot read where (SwiftUI gives a text
field's selection from iOS 18), so it logs nothing. It is the log that differs there, a limit
already listed for 17.5. Build F2 had one real difference, right to left: with tokens and no
text, a touch between the text area's right edge and the field's (356 to 383 pt at L) does
nothing on the reference and began editing on the clone (3 of the 32 touches across the token,
10 of the 44 from the edge). Build G let those touches fall through, which made the two
`tap-select` maps agree; the rule behind it is the clear button's (15).

**15. Where a touch clears** (behaviour; no script taps beside the clear button, the driver taps
its middle). A clear map (`ZTRON_PARITY_CLEARMAP` on the driver's dump test: one real touch at
each of 19 places along the clear button's middle line and 18 up its middle column, every touch
on a fresh field that is editing; build F2, 17.5, the iPhone 15 at L, `clear`: a token and
"harbor"). Left to right the symbol's frame is 359.67 to 379.33 pt across and 101.67 to 120.67
pt down, in a field from 8 to 385 pt and 93 to 129 pt. The reference cleared at 26 of the 37
places: along the middle from 343.67 pt, the leftmost touch, to 383.33 pt, and down the column
from 93.67 to 128.67 pt, the field's whole height; outside the field (385.33 pt, 91.67 and
130.67 pt) nothing. The clone cleared at one, the middle: a plain SwiftUI button whose label is
an image takes a touch on the symbol's disc, and 0.5 pt inside the frame's four edges already
misses. Right to left (the frame from 13.33 to 33.00 pt) the reference cleared from 9.33 to
41.00 pt and placed the caret from 43.00 pt.

For the edges, the dump now asks UIKit itself: `hitTest` on the reference's bar at every
quarter point along three lines (2 pt below the field's top, its middle, 2 pt above its bottom)
and down the clear button's middle column, written as runs of the view found
(`ParitySession.dump`, "reference hit test"). Where the answer is the clear button, in stage
points, first and last sample inside (17.5 unless said; the iPhone 15's field runs from 8 to
385 pt, to 321 pt beside a Cancel button):

| Field | The button's frame | The text rectangle | Along the middle | Along the top and the bottom | Down the button's middle |
|---|---|---|---|---|---|
| L, left to right, at rest and editing | 359.67 to 379.33, 101.67 to 120.67 down | 39.33 to 350.33 | 337.00 to 384.75 | 337.00 to 384.75 | 93.00 to 128.75 |
| XS and XXXL, left to right | 362.67 to 379.33; 352.67 to 379.67 | to 353.33; to 343.00 | 337.00 to 384.75 | 337.00 to 384.75 | the field's height |
| AX5, left to right, at rest | 330.67 to 380.00, 118.67 to 168.00 down | 19.00 to 320.67 | 318.25 to 384.75 | 337.00 to 384.75 | 93.00 to 194.25 |
| AX5, with Cancel, editing | 266.67 to 316.00 | 19.00 to 256.67 | 256.75 to 320.75 | 274.25 to 320.75 | 93.00 to 194.25 |
| XS, L and XXXL, with Cancel, editing | 295.67 to 315.33 at L | to 286.33 at L | 274.25 to 320.75 | 274.25 to 320.75 | the field's height |
| iPhone SE, L (a field to 367 pt; with Cancel to 303 pt) | 341.50 to 361.50; 277.50 to 297.50 | to 332.00; to 268.00 | 319.00 to 366.75; 258.75 to 302.75 | the same | the field's height |
| iPad, L (a field to 812 pt; with Cancel to 748 pt) | 786.50 to 806.50; 722.50 to 742.50 | to 777.00; to 713.00 | 764.00 to 811.75; 700.00 to 747.75 | the same | the field's height |
| iPad, AX5, at rest; editing | 757.50 to 806.50 | 19.00 to 748.00 | 745.00 to 811.75; 748.00 to 811.75 | 764.00 to 811.75 | the field's height |
| L, right to left, at rest | 13.33 to 33.00 | 42.67 to 353.67 | 8.00 to 45.25, and 353.75 to 384.75 | the same | 93.00 to 128.75 |
| L, right to left, editing | the same | the same | 8.00 to 42.50, and 353.75 to 384.75 | top as the middle; bottom 8.00 to 45.25, and 353.75 to 384.75 | 93.00 to 128.75 |
| AX5, right to left, at rest | 13.33 to 62.67, 118.67 to 168.00 down | 72.33 to 374.00 | 8.00 to 72.25 (a token's slot from 72.33), and 374.00 to 384.75 | 374.00 to 384.75 only | 106.25 to 180.50 |
| 18.6, iPad, both directions | 784.50 to 806.50; 13.50 to 35.50 | to 775.00; 45.00 to 778.50 | 764.00 to 811.75; 8.00 to 47.75, and 778.50 to 811.75 | the same | the field's height |
| 27.0, L, left to right (a field to 385 pt and from 93 to 137 pt; with Cancel to 330 pt) | 350.67 to 370.67; 295.67 to 315.67 | 47.67 to 341.00; to 286.00 | 337.00 to 384.75; 282.00 to 329.75 | the same | 93.00 to 136.75 |
| 27.0, L, right to left, at rest; editing | 22.33 to 42.33 | 52.00 to 345.33 | 10.00 to 51.75 (a token's slot from 52.00), and 337.00 to 384.75 | 10.00 to 54.75; editing, the top to 51.75; and 337.00 to 384.75 | 93.00 to 136.75 |

What the runs say:

- *Around the button.* The button is found up to 12.5 pt from its frame on every side, no
  further than the field's edges, whatever the symbol's size: at L right to left to 45.50 pt
  (33.00 and 12.5); at AX5 from 318.17 pt (330.67 less 12.5) and, down the column, from 106.17
  to 180.50 pt; on 27.0 from 9.83 to 54.83 pt. At L the field is lower than that, so the region
  is the field's whole height.
- *A strip at the field's right end*, over the field's whole height. Under left to right it is
  15 % of the field's width and no more than 48 pt: 48 pt in a field of 377 pt (from 337.00 pt
  at XS, L, XXXL and AX5), of 359 pt (the SE), of 804 and of 740 pt (the iPad) and of 322 pt
  (27.0 beside its Cancel symbol); 46.95 pt in the 313 pt field beside Cancel (274.00 pt is
  outside and 274.25 inside; the rule gives 274.05) and 44.25 pt in the SE's of 295 pt (258.50
  outside, 258.75 inside; the rule 258.75). The symbol's size does not move it.
- *The same strip under right to left* is at the right end too, the other end from the button.
  On 17 and 18 it runs from the text rectangle's right edge to the field's (from 353.67 pt at L
  and 374.00 at AX5 on the iPhone 15, 335.50 on the SE, 780.50 on the iPad, 778.50 on the 18.6
  iPad); on 27.0 it is the left-to-right strip (from 337.00 pt, where the text rectangle ends
  at 345.33).
- *What is in front of what.* A token's views are in front of both parts (`token-overflow` at
  rest, left to right: tokens to 350.25 pt and the button from 350.50 along the middle, from
  337.00 above and below them; editing: the last slot to 349.50, the button from 349.75). The
  strip is in front of the text rectangle (at L, left to right and editing, the button from
  337.00 pt along the middle of a rectangle that ends at 350.33). The text rectangle, which
  stands 2 pt inside the field's top and bottom, is in front of the part around the button
  while the field is editing and not at rest: AX5 beside Cancel from 256.75 pt along the
  middle, the rectangle's edge, where the frame less 12.5 is 254.17; L right to left to 42.50
  along the top and the middle and to 45.25 along the bottom, which is below the rectangle;
  the iPad at AX5 from 745.00 at rest and from 748.00 editing.
- *What a touch there does.* Around the button and on the left-to-right strip it clears (the
  clear map). On the right-to-left strip it does nothing at all: ten touches from 356 to 383 pt
  at L, at rest and editing, with tokens alone (`tap-select`) and with text (`clear`), began no
  editing, selected nothing and cleared nothing (the edge maps of 14). UIKit gives the touch to
  the button, and a button acts on a touch that ends on it or near it; this one ends some 320
  pt away. (How near is UIKit's own margin for controls, not measured here: a field narrow
  enough to bring the strip within it was not built.) An empty field has no clear button, and a
  touch on the same place begins editing (`focus-round-trip`).

The clone, before: the symbol's disc cleared and nothing else did; around it a touch placed the
caret or began editing. Build G's rule for the right-to-left strip was right for tokens alone
and wrong with text (it asked for a right-to-left row; the `clear` edge map at rest, ten
touches that began editing on the clone).

Built: `clearTouchRegion` (the two parts as rectangles in the field's coordinates, from the
button's frame, the text rectangle, whether the field is editing and the direction; the part
around the button less the text rectangle while editing; the strip as a place that clears, or
under right to left as one that swallows the touch), laid over the field between the input and
the tokens (`clearTouchArea`), so that the tokens stay in front of it and it stays in front of
the input. `clearTouchStripWidth` is the 15 % and 48 pt rule; `clearStripSameInBothDirections`,
a flag per sampled major (false on 17 and 18, true on 26 and 27; 26 was not measured and takes
27's), is the right-to-left strip's start. Build G's rule is gone. With the region behind the
tokens, a token the row scrolls out of the text area must not take touches where it is not
shown (SwiftUI clips what a view draws, not where it is touched; UIKit's editor clips both):
a slot's touch target is now the part of it inside the area (`shownTouchArea`). Unit tests hold
the runs of the table for L and AX5 in both directions, the four widths of the strip and 27.0's
right-to-left field.

Not modelled: the button's dimmed look while a touch is down outside the symbol (the reference
dims it wherever the touch is the button's; the clone's button dims on its own frame). Not
measured: 26.x; AX5 on 27.0 (the dump's test runner failed twice, exit 65); the 18.6 dumps were
taken at XL, the size that simulator stood at whatever was set (a field 39.5 pt high), which
changes none of the edges above.

Run: the clear maps of builds I to L are in 16, which they led to.

**16. A token the area's edge cuts, and a touch that lands beside its target** (behaviour;
found by the maps that were to verify 15). The clear map grew to 46 touches, 28 along the
button's middle line from 40 pt left of its frame to 24 pt right of it and 18 up its middle
column from 16 pt above the frame to 16 pt below, on a field that is editing or
(`ZTRON_PARITY_CLEARMAP_STATE=rest`) at rest. On the 17.5 iPhone 15 at L, 33 of them land in
the field and 13 beside it left to right, 28 and 18 right to left (the touches past the
screen's edge land on it). Touches that differ, the two counted apart:

| Map | Build | In the field | Beside the field |
|---|---|---:|---:|
| `clear`, left to right, editing | I | 0 of 33 | 3 of 13 |
| the same | J, K | 0 | 0 |
| `clear`, left to right, at rest | J | 0 of 33 | 13 of 13 |
| the same | K | 0 | 10 |
| `token-overflow`, left to right, at rest | J | 15 of 33 | 13 of 13 |
| the same | K | 0 | 10 |
| `token-overflow`, left to right, editing | K | 0 of 33 | 0 of 13 |
| `clear`, right to left, editing | J | 0 of 28 (5 the caret only) | 0 of 18 |
| `clear`, right to left, at rest | J | 0 of 28 | 18 of 18 |

and the edge map of `token-overflow` on build K: left to right 0 of 22 at rest and 17 of 22
editing; right to left 0 of 22 at rest and 8 of 22 editing. Build L's maps left one touch (the
last of the six things below). Six things are in these numbers.

- *SwiftUI hands a touch on.* A touch that lands on no touch target goes to one a few points
  away, and the nearest in front goes first. Build I's clone cleared on the three touches under
  the field, 1.67, 3.67 and 7.67 pt below it (the stage leaves 24 pt of the clone's own view
  there), where the reference does nothing while it is editing. In `token-overflow` at rest the
  three touches from 351.67 to 355.67 pt, 1.33 to 5.33 pt past the area's edge at 350.33 pt
  where it cuts "Calculators", went to that token's slot although they lay in the clear
  button's region behind it (at 357.67 pt, 7.33 pt away, the region got its touch): the
  reference cleared, and the clone, whose slot from build J on dropped a touch that landed
  outside it, did nothing. 14 had met the same thing left of the first token.
- *What is drawn takes touches where it is clipped.* The label of the cut token runs on under
  the clear button, to 412.33 pt. Three touches on the button's column inside the label's line
  (101.17, 102.17 and 120.17 pt down, outside the symbol's disc) went to the label, which has
  no gesture, and so to the field: the clone began editing where the reference cleared.
- *A cut token at rest: the halves of what is shown.* "Calculators" stands from 297.33 to
  416.33 pt and the area shows it to 350.33 pt. The reference selected it at 319.67 pt and did
  nothing at the nine touches from 325.67 to 349.67 pt, where the half of the whole token would
  select up to 356.83 pt: the halves meet at 323.83 pt, the middle of the shown part. Right to
  left the same ("Outbreak" from 308.00 pt, shown to 353.67 pt: the reference selected from
  332 to 353 pt, the row's start being on the right, and did nothing from 320 to 329 pt; the
  shown part's middle is 330.83 pt).
- *A cut token while editing: the halves of the whole token, and the field answers for the
  hidden part.* Left to right the row has scrolled to its end, and "Outbreak" stands from
  -11.33 to 84.67 pt behind an area that starts at 39.33 pt. The reference selected it at
  every touch from 10 to 34 pt, in the field's padding, where UIKit's hit test finds the field
  and not the token (8.00 to 39.25 pt; the token's view from 39.50 pt), and did nothing from 37
  to 73 pt, on the token's own view: the halves meet at 36.67 pt, the middle of the whole
  token. Right to left, editing, the shown part of "Outbreak" (308.00 to 353.67 pt) is all on
  the far side of the whole token's middle (356.00 pt) and did nothing; its near half lies
  under the strip that belongs to the clear button (15), which drops the touch. The editor
  lays the row out as far as it goes and resolves a touch in it wherever the field takes one;
  at rest the line ends with the area.
- *The bar's margin.* The reference is a field in a bar (the bar from 0 to 393 pt and 83 to
  139 pt, the field from 8 to 385 pt and 93 to 129 pt at L). At rest every touch in the bar
  beside the field began editing and did nothing else, 13 of 13 left to right and 18 of 18
  right to left (UIKit's hit test finds the bar's container view there); while the field is
  editing the same touches do nothing. The clone is the field alone and has no margin: the
  space around it is its host's.
- *The input's room is the last token's slot, and a platform view takes its touch.* Build L,
  `token-overflow` right to left at rest: one touch of the 28 in the field, at 43.00 pt,
  0.33 pt inside the area's edge at 42.67 pt, where the last token's slot starts (its chip from
  44.33 pt). The reference did nothing (UIKit's hit test: the clear button to 42.50 pt, the
  token's layout view from 42.75 pt; the slot's far half). The clone began editing: its inner
  text input stands there at rest, the caret's room and no more (41.67 to 44.00 pt, 2.33 pt
  wide), and the platform's text field takes a touch on its frame whatever SwiftUI draws over
  it. The slot's touch view stands in front of the input, and a clear view with a tap of its
  own put over the input (build N) changed nothing: the same touch began editing. With the
  input out of hit testing (builds M and O) the touch is the slot's, and nothing happens. The
  touch 2 pt further in, at 45.00 pt, was the slot's in every build.

A seventh came from the same maps on 27.0 (the iPhone 15 at L, build Q; the edge maps of
`tap-select` and `clear` right to left 0 of 44 each, the clear map left to right 0 of 40 in
the field and 0 of 6 beside it).

- *From iOS 26 the slot is the chip and the row's margins around it.* The clear map of `clear`
  right to left differed at one touch of the 35 in the field, the same one editing and at
  rest: 52.33 pt, 0.33 pt inside the text area, which starts at 52.00 pt, and 2.67 pt left of
  the token's chip (55.00 to 127.33 pt). The reference selected the token (and began editing,
  at rest). Build Q's clone, whose slot from iOS 26 on was the chip and a fixed 1.67 pt before
  it and 1.33 pt after it, did nothing while editing and at rest cleared and began: the touch
  was the clear button's region's. The reference's token layout view, dumped in four states,
  is the chip and the margins the row gives it: 1.67 pt left and 1.33 pt right of each of two
  tokens left to right and of each in a right-to-left row; 1.67 and 2.67 pt of one that text
  follows; 3.00 and 1.33 pt in a Latin row the host set under a right-to-left interface (the
  map's case: the slot from 52.00 to 128.67 pt, from the area's edge on). They are the margins
  the halves stand in before iOS 26 (`tokenSlotInsets`, 14), and from iOS 26 the whole of
  them selects.

Built (builds K to R). What a touch does goes by where it landed, in one place, and not by the
target SwiftUI gave it to: every touch target of the field (the field itself, its touch view
under the row, each half of each token's slot, the two parts of the clear button's region)
reports the touch in the field's coordinate space to `touched`, and `touchTarget`, a function
of the place and of the layout alone, says what it does. In the order the reference's views
stand in: beside the field; a token's slot as far as the area shows it, by its halves (of the
shown part at rest, of the whole slot while editing; all of it from iOS 26); the clear button's
region; while editing and before iOS 26, the part of a slot the area hides, by the whole
slot's halves; the field. The slots report their frames in the field's coordinates
(`ZTronTokenSlotsKey`, kept in a record so that a row that scrolls redraws nothing). A token's
drawing stays in hit testing: a touch on a label where the area clips it goes to the field,
which sends it where it landed. (Builds K to P took the drawing out of hit testing as well,
`allowsHitTesting(false)` between the fade's mask and the slot: the fade of a cut token then
came out with another grain, at XXXL on the 17.5 iPhone 15 2.489 % of `token-overflow`'s
"initial" left to right, one to three levels, 3777 of the 3997 px in the fade's 250 px, where
build D and a lab build without the modifier pass. The same modifier on the fading copy of cut
text changes nothing: `clear` at AX5 stays at 0.884 %, in a lab build without it.) A touch
beside the field, which reaches the field only where no other view took it, begins editing at rest and
does nothing while editing, as the bar's margin does; the field claims no touch area outside
its frame. The gate that asks a host's editing policy reports its touch the same way. The
input itself takes no touch at rest behind tokens with no text, where all there is of it is
the caret's room inside the last token's slot (`inputTakesTouches`,
`allowsHitTesting(false)`); a field with text keeps the input's own touch, which places the
caret. Before iOS 16 SwiftUI does not say where a tap
landed, and each target does what it did. Unit tests hold the touches of the two
`token-overflow` maps, at rest and editing (`testATouchGoesByWhereItLanded`,
`testWhileEditingATokensHalvesAreTheWholeTokens`). From iOS 26 the touch view of a slot takes
the row's margins, as the halves do before it (build R; `testATokensSlotTakesTheMarginsAroundIt`
holds the four states of the dump). Build R's maps on 27.0: the clear map of `clear` right to
left 0 of 35 in the field, editing and at rest (beside the field 0 of 11 editing and 10 of 11
at rest, the bar's margin), and left to right 0 of 40 and 0 of 6; the token maps of
`tap-select` and `clear` 0 of 32 each in both directions (3, 3, 3 and 0 the caret only); the
edge maps right to left 0 of 44 each (6 and 0 the caret only).

*The harness's baseline, which this showed wrong.* Build M, the first with the input out of
hit testing, ran the matrix at L on the 17.5 iPhone 15 at 11 of 56: 31 cells on `initial
metrics: baseline reference 24.33, clone 17.33, off by 7.00 pt`, and on nothing else. The
input had not moved. Its frame on the screen is the same at rest, out of hit testing, and
editing, in it (`tap-select`: 156.00, 180.00, 195.33 by 22.00 pt at "initial" and at
"selected", and the same views around it), and it draws nothing at rest there, being empty.
What moved is the harness's measure: a hidden probe in the stage, pinned by Auto Layout to the
text field's first-baseline anchor. For a text field SwiftUI hosts out of hit testing Auto
Layout puts that anchor 7 pt higher, the field's distance from its hosting view's top: 17.33 pt
is the baseline's distance from the field's own top. The probe now reads that distance alone
(a second probe at the field's top anchor) and adds it to where the field stands on the screen
(`ParityStageController.firstBaseline`); for every view Auto Layout places where it stands,
the reference's field among them, it is the same number as before. Six cells of build O on
that probe: 5 of 6, the sixth on `token-overflow`'s fade.

*The dropped keys of that day are not the input's* (X22). From build M on a hardware key was
lost on the clone's side more often than the day before: 4 of the 28 hardware cells at L in
build M's run, 4 of 112 in build P's over the four sizes (`submit` and `token-overflow`
twice each), where build D had none in 112 and the run before the causes of this section 4
in 112. The first key after the tap that begins editing does not reach the field ("ap" for
"map", nothing for `token-overflow`'s one "x", which the driver now reads the log for again
for two seconds before it calls it lost); the app's window counts the press. An A/B on the
17.5 iPhone 15 at L, the 28 hardware cells three times each in turns: build P 1, 1 and 1
cells, the same product with the input left in hit testing (a lab copy of the tree) 1, 1 and
1, and one more on the reference's side. Not the input's hit testing, then; the reference
lost keys too that day (one cell in most runs, none the day before).

Run (the 17.5 iPhone 15 at L; touches that differ, a moved caret that only the reference can
report not counted, 14). Builds O and Q ran all eighteen maps, with the same counts (on build
Q the edge map of `clear` left to right stopped after six touches, the host app not answering
for 30 s, and ran whole on build R; `clear` right to left had no touch the caret only):

| Map | In the field, builds O and Q | Beside the field | Earlier builds |
|---|---:|---:|---|
| Edge, `token-overflow`, left to right, at rest and editing | 0 of 44 | | L: 0 |
| Edge, `tap-select` and `clear`, left to right | 0 of 44 each (10 the caret only) | | L: 0 |
| Edge, `token-overflow`, `tap-select`, `clear`, right to left | 0 of 44 each (`clear` on build O: 1 the caret only) | | L: 0 |
| Token, `tap-select` and `clear`, left to right | 0 of 32 each (3 and 5 the caret only) | | M: 0 |
| Token, `tap-select` and `clear`, right to left | 0 of 32 each (0 and 5 the caret only) | | M: 0 |
| Clear, `clear` and `token-overflow`, left to right, editing | 0 of 33 each | 0 of 13 | L: 0 |
| Clear, `clear`, right to left, editing | 0 of 28 (5 the caret only) | 0 of 18 | L, M: 0 |
| Clear, `token-overflow`, right to left, editing | 0 of 28 | 0 of 18 | M: 0 |
| Clear, `clear` and `token-overflow`, left to right, at rest | 0 of 33 each | 10 of 13 | L, M: 0 |
| Clear, `clear`, right to left, at rest | 0 of 28 | 15 of 18 | L, M, N: 0 |
| Clear, `token-overflow`, right to left, at rest | 0 of 28 | 15 of 18 | L and N: 1; M: 0 |

Not modelled: the bar's margin where SwiftUI hands nothing on (the touches that still differ
at rest, 10 left to right and 15 right to left, are right of the field, left of it and above
it, where the stage has no view of the clone at all; the 3 under the field, in the clone's own
view, agree). Not measured: the hidden part of a token from iOS 26 (the field's there); a
touch above or below a token's chip at the token's place (the maps run along the field's
middle line); a hidden far half (none of the maps' touches fell on one; the clone does nothing
there, as on a shown one). The clear map at AX5 did not run (tried once, on build M): at rest,
from the reference's first touch that began editing (379.5 pt), XCUITest waited its 60 s for
an idle app at every step and the map would not have ended in its 40 minutes. The app was idle
by every sign there is from outside
(no animation on any of its 50 layers, read with the debugger; in a four-second sample the main
thread waited in its run loop but for the host's own poll timer, with no frame of SwiftUI),
which is X20's stall, met there in a cell of the same script at the same size (14.5).

**Not modelled.**

- *The harness's tap where the content fills the area* (no longer a difference). `tapField`
  taps the middle of the widest free stretch past the content; at AX5 at 3x in `clear` there is
  none, the tap lands on the content, and the reference does not begin editing there. Up to
  build E the clone did ("editing state: editing: reference false, clone true"; the reference's
  log has no begin-editing before `shouldClear`). With the token's slot of 14 the clone does not
  either: from build F on the state and the event log of the cell agree, and what it fails on
  is the text's fade (build I: 0.884 % at "initial" and "editing", nothing over the limit).
- *XXL.* The matrix knows the sizes XS, L, XXXL and AX5 ("unknown size: XXL"), so the
  placeholder's label at XXL at 3x (8), one of the three sizes where it differs from the text's
  line, is held by the probe and the unit tests only.
- *A token under the reference's mask with no fade in it* (17.5 iPhone 15, right to left; found
  on build Q, 2026-12-24; ten cells at XS). While the field is editing with no text after its
  tokens, and while a token is selected there, the token at the right edge of the text area,
  which the area does not cut (292.33 to 357.00 pt at XS, in an area that ends at 357.00 pt),
  carries the mask of a cut token with no ramp in it: a `CAGradientLayer` on its layout view,
  (0, −2, 64.67, 22.67) at XS, the token's own rows exactly, alphas 0 0 1 1 0 0 at the places
  0 0 0 1 1 1. The dumps `.derived/dump-q-XS-rtl`, `dump-q-L-rtl` and `dump-q-XS-ltr` show it at
  `type` "focused", `deletion-veto` "selected" and "vetoed", `binding-insert` "focused" and
  "inserted" (on the first token, not on the one inserted left of it), and not at "initial",
  not at "typed", and nowhere left to right. The reference's line fragment view reaches past
  the area's right edge there (286.33 to 392.33 pt at XS, 272.33 to 396.33 pt at L, where the
  area ends at 353.67 pt), where left to right it ends inside (30.00 to 136.00 pt in an area to
  353.33 pt); but it does so with typed text too (257.00 to 392.00 pt), where no token is
  masked, so the fragment's reach is not the rule.

  Under that mask the token's first and last pixel rows come out one level lighter than the
  fill, over the whole width between the corners: 143 for 142 on a token, 2 for 0 on a selected
  one, which is 0.8 % of the field showing through (the reference against itself, "focused"
  against "initial": 136 of 144 px of the first row and 138 of the last at 143, where all were
  142). At L it is the first row (165 of 173 px) and a few pixels of the last (21). The token the
  area cuts in `token-overflow` has the same two rows where its fade leaves it whole (right to
  left at rest at XS: 202 px in each). The clone's mask leaves both rows whole.

  At XS the two rows are 335 to 404 of the 544 to 641 px that differ, in a snapshot of
  105 183 px: 0.522 to 0.609 %, nothing over the limit (ΔE 1.36 to 1.76), and the cell fails on
  the count. Ten cells, right to left with either keyboard: `binding-insert` ("inserted"),
  `binding-remove` ("focused"), `tap-select` ("deselected"), `deletion-veto` ("selected",
  "vetoed") and `token-overflow` ("initial"). At L the same rows are 433 px of a larger
  snapshot (0.35 %) and the cells pass; at XXXL the snapshot is larger again.

  Not modelled. A mask in the clone that ends 1/128 px inside the token's edge would draw such
  a row, but which edge gets it changes with the size (both at XS, the first at L), which is
  the render server's rounding of an edge that the mask and the fill share and not a rule the
  two sizes show; and when the reference masks a token it does not cut is not known either
  (above).

**The label's single levels.** The lab moved the 17.5 iPad's token label by ±0.0001 to ±0.001 pt
around the rule's rise: `binding-insert` 108 px differ at the rule's value and above it, 218
below; `token-overflow` 2826 against 3969 (the lab's crop). The rule's value is the best there
is; what is left of `token-overflow` at 2x (14.4) is not a matter of place.

**The grain of a fade** (open). What is left of a cut token (`token-overflow`) and of cut text
(`clear` "initial" at AX5) is one to three levels in the faded stretch, none over the limit: the
render server dithers a gradient mask, and the two fields' dither patterns do not always meet.
A lab (a copy of the tree, the 17.5 iPhone 15 at 3x, L right to left, the token the area's right
edge cuts) drew the clone's mask 17 ways (moved by one to three pixels each way, its two ends
moved apart and together, as wide as the slot) and compared the fade's band pixel by pixel:

- The ramp is the same in both fields: fixed on the screen, 150 px (50 pt) long, 0.6465 levels a
  pixel. The reference's mask is a `CAGradientLayer` of contents scale 1 on the token's layout
  view (the slot), the clone's a gradient on the chip.
- The grain repeats every 64 rows, and down the screen it is anchored to the token in both
  fields. Across, the clone's is anchored to the left edge of what is drawn through the mask
  (the chip's, or the mask's where that starts later) and moves with it, pixel for pixel: a
  mask moved k pixels right moves the grain k pixels.
- At rest the two grains are the same: the reference's is anchored at the chip's left edge too
  (924 px, 308.00 pt). With the clone's mask as wide as the slot the fade is the reference's to
  the pixel (580 px differ in the whole slot, 0.475 %, none of them in the fade); the product's
  mask leaves about 12 of the band's 900 px one level off, from the ramp's own arithmetic
  (722 px, 0.591 %).
- While the field is editing, the chip stands at 926 px (308.67 pt), and the reference's grain is
  the clone's only when the clone's is anchored one pixel further right, at 927 px (309.00 pt):
  a mask that starts one pixel late gives the reference's fade to the pixel (889 px differ in
  the lab's crop, 706 of them over the limit: the caret, which the lab does not hide, 446, and
  the chip's first pixel column, 260, which such a mask cuts off; the product has 3411, the
  caret's 446 among them), so it is no fix. This is the cell that fails: 2.44 % at L right to left, nothing over
  the limit.
- Left to right at L the product's fade matches at rest (284 px; the chip at 892 px, 297.33 pt)
  and while editing, where the area's left edge cuts (561 px, 392 of them the caret; the cell
  passes at 0.23 %).
- On the 17.5 iPad (2x), right to left at L, the product's fade matches at rest (211 px,
  0.18 %) and while editing (389 px, 192 of them the caret): at 2x a chip stands on a whole or
  a half point, never at two thirds.

No rule was found for where the reference anchors its grain while it is editing: not the chip
or the slot rounded to whole points (the anchor is the chip's edge where that stands on a whole
point or a third past one, and one pixel right of it at two thirds, in the three places seen).
To anchor the clone's grain right of its chip, the
drawing would need invisible content exactly one period to its left; not tried. Nothing was
built: the product keeps the chip's mask, which is exact at rest.

The text's fade (12) the same way, at AX5, `clear` "initial", pixels differing in the slot left
to right and right to left: the product's masked text 3038 and 3054 (0.884 and 0.888 %); the
same mask on a canvas 2615 and 2631 (0.761 and 0.765 %); on a drawing group 2648 and 2664; the
text drawn in a canvas with the fade in its colour 5000 and 5016 (1.45 %, 2042 px over the
limit, ΔE 68). None is within 0.5 %, and none over the limit but the last: not changed.

**The fill's two rows: the place on the screen, not the field.** Where a token's fill differed
from the reference's by one level in its first and its last pixel row (XXXL and AX5 at 2x,
`token-overflow`: 2662 px, 1.77 %, ΔE 1.33 at XXXL, 2248 of them in the two rows; XS at 3x, every
cell with a token: 373 of the 726 px of `backspace-delete`, 862 of the 1598 of `token-overflow`,
none over the limit), the two fields were drawing the same thing at two places. Down one column
of a token at XS at 3x, the red channel over a field of 239:

| | Row above | First row | Rows between | Last row | Row below |
|---|---:|---:|---:|---:|---:|
| The reference (the fill from row 294) | 239 | 142 | 142 | 141 | 239 |
| The clone (the fill from row 519) | 239 | 141 | 142 | 142 | 239 |

Both fills are the same thing to the render server: one `CALayer` with a background colour and a
continuous corner radius of 4 pt, 185 by 63 px, on whole pixels (the reference's at the end of a
chain of nine layers placed by their centres, the clone's placed by its corner in the hosting
view's layer). A lab (a copy of the tree, 17.5 iPhone 15) drew the clone's fill in 19 other ways
(plain, as a background, a clip, a mask, a canvas, a group, flipped by six different transforms,
with and without antialiasing) and moved and inset it by 1/4096 px, 1/256 px and 0.1 px each
way, 76 more drawings: none of the 96 has the reference's two rows. A flip of the layer leaves
the dark row at the top of the screen, so it does not belong to the layer's own top. The best,
542 px (0.52 %), clears the first row and leaves the last.

Then the lab moved both fields down the stage, a pixel at a time, and exchanged them:

| Both fields moved down by | The reference's first and last row | The clone's |
|---|---|---|
| An even number of pixels: 0, 2, 4, 6, 8, 16, 32, 96, 128 | 142, 141 | 141, 142 |
| An odd number: 1, 3, 5, 7, 9, 15, 17, 31, 33 | 141, 142 | 142, 141 |
| Exchanged (the reference from row 519, the clone from 294) | 141, 142 | 142, 141 |

(At 64 px, 21⅓ pt, the reference's last row is 143, a row partly covered: the field a hair off
the grid.) The row that is one level darker is the one inside an edge at an odd pixel
coordinate: the first row where the fill starts on an odd row, the last where it ends before
one. Right to left the fill is 68 px tall, both edges odd or both even, and the rows are 141
and 141 or 142 and 142: the reference's 142, 142 from row 292 and the clone's 141, 141 from row
517 change places with every pixel and with the fields, like the others. The same holds for
UIKit's layer and SwiftUI's; it is what the render server makes of an edge, and it changes with
every pixel down the screen.

The stage put the clone a whole number of pixels below the reference: 225 px at XS at 3x, an odd
number, and 240 px at L, where no cell ever had the two rows. The harness's fault, fixed in the
harness: the distance is now a whole, even number of pixels (`ParityStageController`,
`viewDidLayoutSubviews`). Nothing changes in the product, and no deviation is tolerated for it.

The earlier lab on the 2x iPad (nine drawings of the fill, moved by 1 to 4 of 256 parts of a
pixel) had found the same thing from the other side: the first row could be cleared (1146 px to
306) and nothing gave the reference's last row.

The same lab on the 17.5 iPad (2x, XXXL, `backspace-delete` and `token-overflow` "initial"; the
lab's stage keeps the old distance, 183 px there): the reference's token from row 132, 63 px
tall, has 142 in its first row and 141 in its last, the clone's from row 315 has 141 and 142; at
each of the nine odd moves the two change places, at each of the ten even ones (64, 96 and 128
among them) they stay, and exchanged they are exchanged. One rule at both scales.

### 14.7 The runs on the final builds (2026-12-23 and 24)

Every number here is a run of the matrix as it stands (`Tools/matrix.py`, 56 cells a
configuration: 14 scripts, two directions, two inputs), light appearance, one simulator at a
time. A cell run again is reported apart from the run it failed in. Nothing of this section is
committed.

**The builds.** Each is the one before it and what is named:

| Build | What it adds | Where it ran |
|---|---|---|
| (causes 1 to 7) | the first seven causes of 14.6 | `results-2x-final` |
| C | 8, the placeholder's label | `results-final-c` |
| D | 9 to 12: the icon's box, the clear button's slot, the label's line, the text's fade | `results-final-d` |
| E | the faded copy on its line, the measuring line in no room | AX5 only |
| F, F2 | 13, the whole-point row; 14, the token's slot; the field's touch area; the stage's even distance (harness) | checks at AX5 |
| G | the editor's slack (13); hit-test runs in the dump (harness) | checks at AX5 |
| H, I, J | 15: the clear button's region, its strip per iOS major, targets that drop a touch outside them | maps |
| K, L | 16: every touch decided by where it landed; a cut token's halves at rest and while editing | maps, checks at L and AX5 |
| M, N, O | 16: the idle input out of hit testing (M, O) or under a gate (N); the baseline probe (harness, O) | L, maps |
| P | the harness alone: a pixel rectangle a rounding error from the grid is on it; a typed key has two seconds | `results-final-p` |
| Q | 16: the token's drawing back in hit testing | `results-final-q`, maps |
| R | 16: from iOS 26 the slot takes the row's margins; the matrix boots a simulator again that a test run took down (harness, 14.5) | `results-final-r`, maps |
| S | the harness alone: the window's input trace (X22, below) | key runs |
| T | 13: a row of tokens that ends on a whole point, added up as UIKit adds it (below); the row probe and a wait before a typing step's first hardware key (harness) | `results-final-t`, row probes, key runs |
| U | the harness alone: the on-screen keyboard's notifications and the hardware keyboard's state in the input trace; a second typing of a first hardware key that reached nothing, off unless asked for (X22, below) | key runs, `results-final-u` |
| V | the harness alone: that second typing made quick and exact; a longer trace in the report | key runs |

**The 17.5 iPhone 15 (3x).** Cells that pass, of 56 at each size:

| Build | L | XS | XXXL | AX5 | All four |
|---|---:|---:|---:|---:|---:|
| Section 12.5 (2026-11-22) | 42 | 4 | 4 | 0 | 50 |
| Causes 1 to 7 | 44 | 4 | 39 | 17 | 104 |
| C | 43 | 8 | 40 | 20 | 111 |
| D | 43 | 18 | 44 | 38 | 143 |
| P | 46 | 35 | 43 | 41 | 165 |
| Q | 46 | 36 | 46 | 40 | **168** |
| R (L alone) | 44 | | | | |

What fails on build Q, 56 cells:

| Cells | Sizes | What |
|---:|---|---|
| 32 | 8 at every size | `text-to-token` and `programmatic-conversion`: the animation recorder (X19). 54 reports of a gap longer than a frame between two samples (52 ms in most), 11 of no change recorded on the reference and 7 on the clone; the final frames are the same in all of them, and no cell of the 32 fails on anything else |
| 10 | XS, right to left | the first and last pixel row of a token under the reference's mask with no fade in it (14.6, not modelled): 0.522 to 0.609 % of the pixels, none over ΔE 1.76 |
| 4 | AX5, `clear` | the grain of the text's fade (14.6): 0.884 and 0.888 %, none over ΔE 0.99 |
| 2 | L, right to left, `token-overflow` | the grain of a cut token's fade (14.6): 0.591 % at "initial", 2.442 % at "focused", none over ΔE 1.48 |
| 4 | AX5 left to right, XXXL right to left, `deletion-veto` | the selected token of a host that will refuse the deletion (14.4, and the reference mapping of 12.3): 543 and 347 px over the limit, ΔE 17.33 and 19.25 |
| 4 | XS `cancel` and AX5 `token-overflow`, hardware keys | a first key that went nowhere on the clone's side (X22, below). Run again, `results-final-q-rerun`: all four pass |

Build R differs from Q from iOS 26 on only; its run at L lost a key in three hardware cells
(`token-overflow` in both directions on the clone's side, `type` right to left on the
reference's) and passed 44. Those three again (`results-final-r-rerun2`): `type` and
`token-overflow` left to right pass, `token-overflow` right to left types its key and fails on
the fade's grain, as it does with on-screen keys. So 46 of 56 at L on both builds, the 8 of the
recorder and the 2 of the grain.

**The 17.5 iPad (10th generation, 2x)**, build Q: 185 of 224 (L 44, XS 47, XXXL 48, AX5 46;
170 on the build of causes 1 to 7: 42, 45, 42, 41; 0 at the three other sizes in 13.1). No
cell that passed there fails. The 39: the recorder in 32 (X19; in the four `text-to-token` cells
right to left with on-screen keys the Arabic keyboard also has no space key, X21);
`deletion-veto` in 4 (L left to right, 188 px, ΔE 15.86; AX5 right to left, 364 px, ΔE 16.30);
`token-overflow` left to right at L in 2, on the count alone (1.02 %, none over ΔE 0.63: the
labels' single levels and the fade, 14.2); and `cancel` right to left with on-screen keys at
XS, where the reference's app stopped reporting itself idle before the tap on Cancel (X20). That
cell again on build R: passes.

**The 17.5 iPhone SE (3rd generation, 2x)**, build Q at L: 43 of 56 (41 on 2026-12-23). The 13:
the recorder in 8, `deletion-veto` left to right in 2 (188 px), and a lost first key in 3
(`submit` left to right and `token-overflow` right to left on the clone's side, `type` right
to left on the reference's). Run again on build R, twice: `type` passed the first time,
`submit` (which lost the reference's key the first time) and `token-overflow` (the clone's,
again) the second.

**18.6**, build R at L (build Q's run was not runnable: 14.5):

- The iPhone 15: 45 of 56 (41 on 2026-12-15, none of them lost). The 11: the recorder in 8;
  `token-overflow` left to right with on-screen keys, where the tap on "x" reaches nothing on
  the reference (the same on 2026-12-15); and `token-overflow` right to left with both inputs,
  where the scrolled row stands 1.00 pt left of the reference's (below).
- The iPad: 34 of 56 (20 on 2026-12-15, 30 on 2026-12-23 before the causes of 14.6). The 22:
  the recorder in 8 (four of them with pixels of the next group); the text typed after a token,
  555 px over the limit at ΔE 90.5, in `type`, `cancel` and `clear` left to right and `submit`
  and the two conversions right to left (X3 at 2x on 18, 14.2: unchanged, 864 px in `clear`);
  `token-overflow` in 4 (2.50 % left to right, none over ΔE 0.71; 11.2 % right to left, 10928
  px over the limit, as on 2026-12-23); and `deletion-veto` left to right in 2 (186 px, ΔE
  15.58), which passed on 2026-12-23: the consequence of 14.4, as on 17.5.

**27.0**, the iPhone 15, build R at L: 8 of 56 (7 on 2026-11-22, 12.5; build Q's run was not
runnable). Left to right 8 of 28 (`focus-round-trip`, `submit` and `type` with both inputs,
`cancel` and `clear` with hardware keys); 14 more fail on the count alone, 0.549 to 1.060 % at
"initial" or with a token on screen, 1.56 % with a selected one, 2.80 % in `deletion-veto`,
none over ΔE 1.31 (the glass's dither and the selected token's blend, left open in 12.5); the
conversions on the recorder and 1.64 %; `token-overflow` on its row (6.48 %, the twelfth token
918.67 pt off: 11.2). Right to left 0 of 28, as then: the baseline 0.67 pt low in a field with
no token (27.33 against 28.00), the first token 0.56 pt off after typed text (136.10 against
136.67), the overflowing row. What this section built reaches 27.0 in its touches (16; the maps
agree) and not in these: the causes of 14.6 were measured on 17.5, and 27.0's own were not
looked for.

**A row of tokens that ends on a whole point** (cause 13, corrected). On 18.6 right to left the
twelve tokens of `token-overflow` are 986.00 pt wide ("Calculators" is 123.67 pt there, 119.00
left to right and on 17.5), and the reference's editor makes its content 987 pt, not 986: the
row starts 1.00 pt inside it. The clone left a whole width alone, as cause 13 said, and stood
1.00 pt left of the reference (13.76 % of the pixels at "focused"). 17.5 does the same in other
rows. The row probe (`ZTRON_PARITY_ROWPROBE=5` on the driver's dump test: every run of five or
more of the twelve tokens, 36 rows, each focused in code and dumped on both fields; the iPhone
15 at L) and the dumps of the twelve at other sizes:

| Where | Rows that end on a whole point | A point wider in the editor | Left alone |
|---|---:|---|---|
| 17.5, L, both directions (the same widths) | 6 | tokens 1 to 11 (898 → 899), 3 to 11 (780 → 781), 4 to 11 (706 → 707) | 2 to 12 (907), 5 to 12 (725), 6 to 12 (603) |
| 18.6, L, left to right | 6 | the same three | the same three |
| 18.6, L, right to left | 12 | 1 to 5 (383 → 384), 1 to 12 (986 → 987) | ten: 385, 485, 549, 648, 726, 868, 794, 466, 544, 603 |
| 17.5, the twelve at M and XXL (both directions) and AX1 (right to left) | 5 | none | 941, 1149, 1440 |

In every row of the four probes that does not end on a whole point (114 of 144) the editor is
the next whole point, as in 13. What tells the two kinds of whole row apart is arithmetic: the
editor rounds up a width that the text layout has added up in double precision, slot after
slot in the order of the text, each slot its token's width (a whole number of pixels, so
thirds of a point at 3x) and the 3 pt around it. A third is not a binary fraction, so the sum
of slots that make 898 pt comes out as 898.0000000000001, and its next whole point is 899; the
slots of tokens 2 to 12 come out as 907.0 exactly. This sum says which of the 35 whole rows
above are a point wider, in all of them. Seven other ways of adding the same row up do not (the
slots from the last one back: 3 of the 6 on 17.5; the token and its two margins added one by
one: none of those 6; the rest half of them or, on 18.6 right to left, 10 of 12 at most). At 2x
a half is a binary fraction, the sum is exact and a whole row is left alone.

Built (build T): `ZTronRowWidth.summedSlots`, the same sum from the tokens' widths in pixels,
and `wholePoints(_:summed:)`, which gives a whole row its extra point where the sum lands above
it. The row's layout takes each token's pixels from its view's width less the margin the row
gave it, so only a row of tokens alone that scrolls to its end is touched: a row with text has
the text's own width in it, which UIKit reports to the pixel, and every such row measured is in
13's table. A unit test holds these rows by their pixels (21 different ones), and that nothing
moves at 2x.

Run on build T (`results-final-t`, row probes `rowprobe-t-*`), light, L:

| Where | The row probe: rows where the clone stands off the reference | The matrix |
|---|---|---|
| 17.5, iPhone 15 | 0 of 36 in each direction (3 of 36 in each on build S) | 46 of 56, as on Q: the recorder's 8 and the grain's 2 |
| 18.6, iPhone 15 | right to left 0 of 36 (2 on S); left to right not run again (3 on S, the rows of 17.5) | **48 of 56** (45 on R): the recorder's 8 and nothing else. `token-overflow` right to left passes with both inputs, and left to right with on-screen keys too, where the tap on "x" had reached nothing on the reference in the two runs before |
| 27.0, iPhone 15 | left to right 0 of 36; 11 rows end on a whole point there and the sum lands above none of them, so the editor leaves all 11 alone, as the rule says | 7 of 56 (8 on R). The change is the glass's dither at "initial", which no build of this section touches: `clear` with hardware keys (0.851 %) and `submit` with on-screen keys (0.582 %) fail on the count where they passed, `cancel` with on-screen keys passes where it failed (0.850 %); none over ΔE 1.08 |
| 17.5, iPad (2x) | not probed: the sum is exact at 2x | 41 of 56 (44 on Q). The three are not this build's: `cancel` in both directions and `programmatic-conversion` right to left lost the clone's first hardware key ("ap" for "map", X22) and `type` left to right stopped on the reference's app not reporting itself idle (X20). Those cells again (`results-final-t-rerun`, build U, the same product): `cancel` and `type` pass in both directions, and `programmatic-conversion` types its text and fails on the recorder alone, so 44 |

The rule was read from rows at L and from the twelve tokens at three other sizes. Three probes
at sizes it was not read from, on build T (17.5, the iPhone 15): at XXL right to left 14 of the
36 rows end on a whole point and the editor makes two of them a point wider (tokens 3 to 12,
1012 → 1013, and 4 to 12, 926 → 927), the two whose sum lands above; at M left to right 15 end
on a whole point and at AX4 right to left all 36 do (every token there is a whole number of
points wide), and the editor leaves every one alone, as their sums say. The clone stands on the
reference in all 108 rows. (The unit test has the two XXL rows since.)

At XXL right to left the same dumps give the reference's tokens y 5.46 pt and the clone's 5.33.
That is the clone's chip on the nearest pixel with its drawing moved by the rest (14.2), not a
difference on screen: the two fields in one screenshot of that row differ in the caret alone
(324 px in 4 columns).

**A first hardware key that goes nowhere (X22): it is the driver's keyboard.** Until this
section the lost key was counted and run again (13.9, 14.6). Over the runs of builds D to R on
17.5 (682 hardware cells) a first key was lost 24 times, 19 on the clone's side, 11 of them in
`token-overflow`, which was reason to suspect the clone. Three things were run on the 17.5
iPhone 15 at L with hardware keys.

*The script that loses most, alone.* `token-overflow` ten times in a row in each direction
(20 cells a run) and the 14 scripts in the matrix's order (28 cells a run), on builds S to V,
with nothing done about a lost key:

| Runs | Cells | First keys lost on the reference | On the clone |
|---|---:|---:|---:|
| `token-overflow` × 10, four runs (t1, t2, u1, v0) | 80 | 21 | 13 |
| the 14 scripts, three runs (a1 to a3): "ap" for "map" in `type` and `text-to-token` | 84 | 5 | 1 |
| `token-overflow` × 10 with a wait of 1 s before the key, two runs (d1, d2) | 40 | 1 | 3 |
| the same with a wait of 3 s (e1) | 20 | 5 | 1 |

UIKit's own field loses the key more often than the clone's, 32 times to 18 in these 224
cells. The driver runs a cell's script on the reference and then on the clone, and a typing
step loses its first key and no other: "ap" for "map" is the same loss as nothing for an "x".
Waiting does not cure it (6 of 20 with 3 s between the focus and the key).

*What the app sees* (build S: the window's trace of touches, text fields that begin or end
editing or change, and key presses with the first responder each finds; build U adds the
on-screen keyboard's notifications). Every lost key reached the app's window as a press while
the field it was meant for was first responder and editing, and no text change followed. With
the keyboard in the trace, one lost key of u1, times before the report:

```
3.780 s  began editing (UISearchBarTextField)
3.744 s  keyboard will show (y 561, 291 pt high)
3.238 s  keyboard did show
2.767 s  keyboard will hide (y 852, 75 pt high)
2.764 s  key "x" (first responder: UISearchBarTextField, editing)
2.256 s  keyboard did hide
1.408 s  keyboard will show (y 561, 291 pt high)
0.891 s  keyboard did show
```

XCUITest's `typeKey` brings a hardware keyboard with each key and takes it away about a second
after the last one (13.3 found the same of the window's focus system). So a field that begins
editing between two typing steps gets the on-screen keyboard, and the step's first key arrives
together with the news of a hardware keyboard, on which the system puts the on-screen one away:
the notification comes 2 to 5 ms before the press. Some of the time that key inserts nothing.
The on-screen keyboard is back 1.36 s after the key. Later keys of the same step arrive: the
keyboard is still there. The trace shows nothing that tells a key that will be lost from one
that will arrive (build V's longer trace has both in one report: the same notifications in the
same order, the press about half a second after the keyboard was up in both). Neither field has a
part in the switch, which is why both lose keys and why neither the input's hit testing (14.6)
nor the focus fix (13.9) moved the rate. Why `token-overflow` loses more than the other scripts
was not found; it is the one script that types after taking focus in code, and its field has
twelve tokens to lay out.

*A second press* (`ZTRON_PARITY_KEY_RETRY=1`, off in a run of the matrix: the driver types a
step's first key alone and, if it is lost, once more). Two forms, in runs of the same two
kinds:

| Form | Runs | Cells | First keys typed again (reference, clone) | Of them arrived |
|---|---|---:|---|---:|
| Build U: lost is no entry in the field's log after 2 s; the second press comes when the hardware keyboard is gone again | u2 to u5 | 96 | 15 (5, 10) | 8 |
| Build V: lost is the app's window has seen the press and the field has logged nothing 0.3 s later; the second press comes 0.9 s after the first, while the keyboard is still there | v1, v2, v4 | 68 | 30 (16, 14) | 28 |

With build V's form the 14 scripts ran as a run without a lost key does (v4: 23 of 28, the
recorder's 4 and the grain's 1) and `token-overflow` ten times failed on the grain alone (v2).
The two second presses that did not arrive, both on the clone's side in v1, were not lost
either: the driver, which waits two seconds for a key, made its report 18 and 20 s after the
press, the time the app took to answer it, and the text had changed 0.07 and 0.09 s before.
So some of the keys counted as lost are late ones, held in an app that answers nothing while
the keyboards change over. A third run of the 14 scripts (v3) stopped after 14 cells, none of
which had needed a second press: the test runner exited half a minute into waiting for the app
to go idle after a tap (X20, and by the look of it the same hold).

What this settles: X22 is not the clone's. It comes from a driver that brings a keyboard with
every key, and a run of the matrix will go on losing a first key in a few hardware cells a
configuration (two of 56 in build U's run at L, `results-final-u`: 45 of 56, the reference's
in `type` and the clone's in `text-to-token`, both left to right), on either field. What would
end it is a hardware keyboard that stays, as the lab of 13.3 had one (it typed through
SimulatorKit's HID client, for the focus drop; what the first key does there was not looked
at); that is a driver of its own and was not built. The second press is built and off: with it
a cell that passes has had its first key typed twice where the first press inserted nothing,
which is a weaker thing to have passed, and whether the matrix should run that way is not this
section's to decide.

**The harness, as this section changed it.** The stage keeps the clone an even number of pixels
below the reference (14.5). The hardware key that brings the on-screen keyboard back is typed
before every run, and inside the matrix's own test run where a simulator has to be booted again
(14.5: `settled_state` in `matrix.py`, `ZTRON_PARITY_PREPARE_KEYBOARD`). The driver's dump test
has the touch, edge and clear maps, the reference's hit test, the baseline probe and the row
probe. A pixel rectangle a rounding error from the grid is on it; a typed key has two seconds
to show in the field's log. A hardware key that reaches nothing is reported with the window's
trace. `ZTRON_PARITY_KEY_DELAY` and `ZTRON_PARITY_KEY_RETRY` are for experiments and off.

**Not run.** The matrix knows four content sizes (XS, L, XXXL, AX5). Of the other eight, S, M,
XL, XXL, AX1 and AX4 were looked at with dumps and probes of `token-overflow` alone, never cell
by cell, and AX2 and AX3 not at all. Dark appearance and bold text on these builds: every run
of this section is light. Build T anywhere but at L (its rule touches a focused row of tokens
alone): the 17.5 iPhone's and iPad's XS, XXXL and AX5 are build Q's, the SE ran at L alone, on
Q, and the 18.6 iPad's L is build R's. 18.6 at any size but L, and its 2x table is still not
sampled (14.3). 26.x: the runtime is gone (13). 27.0 at any size but L, and none of its
right-to-left failures was looked into. iOS 15 and 16: no simulator of theirs runs
here (14.5); on 15 the row keeps the sampled rooms and the per-target taps, on 16 it takes this
section's layout unmeasured. Token labels other than the scripts' for the tightening of a cut
label. The clear map at AX5.

**Tests**, on the tree as build V has it (2026-12-24): `swift build`; `swift test --filter
ZTronSearchEngineUITests`, 198 tests, one skipped, two failures that predate this work
(`LintTests`: a `DispatchGroup` in the service module's `SearchService+Context.swift`, and the
lab's copy of the tree under `.derived`, which the source lint walks into); `python3
Scripts/generate_ui_assets.py --check`; the tools' unit tests (`test_matrix`, `test_gate`: 17);
the harness package's `ComparatorTests` on the 17.5 simulator (19).

