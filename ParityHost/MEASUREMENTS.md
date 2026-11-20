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
  cell fails on pixels, 18 to 19 per group on pixels alone with metrics within 0.5 pt: the
  empty field differs by 1.70% (SE) / 0.76% (iPad) at ΔE 28.74 at the initial checkpoint,
  with content by 2 to 4.4% at ΔE 92.46. On a 2x screen the clone's placeholder, glyph and
  text land half a pixel away from the reference's, which the 3x iPhone 15 does not show;
  the worst metric is 0.50 pt, exactly the threshold, so the metrics comparator passes and
  only the pixels fail. Device-specific on top of that: on 17.5 iPad the two hardware `cancel`
  cells fail with `driver: clone: the clone shows no Cancel button to tap`
  (`editing metrics: field.width reference 740.00, clone 804.00, off by 64.00 pt`,
  `cancelButton (reference only)`): under hardware input on the 17.5 iPad the clone did not
  show its Cancel button when editing began; the software `cancel` cells of the same group
  and both inputs on the 18.6 iPad did. One 17.5 SE cell (`ltr/hardware/type`) failed with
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
| D35 (high): the recorded run does not meet 15.7 on the 12.5 matrix | Measured again on every bootable runtime (sections 5 to 7); the gate stays closed and the per-version verdicts are in section 7. The clone defects behind it are named per axis: RTL token order and height (5.1), Bold Text symbols (5.3), glyph rasterization at XS/XXXL (5.4), the AX5 glyph capture and token heights (5.3), half-pixel placement on 2x devices (5.3), the whole iOS 26/27 chrome (5.2, 6) | `Tools/gate.py ParityHost/Results --os <v>` rows of section 7; `Results/summary.md` |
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
