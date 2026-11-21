# Chat layer: fixes for the verification findings

Scope: the chat layer of ZTronSearchEngine (`Sources/ZTronSearchEngine/Chat/`, `Contracts/ChatBoundary.swift`,
`Sources/ZTronSearchEngineUI/ZTronChatModel.swift`, the chat fixtures). Audited commit `cee4620` plus the
documentation commit `1473763`. Protocol: for every finding a test that asserts what the specification
requires and fails on the audited code, then a step design, then the fix, then proof.

Machine note: a shared Mac under heavy concurrent load for the whole session (`uptime` load averages between
20 and 950, typically 150-350). No budget or tolerance was loosened for it. Timings quoted below carry the
load average of their run.

## Status table

| finding id | severity | test method | failed before? | fix steps | passes after? | full target result | status |
|---|---|---|---|---|---|---|---|
| C1-s05-chat-01 | high | `Findings_ChatTests/test_C1_s05_chat_01_interruptedCalibrationIsNotPersisted` | yes (6 failures: `false` persisted, `.unavailable(.device)`) | 1-6 of section 1 | yes | core 292/292 (18 skipped) pass | fixed |
| C1-s05-chat-02 (+ -10) | high (+ low) | `Findings_ChatModelTests/test_C1_s05_chat_02_aSecondPrepareJoinsTheRunningDownload`, `.../test_C1_s05_chat_10_theModelKeepsItsReferenceToTheRunningPreparation` | yes (fetchCalls 2, cancelledFetches 1; `isPreparing` false) | 1-4 of section 2 | yes | UI 64/64 pass | fixed |
| C2-m02-query-service-06 | medium | `Findings_ChatTests/test_C2_m02_query_service_06_aLoadIsNeitherUndoneNorRepeated` | yes (2 failures: model resident after unload; one load for two callers expected) | 1-5 of section 3 | yes | core 292/292 (18 skipped) pass | fixed |
| Report #8 (C1-s05-chat-05, C2-m02-query-service-18, B8) | medium | `Findings_ChatTests/test_C1_s05_chat_05_thePromptBudgetCountsTheTemplateOverhead`, `Findings_ChatModelTests/test_C1_s05_chat_05_theTranscriptIsBounded` | yes (16 failures: estimate 103 vs 263, rounds 1-11 over budget; transcript 14 > 6) | 1-6 of section 4 | yes | core 292/292 (18 skipped) pass; UI 64/64 pass | fixed (defaults are placeholders until the template is measured) |
| Report #9 (C1-s05-chat-07, C2-m02-query-service-08) | medium | `Findings_ChatTests/test_C1_s05_chat_07_citationIDsMayContainColons` | yes (8 failures: `[map:region:1]` leaked as text) | 1-4 of section 5 | yes | core 292/292 (18 skipped) pass | fixed |
| Report #17 (C1-s05-chat-06, C2-m02-query-service-07) | medium | `Findings_ChatTests/test_C1_s05_chat_06_truncationKeepsUnspacedCaptions` | yes (3 failures: ja 22/80, zh 19/80, th 54/80 tokens kept) | 1-4 of section 6 | yes | core 292/292 (18 skipped) pass | fixed |
| Report #19 (C1-s05-chat-12, C2-m02-query-service-16) | low | `Findings_ChatTests/test_C1_s05_chat_12_aTurnCancelledDuringAFetchEndsPromptly` | yes (3 failures: stream open 59,952 ms after cancel) | 1-4 of section 7 | yes | core 292/292 (18 skipped) pass | fixed |
| C2-m02-query-service-05 | low | `Findings_ChatTests/test_C2_m02_query_service_05_theIdleTimerNeverCancelsATurnInFlight` | yes (3 failures: `CancellationError`, unloadCalls 1) | 1-3 of section 8 | yes | core 292/292 (18 skipped) pass | fixed |
| C2-m02-query-service-15 (B9) | low | `Findings_ChatTests/test_C2_m02_query_service_15_releasingTheFacadeFreesBothServices` | yes (neither service freed) | 1-2 of section 9 | yes | core 292/292 (18 skipped) pass | fixed |
| C1-s05-chat-09 | low | `Findings_ChatTests/test_C1_s05_chat_09_aVerdictNeedsBothMeasurements` | yes (5 failures: `true` persisted from one token) | 1-3 of section 10 | yes | core 292/292 (18 skipped) pass | fixed |
| C1-s05-chat-11 | low | `Findings_ChatTests/test_C1_s05_chat_11_hugeByteCountsNeverTrap` | crash (xctest `exited with unexpected signal code 5`, run alone) | 1-2 of section 11 | yes | core 292/292 (18 skipped) pass | fixed |
| C1-s01-contracts-12 | low | `Findings_ChatTests/test_C1_s01_contracts_12_theApplicationVersionIsInjected` | yes, after an inert API scaffold (key held the xctest bundle's `16.0(25228)`) | 1-3 of section 12 | yes | core 292/292 (18 skipped) pass | fixed |
| C1-s05-chat-04 (core side) | medium | `Findings_ChatTests/test_C1_s05_chat_04_droppingTheReadinessStreamDoesNotCancelTheDownload` | yes (3 failures: cancelledFetches 1, never loaded) | 1-4 of section 13 | yes | core 292/292 (18 skipped) pass | fixed in core; adapter side (background session with progress) stays with the adapter agent |
| C1-s06-quality-03 | high | `Findings_ChatTests/test_C1_s06_quality_03_groundedAnswersGoldenSetMeetsTheTargets` | n.a. (spec-missing: nothing existed to fail; the test asserts the set's shape and the 15.6 targets) | 1-6 of section 14 | yes: 80/80 cite correctly, 20/20 decline, 25 unknown citations written, 0 leaked | core 292/292 (18 skipped) pass | fixed with the fake; the real-runtime measurement is a run away (section 14) |

Pre-fix runs: all on the audited code plus inert scaffolding (new API surface that nothing used: `ChatTemplateOverhead` and
the descriptor property, `ChatConfiguration.applicationVersion`, `PromptAssembler.overhead` stored and ignored,
`ZTronChatModel.transcriptLimit` stored and ignored, `ChatService.cancelPreparation()`, `truncate(language:)` ignored),
so that the tests compile against the final API and fail on the audited behaviour. Each test was run alone with
`swift test --filter <class>/<method>`; the trap test crashed the process, run alone. Logs were kept in the agent's
scratchpad (`runs/before-*.log`, `runs/after-*.log`); the decisive lines are quoted per finding below.

Behaviour changes to existing tests, both deliberate and explained in their sections: `ChatTests.testCancelDuringDownload`
(section 13: dropping the stream no longer cancels the download; `cancelPreparation()` does) and the `[note:x]`
expectation in `ChatTests.testUnknownIDsAreDroppedAndOrdinaryBracketsPassThrough` (section 5: an unknown kind is an
unknown citation). Three `PromptAssembler(...)` calls in `ChatTests` gained the explicit `overhead: .zero` argument.

## 1. C1-s05-chat-01: an interrupted calibration is not a verdict

**Spec.** 14.4: one-time calibration, prefill 512 and decode 64, enable only inside the thresholds; the verdict is
persisted and recomputed after an app or OS update. A measurement that never completed is not a verdict.

**Before** (`test_C1_s05_chat_01_interruptedCalibrationIsNotPersisted`, alone, load avg 18):

```
Findings_ChatTests.swift:142: XCTAssertFalse failed - a cancelled calibration is not a failing verdict: ["chat-calibration|findings-app-1.0(1)|os-18.2|fake-llm-4bit@0123abcd": false]
Findings_ChatTests.swift:144: XCTAssertEqual failed: ("Optional(...unavailable(.device))") is not equal to ("Optional(...ready)") - the device was never measured as too slow; chat stays available
Findings_ChatTests.swift:157: XCTAssertNotEqual failed: ... unavailable(.device) ... - an interrupted measurement is no verdict
Findings_ChatTests.swift:159: XCTAssertFalse failed - an unloaded calibration is not a failing verdict: [...: false]
Findings_ChatTests.swift:163: XCTAssertEqual failed: ... - the next preparation measures again
Findings_ChatTests.swift:165: XCTAssertEqual failed: ("1") is not equal to ("2")
Executed 1 test, with 6 failures (0 unexpected) in 3.478 seconds
```

Scenario A is the lazy first send with Stop tapped during the prefill; scenario B is an unload (memory warning)
during the prefill on the prepare path, with the fake runtime ending the interrupted generation the way MLX does
(`.finished(.cancelled)`, stream ends normally). Both persisted `false`.

**Steps (designed before implementing).**
1. `FakeChatBoundaries.swift`, `FakeLanguageModel`: add `setUnloadCancelsGenerations(_:)`; `unload()` then cancels
   the generations in flight, which yield `.usage`, `.finished(.cancelled)` and end normally, as the MLX runtime does.
   Generations are launched on the actor (`launch`/`run`) so an unload never misses one. Check: existing ChatTests pass.
2. `ChatService.swift`: replace `calibrationPasses() -> Bool` by `calibrate() -> CalibrationOutcome` with
   `.verdict(Bool)`, `.interrupted`, `.inconclusive`. Interrupted: the task was cancelled, the stream ended without
   `.finished`, or it finished with `.cancelled`. Only `.verdict` is persisted. Check: the fake's store after A and B.
3. `ChatService.swift`, `load(from:)`: switch on the outcome. `.verdict(false)` unloads and settles
   `.unavailable(.device)` (unchanged); `.interrupted` releases the weights and settles `.onDisk` (readiness
   `.ready`, the next message or preparation loads and measures again); `.inconclusive` releases and settles the
   retryable `.failed(.loadFailed)`. Check: readiness after A and B.
4. `ChatService.swift`: run every load inside the one preparation task (`ensureLoaded` starts a `.never`
   preparation from `.onDisk` and waits for it), so cancelling a turn no longer cancels the calibration it triggered:
   the measurement completes in the background and the turn simply ends. Check: scenario A ends `.ready` with
   `generateCalls == 1` at the first preparation.
5. `ChatService.swift`, `unload()` during `.loading`: cancel the preparation task and settle `.onDisk`; the load
   path sees the cancellation and releases what it loaded (section 3). Check: scenario B.
6. Calibration request (`calibrationRequest()`): at least 512 tokens by `countTokens` plus an instruction asking
   for a long answer, decoded greedily (temperature 0, top-p 1, seed 0, thinking off) for 64 tokens, so the run is
   deterministic and does not end its turn early. The existing calibration tests still assert `maxNewTokens == 64`
   and a prompt of at least 480 tokens.

**After** (alone, load avg 222): `test_C1_s05_chat_01_interruptedCalibrationIsNotPersisted passed (0.865 seconds)`,
`Executed 1 test, with 0 failures (0 unexpected)`. Scenario A ends `.ready` with no `false` in the store; scenario B
leaves the store empty, the model unloaded, and the next preparation measures again (`generateCalls == 2`).

**Regressions:** none; `ChatTests` 33/33.

**Files:** `Sources/ZTronSearchEngine/Chat/ChatService.swift`, `Sources/ZTronSearchFixtures/FakeChatBoundaries.swift`.

## 2. C1-s05-chat-02 with C1-s05-chat-10: a second `prepare()` joins the running preparation

**Spec.** 14.1 (`.downloading` attaches to the running fetch), 14.4 (the engine only observes), 14.5 (`.zTronChat`
prepares on appear; section 16 expects the modifier's view to be recreated).

**Before** (alone, load avg 73-93):

```
Findings_ChatModelTests.swift:53: XCTAssertEqual failed: ("2") is not equal to ("1") - the second prepare joined the running download instead of restarting it
Findings_ChatModelTests.swift:54: XCTAssertEqual failed: ("1") is not equal to ("0") - the download was never cancelled
Executed 1 test, with 2 failures (0 unexpected) in 0.990 seconds

Findings_ChatModelTests.swift:70: XCTAssertTrue failed - after a second prepare the model lost its reference to the preparation it observes
Findings_ChatModelTests.swift:72: XCTAssertTrue failed
Executed 1 test, with 2 failures (0 unexpected) in 5.379 seconds
```

The test keeps the main actor busy for 5 ms after the second `prepare`, as a SwiftUI update does, which made the
restart deterministic (the skeptic saw 18/18 under that condition).

**Steps.**
1. `ZTronChatModel.swift`, `prepare(policy:)`: when a preparation task exists and readiness is `.checking`,
   `.downloading` or `.loading`, return: the running task already publishes every step. When it is `.ready` or
   `.unavailable`, the previous preparation ended and its task is about to clear itself: cancel it and start over
   (a retry). Check: one fetch, zero cancelled fetches in the UI test.
2. `ZTronChatModel.swift`: a `preparationGeneration` counter; only the task that is still current clears
   `preparation` when its stream ends, so a stale task never drops a live reference. Check: `isPreparing` stays
   `true` after the second call until `.ready`, then clears.
3. `ZTronChatModel.swift`: expose `isPreparing` (internal) for the tests.
4. Core side (section 13): `ChatService.removeObserver` no longer cancels the preparation when the last observer
   leaves, so even a host that does cancel its consumer cannot restart or strand a download.

**After** (alone, load avg 222): `test_C1_s05_chat_02_aSecondPrepareJoinsTheRunningDownload passed (0.359 seconds)` and
`test_C1_s05_chat_10_theModelKeepsItsReferenceToTheRunningPreparation passed (0.347 seconds)`, each
`Executed 1 test, with 0 failures (0 unexpected)`: one fetch, no cancelled fetch, one load, `isPreparing` held until `.ready`.

**Regressions:** none; `AttachmentModifierTests` 12/12 (the `.zTronChat` tests among them).

**Files:** `Sources/ZTronSearchEngineUI/ZTronChatModel.swift`, `Sources/ZTronSearchEngine/Chat/ChatService.swift`.

## 3. C2-m02-query-service-06: a load is neither undone nor repeated

**Spec.** 14.3 rule 5 and 14.4: unload on a memory warning; one resident model.

**Before** (alone, load avg 18):

```
Findings_ChatTests.swift:208: XCTAssertFalse failed - the memory warning was undone: the model is resident again
Findings_ChatTests.swift:213: XCTAssertEqual failed: ("1") is not equal to ("2")
Executed 1 test, with 2 failures (0 unexpected) in 2.140 seconds
```

(b), the double load, happened to pass on the audited code in this run because the test's `prepare()` arrived after
`ensureLoaded` had settled; the skeptic reproduced it with `loadCalls 3`. The fix below removes the second path to
`model.load` altogether, so the assertion `bLoads == 1` is structural.

**Steps.**
1. `ChatService.swift`, `ensureLoaded()`: from `.onDisk` (and from `.idle` once the files are known to be
   available) start the one preparation task with policy `.never` and wait for it, instead of calling `load`
   inline. `runPreparation` short-circuits `.onDisk` to the load, with no availability call, so "the next message
   only reloads the weights" still holds (`testUnloadAfterIdleKeepsFilesAndHistory`). Check: `loadCalls == 1`
   for a send and a prepare that overlap.
2. `ChatService.swift`, `prepare()`: unchanged logic now covers `.loading`: `preparation != nil` joins.
3. `ChatService.swift`, `unload()` during `.loading`: cancel the preparation task and settle `.onDisk`.
4. `ChatService.swift`, `load(from:)`: after `model.load` returns, and after calibration, `Task.isCancelled`
   means an unload or `cancelPreparation()` overtook the load: `releaseOvertakenLoad` unloads the runtime and
   settles `.onDisk` (readiness `.ready`), never `.ready(directory)`. A `CancellationError` thrown by the load
   itself takes the same path. Check: `isLoaded == false` after the unload, `loadCalls == 2` after a new prepare.
5. `ChatService.swift`: `load` returns nothing; callers read the lifecycle. `ensureLoaded` throws
   `CancellationError` when it finds `.onDisk` after the wait (its load was overtaken) and `notReady` for failures.

**After** (alone, load avg 222): `test_C2_m02_query_service_06_aLoadIsNeitherUndoneNorRepeated passed (0.350 seconds)`,
`Executed 1 test, with 0 failures (0 unexpected)`.

**Regressions:** none.

**Files:** `Sources/ZTronSearchEngine/Chat/ChatService.swift`.

## 4. Report #8: the budget counts the chat template, and the transcript is bounded

**Spec.** 14.2: system prompt, sources, history and a 512-token reply fit in the 4,096-token window; 14.3 step 2:
the prompt fits `contextWindow - maxNewTokens - 64`. The runtime renders the template around the contents.

**Before** (alone, load avg 18; UI test load avg 93):

```
Findings_ChatTests.swift:355: XCTAssertEqual failed: ("103") is not equal to ("263") - the estimate is the rendered prompt, template included
Findings_ChatTests.swift:363: XCTAssertEqual failed: ("0") is not equal to ("9")
Findings_ChatTests.swift:365: XCTAssertEqual failed: ("103") is not equal to ("128")
Findings_ChatTests.swift:370: failed - the fixed part does not fit once the template is counted
Findings_ChatTests.swift:389: XCTAssertLessThanOrEqual failed: ("237") is greater than ("236") - round 1: the rendered prompt fits contextWindow - maxNewTokens - 64
Findings_ChatTests.swift:389: XCTAssertLessThanOrEqual failed: ("315") is greater than ("236") - round 2 ... round 11
Executed 1 test, with 16 failures (0 unexpected) in 2.175 seconds

Findings_ChatModelTests.swift:87: XCTAssertLessThanOrEqual failed: ("14") is greater than ("6") - the transcript keeps at most transcriptLimit entries
Findings_ChatModelTests.swift:89: XCTAssertEqual failed: ("Optional("question 0")") is not equal to ("Optional("question 4")")
Executed 1 test, with 3 failures (0 unexpected) in 0.196 seconds
```

**Steps.**
1. `ChatBoundary.swift`: add `public struct ChatTemplateOverhead { tokensPerMessage, tokensPerPrompt }` with
   `static let conservative = (12, 32)` and `static let zero`. **This is the one place the defaults live:**
   `ChatTemplateOverhead.conservative` in `Sources/ZTronSearchEngine/Contracts/ChatBoundary.swift`. When the
   measurement of Qwen3's ChatML template arrives, change the two numbers there (or have the MLX adapter pass
   exact values through its descriptor); nothing else needs to change. Check: `swift build`.
2. `ChatBoundary.swift`, `LanguageModelDescriptor`: add `let templateOverhead: ChatTemplateOverhead`, an init
   parameter defaulting to `.conservative`, included in `==` and `hash`. Source-compatible: the MLX adapter's
   four-argument init still compiles and gets the default. Check: adapter builds (section "Boundary changes").
3. `CitationParser.swift`, `PromptAssembler`: an explicit `overhead` argument; every message costs
   `countTokens(content) + tokensPerMessage`, every prompt `tokensPerPrompt`; the budget check and the history
   trimming use the same `cost(of:)`, and `Assembly.promptTokens` is the rendered estimate. The `budget` in
   `messageTooLong(required:budget:)` stays the spec's `window - maxNewTokens - 64`; `required` carries the
   overhead. Check: the unit part of the test (fixed part, three kept entries, `exceedsBudget`).
4. `ChatService.swift`, `runTurn`: pass `model.descriptor.templateOverhead` to the assembler. Check: twelve rounds in
   a 400-token window never exceed 236 rendered tokens.
5. `FakeChatBoundaries.swift`, `FakeLanguageModel.init`: `templateOverhead:` parameter, default `.conservative`,
   so the fake behaves like a template-rendering runtime. Existing budget tests still hold (they are implied).
6. `ZTronChatModel.swift`: `transcriptLimit` init parameter, default `defaultTranscriptLimit = 300`; `send` trims
   the oldest entries past the limit, whole exchanges at a time (the transcript always opens on a user message, the
   newest exchange is always kept). **Choice:** the default prompt budget is 3,520 tokens and a message costs at least
   1 + 12 tokens once the template is counted, so at most 270 history messages can ever reach a prompt; 300 entries
   keep everything a prompt can carry plus a margin. The service's session history is not trimmed (the spec says a
   session keeps its history; only prompts are trimmed).

**After** (alone, load avg 222): `test_C1_s05_chat_05_thePromptBudgetCountsTheTemplateOverhead passed (0.091 seconds)` and
`test_C1_s05_chat_05_theTranscriptIsBounded passed (0.069 seconds)`, each `Executed 1 test, with 0 failures (0 unexpected)`.

**Regressions:** none; `testHistoryIsTrimmedOldestFirstAndThePromptNeverExceedsTheWindow` and
`testAMessageThatCannotFitIsRefusedRatherThanTrimmed` pass unchanged.

**Files:** `ChatBoundary.swift`, `CitationParser.swift`, `ChatService.swift`, `ZTronChatModel.swift`,
`FakeChatBoundaries.swift`.

## 5. Report #9: citations whose id contains ':'

**Spec.** 14.3 step 3: `[kind:id]` parsed incrementally, `.citation` when the id is among the sources, unknown ids
dropped and logged, markers never in the text. 9.2 and `DatabaseBoundary`'s `.verbatim` / `.prefixed` identities
produce ids with colons, and the prompt tells the model to cite them exactly as written.

**Before** (alone, load avg 18):

```
Findings_ChatTests.swift:447: XCTAssertEqual failed: ("[.text("See [map:region:1] here.")]") is not equal to ("[.text("See "), .citation(region:1), .text(" here.")]")
Findings_ChatTests.swift:448: ... ("[.text("[tip:tip:42].")]") is not equal to ("[.citation(tip:42), .text(".")]")
Findings_ChatTests.swift:449: ... ("[.text("See [map:m:harbor] now")]") ...
Findings_ChatTests.swift:451: ... ("[.text("Try [map:x:y].")]") is not equal to ("[.text("Try "), .unknown("x:y"), .text(".")]")
Findings_ChatTests.swift:453: ... ("[.text("See [note:x] and [Map:region:1].")]") ...
Findings_ChatTests.swift:469: XCTAssertEqual failed: ("[]") is not equal to ("[m:harbor]")
Findings_ChatTests.swift:470: XCTAssertEqual failed: ("Take the gate [tip:m:harbor] then [tip:m:nowhere].") is not equal to ("Take the gate  then .") - markers never reach the transcript text
Findings_ChatTests.swift:472: XCTAssertEqual failed: ("[]") is not equal to ("[.unknownCitation(id: "m:nowhere")]")
Executed 1 test, with 8 failures (0 unexpected) in 4.363 seconds
```

**Steps.**
1. `CitationParser.swift`, `consume`: the early release at a colon applies to the *first* colon only, and only when
   the text before it is not one word (empty, or whitespace inside). Everything else is held until `]`.
2. `CitationParser.swift`, `marker(in:)`: split at the first colon; kind = before it (trimmed), id = everything
   after (trimmed). Returns `.known(id)` when the id is among the sources, `.unknown(id)` for a known kind with an
   unknown id (as before), and `.unknown("kind:id")` for a kind that is not one of the schema's, as instructed:
   an unknown kind is a citation attempt, dropped and reported, not plain text.
3. `consume` at `]`: `.known` emits `.citation`, `.unknown` emits `.unknown`, `nil` releases the bracket as text.
   Brackets without a colon (`[1]`, `[link](url)`), with a line break inside, or unterminated stay text.
4. `ChatTests.testUnknownIDsAreDroppedAndOrdinaryBracketsPassThrough`: `[note:x]` is now `.unknown("note:x")` rather
   than text; the expectation was updated with a comment. Trade-off, stated: prose such as `[Note: ...]` or `[12:30]`
   in an answer is now dropped and logged as an unknown citation; the prompt reserves brackets for citations, so this
   was judged the lesser evil against leaking a near-marker.

**After** (alone, load avg 222): `test_C1_s05_chat_07_citationIDsMayContainColons passed (0.009 seconds)`,
`Executed 1 test, with 0 failures (0 unexpected)`.

**Regressions:** none beyond the deliberate expectation change.

**Files:** `Sources/ZTronSearchEngine/Chat/CitationParser.swift`, `Tests/ZTronSearchEngineTests/ChatTests.swift`.

## 6. Report #17: truncation on word boundaries of unspaced scripts

**Spec.** 14.3 step 1: `[kind:id] title, caption` from the localized surface, at most 80 tokens per source.

**Before** (alone, load avg 18):

```
Findings_ChatTests.swift:413: XCTAssertGreaterThanOrEqual failed: ("22") is less than ("60") - ja: the caption was cut whole, only 22 of 80 tokens survive: '[tip:tokyo] 東京の地下鉄の乗り方,'
Findings_ChatTests.swift:413: ... ("19") is less than ("60") - zh: ... '[map:harbor] 冰冻港口地图,'
Findings_ChatTests.swift:413: ... ("54") is less than ("60") - th: ... '[tip:bangkok] วิธีขึ้นรถไฟฟ้า, รถไฟฟ้าในกรุงเทพมีหลายสาย'
Executed 1 test, with 3 failures (0 unexpected) in 0.829 seconds
```

The test counts one token per non-whitespace character to stand in for a subword tokenizer on these scripts, and
requires at least 60 of the 80 tokens to survive (a cliff to the title alone is the defect).

**Steps.**
1. `CitationParser.swift`, `PromptAssembler.truncate(_:toTokens:language:countTokens:)`: collect word ends with
   `NLTokenizer(unit: .word)` for the document's language (`TokenizerSession.languageKey(for:)`, the core's own
   mapping), falling back to whitespace boundaries when the tokenizer finds no words. `import NaturalLanguage` is
   already in the core's allowed list.
2. Binary search for the longest prefix ending at a word boundary whose `countTokens` fits; return the prefix of the
   original string (punctuation and spacing preserved; the cut never splits a word).
3. `ChatService.swift`, `render`: pass `document.language`.
4. Latin control: the same 80-word cut as before (`testEachSourceIsAtMostEightyTokens` unchanged); the new test also
   runs a Japanese catalog item end to end through the service with a per-character token counter
   (`FakeLanguageModel.setTokenCounter`).

**After** (alone, load avg 222): `test_C1_s05_chat_06_truncationKeepsUnspacedCaptions passed (0.399 seconds)`,
`Executed 1 test, with 0 failures (0 unexpected)`: ja, zh and th keep between 60 and 80 of 80 tokens, as prefixes of the
source; the Latin control is still the 80-word cut.

**Regressions:** none.

**Files:** `Sources/ZTronSearchEngine/Chat/CitationParser.swift`, `Sources/ZTronSearchEngine/Chat/ChatService.swift`,
`Sources/ZTronSearchFixtures/FakeChatBoundaries.swift`.

## 7. Report #19: a turn cancelled during a fetch or load ends promptly

**Spec.** 14.3 rule 4 (a new send cancels the one in flight; other sessions queue), 15.6 cancellation target.

**Before** (alone, load avg 18): the stalled download holds the cancelled turn for its whole 60 s.

```
Findings_ChatTests.swift:291: XCTAssertNotNil failed - the cancelled turn's stream stayed open for over 2 s while the download ran
Findings_ChatTests.swift:293: XCTAssertLessThan failed: ("59.95272898674011") is not less than ("1.0") - cancel took 59952.72898674011 ms
Executed 1 test, with 3 failures (0 unexpected) in 62.129 seconds
```

**Steps.**
1. `ChatService.swift`, `awaitPreparation()`: a cancellable wait. The continuation is keyed by id in
   `preparationWaiters`; `withTaskCancellationHandler` resumes and removes it on cancellation (the registration
   closure also checks `Task.isCancelled` first, so a cancellation that lands before registration cannot be missed);
   the preparation's `defer` resumes the rest. `try Task.checkCancellation()` after the wait throws out of the turn.
2. `ChatService.swift`: the generation lock becomes cancellable the same way (`acquireGenerationLock` /
   `abandonGenerationWait` / `releaseGenerationLock`, replacing the `AsyncLock` use in this file): a waiter is
   resumed with `true` when the lock is handed to it, `false` when it gave up; a cancelled waiter leaves the queue,
   and FIFO order for the others is kept (`testOtherSessionsQueue`).
3. `runTurn`: `try await acquireGenerationLock()` before the `defer { release }`, so the lock is released only when
   held; the cancelled turn releases it on its way out instead of holding it until the preparation ends.
4. The test bounds the wait with a 2 s race so that a regression fails fast instead of hanging for the stall.

**After** (alone, load avg 222): `test_C1_s05_chat_12_aTurnCancelledDuringAFetchEndsPromptly passed (0.132 seconds)`,
`Executed 1 test, with 0 failures (0 unexpected)`: the cancelled turn's stream ends with `CancellationError` well inside
the second (the whole test, download stall included, took 132 ms against 62 s before).

**Regressions:** none; `testANewSendInTheSameSessionCancelsTheOneInFlight`, `testOtherSessionsQueue` pass.

**Files:** `Sources/ZTronSearchEngine/Chat/ChatService.swift`.

## 8. C2-m02-query-service-05: the idle timer never fires into a turn

**Spec.** 14.3 rule 5: unload after 120 s idle. A turn retrieving or assembling is not idle.

**Before** (alone, load avg 18; idle 150 ms, a semantic channel that takes 250 ms):

```
Findings_ChatTests.swift:310: XCTAssertNil failed: "CancellationError()" - the idle timer fired during retrieval and cancelled the turn
Findings_ChatTests.swift:313: XCTAssertEqual failed: ("1") is not equal to ("0") - a model in use is never unloaded
Executed 1 test, with 3 failures (0 unexpected) in 3.613 seconds
```

**Steps.**
1. `ChatService.swift`: `activeTurns` counter; `beginUse()` right after the lock is taken (bumps `use`, cancels the
   timer), `endUse()` in a `defer` (arms the timer only when the last turn ends).
2. `armIdleTimer()` (the old `noteUse`) arms only when the lifecycle is `.ready`; `load` arms it only when
   `activeTurns == 0`; `unloadIfIdle` additionally checks `activeTurns == 0`.
3. The test asserts the turn completes with no unload during it, and that the timer re-arms afterwards
   (`unloadCalls == 1` eventually).

**After** (alone, load avg 222): `test_C2_m02_query_service_05_theIdleTimerNeverCancelsATurnInFlight passed (0.456 seconds)`,
`Executed 1 test, with 0 failures (0 unexpected)`.

**Regressions:** none; `testUnloadAfterIdleKeepsFilesAndHistory` passes.

**Files:** `Sources/ZTronSearchEngine/Chat/ChatService.swift`.

## 9. C2-m02-query-service-15: no retain cycle through the facade

**Spec.** 9.1 rule 6: releasing the service frees everything.

**Before** (alone, load avg 18):

```
Findings_ChatTests.swift:336: XCTAssertTrue failed - search service freed: false; chat service freed: false
Executed 1 test, with 1 failure (0 unexpected) in 5.203 seconds
```

**Steps.**
1. `ChatService.swift`, `ZTronSearch.init`: the memory-warning predecessor captures the chat service weakly, in both
   the wiring task and the stored closure (`Task { [weak service] in ... { [weak service] in await service?.unload() } }`).
   The search service keeps the closure for its lifetime, so it must not keep the chat service, which keeps the search
   service.
2. The test holds `weak` references to both services, lets the harness go out of scope in a `do` block, and polls
   (no autoreleasepool, async teardown) until both are nil.

**After** (alone, load avg 222): `test_C2_m02_query_service_15_releasingTheFacadeFreesBothServices passed (0.026 seconds)`,
`Executed 1 test, with 0 failures (0 unexpected)`: both weak references are nil once the harness is out of scope.

**Regressions:** none; `testTheLanguageModelUnloadsBeforeTheEmbeddingModelOnAMemoryWarning` passes (the order still holds
while the facade lives).

**Files:** `Sources/ZTronSearchEngine/Chat/ChatService.swift`.

## 10. C1-s05-chat-09: a verdict needs both measurements

**Spec.** 14.4: time to first token at most 3 s *and* decode at 8 tokens/s or more.

**Before** (alone, load avg 18):

```
Findings_ChatTests.swift:175: XCTAssertNotEqual failed: ("Optional(.ready)") is equal to ("Optional(.ready)") - a run of one token cannot pass the decode gate
Findings_ChatTests.swift:177: XCTAssertTrue failed - an unmeasured rate is no verdict: ["chat-calibration|...": true]
Findings_ChatTests.swift:188/190: the same for a reply delivered in one delta
Executed 1 test, with 5 failures (0 unexpected) in 1.710 seconds
```

**Steps.**
1. `ChatService.swift`, `calibrate()`: `rate` is never infinity. A verdict needs the first token and at least two
   generated tokens; otherwise the run is `.inconclusive`: nothing persisted, lifecycle `.failed(.loadFailed)`
   (retryable, so a retry may measure; the spec is silent on the state of an unmeasured device and a permanent
   `.unavailable(.device)` would be a verdict by another name).
2. The decode window ends at `.finished`, not at the last delta, as the MLX `ChatCalibration` measures it; the
   rate is `(generated - 1) / max(decodeSeconds, 1 ns)`.
3. The greedy long-answer request of section 1 step 6 makes a one-token run unlikely with the real model.

**After** (alone, load avg 222): `test_C1_s05_chat_09_aVerdictNeedsBothMeasurements passed (0.022 seconds)`,
`Executed 1 test, with 0 failures (0 unexpected)`: one-token and one-delta runs end `.unavailable(.loadFailed)` (retryable)
with an empty store.

**Regressions:** none; `testCalibrationEnablesOnlyInsideItsThresholdsAndPersistsTheVerdict` and
`testTheVerdictIsMeasuredOnceAndAgainAfterAnAppOrOSUpdate` pass.

**Files:** `Sources/ZTronSearchEngine/Chat/ChatService.swift`.

## 11. C1-s05-chat-11: huge byte counts never trap

**Spec.** 14.1 `totalBytes`; 14.4 free disk of twice the asset.

**Before** (alone): the test process crashed.

```
error: Process '.../xctest -XCTest ZTronSearchEngineTests.Findings_ChatTests/test_C1_s05_chat_11_hugeByteCountsNeverTrap ...' exited with unexpected signal code 5
```

**Steps.**
1. `ChatBoundary.swift`, `ModelAsset.totalBytes`: `addingReportingOverflow`, saturating at `Int64.max`; a negative
   count counts as zero.
2. `ChatService.swift`, the disk check: `multipliedReportingOverflow(by: 2)`; an overflow means the asset cannot fit
   and settles `.insufficientDisk`.

**After** (alone, load avg 222): `test_C1_s05_chat_11_hugeByteCountsNeverTrap passed (0.014 seconds)`,
`Executed 1 test, with 0 failures (0 unexpected)`: `totalBytes == Int64.max` and `[.checking, .unavailable(.insufficientDisk)]`.

**Regressions:** none; `testFreeDiskMustBeTwiceTheAssetBeforeADownloadStarts` passes.

**Files:** `Sources/ZTronSearchEngine/Contracts/ChatBoundary.swift`, `Sources/ZTronSearchEngine/Chat/ChatService.swift`.

## 12. C1-s01-contracts-12: the app version is injected

**Spec.** 4 and 5.12: core consults no bundle; 14.4: the verdict is keyed on the app and OS version.

**Before** (alone, load avg 18; the API existed as an inert scaffold so the test could compile):

```
Findings_ChatTests.swift:515: XCTAssertTrue failed - the verdict is keyed on the injected app version: ["chat-calibration|16.0(25228)|Versione 27.0 (Build 26A428)|fake-llm-4bit@0123abcd"]
Executed 1 test, with 1 failure (0 unexpected) in 3.016 seconds
```

(`16.0(25228)` is the xctest bundle's version, read from `Bundle.main`.)

**Steps.**
1. `ChatBoundary.swift`, `ChatConfiguration`: `applicationVersion: @Sendable () -> String`, a trailing init parameter
   whose default is `ChatConfiguration.mainBundleApplicationVersion()`: `"<CFBundleShortVersionString>(<CFBundleVersion>)"`
   from the main bundle, the only bundle lookup left in the chat layer and now a replaceable default.
2. `ChatService.swift`: `ChatDeviceProfile.current(applicationVersion:)`; the fingerprint is
   `"<applicationVersion>|<operatingSystemVersionString>"`. `ChatDeviceProfile.current` stays, calling the default.
3. `ChatService.device` reads `configuration.applicationVersion()` when `configuration.device` is `nil`.

**After** (alone, load avg 222): `test_C1_s01_contracts_12_theApplicationVersionIsInjected passed (0.100 seconds)`,
`Executed 1 test, with 0 failures (0 unexpected)`: the one verdict key carries `injected-app-9.9(7)` and the OS version string.

**Regressions:** none.

**Files:** `Sources/ZTronSearchEngine/Contracts/ChatBoundary.swift`, `Sources/ZTronSearchEngine/Chat/ChatService.swift`.

## 13. C1-s05-chat-04 (core side): an unobserved download continues

**Spec.** 14.4: downloads continue in the background through ZTronAssetKit's own session, and the engine only
observes progress. Section 16 lists "cancel during download" among the transitions to test. The adapter README's
"open question" explains that the bridge cannot have background continuation and progress at once; that side is the
adapter agent's. In core, a download that was asked for is no longer cancelled because nobody observes it.

**Before** (alone, load avg 18):

```
Findings_ChatTests.swift:245: XCTAssertTrue failed - the download and the load ran to completion without an observer
Findings_ChatTests.swift:248: XCTAssertEqual failed: ("1") is not equal to ("0") - an unobserved download is not cancelled
Findings_ChatTests.swift:251: XCTAssertEqual failed: ("checking") is not equal to ("ready")
Executed 1 test, with 3 failures (0 unexpected) in 10.029 seconds
```

**Steps.**
1. `ChatService.swift`, `removeObserver`: only forget the continuation; never cancel the preparation.
2. `ChatService.swift`: `public func cancelPreparation()`: the explicit way to stop a download (it resumes on the
   next `prepare`), a load (released) or a calibration (no verdict). A public addition; nothing implements
   `ChatService`, so nothing breaks. The spec's "cancel during download" transition is this call.
3. `ChatTests.testCancelDuringDownload`: cancelling the consumer no longer cancels the fetch (asserted:
   `cancelledFetches == 0` after a grace period); `cancelPreparation()` does, and the next prepare resumes from the
   verified bytes (`resumeOffsets == [0, 300]`, unchanged).
4. `ZTronChatModel.deinit` still cancels its consumer task; the download goes on in the service, which is what a
   screen-owned model being released should mean.

**After** (alone, load avg 222): `test_C1_s05_chat_04_droppingTheReadinessStreamDoesNotCancelTheDownload passed (0.364 seconds)`,
`Executed 1 test, with 0 failures (0 unexpected)`: the unobserved download and load complete (`cancelledFetches 0`,
`fetchCalls 1`, readiness `.ready`); `cancelPreparation()` stops a stalled one and the next prepare resumes at byte 300.

**Regressions:** none beyond the deliberate change to `testCancelDuringDownload`.

**Files:** `Sources/ZTronSearchEngine/Chat/ChatService.swift`, `Tests/ZTronSearchEngineTests/ChatTests.swift`.

## 14. C1-s06-quality-03: the grounded-answers golden set and its harness

**Spec.** 15.6, "Grounded answers, 100-question golden set over the corpus: at least 90% cite a correct source; 100%
of unknown citations dropped; at least 80% decline when the sources do not cover the question."

**Before:** n.a. Nothing existed: no question set, no scorer, no runner. The test asserts the shape of the set
(100 questions, 80 covered with 16 per kind, 20 uncovered, `validate()` empty) and the three targets.

**Steps.**
1. `Sources/ZTronSearchFixtures/ChatGoldenSet.swift`: `ChatGoldenQuestion` (id, text, `expectedIDs`, kind, variant)
   and `ChatGoldenSet`: 80 covered questions derived deterministically from `GoldenCorpus` (16 per kind, spread over
   each kind's items, two phrasings per kind, each naming the item's English title; expected id = that item) and 20
   hand-written uncovered questions about things no lexicon concept covers. `validate()` checks counts, duplicates,
   that expected ids are golden and of the right kind, that covered questions name their title, and that uncovered
   questions mention no lexicon concept (`FixtureLexicon.conceptIDs(in:)`; five first drafts did, and were replaced).
   `Targets.specification` holds the three thresholds.
2. `Sources/ZTronSearchFixtures/ChatGoldenHarness.swift`: `ChatGoldenHarness.run(_:through:system:topK:)` sends every
   question in a fresh grounded session (top K 6, all kinds) and collects text, sources, citations, usage and errors;
   `score(_:unknownCitations:)` computes `citationAccuracy` (covered questions whose citations include an expected
   id), `declineRate` (uncovered questions with no citation and a decline phrase), `unknownCitationsDropped`
   (`written / (written + leaked)`, where leaked markers are `[kind:...]` of a catalog kind still in the text), plus
   wrong citations, uncited answers (covered, no citation, no decline: the spec names no "uncited claim" rule beyond
   this, so this is the count reported) and one failure line per missed question. `meets(_:)` and `summary`.
3. Decline detection: `ChatGoldenHarness.declinePhrases` (lowercase substrings: "do not cover", "not covered", "none of
   the sources", "cannot answer", ...), the ways a model says what the grounding instructions ask it to say.
4. `ChatDiagnosticsLog`: a Sendable sink for `ChatConfiguration.diagnostics` plus `finish()`; the service reports an
   unknown citation before it finishes the turn, so the log is complete when the run ends.
5. `GroundedOracle`: the scripted grounded answerer for `FakeLanguageModel.setReplyPolicy`: reads the sources block,
   cites the source whose title the question names, declines otherwise, and adds an unknown citation for every item
   whose number is a multiple of three so the drop path is exercised and counted. `FakeLanguageModel` gained
   `setReplyPolicy(_:)` (and `setTokenCounter(_:)`, used by section 6).
6. `Findings_ChatTests.test_C1_s06_quality_03_groundedAnswersGoldenSetMeetsTheTargets`: indexes `GoldenCorpus.items`,
   runs the hundred questions through the real `ChatService` with the fake and the oracle, prints the numbers and
   asserts the targets.

**After** (alone, load avg 24-165): `test_C1_s06_quality_03_groundedAnswersGoldenSetMeetsTheTargets passed (1.545 seconds)`,
`Executed 1 test, with 0 failures (0 unexpected)`, printing

```
CHAT GOLDEN SET: grounded answers: 80/80 cite a correct source (100.0%), 0 cite only other items, 0 uncited, 0 declined | declines: 20/20 (100.0%) | unknown citations: 25 written, 0 leaked (100.0% dropped)
```

The run with the fake measures the pipeline (retrieval puts the expected item among the six sources for every covered
question, prompt assembly, citation parsing, unknown-citation dropping, decline scoring), not a model.

**Running the harness against the real runtime** (another agent has Qwen3 running on this Mac):

```swift
import ZTronSearchEngine
import ZTronSearchEngineMLX
import ZTronSearchFixtures

// 1. The corpus the questions are about, English locale.
let search = SearchService<CatalogSchema>(index: LexicalIndex(), configuration: SearchEngineConfiguration(locale: Locale(identifier: "en"), followsSystemLocale: false))
await search.index(GoldenCorpus.items)

// 2. The runtime and the files. Any ModelAssetProviding works; the fake answers `.available(directory)`
//    for a directory that already holds the verified Qwen3 files, so no AssetKit client is needed.
let runtime = MLXLanguageModel(asset: Qwen3Asset.asset)                 // or MLXLanguageModel(descriptor:)
let assets = FakeModelAssetProvider(available: true, directory: URL(fileURLWithPath: "/path/to/qwen3-1.7b-4bit"))

// 3. The service, with a diagnostics log for the unknown citations it drops. `.on` skips the device gate
//    (a Mac is past it anyway); use `.auto` to include the calibration.
let log = ChatDiagnosticsLog()
let facade = ZTronSearch(search: search, assets: assets, languageModel: runtime,
                         chat: ChatConfiguration(availability: .on, diagnostics: log.sink))
for await state in await facade.chat!.prepare(policy: .never) { print(state) }

// 4. The hundred questions, then the score.
let transcripts = await ChatGoldenHarness.run(through: facade.chat!)
let unknown = ChatDiagnosticsLog.unknownCitations(in: await log.finish())
let report = ChatGoldenHarness.score(transcripts, unknownCitations: unknown)
print(report.summary)
report.failures.forEach { print($0) }
print(report.meets(.specification) ? "15.6 grounded-answers targets met" : "targets missed")
```

Run it from a test in the MLX adapter package (the only package that links the runtime), or from a small macOS
executable that depends on `ZTronSearchEngineMLX` and `ZTronSearchFixtures`. The fixtures product is part of the
root package (`ZTronSearchFixtures` target); the MLX package already depends on the root package by path. With a
sampling temperature the numbers vary run to run; `GenerationOptions(temperature: 0, topP: 1, seed: 0)` in the
`ChatConfiguration.options` makes a run reproducible. If the model declines in words the phrase list misses,
extend `ChatGoldenHarness.declinePhrases` and say so in the measurement.

**Files:** `Sources/ZTronSearchFixtures/ChatGoldenSet.swift`, `Sources/ZTronSearchFixtures/ChatGoldenHarness.swift`,
`Sources/ZTronSearchFixtures/FakeChatBoundaries.swift`, `Tests/ZTronSearchEngineTests/Findings_ChatTests.swift`.

## Boundary changes

All in `Sources/ZTronSearchEngine/Contracts/ChatBoundary.swift`, all additive; no member was removed, renamed or made
required. Both adapters implement `ModelAssetProviding` / `LocalLanguageModel` and construct `LanguageModelDescriptor`,
`ModelAsset` and `ChatDeviceProfile` through existing initializers, which keep their signatures.

| change | kind | adapter compatibility |
|---|---|---|
| `public struct ChatTemplateOverhead` (`tokensPerMessage`, `tokensPerPrompt`, `.conservative`, `.zero`) | new type | nothing to implement |
| `LanguageModelDescriptor.templateOverhead: ChatTemplateOverhead` | new stored property; new init parameter `templateOverhead: = .conservative` appended; part of `==` and `hash` | the MLX adapter's `MLXLanguageModel.descriptor(for:contextWindow:)` and the tests' four-argument inits compile unchanged and get the default |
| `ChatConfiguration.applicationVersion: @Sendable () -> String` | new property; new trailing init parameter with the default `ChatConfiguration.mainBundleApplicationVersion()` | no adapter constructs a `ChatConfiguration` |
| `ChatConfiguration.mainBundleApplicationVersion()` | new static function | none |
| `ModelAsset.totalBytes` | same signature; saturating sum | the AssetKit adapter reads it (`FetchOperation.swift:219`); same value for every sane asset |
| `ChatDeviceProfile.current(applicationVersion:)` (in `ChatService.swift`) | new static function; `current` kept | none |
| `ChatService.cancelPreparation()` | new public method on the actor | no adapter touches `ChatService` |

`ModelAssetProviding` and `LocalLanguageModel` are untouched.

**The template-overhead defaults live in one place:** `ChatTemplateOverhead.conservative` in
`Sources/ZTronSearchEngine/Contracts/ChatBoundary.swift` (12 tokens per message, 32 per prompt). Every descriptor,
the fake runtime included, takes it unless told otherwise; the chat service reads `model.descriptor.templateOverhead`.
When the measured Qwen3 ChatML figures arrive, replace the two numbers there, or have the MLX adapter pass exact values
to `LanguageModelDescriptor(templateOverhead:)`.

Adapter builds after the changes (from the worktree, so the AssetKit manifest's default `../../../ZTronAssetKit` points
at the wrong parent; the manifest's `ZTRON_ASSETKIT_PATH` override names the sibling checkout):

- `cd Adapters/ZTronSearchEngineAssetKit && ZTRON_ASSETKIT_PATH=/Users/admin/Documents/ZTronAssetKit swift build`:
  `Build complete! (49,60 s)`, no diagnostics from the adapter's sources (load avg 242-658).
- `cd Adapters/ZTronSearchEngineMLX && swift build`: `Build complete! (129,41 s)` (the checkouts were cached; load avg
  242-678). The only warnings are `-Wc++17-extensions` from mlx-swift's own generated Metal headers
  (`.build/checkouts/mlx-swift/Source/Cmlx/mlx-generated/metal/*.h`), third-party and unrelated to this change; none
  from `ZTronSearchEngineMLX` or core.

## Proof summary

- New tests alone, after the fixes (load avg 222-600): all 16 methods `passed`, each `Executed 1 test, with 0 failures
  (0 unexpected)` (13 in `Findings_ChatTests`, 3 in `Findings_ChatModelTests`).
- Whole targets (load avg 84-600 during the runs):
  - `swift test --filter ZTronSearchEngineTests`: `Executed 292 tests, with 18 tests skipped and 0 failures (0 unexpected) in 460.211 (460.266) seconds`
    (the 18 skips are the pre-existing device-only performance cases).
  - `swift test --filter ZTronSearchEngineUITests`: `Executed 64 tests, with 0 failures (0 unexpected) in 8.011 (8.019) seconds`.
  - `swift test --filter ZTronSearchFixturesTests` (the fixtures changed too): `Executed 68 tests, with 1 test skipped and 0 failures (0 unexpected) in 21.370 (21.379) seconds`.
- `swift build`: zero warnings (checked after every step; the final full build of all targets and tests printed none).
- Thread Sanitizer on the new tests, `swift test --sanitize=thread --filter "Findings_ChatTests|Findings_ChatModelTests"`
  (load avg 84-461): `Findings_ChatTests` `Executed 13 tests, with 0 failures (0 unexpected) in 6.490 seconds`,
  `Findings_ChatModelTests` `Executed 3 tests, with 0 failures (0 unexpected) in 0.899 seconds`, and no
  `WARNING: ThreadSanitizer` in the log.

# Two-lens verification of 2026-11-20: the chat entries

Source: `Verification/TWO_LENS_VERIFICATION_2026-11-20.md`; the 20 entries whose primary file is the chat layer are
listed in `Verification/fixes/new-findings/chat.md`. D43 is not on that list (its primary file is the MLX adapter's
descriptor) but the comparison it faults is core's gate, so its core side is done here too. Nothing from the report's
"Refuted findings" table was chased.

**Probes against the branch first.** The finder probes of units A14, A13, B6 and A11 (`..._probes/sandboxes/<unit>/pkg/Tests/...`)
were copied into the worktree's test targets unchanged, built, and run in one invocation (load avg 24-67; log kept in the
scratchpad): 40 of 46 passed on the branch, which is what the earlier fixes predicted. The six that still failed named the
work left: `Probe_find_A11_Chat.testProbe_find_A11_consentStatePublishesNoDownloadSize` (D70),
`Probe_find_A14_ChatGate.test_Probe_find_A14_B2_*` (D74, asserting the non-retryable `.device`; see D74 below),
`..._A14_D_*` (D77), `..._A14_F_*` (D43), `..._A14_G_*` (D78),
`Probe_find_B6_ChatServiceTests.testProbe_find_B6_aGenerationFailureDropsHeldTextAndTheExchange` (D240),
`Probe_find_B6_ChatModelTests.testProbe_find_B6_aDiscardedChatModelLeavesItsSessionInTheService` (D244),
`...aMemoryWarningMidAnswerLooksLikeACompleteAnswer` (D241), and `Probe_find_B6_CitationTests.testProbe_find_B6_otherRenderableIDsTheParserCannotReadBack`
(ids containing `[`, `]`, edge whitespace or 158 characters: not an entry on my list; noted below). The crash-gated
`testProbe_find_B6_infiniteIdleUnloadTraps`, run alone with `PROBE_B6_CRASH=1`, killed the process (D165). The copies were
then removed; the D-tests below are adaptations of those probes, one method per entry, in
`Tests/ZTronSearchEngineTests/Findings_TwoLens_ChatTests.swift` and `Tests/ZTronSearchEngineUITests/Findings_TwoLens_ChatModelTests.swift`.

## Second table

Every D-test was run on the branch before the new fixes (with the inert API they need: `ChatError.interrupted` declared,
`ChatService.asset`/`sessionCount`, `ZTronChatModel.downloadSize`, the fake hooks) and after them. "no" in "failed
before?" means the entry was already fixed on this branch; the report's probes show it failing on the audited code.

| D-id | severity | lens | test | failed before? | status |
|---|---|---|---|---|---|
| D1 | high | both | `Findings_TwoLens_ChatTests/test_D1_anInterruptedFirstCalibrationLeavesNoVerdict` | no (A14 A1/A2, B6-1/2/3 pass on the branch) | covered by C1-s05-chat-01 |
| D7 | high | both | `.../test_D7_unspacedSourcesAreCutToTheLimitNotDropped` | no (B6-16, A13 cjk probes pass) | covered by report #17 (C1-s05-chat-06) |
| D37 | high | A | `.../test_D37_theLastObserverLeavingNeverCancelsTheDownload`; `Findings_TwoLens_ChatModelTests/test_D37_reappearingDuringADownloadKeepsTheDownload` | no (A14-C 0/10 cancelled, A13 service and UI probes pass) | covered by C1-s05-chat-04 (+ C1-s05-chat-02) |
| D11 | medium | both | `.../test_D11_idsThatContainColonsAreCitedAndTheMarkerNeverLeaks` | no | covered by report #9 (C1-s05-chat-07) |
| D12 | medium | both | `.../test_D12_anUnloadDuringTheLoadIsHonoured` | no (A13 memory-warning-during-load, B6-6/6b pass) | covered by C2-m02-query-service-06 |
| D13 | medium | both | `.../test_D13_theRenderedPromptAlwaysLeavesTheFullReplyBudget` | no (A13 budget, A14-E/E2, B6-8 pass) | covered by report #8 (C1-s05-chat-05) |
| D14 | medium | both | `.../test_D14_aPrepareDuringTheUnwindOfACancelledPreparationIsServed` | yes: load path, weights not loaded after the joined prepare (`loadCalls 1`); fetch path, second stream ended on `.downloading(300)` with no resume (`resumeOffsets [0]`) | fixed |
| D15 | medium | both | `.../test_D15_theCalibrationRequestUsesFixedOptionsNotTheHosts` | no (A14-B1, B6-4 pass) | covered by C1-s05-chat-01 step 6, now proven |
| D164 | medium | B | `.../test_D164_aPrepareDuringALazyLoadJoinsItInsteadOfLoadingAgain` | no (B6-5, 5b, 5c pass) | covered by C2-m02-query-service-06 |
| D165 | medium | B | `.../test_D165_anInfiniteIdleUnloadMeansNever` | crash, run alone (`xctest ... exited with unexpected signal code 5`) | fixed |
| D43 (core side; not on the list) | medium | A | `.../test_D43_theMemoryFloorIsComparedInWholeGigabytes` | yes (`gate() == .unavailable(.device)` for 5,928,000,000 bytes) | fixed in core; MLX owner: nothing required |
| D70 | low | A | `Findings_TwoLens_ChatModelTests/test_D70_theDownloadSizeIsPublishedBeforeTheFirstFetch` | probe A11 failed on the branch; the D-test is the API itself | fixed |
| D74 | low | A | `.../test_D74_aOneTokenOrBunchedReplyIsNoVerdict` | yes, bunched case (`true` persisted from one delta reporting 64 tokens) | fixed; one-token case covered by C1-s05-chat-09 |
| D77 | low | A | `.../test_D77_theDiskCheckAlsoRunsAfterAFailedAvailability` | yes (fetch started with 1 byte free) | fixed |
| D78 | low | A | `.../test_D78_onOverridesTheDiskCriterionOfTheGate` | yes (`.insufficientDisk` under `.on`) | fixed |
| D239 | low | B | `.../test_D239_cancellingATurnDuringItsLazyLoadDoesNotPoisonLaterSends` | no (B6-20 passes) | covered by C2-m02-query-service-06 and report #19 |
| D240 | low | B | `.../test_D240_aGenerationFailureKeepsHeldTextAndTheExchange` | yes (`"Step "` for `"Step [1 of 3"`; history empty) | fixed |
| D241 | low | B | `.../test_D241_aTurnCutByTheServiceEndsWithInterrupted`; `Findings_TwoLens_ChatModelTests/test_D241_aMemoryWarningMidAnswerIsReportedAsInterrupted` | yes (`CancellationError`; `lastError` nil) | fixed |
| D242 | low | B | `.../test_D242_aTurnWaitingForADownloadCanBeCancelled` | no (B6-12 passes) | covered by report #19 (C1-s05-chat-12) |
| D243 | low | B | `.../test_D243_droppingTheFacadeReleasesServicesProviderAndRuntime` | no (B6-11 passes) | covered by C2-m02-query-service-15 |
| D244 | low | B | `Findings_TwoLens_ChatModelTests/test_D244_aReleasedModelEndsItsSessionAndRacingFirstSendsLeaveOne` | yes (3 sessions open after release; 5 after two racing first sends) | fixed |

After the fixes (load avg 3.7-42): `swift test --filter 'Findings_TwoLens_ChatTests|Findings_TwoLens_ChatModelTests'` ->
all 23 methods `passed`; `Findings_TwoLens_ChatTests` `Executed 19 tests, with 0 failures (0 unexpected) in 20.630 seconds`,
`Findings_TwoLens_ChatModelTests` 4 tests, 0 failures (D37 4.4 s, D70, D241, D244). `test_D165_anInfiniteIdleUnloadMeansNever`
`passed (0.409 seconds)` where it had killed the process.

Whole targets after the fixes (load avg 3.7-30): `swift test --filter ZTronSearchEngineTests` ->
`Executed 311 tests, with 18 tests skipped and 0 failures (0 unexpected) in 277.958 (277.989) seconds` (the 18 skips are the
pre-existing device-only performance cases); `swift test --filter ZTronSearchEngineUITests` -> `Executed 68 tests, with 0
failures (0 unexpected) in 12.609 (12.616) seconds`; `swift test --filter ZTronSearchFixturesTests` -> `Executed 68 tests,
with 1 test skipped and 0 failures (0 unexpected) in 31.821 (31.830) seconds`. `swift build --build-tests`: no warning.

Thread Sanitizer (load avg 8-30), `swift test --sanitize=thread --filter 'Findings_TwoLens_ChatTests|Findings_TwoLens_ChatModelTests|Findings_ChatTests|Findings_ChatModelTests'`,
a full sanitized rebuild: core bundle `Executed 32 tests, with 0 failures (0 unexpected) in 29.918 seconds` (13 + 19), UI
bundle `Executed 7 tests, with 0 failures (0 unexpected) in 5.922 seconds` (3 + 4), and no `WARNING: ThreadSanitizer` in the log.

Adapters (load avg 3.7-21, after the fixes; both recompiled the changed core module, checked by the module's timestamp):
`cd Adapters/ZTronSearchEngineAssetKit && ZTRON_ASSETKIT_PATH=/Users/admin/Documents/ZTronAssetKit swift build` ->
`Build complete! (3,95 s)`, no diagnostics; `cd Adapters/ZTronSearchEngineMLX && swift build` -> `Build complete! (4,04 s)`,
the only line besides the usual mlx-swift Metal header warnings being SwiftPM's own
`warning: missing creator for mutated node: (.../mlx-swift_Cmlx.bundle/Contents/MacOS)`, a build-system note about
mlx-swift's resource bundle, not from our sources.

## New code, entry by entry

### D14: a prepare during the unwind of a cancelled preparation

**Before** (load avg 8-40): `test_D14_...` failed on both paths:

```
Findings_TwoLens_ChatTests.swift:428: XCTAssertTrue failed - the prepare that joined a dying preparation must still end with the weights loaded: [.loading, .ready]
Findings_TwoLens_ChatTests.swift:430: XCTAssertEqual failed: ("1") is not equal to ("2") - the overtaken load was released and a fresh one served the new prepare
Findings_TwoLens_ChatTests.swift:440: XCTAssertEqual failed: ("Optional(.downloading(bytes: 300, of: 1000))") is not equal to ("Optional(.ready)") - cancel then prepare at once: the download resumes and the stream ends on ready
Findings_TwoLens_ChatTests.swift:442: XCTAssertEqual failed: ("[0]") is not equal to ("[0, 300]")
```

On this branch nothing cancels a preparation but `cancelPreparation()`, `unload()` during a load and `deinit`, so the
report's race (removeObserver cancelling and a re-prepare attaching) was already gone (B6-22: 0 of 40 stranded, A14-C:
0 of 10). What remained is the same shape through the explicit API: a `prepare()` that lands while the cancelled
preparation unwinds attached to it, got no terminal state on the fetch path, and on the load path was told `.ready` (on
disk) without the weights being loaded.

**Steps.**
1. `ChatService.swift`: a `pendingRestart: DownloadPolicy?`. In `prepare()`, when the running preparation `isCancelled`,
   register the observer and remember the policy (first one wins) instead of yielding the dying preparation's readiness.
2. `runPreparation`'s `defer`: after clearing `preparation`, if a restart is pending and observers remain, start a new
   preparation under that policy and keep the observers for it; otherwise finish them as before. Preparation waiters are
   resumed either way; `awaitPreparation` loops while a preparation exists, so a waiting turn waits for the restart.
3. Test: deterministic on the load path with the fake's `setLoadIgnoresCancellation(true)` (a load that cannot be
   aborted unwinds for 0.3 s, as MLX's does); on the fetch path `cancelPreparation()` then `prepare()` at once, which
   attached to the dying preparation in the run above.

**Files:** `Sources/ZTronSearchEngine/Chat/ChatService.swift`, `Sources/ZTronSearchFixtures/FakeChatBoundaries.swift`.

### D165: `idleUnload = .infinity` means never

**Before:** the test process crashed (`xctest ... exited with unexpected signal code 5`; the probe printed
`Fatal error: Double value cannot be converted to UInt64 because it is either infinite or NaN`).

**Steps.**
1. `ChatService.armIdleTimer`: `guard idle.isFinite, idle > 0, idle * 1_000_000_000 <= Double(Int64.max)` before the
   conversion; anything else means never.
2. `ChatBoundary.swift`, `ChatConfiguration.idleUnload` doc: zero, negative or `.infinity` means never.
3. Test: `.infinity` and `1e12` both prepare, answer a message and never unload.

**Files:** `ChatService.swift`, `ChatBoundary.swift`.

### D43 (core side): the memory floor is compared in whole gigabytes

**Before:** `gate()` answered `.unavailable(.device)` for a device reporting 5,928,000,000 bytes (a 6 GB iPhone, scaled
from the 4 GB fixture of `RerankCalibrationGateTests`, 3,952,000,000 bytes) against the 6 x 1024^3 floor.

**Steps.**
1. `ChatService.gateFailure`: compare `ChatDeviceProfile.wholeGigabytes(device.physicalMemory)` with
   `wholeGigabytes(descriptor.minimumPhysicalMemory)`, rounding to the nearest gigabyte as `RerankCalibrationGate.wholeGigabytes`
   does. A 6 GiB floor now admits anything reported above 5.5 GiB; a 4 GB device (3.68 GiB, rounds to 4) stays refused.
2. `ChatBoundary.swift`, `LanguageModelDescriptor.minimumPhysicalMemory` doc: compared in whole gigabytes.
3. The MLX adapter's floor (`MLXLanguageModel.minimumPhysicalMemory = 6 x 1024^3`) needs no change for this; the adapter
   owner may still prefer a measured byte value. Not executed on a real 6 GB device (none here), as the report says.

**Files:** `ChatService.swift`, `ChatBoundary.swift`.

### D70: the download size before the first fetch

**Before:** the A11 probe listed everything the model publishes in the consent state and found nothing carrying
`asset.totalBytes`.

**Steps.**
1. `ChatService.swift`: `public nonisolated var asset: ModelAsset` (the descriptor's asset; `totalBytes` is the size).
2. `ZTronChatModel.swift`: `public let downloadSize: Int64?`, `chat?.asset.totalBytes` at init, `nil` without a service.
   A constant, since the asset never changes for a model; the readiness card reads it with `readiness`.

**Files:** `ChatService.swift`, `ZTronChatModel.swift`.

### D74: bunched deltas measure no decode rate

**Before:** `Findings_TwoLens_ChatTests.swift:560: XCTAssertNotEqual failed: ("Optional(.ready)") is equal to ("Optional(.ready)") - 64 tokens in one delta give no decode window`,
`:562: ["chat-calibration|...": true]`. C1-s05-chat-09 had required two *generated* tokens, but `.usage` may report 64
for a single delta: the rate was then 63 tokens over microseconds.

**Steps.**
1. `ChatService.calibrate`: a verdict also needs at least two deltas (`pieces >= 2`); otherwise the run is
   inconclusive, nothing persisted, retryable `.unavailable(.loadFailed)`.
2. `FakeLanguageModel.setReportedGeneratedTokens(_:)` to script a runtime that reports more tokens than deltas.
3. The probe's one-token case asserted the non-retryable `.unavailable(.device)`; this branch answers the retryable
   `.loadFailed` on purpose (section 10 of the first report: an unmeasured device is not a measured failure), and the
   D-test asserts "not ready, nothing persisted, retryable".

**Files:** `ChatService.swift`, `FakeChatBoundaries.swift`.

### D77 and D78: the disk criterion runs after a failed availability, and `.on` skips it

**Before:** D77 `("1") is not equal to ("0") - a download started with 1 byte free` for a provider reporting
`.failed(.offline)`; D78 `.unavailable(.insufficientDisk)` under `.on` with 1 byte free.

**Steps.**
1. `ChatService.runPreparation`: the check runs for every availability that starts a download (`.missing` and
   `.failed`), not when a running fetch is only attached to (`.downloading`), and only under `.auto`: the spec lists free
   disk among the gate's criteria and says `.on` and `.off` override the gate.
2. `ChatBoundary.swift`, `ChatAvailability.on` doc: OS, memory, free disk and calibration alike.
3. `FakeModelAssetProvider.setAvailabilityOverride(_:)` to report `.failed(.offline)`.
4. Existing tests moved to `.auto`, where the disk criterion now lives: `ChatTests.testFreeDiskMustBeTwiceTheAssetBeforeADownloadStarts`
   and `Findings_ChatTests.test_C1_s05_chat_11_hugeByteCountsNeverTrap` (same assertions, the gate they test is the
   `.auto` gate).

**Files:** `ChatService.swift`, `ChatBoundary.swift`, `FakeChatBoundaries.swift`, `ChatTests.swift`, `Findings_ChatTests.swift`.

### D240: a generation failure keeps the held text and the exchange

**Before:** `("Step ") is not equal to ("Step [1 of 3") - generated text must not vanish`; `("[]") is not equal to ("[user, assistant]")`.

**Steps.**
1. `ChatService.runTurn`, the generic catch: `forward(parser.finish())` and `remember()` before throwing
   `generationFailed`, as the success and cancellation paths do.

**Files:** `ChatService.swift`.

### D241: a turn the service cuts short ends with `ChatError.interrupted`

**Before:** core `("nil") is not equal to ("Optional(ChatError.interrupted)") - cut by unload(): Optional(Swift.CancellationError())`
and the same for the memory warning; UI `lastError` nil after the warning.

**Steps.**
1. `ChatService.swift`: `ChatError.interrupted` (documented: the service unloaded the model while the turn ran; what was
   generated stays; a host cancel stays `CancellationError`).
2. `Session.interruptedTurn`; `unload()` marks the turn in flight of every session before cancelling its task.
3. `send()`'s task maps a `CancellationError` of a marked turn to `.interrupted` (`ending(of:in:)`), once.
4. `ZTronChatModel` already sets `lastError` for any `ChatError`, so the UI needed no change beyond the case.
5. Compatibility: a new case of a public enum. No adapter and no code in this repository switches exhaustively over
   `ChatError` (the UI uses `if case`); a host that does will get a compile error naming the new case, which is the
   one non-defaulted addition of this round and is listed under "Boundary changes".

**Files:** `ChatService.swift`.

### D244: a released model ends its session; racing first sends leave one

**Before:** `a discarded model's session is ended; sessions still open: 3`; `racing first sends left 5 sessions open`.

**Steps.**
1. `ZTronChatModel.deinit`: `Task { await chat.endSession(session) }` for the session the model created.
2. `sessionID(in:)`: the loser of two racing first sends ends the session it created and uses the winner's.
3. `ChatService.sessionCount` (public, additive) and `ZTronChatModel.sessionID` (internal) make the count observable.

**Files:** `ZTronChatModel.swift`, `ChatService.swift`.

### Noted, not chased

- `Probe_find_B6_CitationTests.testProbe_find_B6_otherRenderableIDsTheParserCannotReadBack` (ids containing `]` or `[`,
  edge whitespace, or longer than 158 characters) fails on the branch and is not one of the 20 entries. Such ids cannot be
  written as `[kind:id]` and read back by any bracket grammar; the parser now reports `[tip:a]b]` as `.unknown("a")` plus
  text, trims edge whitespace, and abandons brackets longer than 160 characters. If an entry exists for it, the fix belongs
  with the id strategies (escape or forbid these characters in `.verbatim`/`.prefixed` ids), not the parser alone.

## Boundary changes of this round

| change | kind | compatibility |
|---|---|---|
| `ChatError.interrupted` | new enum case | source-compatible for `if case`/`catch` users; an exhaustive `switch` over `ChatError` in a host gets a compile error naming the case. No adapter uses `ChatError`. |
| `ChatService.asset: ModelAsset` (nonisolated) | new public property | additive |
| `ChatService.sessionCount: Int` | new public property | additive |
| `ZTronChatModel.downloadSize: Int64?` | new public constant | additive |
| `LanguageModelDescriptor.minimumPhysicalMemory` | same signature; now compared in whole gigabytes by the gate | a 6 GiB floor admits devices reporting more than 5.5 GiB; adapters compile unchanged |
| `ChatAvailability.on` | same; the disk criterion is now skipped with the rest of the gate | documented |
| `ChatConfiguration.idleUnload` | same; `.infinity`, zero and negatives mean never | documented |
| `FakeLanguageModel.setLoadIgnoresCancellation`, `setReportedGeneratedTokens`; `FakeModelAssetProvider.setAvailabilityOverride` | new fixture hooks | additive |

`ModelAssetProviding`, `LocalLanguageModel`, `ChatTemplateOverhead.conservative` and every initializer are unchanged.

# Grounding instructions against the real model (D47 / C1-s06-quality-03)

The MLX owner's `Findings_MLXTests.test_D47_groundedAnswersGoldenSetAgainstTheRealModel` (recipe in
`Verification/fixes/mlx.md`, section 5) runs the hundred questions through the real Qwen3-1.7B-4bit, greedy and seeded,
so every run is reproducible and a change to core's grounding instructions is measured against the same answers. Command,
from `Adapters/ZTronSearchEngineMLX`:

```
ZTRON_QWEN3_DIR=/Users/admin/Documents/ZTronModels/Qwen3-1.7B-4bit ZTRON_RUN_GOLDEN_SET=1 swift test --filter Findings_MLXTests/test_D47_groundedAnswersGoldenSetAgainstTheRealModel
```

Retrieval put the expected item in front of the model for every covered question (no wrong citation in any run), so the
lever is the system prompt that `PromptAssembler` builds: the grounding instructions (`PromptAssembler.groundingInstructions`
in `Sources/ZTronSearchEngine/Chat/CitationParser.swift`) ahead of the `Sources:` block. Rules kept through every
iteration: no question text and no answer of the golden set in the instructions (the one-shot example has its own
invented source, question and answer, phrased unlike the set's five templates); the fake-based
`Findings_ChatTests.test_C1_s06_quality_03_…` passes after every change; the prompt stays inside the assembler's budget
(the small-window tests of `ChatTests` and `Findings_ChatTests`, 400-token window, are the tightest check); the
`Sources:` block is untouched so `GroundedOracle` and the source tests keep reading it.

| iteration | instructions | cite a correct source (target >= 90%) | decline when uncovered (target >= 80%) | unknown citations dropped (target 100%) | run |
|---|---|---|---|---|---|
| 0 (baseline, merged branch) | the original three sentences: answer only from the sources; cite as `[kind:id]` exactly as written; say when the sources do not cover the question | 49/80 = 61.3% (31 right in substance, no marker) | 15/20 = 75.0% (5 answered from the model's own knowledge) | 100% (none written) | 184 s, load 45-202 |
| 1 | three rules, then a one-shot example: (a) answer only from the sources, never from your own knowledge, not even for simple facts; (b) every sentence that uses a source ends with that source's marker, the `[kind:id]` at the start of its line, copied exactly; (c) if no source covers the question, reply only "The sources do not cover this question."; example with an invented source `[tool:example-tool-1] Lamp Finder, A small utility that finds and polishes lamps.`, a cited answer ("Yes, the Lamp Finder polishes lamps [tool:example-tool-1].") and a decline for an unrelated question | **79/80 = 98.8%** (the one miss, covered-030, cited `gold-tip-013` instead of `gold-tip-066`: a neighbouring tip, not a missing marker) | **20/20 = 100%** (every uncovered answer is the fixed sentence) | 100% (none written) | 132 s, load 27-70; `test_D47` passed |

Iteration 1 met the three targets, so the iteration stopped there (the brief: stop when the targets are met). The one
remaining miss is a wrong neighbour, not a missing marker, and chasing it with wording would be tuning to one question.
No run got worse; the baseline is kept for comparison. The 1.7B model does reach the 90% target under greedy decoding once
the marker rule is explicit and shown once.

What changed in the prompt and why it mattered:

- The 31 uncited answers of the baseline named the right item and its facts: the model treated `[kind:id]` as metadata
  it could drop. The rule "every sentence that uses a source ends with that source's marker, copied exactly from the
  start of its line" plus the example of such a sentence made it copy the marker (98.8%); it still never cited a source
  it did not use (0 unknown, 1 neighbour).
- The five baseline answers from the model's own knowledge (boiling point, miles to kilometres, boiling an egg, plural of
  octopus, the printing press) stopped with "never from your own knowledge, not even for simple facts" and the fixed
  decline sentence, which also makes the decline unambiguous for the harness ("do not cover").
- Budget: the instructions grew from 36 to about 100 words (roughly 130 tokens of a 3,520-token default budget). The
  tightest tests, `ChatTests.testHistoryIsTrimmedOldestFirstAndThePromptNeverExceedsTheWindow` and
  `Findings_ChatTests.test_C1_s05_chat_05` (400-token window, 236 for the prompt), still pass with their trimming
  assertions, as does `testAMessageThatCannotFitIsRefusedRatherThanTrimmed`; `test_C1_s06_quality_03` (fake oracle) stays
  at 80/80, 20/20, 25 unknown written and 0 leaked, since the `Sources:` block is unchanged and the example block's heading
  is "Example sources:" (the oracle and the source tests split on `Sources:\n`).
- Nothing from the golden set is in the instructions: the example source, question and answer are invented and phrased
  unlike the set's five templates; the example marker's id (`example-tool-1`) is not an item, so copying it verbatim
  would be dropped as an unknown citation rather than scored.

Root-package proof after the change (load avg 8-48; the branch now carries every module's fixes after
`git merge --no-edit findings-fixes`, a fast-forward):

- Chat tests first: `swift test --filter 'ChatTests|Findings_ChatTests|Findings_TwoLens_ChatTests'` -> `Executed 65 tests,
  with 0 failures (0 unexpected) in 26.285 seconds`, with `CHAT GOLDEN SET: ... 80/80 ... 20/20 ... 25 written, 0 leaked`.
- `swift test --filter ZTronSearchEngineTests` -> `Executed 415 tests, with 31 tests skipped and 1 failure (0 unexpected) in
  289.181 seconds`. The failure lines are not in the chat layer and do not stem from this change:
  `SearchContextTests.testCreatingAndReleasingContextsDoesNotGrowMemory` ("grew 6865112 bytes" over 1,000 context cycles
  during the full run; it `passed (4.509 seconds)` when run alone at load 8, a load-sensitive memory measurement of the
  search-service owner's area, no chat involved) and the test-gates owner's expected-failure probe
  `Findings_GatesTests.BudgetGateProbe.knownGapThatIsMet` ("Expected failure 'known gap: a known gap, now met' but none
  recorded", `PerformanceTests.swift:1098`, their strict-waiver helper's own probe).
- `swift test --filter ZTronSearchEngineUITests` -> `Executed 117 tests, with 1 test skipped and 1 failure (0 unexpected) in
  27.125 seconds`. The failure is `LintTests.testNothingBlocksTheCooperativePool`, which names
  `SearchService+Context.swift:877, :903, :906` (`DispatchGroup`, the text-index owner's parallel chunked builds);
  `Verification/fixes/text-index.md` (line 659) records that this lint fails on the merged baseline itself. My files contain
  no blocking call, and the lint blanks string literals, so the instructions cannot trigger it.
- `swift test --filter ZTronSearchFixturesTests` -> `Executed 68 tests, with 1 test skipped and 0 failures (0 unexpected) in
  21.980 seconds`.
- Build warnings: the only ones in the merged tree are two `onChange(of:perform:)` deprecations in the UI owner's
  `Tests/ZTronSearchEngineUITests/Findings_UITests.swift:78-79`, not mine; none from the chat files.
- Adapters: the MLX adapter compiled and ran against this change in iteration 1 (`test_D47` passed); AssetKit
  `ZTRON_ASSETKIT_PATH=/Users/admin/Documents/ZTronAssetKit swift build` -> `Build complete! (14,56 s)`, no diagnostics.
