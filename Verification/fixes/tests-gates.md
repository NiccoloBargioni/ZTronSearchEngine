# Test-integrity fixes — tests, gates, fixtures and CI

Branch `worktree-agent-a0a622b5287f2f4b5`, based on `1473763` (`cee4620` plus the audit). Findings are
the ones assigned to the tests/gates owner in `Verification/REPORT.md`; ids as there and in
`cycle-1/SUMMARY.md` / `cycle-2/SUMMARY.md`. Protocol per finding: confirm, mutation check, step
design written before implementing, implement step by step, prove (fails under the mutation, passes
unmutated, whole debug suite, zero warnings, TSan for `ConcurrencyTests`, release suites touched).

Machine: Apple M3 (Mac15,5, 8 cores), Xcode 27.0 (27A266a), Swift 6.4. Other agents ran builds on the
same machine throughout; the load average sat between 120 and 720 while this work was done (see the
`uptime` lines next to every measurement). Every timing below is indicative, not a measurement of
the package's speed.

## Status table

Checkpoint 2026-11-19 16:35 (usage limit approaching; the debug test chain for ConcurrencyTests,
ZTronSearchFixturesTests and RelevanceTests and the release PerformanceTests run were still to
complete; see the per-finding sections for what is verified).

| finding | severity | test or file | mutation shown? | fix steps | fails under mutation now? | passes unmutated? | full suite | status |
|---|---|---|---|---|---|---|---|---|
| 1. Report #2 (C2-m06-01, C2-m01-01, C1-s06-02, C1-s01-04) | high | `PerformanceTests.check` -> `BudgetGate`; `Findings_GatesTests` | yes: observer saw 0 of 2 issues under the legacy waiver | 4/4 implemented | yes: scoped waiver lets the control through (1 of 1); strict waiver fails on a met gap (seen in the log; probe meta-test rebuilt, rerun pending) | meta-tests pass (16/17; the strict one rewritten) | pending | in progress: rerun meta-test, release run |
| 2. C2-m06-02, C2-m01-02 | high | README, ci.yml, known-gap texts | n.a. | 4/5 (release run left) | n.a. | n.a. | pending | in progress: release PERF lines to record |
| 3. Report #6 (C1-s03-10, C2-m02-10, C2-m06-04) | medium | `ConcurrencyTests` cancellation tests, `StubSemantic` | yes: stand-alone producer finishes 140 ms after the cancel while the exit timing passes | 6/6 implemented | by construction (producer observed: encode cancelled, no `nearest`, index actor free) | debug run in progress | pending | in progress: debug + TSan runs |
| 4. Report #12 (C1-s06-08, C2-m02-03, C2-m06-05) | medium | `ConcurrencyTests` stale test, `StubSemantic` gate | yes: old ledger counts 0 on a stale snapshot, new rule 1 | 4/4 implemented | catches `isCurrent` -> true; publish-time guard alone needs the hook (specified, test skipped) | debug run in progress | pending | in progress |
| 5. Report #15 (C1-s06-06, C2-m06-03) | medium | `PerformanceTests` semantic + reranked snapshot | n.a. (arithmetic on a release-only test) | 3/3 implemented | n.a. | release run pending | pending | in progress |
| 6. Report #13 (C1-s06-05, C2-m03-01, C2-m06-09, C2-m05-06) | medium | `PerformanceTests` memory tests, `PerformanceBudget` | n.a. | 4/4 implemented | n.a. | release run pending | pending | in progress |
| 7. Report #14 + C2-m05-12 (C1-s06-04, C2-m05-01, C2-m06-10) | medium | `adapter-tests.yml` | n.a. (CI) | 4/4 | n.a. | YAML parses; not runnable here | n.a. | fixed (unverified on a runner) |
| 8. Report #22 (C1-s06-09, C2-m06-07) | low | `RelevanceMetrics.precision`, `GoldenGates`, `RelevanceTests` | yes: all-empty outcome scored 1.0, now 0 | 4/4 implemented | yes (meta-test) | meta-test passes; relevance run in progress | pending | in progress |
| 9. C2-m06-08 | low | `SyntheticCorpus` hard negatives, `RelevanceTests` | yes: default titles carry no lexicon word; hard mode 16 vs 13 prefix queries with a distractor in the head (2,000 items) | 4/4 implemented, runs pending | n.a. | fixture meta-tests pass | pending | in progress: relevance runs with hard negatives |
| 10. C2-m06-11 | low | `HashingEmbeddingProvider`, `RelevanceTests` non-oracle | yes: hasher knows tokens not synonyms (meta-test) | 3/3 implemented, run pending | n.a. | meta-test passes | pending | in progress: non-oracle run |
| 11. C2-m06-12 | low | `withTimeout` (`ConcurrencyTests`) | yes: old guard still waiting 0.5 s after a 0.1 s timeout | 3/3 | yes: new guard returns nil for a lost continuation and a blocked thread | meta-tests pass | pending | fixed (full suite pending) |
| 12. C2-m06-13 | low | `ConcurrencyTests` cap test, `PerformanceTests` names | n.a. (reasoning: count == cap) | 3/4 (SearchContextTests not in scope) | n.a. | debug run in progress | pending | partial by scope |
| 13. C2-m06-06 | low | README load-sensitive list; release records | n.a. | README done; release run pending | n.a. | n.a. | pending | in progress |
| 14. C1-s06-07 | medium | `PerformanceTests` non-English + bigram sets | n.a. | 3/3 implemented | n.a. | release run pending | pending | in progress |
| 15. C2-m06-14 | low | README, ci.yml, parity.yml comments | n.a. | 3/3 | n.a. | n.a. | n.a. | fixed |
| 16. G2, F1/F2 | medium | `ReferenceDevice.calibrate`, workflows | n.a. | 3/3 (anchor figure to confirm from the release run) | n.a. | meta-test passes | pending | in progress |

## Findings

Each section: confirmation, mutation check, the step design as written before implementing, then the
outputs after. Steps are about five minutes of work each.

### 1. Report #2 — `check()` issues an unscoped `XCTExpectFailure` (C2-m06-tests-gates-01, C2-m01-text-index-01, C1-s06-quality-02, C1-s01-contracts-04)

Confirmed at `1473763`: `PerformanceTests.swift:77-81` calls `XCTExpectFailure(knownGap)` with no
closure, only when `measured > allowed`. The waiver covers every later issue of the test method
(`:327` after `:323-326`, `:535` after `:534`), and the strict option can never fire.

Design:
1. `Findings_GatesTests.swift`: a hidden probe test case (`defaultTestSuite` overridden to an empty
   suite, so the normal run never schedules it) that is driven programmatically with `run()`. Probe
   body A reproduces the old `check()` verbatim: a known-gap miss, then an always-failing control
   assertion. Meta-test: the probe run *succeeds* with zero failures although it contains the control
   failure. That is the mutation witness, kept as a passing test. Check: the meta-test passes.
2. `PerformanceTests.swift`: move the budget verdict into an internal `BudgetGate.assert(...)` helper
   (same file, same target) that `check()` calls, so the probe exercises the real code instead of a
   copy. In it, when a `knownGap` is given the waiver is the closure form
   `XCTExpectFailure(knownGap, options: strict) { XCTAssertLessThanOrEqual(...) }`, issued whether
   or not the budget is missed; without a `knownGap` the assertion is plain. Why: the closure scopes the
   waiver to that one assertion, and strictness makes a gap that closes fail the test with "expected
   failure did not occur", which is the signal to remove the waiver. Check: `swift build`, zero
   warnings.
3. Meta-tests on the real helper: probe body B (known-gap miss, then the control) must *fail* with
   exactly one failure, the control; probe body C (known gap, measurement within budget) must fail
   (strict). Check: both pass.
4. Fix the comment at the call site and the PERF line (mark known gaps). Check: release run (finding 2).

### 2. C2-m06-tests-gates-02, C2-m01-text-index-02 — missed budgets pass as expected failures; README and CI do not say so

Mutation: n.a. (documentation and CI). Checked: `README.md:205-210` says "hold every measurement
against its budget", `ci.yml:5-7` says "asserts each budget"; neither names a known gap.

Design:
1. After finding 1, run `swift test -c release -Xswiftc -enable-testing --filter PerformanceTests`
   once, with `uptime` before and after; keep every PERF line (section "Release measurements").
2. Known-gap texts in `PerformanceTests.swift`: name the measured ratio (skeptic's load-6 figures and
   this run's) so the waiver carries its evidence. The catalog-sized scan creation (8.2 vs 8.3 ms,
   borderline, within in half the runs) is asserted *without* a waiver: a strict waiver would fail
   every run in which it is met, and a plain assertion fails only when it is missed.
3. `README.md` gate section: a "Known gaps" list with budget, measured value, ratio and the load it
   was measured at; say they are strict, scoped waivers.
4. `ci.yml` header comment: the same, in two lines.
5. Hot spots from the PERF lines go into this report, not into the engine.

### 3. Report #6 — cancellation tests time the consumer's exit (C1-s03-engine-api-10, C2-m02-query-service-10, C2-m06-tests-gates-04)

Confirmed: `ConcurrencyTests.swift:34-47`, `:49-80`, `:119-140` time `await task.value` after
`task.cancel()`; `AsyncStream`'s iterator returns `nil` as soon as the iterating task is cancelled,
whatever the producer does. The engine mutation that no test catches: delete
`continuation.onTermination = { _ in task.cancel() }` (`SearchService.swift:293`). Not applied in
Sources (another owner); demonstrated with a stand-alone producer/consumer in the meta-test.

Design:
1. Meta-test (mutation witness): an `AsyncStream` whose producer sleeps 150 ms then yields, with no
   `onTermination`; the consumer is cancelled after 10 ms. Assert the consumer exits in under 10 ms
   *and* the producer still finishes its work after the cancel: the timing method the three tests use
   passes for a producer that keeps running. Check: passes.
2. `TestSupport.StubSemantic`: record when an encode was cancelled (`encodeCancellations`,
   `lastCancellationAt`) and when `nearest` was called. Additive.
3. `testCancellingTheConsumerCancelsTheProducerThroughOnTermination`: encode delay 250 ms; cancel the
   consumer while the stub is encoding; assert the stub's sleep was cancelled within 10 ms of the
   consumer's cancel (spec 15.4), and after the delay plus a margin `encodeCalls == 1`,
   `nearestCalls == 0` (the producer did not go on). Under the onTermination mutation the encode sleeps
   out and `nearest` is called: both assertions fail.
4. `testCancellationBeforeTheSearchStarts`: with a `StubSemantic` attached and a 300 ms lexical
   debounce, cancel during the debounce, wait the debounce out plus a margin, assert `encodeCalls == 0`:
   a producer whose sleep was not cancelled would wake, search and encode. Keep the consumer-exit check.
5. `testCancellationDuringTheIndexSearchIsHonouredAtTheNextCheckpoint`: after the cancel, time an
   actor hop to the `LexicalIndex` (`await index.count`): the scoring loop holds the index actor
   synchronously until its next `Task.checkCancellation()` throws, so the hop measures how long the
   producer kept working after the cancel. Assert the spec's 10 ms on the p95 of 40 attempts where the
   measurement supports it (decided from the TSan/debug numbers; the test name says the proxy).
   Under the onTermination mutation the hop waits for the whole search.
6. Prove: debug run, TSan run of `ConcurrencyTests`.

### 4. Report #12 — the randomized stale-snapshot test cannot detect a stale snapshot (C1-s06-quality-08, C2-m02-query-service-03, C2-m06-tests-gates-05)

Confirmed: the `Ledger` (`:172-177`) compares a snapshot with its own stream's query and first
generation only. A snapshot of generation g delivered after generation g+1 was issued satisfies both.

Design:
1. Meta-test (mutation witness): a model of the old `Ledger` fed the sequence "stream g publishes
   lexical; query g+1 issued; stream g publishes semantic (stale)": `mismatched == 0`. The new rule
   (every delivered snapshot's generation equals the latest generation the consumer requested) flags
   it. The engine mutation it stands for: `isCurrent(_:)` returning `true` (the cancellation check and
   the generation check gone).
2. `StubSemantic`: a gate mode (`setGated(true)` / `release()`): `encodeQuery` parks on a continuation
   until released, throwing `CancellationError` if cancelled meanwhile. Deterministic parking, no sleeps.
3. Rewrite `testNoStaleSnapshotsOverRandomizedQuerySequences`: one consumer task issues the 10,000
   randomized queries (seeded) and reads every stream with an iterator. Per step: read the lexical
   snapshot, check its generation against `service.generation` (the latest requested; `@testable`),
   then at random either release the gate and read the semantic snapshot (checked the same way), or
   issue the next query while the old producer is parked, release the old gate, and assert the old
   iterator yields `nil`: a late snapshot of the superseded query would be produced here if the engine
   let it through. Keep the consistency checks (query equality, generations grow, last query final).
4. What this cannot see: a stale emission inside `publish()`'s `await describe(...)` window with only
   the publish-time guard removed (the skeptic's mutant); the task is already cancelled there, so the
   stream is parked nowhere a test can reach. The exact oracle needs a hook: specified under "Needs a
   hook in Sources", with a disabled test (`XCTSkip`) written against it.

### 5. Report #15 — semantic-snapshot latency holds an unscaled 20 ms residual; no 750 ms test (C1-s06-quality-06, C2-m06-tests-gates-03)

Confirmed: `PerformanceTests.swift:270-273` holds `total - 0.300 - lastEncoding` to 20 ms unscaled
(the debounce timer's overshoot included) and never asserts the 500 ms total;
`PerformanceBudget.rerankedSnapshot` is used by no test.

Design:
1. `TimedSemantic`: record encode start and end and the `nearest` duration per query.
2. `testSemanticSnapshotAfterTheTypingPause`: components per query: pre-encode (300 ms debounce plus
   timer overshoot), encode (180 ms sleep), post-encode (the engine's work after the encoder answers,
   the fake's brute-force `nearest` included). Assert p95(total) <= 500 ms (the spec's row, wall-clock)
   and p95(post-encode) <= scaled(20 ms); print the overshoot so a reader sees it.
3. New `testRerankedSnapshotAfterTheTypingPause`: `StubReranker` sleeping the 250 ms rerank budget,
   `reranking: .on`, default profile (topN 16). Assert p95(total) <= 750 ms and the engine share
   (total minus pre-encode, encode and rerank) <= scaled(20 ms).
4. Mutation: a 6x engine regression inside 20 ms passed before (skeptic); now scaled(20 ms) = 3.3 ms
   here. Shown by arithmetic in the meta-test on the recorded components? No: shown by the release run's
   printed components against the new bounds (release-only test).

### 6. Report #13 — the resident-memory budgets of 15.2 are not asserted (C1-s06-quality-05, C2-m03-semantic-01, C2-m06-tests-gates-09, C2-m05-adapters-06)

Design:
1. `ReferenceDevice.swift`: `PerformanceBudget.steadyStateBytes` (110 MB), `semanticQueryPeakBytes`
   (200 MB), `rerankedQueryPeakBytes` (320 MB), `modelReload` (0.8 s).
2. `testSteadyStateWithModelsUnloaded`: (a) the memory-mapped configuration the spec prescribes: index
   file written, footprint baseline, load, run the golden set, footprint delta <= 110 MB; (b) the
   in-memory quick-start configuration: heap retained after indexing 100k items (already measured by
   `Reference`) against 110 MB, with a strict scoped known-gap waiver carrying the measured number if
   it is over (125 MB in the skeptic's run).
3. `testPeakResidentMemoryDuringASemanticQuery` / `...DuringARerankedQuery`: a 1 ms footprint sampler
   while 12 queries run against the 100k service with `StubSemantic` / `StubReranker`; peak delta over
   the pre-query footprint <= 200 MB / 320 MB. The model rows (80/60 MB) are absent from these numbers
   and the PERF line says so.
4. Report: the 15.1 and 15.2 rows that still have no assertion and why.

### 7. Report #14 and C2-m05-adapters-12 — 15.9 over real SQLite never runs in CI; AssetKit tests run in no workflow (C1-s06-quality-04, C2-m05-adapters-01, C2-m06-tests-gates-10)

Mutation: n.a. (CI). Checked: `adapter-tests.yml` runs `swift test` and `--sanitize=thread` only
(debug); no workflow names `ZTronSearchEngineAssetKit`.

Design:
1. SQLite job: add `swift test -c release -Xswiftc -enable-testing --filter DatabaseTargetsTests`.
2. New job `assetkit-adapter`: check out this repository and `NiccoloBargioni/ZTronAssetKit`
   (remote of the local checkout; branch `feature/asset-kit`, the one the local checkout tracks) as
   siblings under the workspace, set `ZTRON_ASSETKIT_PATH`, run `swift test` in the adapter.
   The adapter's manifest is tools 6.3, so the job needs a Swift 6.3+ Xcode.
3. `paths:` filters: add `Adapters/ZTronSearchEngineAssetKit/**`.
4. Validate with ruby's YAML (PyYAML is not installed here).

### 8. Report #22 — filter/kind precision passes on empty lists (C1-s06-quality-09, C2-m06-tests-gates-07)

Design:
1. Meta-test (mutation witness): the old formula, `precision([]) == 1`, scores an all-empty outcome
   1.0 for the class; the fixed gate scores it 0.
2. `RelevanceMetrics.precision` returns `Double?`: `nil` (undefined) on an empty list. Update the
   fixture test that asserted `1`.
3. `GoldenGates.gatedValue(.filterAndKind)`: an empty list for a query with judged relevant items is
   0 (recall); otherwise precision.
4. `RelevanceTests.testNoHitEverViolatesAHardConstraint`: an empty list for a judged constrained query
   fails.

### 9. C2-m06-tests-gates-08 — distractors never compete at title level

Design:
1. `SyntheticCorpus(seed:count:hardNegatives:)`: in hard-negative mode every distractor's title carries
   one anchor, either a lexicon lemma (a word of golden titles) or a typo neighbour of one (one
   substitution past the third letter, checked not to be a lexicon form), and bodies may hold one
   lexicon word inside the embedded window. At most one concept reaches a hard negative's vector, so
   none is relevant by the golden set's own rule (two shared title concepts). Default mode unchanged
   byte for byte (pinned checksums).
2. Fixture meta-tests: in hard mode most titles carry an anchor, no title equals a golden title, no
   embedded composition mentions two concepts; in default mode no title carries a lexicon word.
3. `RelevanceTests.Evaluation`: `ZTRON_HARD_NEGATIVES=1` selects the mode; RELEVANCE lines name it.
4. Run with and without, debug (5,000) and release (100,000); report before/after. A gate that fails
   with hard negatives stays failing in that mode and is described.

### 10. C2-m06-tests-gates-11 — gates reached only with oracle fakes

Design:
1. `HashingEmbeddingProvider` (fixtures): feature hashing of folded Latin tokens and Japanese character
   bigrams into unit vectors; no lexicon. A `FakeEmbedding` protocol shared with
   `FakeEmbeddingProvider`; `FakeSemanticSearcher.init(embedding:)` added, `init(provider:)` kept.
2. `RelevanceTests`: a non-oracle evaluation (hashing embedding, token-overlap reranker through
   `FakeReranker.setScoring`) that prints the RELEVANCE lines and asserts what must hold without a
   model (exact title, typo, localized title, filter/kind) and what must *not* hold without one
   (paraphrase and cross-language recall below their gates: if a token hasher passed them, the gates
   would be measuring lexical leakage, not semantics).
3. README: mark the gates that are meaningful only with a real model.

### 11. C2-m06-tests-gates-12 — `withTimeout` cannot time out

Design:
1. Meta-test (mutation witness): the old `withTaskGroup` guard around a never-resumed continuation
   has not returned 0.5 s after a 0.1 s timeout.
2. Rewrite `withTimeout`: `withCheckedContinuation`, two unstructured tasks (work, timer) racing to a
   once-only resume; the loser is cancelled; a hung operation is abandoned, not awaited.
3. Meta-tests of the guard: returns `nil` on time for a never-resumed continuation and for a blocked
   thread (a semaphore, signalled afterwards so the pool thread is released), returns the value for a
   quick operation.

### 12. C2-m06-tests-gates-13 — proxies that cannot fail

Design, one by one:
1. `testAtMostTwoThousandLexicalCandidatesAreScored`: assert the engine's own candidate count equals
   the cap (2,000 with 6,000 matching documents; 50 under the tight limit): without a cap it would be
   6,000. Rename to say the cap is what is checked.
2. `PerformanceTests.testColdStartFromAMemoryMappedIndex`: the file is written just before each load,
   so the page cache is warm; rename the check "warm page cache" and say a cold load needs the device.
3. `PerformanceTests:143`: comment that it checks the configured default through the engine's count.
4. `SearchContextTests` (b) disk I/O by directory existence, (c) id reuse: not in this owner's files;
   listed as left.

### 13. C2-m06-tests-gates-06 — release suites fail under load

Design: run the release suites touched here with `uptime`, record what fails, and add a
"load-sensitive" note to the README naming the checks (15.9 upsert p95, context creation, RRF
fusion, scan creation, semantic/reranked totals).

### 14. C1-s06-quality-07 — latency timed on English queries only; bigram lookups untimed

Design:
1. `Reference.prepare(locale:)`: one indexed 100k service per locale, cached.
2. `testLatencyOfNonEnglishGoldenQueries`: for it, de, ja: stage p95s (lookup, fuzzy, scoring) and
   first-lexical-snapshot p95 against the same budgets.
3. `testLatencyOfBigramFallbackQueries`: queries that take the bigram path (two-character substrings
   of katakana titles of ja-localized distractors, on the ja engine); assert they do hit, time the
   first lexical snapshot against its budget. The engine does not accumulate `timings.lookup` for a
   bigram clause (`QueryPlanner.swift:158`), so the stage figure cannot be timed here: hook specified.

### 15. C2-m06-tests-gates-14 — README and CI comments the configuration does not keep

Mutation: n.a. Design: README baselines paragraph says how to record them (Release with
testability on a device; the class skips in Debug); `ci.yml` iOS matrix comment states what 15.5 and
18.6 are and what the runner offers; `parity.yml` "current beta" becomes "iOS 27.0".

### 16. Aging risks G2 and F1/F2

Design:
1. G2: `ReferenceDevice.calibration`: a fixed single-core micro-benchmark (best of five), an anchor
   figure for the machine the factor 6 was estimated on, the implied factor, printed once per release
   run ("PERF calibration ..."). The factor stays 6 unless `ZTRON_REFERENCE_SLOWDOWN` overrides it:
   the A9's time for the benchmark is unknown, so the ratio only says how far this machine is from the
   anchor machine. Limit explained in the report.
2. F2: pin `runs-on` to a named image and select a named Xcode in every job.
3. F1: the iOS 15.5 job checks `xcrun simctl list runtimes` first and fails with a clear
   `::error::` naming the missing runtime (not a skip); the parity matrix does the same per cell.
   Runner facts recorded from GitHub's image READMEs (fetched 2026-11-19).

## Outputs and results per finding

### CI and README findings (7, 13-README part, 15, 16): what was checked and changed

Mutation: n.a. for all four (configuration and documentation). What was checked, by reading:
- `adapter-tests.yml` at `1473763` ran `swift test` and `swift test --sanitize=thread` only, both
  debug, where `DatabaseTargetsTests.testSection159TargetsOverSQLite` throws `XCTSkip`
  (`Adapters/ZTronSearchEngineSQLite/Tests/ZTronSearchEngineSQLiteTests/DatabaseTargetsTests.swift:68-70`);
  no workflow named `ZTronSearchEngineAssetKit`.
- `README.md:205-210` said the performance tests "hold every measurement against its budget" and
  that the class "carries XCTClockMetric and XCTMemoryMetric baselines to record there" with no way
  given to run Release with testability on a device; `ci.yml:65-67` called `["15.5", "18.6"]` "the
  floor and the current release"; `parity.yml:10-12` called 27.0 "the current beta".
- All nine jobs ran on `macos-latest` with no Xcode pin.

Runner facts (GitHub `actions/runner-images`, fetched 2026-11-19, not guessed):
- Available macOS labels: `macos-latest` = macOS 26 arm64 (`macos-26`, `macos-26-xlarge`);
  `macos-latest-large` = macOS 26 x64; `macos-15` / `macos-15-xlarge` (arm64), `macos-15-large` /
  `macos-15-intel` (x64); `macos-14` retired on 2026-11-02; an `xcode-27` preview image (arm64).
- `macos-26` arm64 image 20261102.0473.1: macOS 26.7.2, Xcode 26.0.1, 26.1.1, 26.2, 26.3, 26.4.1,
  26.5 and 26.6 (default); iOS SDKs and simulator runtimes 26.0, 26.1, 26.2, 26.4, 26.5 only.
- `macos-15` arm64 image 20261104.0514.1: macOS 15.8.2, Xcode 16.0-16.4 (16.4 default) and
  26.0.1-26.3; iOS simulator runtimes 18.5, 18.6, 26.0, 26.1, 26.2.
- Policy: one Xcode major per macOS version, previous patch releases replaced when a new patch
  arrives, at most three major.minor simulator runtimes per platform.
- Consequence: no GitHub-hosted image has the iOS 15.5, 16.4 or 17.5 runtime; 18.6 exists on
  `macos-15` only; the iOS 15 floor and four of the five parity rows cannot run on GitHub-hosted
  runners at all.

Changes:
- `ci.yml`: header discloses the three known gaps and the load-sensitive checks (finding 2, 13);
  every job `runs-on: macos-26` with `sudo xcode-select -s /Applications/Xcode_26.6.app` (one env
  var `XCODE_APP` to change); the quality job prints `uptime` before and after, and gains the
  hard-negative relevance step and the non-oracle step (findings 9, 10); the iOS matrix is
  `["15.5", "26.5"]` with a runtime-check step that fails with `::error::` naming the missing runtime
  (15.5 is red on purpose, and says so); the stale "floor and current release" comment is replaced.
  Pinning to `Xcode_26.6.app` by path means the job fails loudly when GitHub replaces that patch
  release: that is the intended behaviour of a pin (change `XCODE_APP` deliberately), not drift.
- `adapter-tests.yml`: the SQLite job gains `swift test -c release -Xswiftc -enable-testing
  --filter DatabaseTargetsTests` between `uptime` prints; a new `assetkit-adapter` job checks out
  this repository and `NiccoloBargioni/ZTronAssetKit` (the `origin` of
  `/Users/admin/Documents/ZTronAssetKit`; branch `feature/asset-kit`, the one that checkout tracks)
  side by side under the workspace and runs `swift test` with `ZTRON_ASSETKIT_PATH`; the `paths:`
  filters include `Adapters/ZTronSearchEngineAssetKit/**`. The job notes that a private
  ZTronAssetKit needs a token with read access (the default token cannot reach it). The adapter and
  ZTronAssetKit declare tools version 6.3, so the job needs Swift 6.3+: Xcode 26.6 provides it and the
  Toolchain step prints the version. Not run here: no GitHub runner is available from this Mac.
- `parity.yml`: `macos-26` plus the Xcode selection in the jobs that build; the matrix gains the
  same runtime check per cell; the header says what the hosted images offer and that every cell
  fails at the check until a runner with those runtimes is attached.
- `README.md`: "Known gaps", "Load-sensitive checks", "Baselines on the device" (how to run
  Release with testability on a device), "Not asserted anywhere", the oracle/non-oracle and
  hard-negative paragraphs, and the two new commands.
- All three files parse (ruby `YAML.load_file`; PyYAML is not installed here).

## Needs a hook in Sources

Specified here for the owners of `Sources/ZTronSearchEngine/**`; the tests that need them are
written and skipped with the hook named in their `XCTSkip` message.

1. Publish-order oracle for the stale-snapshot property (finding 4;
   `Findings_GatesTests.test_report12_publishOrderOracle_needsADiagnosticHook`). Two debug
   diagnostics, reported through `reporter.debug(_:)` (logged in debug builds, always forwarded to
   the sink) on the service actor:
   - `SearchDiagnostic.searchAccepted(generation: UInt64)` in `SearchService.results(for:trigger:)`
     (`SearchService.swift:278-296`), right after `generation &+= 1`.
   - `SearchDiagnostic.snapshotPublished(generation: UInt64, phase: SearchPhase, isFinal: Bool)` in
     `run(_:lane:trigger:emit:)`'s nested `publish` (`SearchService.swift:377-384`), right before
     `emit(snapshot)`, for the interactive lane.
   Both run inside synchronous actor sections, so a `DiagnosticsRecorder` sink sees them in actor
   order; a `snapshotPublished` whose generation is not the latest `searchAccepted` is a stale
   publication, whatever the tasks' scheduling. This is the only way to catch the skeptic's mutant
   (the publish-time `isCurrent` guard removed while the task is already cancelled), which the
   rewritten randomized test cannot reach because that producer is parked nowhere a test controls.
   `SearchDiagnostic` is public and `Hashable`; adding cases is source-compatible for hosts that
   switch with `default`.
2. Bigram-clause lookup timing (finding 14; `PerformanceTests.testLatencyOfBigramFallbackQueries`,
   which times the end-to-end snapshot instead). `QueryPlanner.swift:150-159`: when the bigram
   fallback matches, `continue` runs before `timings.lookup += ...` (`:162`), so a bigram clause's
   exact, prefix and bigram lookups never reach `LexicalTimings.prefixLookup`. Accumulate the lookup
   time before the `continue` (or move the accumulation into a `defer` at the top of the clause
   loop). No test change needed afterwards: the existing stage checks will then include these
   clauses once the bigram query set is fed through `lexicalSearch` (the test prints a note until
   the figure is non-zero).

G2, the calibration: `ReferenceDevice.calibrate()` runs an 8-million-step xorshift/float mixing
loop five times (one core, no memory traffic) and reports the best time against
`anchorBenchmarkSeconds`, the factor in force and the factor the anchor implies for this machine
(`slowdown * anchor / measured`). The limit: the anchor is this M3's own time, so the ratio says how
far a machine is from the machine the estimate of 6 was made on, not from the iPhone 6s; it is
printed by the release run (`PERF calibration ...`) and by `Findings_GatesTests`, not applied.
Applying it needs one measurement of the same loop on an A9 to replace the anchor, after which the
implied factor is a measurement and `ReferenceDevice.slowdown` can read it. `ZTRON_REFERENCE_SLOWDOWN`
remains the manual override.
