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
too.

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

Configurations finished at the time of writing (each 40 cells; AX5, iPhone SE and iPad rows appear as their runs complete):

| os | device | appearance | contentSize | Cells | Pass | Fail | Not runnable | pixels | metrics | eventLog | accessibility | animation | state | Worst px % | Worst ΔE | Worst metric pt | Median s/cell |
|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 17.5 | iPad (10th generation) | light | L | 10 | 0 | 10 | 0 | 0/10 | 10/10 | 10/10 | 10/10 | 0/1 | 10/10 | 16.142 | 92.46 | 0.50 | 5.9 |
| 17.5 | iPhone 15 | bold-text | L | 40 | 0 | 31 | 9 | 0/31 | 0/31 | 31/31 | 31/31 | 0/3 | 31/31 | 22.308 | 100.00 | 52.33 | 5.2 |
| 17.5 | iPhone 15 | dark | L | 40 | 18 | 13 | 9 | 18/31 | 21/31 | 31/31 | 31/31 | 2/3 | 31/31 | 20.217 | 84.66 | 50.00 | 5.7 |
| 17.5 | iPhone 15 | light | AX5 | 40 | 0 | 31 | 9 | 0/31 | 2/31 | 29/31 | 4/31 | 0/3 | 29/31 | 55.394 | 100.00 | 154.67 | 7.1 |
| 17.5 | iPhone SE (3rd generation) | light | L | 40 | 0 | 31 | 9 | 0/30 | 20/30 | 30/30 | 30/30 | 0/3 | 30/30 | 21.752 | 100.00 | 50.50 | 5.1 |
| 18.6 | iPhone 15 | bold-text | L | 40 | 0 | 31 | 9 | 0/31 | 0/31 | 29/31 | 31/31 | 0/3 | 31/31 | 22.302 | 100.00 | 52.33 | 5.4 |
| 18.6 | iPhone 15 | dark | L | 40 | 18 | 13 | 9 | 18/31 | 21/31 | 29/31 | 31/31 | 2/3 | 31/31 | 20.182 | 84.66 | 50.00 | 5.1 |
| 18.6 | iPhone 15 | light | AX5 | 40 | 0 | 31 | 9 | 0/31 | 2/31 | 27/31 | 4/31 | 0/3 | 29/31 | 55.317 | 100.00 | 154.67 | 6.5 |
| 27.0 | iPhone 15 | bold-text | L | 40 | 0 | 31 | 9 | 0/31 | 0/31 | 23/31 | 0/31 | 0/3 | 24/31 | 98.357 | 100.00 | 929.33 | 6.2 |
| 27.0 | iPhone 15 | dark | L | 40 | 0 | 31 | 9 | 0/31 | 0/31 | 23/31 | 0/31 | 0/3 | 24/31 | 98.600 | 100.00 | 889.67 | 6.1 |
| 27.0 | iPhone 15 | light | AX5 | 40 | 0 | 33 | 7 | 0/33 | 0/33 | 23/33 | 4/33 | 0/3 | 28/33 | 99.563 | 100.00 | 1698.67 | 6.9 |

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
- **Light AX5, iPhone SE, iPad**: see the table; prose for these follows in the next revision of this file if the runs complete.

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
| `Colors.xcassets` | `searchFieldFill`, `tokenFill` (dark high contrast), `tokenSelectedFill` and `clearGlyph` rewritten with iOS 27's values; `tokenText`, `tokenSelectedText`, `placeholderText` unchanged |
| `nearestSampledVersion` | 15 → 17, 16 → 17 (unchanged), 26 → 26, 27 → 27 |
| `swift build` (root package) | exit 0, 29 s, 0 warnings (load 167.90 146.29 140.72 at start) |
| `swift test --filter ZTronSearchEngineUITests` | exit 0, 27 s, `ZTronSearchEngineUITests.xctest`: 61 tests, 0 failures, 0 warnings |
| Host app rebuild | see below |

The catalog's colors deserve a sentence before the numbers: the generator carries the colors
of the newest sampled version in the single asset catalog, so with iOS 27 installed every
iOS version now gets a near-white 54% `searchFieldFill` (iOS 27's glass, solved from pixels)
instead of the 12% grey of `tertiarySystemFill`, an opaque black `clearGlyph` instead of 60%
`secondaryLabel`, and so on. That is what the 18.6 control run measures.


## 7. Status at this checkpoint (17:42)

Written while runs were still going, at the coordinator's request. What this file already
covers: steps 1 to 4 complete; step 5 complete for light/L on every bootable runtime (5.1,
5.2) and for dark/L and bold-text/L on 17.5 and 18.6 (5.3); step 6's generation, root
package build and tests complete (6), its host-app rebuild and the before/after re-runs
**not yet run**. Still running or not started at 17:42:

- step 5 extras: light/AX5 on iPhone 15 and light/L on iPhone SE (3rd generation) and
  iPad (10th generation) for 17.5 and 18.6 (running, one simulator); dark/L, bold-text/L,
  light/AX5, SE and iPad for 27.0 (running, one simulator);
- step 6: host app rebuild with the regenerated assets, then light/L iPhone 15 on 26.5, 27.0
  and 18.6 (control) with the new build, before/after per comparator (not started: it must
  wait for the baseline runs above, which measure the committed clone);
- step 7: light XS/XXXL/AX5 on 18.6 iPhone 15 (not started);
- `Results/summary.md` / `summary.csv` are rewritten by every run; the committed copy is the
  state at the last commit.

Every simulator booted by these runs is shut down by `matrix.py` at the end of its device
run; if this session is cut off while a run is in progress, `xcrun simctl list devices
booted` shows what is left and `xcrun simctl shutdown all` ends it.
