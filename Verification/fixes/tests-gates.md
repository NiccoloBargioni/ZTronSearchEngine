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

### 1. Report #2: outputs

Mutation witness (`Findings_GatesTests.test_report02_mutation_theUnscopedWaiverExcusesEveryLaterAssertion`,
debug, passes): under an observing non-strict `XCTExpectFailure` the legacy `check()` shape
(known-gap miss, then `XCTFail("control ...")`) let **0 of 2** issues reach the observer: the
unscoped waiver absorbed both, as the log shows:
```
XCTExpectFailure: matcher accepted Assertion Failure at Findings_GatesTests.swift:21: XCTAssertLessThanOrEqual failed: ("2.0") is greater than ("1.0") - budget
XCTExpectFailure: matcher accepted Assertion Failure at Findings_GatesTests.swift:43: failed - control: an unrelated assertion after the gap ... Reason: (a known gap, missed)
```
Fixed helper (`BudgetGate.assert`), same shape: the observer received exactly
`["failed - control: an unrelated assertion after the gap"]` (the miss was the expected failure,
the control reached the test). Strictness, through the hidden `BudgetGateProbe` run by hand: a
known gap that is met records one issue of type `.unmatchedExpectedFailure`,
`Expected failure 'known gap: a known gap, now met' but none recorded`, and a missed known gap
records `[.assertionFailure]` with the probe run succeeding. Without a known gap a miss is a plain
failure and a pass records nothing. Run 2026-11-20 09:13 (debug, `.build-debug`):
`Executed 17 tests, with 1 test skipped and 0 failures`.

Release run (below): the three known gaps were recorded as expected failures and nothing after
them was excused: `XCTAssertLessThan(worstQuery, 0.25)` ran and passed (30.95 ms), and the
catalog-sized scan-query check failed on its own merits under load instead of being absorbed.

### 2. Known gaps disclosed: outputs

Release run 2026-11-20 09:11:49-09:12:48, load average 224 → 124 (other agents' builds; the
quiet-machine figures are the skeptic's, load about 6): rebuild 1,679.6 ms against 333.3 ms
allowed (5.0x under this load; 2.6x at load 6), upsert of new documents 0.059 ms (3.5x) and of
replaced documents 0.084 ms (4.9x) against 0.017 ms (3.0x and 3.9x at load 6), in-memory steady
state 124.3 MB against 110 MB (1.13x; load-independent). Hot spots the PERF lines show, for the
engine's owners: of the 0.059 ms per new document, 0.015 ms is `NLTokenizer` alone on 57-word
documents (a quarter); normalizing and interning the words and building each 100-document
segment are the rest; the rebuild re-indexes the 20,445 items that carry localizations. The
catalog-sized scan creation, now asserted without a waiver, read 44.6 ms under this load
(8.2 ms at load 6): load-sensitive, listed in the README.

### 3. Report #6: outputs

Mutation witness (`test_report06_mutation_consumerExitTimingPassesForAProducerThatKeepsRunning`,
passes): the stand-alone producer without `onTermination` finished its 150 ms of work more than
100 ms after the consumer was cancelled, while the consumer exited in under 100 ms with no element,
which is all the three tests asserted at `cee4620`. Strengthened tests, debug run 2026-11-20
09:13 (load about 120):
```
CANCEL during the index search (12 ms when left alone): index actor free after the cancel, median 0.40 ms, p95 5.02 ms, worst 5.12 ms; consumer exit worst 5.12 ms
CANCEL consumer cancel to the producer's encode being cancelled: best 0.04 ms, worst 0.09 ms over 5 attempts
```
Under the `onTermination` mutation the stub's encode would sleep its 250 ms out and `nearest`
would be called (asserted 0), and the index actor would stay busy for the rest of the search on
every attempt (median far above 10 ms). The 10 ms of 15.4 is asserted on the median hop latency
and on the best-of-five encode cancellation; the p95 and worst are printed.

In the whole-suite debug run (load 70-100) the producer-side figures held (median 0.73 ms, best
encode cancellation 0.03 ms) while the test failed once on the *old* consumer-exit bound
(`0.010 + full/4`): the consumer's exit took 87 ms once, which is the scheduler resuming a task
under load and says nothing about the engine (the point of the finding). That bound is now
printed, not asserted; the producer-side assertions carry the property. Under Thread Sanitizer
(search 104 ms when left alone, median hop 8.3 ms, consumer exit worst 46.7 ms) the 10 ms median
is reported rather than asserted (`TestSupport.isThreadSanitizerActive`, a `dlsym` of
`__tsan_init`): every hop is many times slower there, and the plain debug and release runs assert
it.

### 4. Report #12: outputs

Mutation witness (`test_report12_mutation_aStaleSnapshotPassedTheOldLedger`, passes): the old
ledger counted 0 mismatches on a sequence with a late snapshot of generation 7 delivered after
generation 8 was requested; the new rule counts 1. Rewritten randomized test: 0 stale snapshots
over 10,000 changes, about 5,500 of them typed over while the producer was parked at the gate,
the rest run to completion; one iteration failed on an over-specified assertion of mine (that
superseded producers are cancelled *at the gate*: the release usually wins the race against the
cancellation handler, so most leave the gate normally and are stopped by `isCurrent`), replaced by
a printed `STALE` line. The gate's first version could deadlock when a release or a wait reached
the wrong producer (two can be in flight); encodes are now addressed by ticket.

### 5. Report #15: outputs

Release run 2026-11-20 (load 124-224): semantic snapshot p95 total 504.5 ms against 500 ms
(**fails**, honestly: debounce overshoot p95 12.0 ms, encoder 196.8 ms for a 180 ms sleep),
engine share p95 0.891 ms against 3.333 ms (within); reranked snapshot p95 total 768.6 ms against
750 ms (**fails**: overshoots 11.8 + 12.1 + 16.1 ms), engine share 1.546 ms against 3.333 ms
(within). Before this change the same 504.6 ms total passed (skeptic's run). The totals are
load-sensitive (README); the engine's share is the scaled check the finding asked for.

### 6. Report #13: outputs

Release run: steady state, memory-mapped index after the golden set: footprint grew 0.0 MB,
mapped pages touched 50.2 MB, total 50.3 MB against 110 MB (within; stored-document pages
included, see D49); in-memory index: 124.3 MB against 110 MB, OVER, strict scoped waiver with the
measured figure in its text. Peak during a semantic query with the stub: steady 13.2 MB, peak
13.2 MB against 200 MB; reranked with both stubs: 36.9 MB against 320 MB (the models' 80 and
60 MB are absent, as the PERF lines say). Not assertable without a model or a device: query
embedding 180 ms, rerank 250 ms, reload 800 ms, loaded model sizes, "no frame over 16.7 ms".

### 8. Report #22: outputs

`test_report22_mutation_anEmptyResultPassedTheFilterAndKindGate` passes: the legacy formula
scores an all-empty outcome 1.0 for the class, the fixed gate 0; `precision([])` is `nil`; a list
with the source item scores 1, with one outsider 0.5. The fixture tests that asserted `1` for an
empty list were updated (`RelevanceMetricsTests.testPrecision`, `EngineSmokeTests`).

### 9. C2-m06-tests-gates-08: fixture outputs

`test_m06_08_*` pass: default distractors carry no lexicon title word (2,000 checked); in hard
mode exactly 100 of 2,000 are near misses, each with an anchor past its first word, never a golden
title, at most one concept in its embedded composition, and the rest byte-identical to the default
corpus; among 2,000 distractors the number of title-prefix queries with a distractor in their top
ten rises from 13 to 16. Relevance runs at 5,000 and 100,000: see "Release measurements".

### 10. C2-m06-tests-gates-11: fixture outputs

`test_m06_11_theHashingEmbeddingKnowsTokensNotMeanings` passes: the oracle puts a synonym on its
lemma's vector (cosine > 0.99), the hasher does not (|cosine| < 0.5, nor for the Italian form);
shared tokens and shared Japanese bigrams are close; vectors are unit length.

### 11. C2-m06-tests-gates-12: outputs

`test_m06_12_mutation_theTaskGroupGuardCannotTimeOutOnALostContinuation` passes: 0.5 s after a
0.1 s timeout the old guard had not returned. The new guard returns `nil` in about the timeout for
a lost continuation and for a blocked thread, and the value for an operation that finishes
(`test_m06_12_theGuard*`, all pass); the deadlock test uses it (0.66 s in debug).

### 12. C2-m06-tests-gates-13: outputs

`testTheCandidateCapAdmitsExactlyTheLimitWhenMoreDocumentsMatch` passes: the engine's count is
2,000 of 6,000 matching documents, 50 under the tight limit. The cold-start check is named
"warm page cache". `SearchContextTests` (b) and (c) are left to their owner.

### 14. C1-s06-quality-07: outputs

Release run (load 124-224): it: lookup 0.005 ms, scoring 0.054 ms, fuzzy 0.473 ms, first
snapshot 0.857 ms; de: 0.006 / 0.080 / 0.421 / 1.661 ms; ja: 0.007 / 0.114 / 0.018 / **3.141 ms
against 2.0 ms allowed** (fails under this load; English read 3.670 ms in the same run, 1.079 ms
when quiet). Bigram-fallback fragments: p95 first snapshot 6.589 ms against 2.0 ms (fails; 1.8x
the English figure in the same run, so part of it may be real: a two-kana fragment's bigram
postings are long over 20,000 Japanese-localized items). A quiet re-run decides whether this is a
known gap or load; the hook for the stage figure is listed below.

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

## Second list: the 2026-11-20 two-lens verification (D-ids)

Source: `Verification/TWO_LENS_VERIFICATION_2026-11-20.md`; the 32 entries whose primary file is
this owner's are indexed in `Verification/fixes/new-findings/gates.md`. Handled after the first
list, in severity order; an entry a first-list fix already covers is proved with a check named
after the D-id and recorded as "covered by". Nothing from the report's "Refuted findings" table
was chased.

| D-id | severity | lens | test or file | mutation shown? | status |
|---|---|---|---|---|---|
| D5 | high | both | `PerformanceTests.check` / `BudgetGate`, `Findings_GatesTests.test_report02_D5_*` | yes (finding 1's witnesses) | covered by 1 |
| D47 | medium | A | grounded-answers golden set and harness | n.a. | not fixable here: needs the MLX runtime and a model; design below |
| D49 | medium | A | `PerformanceTests.testLexicalIndexMemory`, steady-state test | n.a. (measurement) | covered by 6, plus the store figure printed and the row's exclusion stated |
| D50 | medium | A | `PerformanceTests` 15.2 tests | n.a. | covered by 6 for steady state and the two peaks (stubs); model rows and reload not fixable here; vectors+graph steady state: design below |
| D188 | medium | B | `DatabaseSourceTests.testAChangeBatchReadUnderAnOlderGenerationIsDropped` | yes (sandbox mutation `apply_no_lock_no_guard`, see section) | see section |
| D190 | medium | B | `Findings_GatesTests.test_D190_*` | yes (sandbox mutations `*_no_semantic_remove`) | see section |
| D192 | medium | B | `SemanticIndexTests.testD192_*` (port of probe BG3-5) | yes (sandbox mutation `sem_no_exclusive`) | see section |
| D30 | low | both | `ConcurrencyTests` stale test, hook | yes (finding 4's witness) | covered by 4; hook specified (its suggested fix) |
| D63 | low | A | `README.md:26` | n.a. | fixed in README; ParityHost docs are another owner's |
| D64 | low | A | `GoldenGates.RelevanceBlindSignals`, `LintTests` | n.a. | see section |
| D80 | low | A | `PerformanceTests.testFullLexicalRebuildOnLocaleChange` | n.a. (release-only timing) | see section |
| D81 | low | A | `PerformanceTests.testSemanticSnapshotAfterTheTypingPause` | n.a. | partial: scaled engine share (5), p95 over paraphrase + cross-language; 100k/HNSW needs the semantic module in the core tests |
| D82 | low | A | `PerformanceTests.testRerankedSnapshot...`, `Findings_GatesTests.test_D82_*` | n.a. | covered by 5, plus the cap constants pinned to the configuration defaults |
| D83 | low | A | `GoldenQuery`, `RelevanceTests` typo gate | n.a. | see section |
| D84 | low | A | `README.md` | n.a. | covered by 2 and 15 |
| D86 | low | A | `InternationalizationTests.testLocaleChangeRebuilds...` | n.a. | see section |
| D88 | low | A | `PerformanceTests` baselines | n.a. | partial: documented (15); recording needs the device |
| D89 | low | A | `ci.yml` mlx job, `adapter-tests.yml` | n.a. | fixed: TSan steps added |
| D216 | low | B | `withTimeout` | yes (finding 11's witness) | covered by 11 |
| D217 | low | B | `GoldenGates`, `RelevanceTests` | yes (finding 8's witness) | covered by 8 (a missing final maps to [] which now scores 0) |
| D218 | low | B | `SnapshotPipelineTests.testDebounceTimersStartAtTheKeystroke` | n.a. (reasoning on the bounds) | see section |
| D219 | low | B | `FakeSearchDatabase.changes(in:)` | n.a. | not fixable within the lint: a synchronous registry needs an unchecked wrapper the fixtures lint forbids; the engine covers the window (verifier) |
| D222 | low | B | `FakeEmbeddingProvider` dimensions | yes (`test_D222_*`) | see section |
| D223 | low | B | `FixtureText.scan` | yes (`test_D223_*`) | see section |
| D225 | low | B | `parity.yml` sample job | n.a. | fixed: the Samples directory is diffed too, ignoring the sampling date |
| D228 | low | B | `parity.yml` paths | n.a. | fixed |
| D229 | low | B | `ci.yml` | n.a. | fixed: the pruning tests run in the unit job |
| D267 | low | B | `IndexMaintenanceTests` | n.a. | needs a hook (merge statistics); specified below |
| D268 | low | B | `TestSupport.final`, `Findings_GatesTests.test_D268_*` | yes (sandbox mutation `no_final_when_empty`) | see section |
| D130 | info | A | fakes and distractors | n.a. | documented: hard negatives (9) and the non-oracle run (10); a real-model harness needs a model |
| D272 | info | B | `ci.yml` mlx job | n.a. | documented: the job annotates when every Qwen3 test skips |
| D273 | info | B | `EngineSmokeTests`, `SignalTuningTests` | n.a. | see section |

Designs for the entries with their own work are in the sections below; outputs follow each.

### D188 — the stale-batch test waits on a count that already holds

Confirmed by reading: `seededConnection()` leaves `transactionCount` at 2 (two seed inserts;
`resetLog()` clears the log only), the service's first page read makes 3, so
`eventually { transactions() >= 3 }` at `:599` is true before the insert; the silent update and
the refresh always run before the slow change-stream read begins, and no stale batch exists.
Design:
1. After the insert, `let afterInsert = await connection.transactions()`; wait for
   `transactions() > afterInsert`, which is the slow read starting (`read()` counts its transaction
   before it sleeps, `FakeSearchDatabase.swift:37-42`).
2. After the sleep, find the statement containing `rowid IN` (the change-stream re-read) and the
   refresh's whole-table read in `connection.statements()`, and assert the stale read's
   transaction ordinal is below the refresh's: the scenario really happened.
3. Keep the two result assertions. Mutation proof: run the corrected test in the two-lens
   sandbox `BG3/pkg` with its `apply_no_lock_no_guard` mutation applied (their script), then
   reverted; record both outputs.

### D190 — removals never checked against the semantic channel

Design: port the five probe tests of `Probe_find_BG3_2.swift` into `Findings_GatesTests` under
`test_D190_*`: `remove()` hands the id to the channel; `replace(items:)` hands the dropped id; a
database delete reaches the channel through the change stream; a removed neighbour the channel
still returns does not resolve; a removed document has no stored projection. Each pins one of
the sandbox mutations named in the probe's header; the sandbox logs `mutations/probe_<name>.log`
show the probe failing under its mutation and `full_<name>.log` every other test passing.

### D192 — the semantic concurrency test passes without the change queue

Design: port `Probe_find_BG3_5.swift` into `SemanticIndexTests` as
`testD192_concurrentUpsertsAcrossTheRefitThresholdStillRefit`: the same 6 + 8 x 60 vectors
upserted sequentially and concurrently, and the concurrent index's reconstruction error held to
1.5x the sequential one (under the `sem_no_exclusive` mutation the sandbox log shows 0.162 against
0.048). The semantic module is another owner's; the test is in the semantic test target, which is
this owner's.

### D64 — an `@unchecked Sendable` test helper the lint never sees

`SearchService` has `setProfile` but no way to swap signal providers, so
`SignalTuningTests` must mutate one `RelevanceBlindSignals` per seed, and the providers'
protocols are synchronous: an actor cannot conform and an immutable struct cannot be swapped in.
On the iOS 15 floor there is no checked lock type (`Mutex`, `OSAllocatedUnfairLock` are newer).
Design: keep the lock, but make the exception what the specification asks of the one allowed
wrapper: a doc comment that states the invariant (every access to the four fields goes through
`lock`; the class is otherwise immutable), and extend the lint to `Tests/` with an allow-list
naming exactly `GoldenGates.swift`, so any other unchecked declaration in test code fails
(`LintTests.testNoUncheckedSendableInTestCodeBeyondTheOneDocumentedHelper`). Adapters and
ParityHost are other owners' directories and are not scanned here.

### D80 — the "never waits" bound is unscaled

Design: the probe records every query's duration during the two rebuilds; assert p95 within
`scaled(PerformanceBudget.lexicalSnapshot)` and the worst within `scaled(0.25 s)` (41.7 ms here),
both printed. The release run of 2026-11-20 read a worst of 30.95 ms at load 124-224.

### D83 — typo queries that corrupt short tokens

Design: `GoldenQuery.typoCorruptsAShortToken` (fixtures), computed from the query's tokens
against the source entry's title words and keywords: a token that is not one of them is matched to
the nearest by edit distance, and the class is left when that source token is shorter than six
characters. The gate's mean for `.typo` excludes those queries; their number and mean are printed
as an informational row. The generator is untouched (pinned checksums hold).

### D86 — the locale-rebuild test cannot see which index answered

Design: alternate two queries during the rebuild: "zyxquartz" (found in both indexes) and
"porto ghiacciato" (found only under Italian). Record each completion against the moment
`await rebuild` returns; assert that most queries completed while the rebuild was still running
(they were not held), and that every "porto ghiacciato" answered before the rebuild ended was empty
(answered from the old index), while afterwards it finds the harbor.

### D218 — the debounce-timer bounds accept both timers

Design: lexical debounce 0.20 s, semantic 0.25 s; the semantic snapshot must arrive in
`[0.25, 0.35)`: a timer started at the keystroke gives about 0.25 s, one started at the lexical
snapshot about 0.45 s. The lexical arrival stays bounded in `[0.20, 0.32)`.

### D222 — tiny Hadamard blocks at odd dimensions

Design: dimensions are rounded down to a multiple of 16 (8 stays 8), so no block is smaller than
16 coordinates; the doc states the cross-group overlap bound by the smallest block;
`test_D222_*` checks that no two distinct concepts are identical or antipodal at 100 (now 96)
and 48 dimensions. No test uses an odd dimension today.

### D223 — NFD text tokenizes differently

Design: `FixtureText.scan` works on `text.precomposedStringWithCanonicalMapping`, so NFD and NFC
input yield the same tokens, concepts and vectors; `test_D223_*` checks "Brücke" in both forms
and a dakuten written as a combining mark.

### D268 — a query that publishes nothing passes negative assertions

Design: `TestSupport.final` returns the stream's final snapshot only (a stream that ends on a
non-final snapshot yields `nil`), and `Findings_GatesTests.test_D268_*` pins what the sandbox's
`no_final_when_empty` mutation removes: a zero-hit query publishes exactly one snapshot, final and
empty, and `document(for:)` of an unknown id is `nil` while `final` of a query for it is non-nil.
Changing `ids()` to a non-optional parameter touches about 100 call sites and is left as noted.

### D273 — diagnostics that assert nothing

Design: `EngineSmokeTests.report` returns the per-class means, and
`testGoldenSetAgainstFrozenCore` asserts floors that the golden corpus alone must meet (exact
title at least 0.95, filter and kind exactly 1.0 with the fixed gate rule); the two env-gated
diagnostics keep their doc comments naming them as diagnostics.

### D47 — grounded-answers golden set (not fixable here)

What it would take: a `ChatGoldenSet` fixture of 100 questions generated from the golden corpus
(one per sampled entry: a question naming the entry's title and a concept of its text, expected
source = that entry; plus questions about concepts no entry carries, expected = decline), and a
harness in the MLX adapter's integration tests that runs `ChatService` over the corpus with the
real runtime and computes the three rates (correct citation, unknown citations dropped, declines
when uncovered). The fake runtime cannot measure any of the three, and this Mac has no Metal
toolchain for the MLX runtime (`Verification/REPORT.md`). Left to a run with the model.

### D50 — steady state with vectors and graph (design)

The core test target does not depend on the semantic module, so the 100k INT8 vectors and the
HNSW graph cannot join `PerformanceTests`' steady-state figure without changing `Package.swift`.
A release-only test in `ZTronSearchEngineSemanticTests` (under `ZTRON_SEMANTIC_LARGE`, like the
100k recall tests) could build a `SemanticIndex` over 100k fake 384-dimensional vectors in
batches, map the lexical index from the fixtures corpus, and hold the footprint growth plus the
mapped pages touched to 110 MB. Not done in this pass; listed for the next.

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
2. Merge statistics for D267 (`IndexMaintenanceTests.testMutationsDoNotWaitForMergesAndMergesLoseNothing`
   checks its first half by count only): an internal, `@testable` counter on `LexicalIndex`, for
   example `mergeStatistics: (offActor: Int, inline: Int, retried: Int)`, incremented where a merge
   is scheduled off the actor, run inline (`inlineMergeLimit`, `LexicalIndex.swift:28`) and dropped
   for a retry. The test then asserts `offActor > 0` and `retried > 0` for its 24 rounds; under the
   `merges_inline` mutation `offActor` stays 0. Timing the one-document upsert during a merge was
   considered and rejected: a debug build on a shared machine cannot tell 1 ms from 34 ms reliably.
3. Bigram-clause lookup timing (finding 14; `PerformanceTests.testLatencyOfBigramFallbackQueries`,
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
