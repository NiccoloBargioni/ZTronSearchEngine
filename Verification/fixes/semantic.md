# Fixes — semantic product (`Sources/ZTronSearchEngineSemantic`)

Findings of `Verification/REPORT.md` for module m03-semantic (cycle 2) and the aging risks D1, D2,
B1, B2 of `Verification/AGING_RISKS.md`, fixed with the failing-test-then-fix protocol. Every
test is in `Tests/ZTronSearchEngineSemanticTests/Findings_SemanticTests.swift`, one method per
finding, named after its id. The code before the fixes is commit `cee4620` plus the
documentation-only commit `1473763`.

The machine was shared with other builds and simulators while this was done (load averages of
40–230 on 8 cores); every timing below is indicative, and `uptime` is quoted next to it.

## Status

Every finding of the original list is fixed; the whole `ZTronSearchEngineSemanticTests` target
passes after each group (the last column names the run after that group), the build has zero
warnings, and the new report's entries are in a second table below. Commits, in order:
`c68235c` (02, 03, 04), `04d9247` (05, 07, 08, 11, 12), `986fbd3` (01, 09, 10, 14), `9d8f36d`
(06), `4ae870d` (D1, D2, B1, B2), `ecdb70e` (D169, D172, D175, D181 + covered mediums), `ee88a31`
(lows), `c242a7c` (D43, D8), plus the report commits.

| finding id | severity | test method | failed before? | fix steps | passes after? | full target result | status |
|---|---|---|---|---|---|---|---|
| C2-m03-semantic-02 | medium | `test_C2_m03_semantic_02_buildRejectsMismatchedDimensions` | crash (SIGSEGV) | 1 | yes | 175 tests, 0 failures (3 skipped) | fixed |
| C2-m03-semantic-03 | medium | `test_C2_m03_semantic_03_aLimitBeyondTheNodeCountIsClampedWithoutOverflow` | crash (SIGTRAP, arithmetic overflow) | 3 | yes | 175 tests, 0 failures (3 skipped) | fixed |
| C2-m03-semantic-04 | medium | `test_C2_m03_semantic_04_continuationPiecesStartingWithACombiningMarkAreFound` | yes, 9 assertions | 1 | yes | 175 tests, 0 failures (3 skipped) | fixed |
| C2-m03-semantic-05 | low | `test_C2_m03_semantic_05_aCancelledUpsertLeavesTheIndexAsItWas` | yes, 4 assertions | 2 | yes | 180 tests, 0 failures (3 skipped) | fixed |
| C2-m03-semantic-07 | low | `test_C2_m03_semantic_07_tombstoneBitsBeyondTheRowCountAreRefused` | yes, 2 assertions | 3 | yes | 180 tests, 0 failures (3 skipped) | fixed |
| C2-m03-semantic-08 | low | `test_C2_m03_semantic_08_canonicallyEquivalentIDsAreOneVector` | yes, 7 assertions | 1 | yes | 180 tests, 0 failures (3 skipped) | fixed |
| C2-m03-semantic-11 | low | `test_C2_m03_semantic_11_anUnusableLocaleSetDoesNotReloadTheActiveBaseSet` | yes, 2 assertions (with the load counter instrumented) | 2 | yes | 180 tests, 0 failures (3 skipped) | fixed |
| C2-m03-semantic-12 | low | `test_C2_m03_semantic_12_aRemovalIsCarriedToTheSetsThatHoldTheID` | yes, 4 assertions | 1 | yes | 180 tests, 0 failures (3 skipped) | fixed |
| C2-m03-semantic-01 | medium | `test_C2_m03_semantic_01_aModelOverItsResidentBudgetIsReleasedAndRefused` | yes, 4 assertions (API surface stubbed) | 6 | yes | 184 tests, 0 failures (3 skipped) | fixed |
| C2-m03-semantic-09 | low | `test_C2_m03_semantic_09_unsupportedTokenizerFeaturesAreRefusedByName` | yes, 7 assertions | 4 | yes | 184 tests, 0 failures (3 skipped) | fixed (Precompiled maps stay documented, see section) |
| C2-m03-semantic-10 | low | `test_C2_m03_semantic_10_itemsEmbeddedOnDeviceGetTheDocumentPrefix` | yes, 1 assertion (API surface stubbed) | 4 | yes | 184 tests, 0 failures (3 skipped) | fixed |
| C2-m03-semantic-14 | low | `test_C2_m03_semantic_14_documentedScriptPathsExist` | yes, 9 assertions | 3 | yes | 184 tests, 0 failures (3 skipped) | fixed (CI step: Needed elsewhere) |
| C2-m03-semantic-06 | low | n.a. (test-integrity: the change is in `HNSWRecallTests`) | n.a. (release log of the verification) | 3 | release run: the isotropic runs report (2.1–2.2 ms) and no longer fail | 184 tests, 2 failures: the real latency gates on a machine at load > 200 (see section) | fixed |
| D1 (model content fingerprint) | aging, medium | `test_D1_vectorFilesRecordTheModelsContentFingerprint` | yes, 3 assertions (API surface stubbed) | 6 | yes | 188 tests, 0 failures (3 skipped) | fixed |
| D2 (pinned conversions) | aging, medium | `test_D2_conversionRequirementsArePinnedExactly` | yes, 16 assertions | 3 | yes | 188 tests, 0 failures (3 skipped) | fixed (pins not installed here) |
| B1 (automatic compaction) | aging, medium | `test_B1_tombstonesPastTheConfiguredShareAreCompactedAutomatically` | yes, 3 assertions (configuration stubbed) | 3 | yes | 188 tests, 0 failures (3 skipped) | fixed |
| B2 (refit on compaction) | aging, low–medium | `test_B2_compactionRefitsTheQuantizationWhenTheDataAllows` | yes, 6 assertions | 4 | yes | 188 tests, 0 failures (3 skipped) | fixed |

## C2-m03-semantic-02 — `QuantizedVectorStore.build` writes out of bounds with a wider quantization

### Confirmed

`build(from:modelID:dimensions:quantization:)` (`Vector/QuantizedVectorStore.swift:146-200`)
checks every vector against `dimensions` and sizes `codes` and `scratch` by `dimensions`, but
takes the caller's `quantization` unchecked and calls `parameters.encode(_:into:scratch:)`, which
runs its vDSP calls over `parameters.dimensions`. The only check of the quantization's dimensions
is in the staging initializer, after the writes.

### Failure before

Run alone (`swift test --filter Findings_SemanticTests/test_C2_m03_semantic_02_buildRejectsMismatchedDimensions`),
the test process died:

```
error: Process '.../xctest -XCTest ZTronSearchEngineSemanticTests.Findings_SemanticTests/test_C2_m03_semantic_02_buildRejectsMismatchedDimensions ...' exited with unexpected signal code 11
```

Crash report `xctest-2026-11-19-172053.ips`: `EXC_BAD_ACCESS SIGSEGV`, faulting thread in
`static QuantizedVectorStore.build(from:modelID:dimensions:quantization:)` (closure #1 in closure
#2, the encoding loop), the heap already corrupted by the time the Swift runtime's metadata cache
is touched. This is a trap, so there is no assertion message to quote.

### Step design

1. `Vector/QuantizedVectorStore.swift`, `build(from:...)`: right after the range check on
   `dimensions`, `if let quantization, quantization.dimensions != dimensions { throw
   SemanticError.dimensionMismatch(expected: dimensions, found: quantization.dimensions) }`.
   The doc comment of `build` names the error. Check: the test passes; the staging check
   becomes unreachable for mismatches but stays as the invariant of the designated initializer.

## C2-m03-semantic-03 — a large `limit` traps or pins scratch memory proportional to the limit

### Confirmed

`HNSWGraph.search` (`HNSW/HNSWGraph.swift:189-194`) sets `breadth = max(ef, limit)` and sizes the
workspace with `max(breadth, efEntry)`; `HNSWWorkspace.reserve` computes `ef + 2` (overflow for
`Int.max`) and allocates `2 * listCapacity + ...` entries that never shrink. `HNSWIndex.search`
clamps `efSearch` to 4,096 and passes `limit` through; `SemanticIndex.nearest` only requires
`limit > 0`. The exhaustive path clamps with `min(limit, liveCount)`.

### Failure before

Run alone, the test process died:

```
error: Process '.../xctest -XCTest ZTronSearchEngineSemanticTests.Findings_SemanticTests/test_C2_m03_semantic_03_aLimitBeyondTheNodeCountIsClampedWithoutOverflow ...' exited with unexpected signal code 5
```

Crash report `xctest-2026-11-19-172053.000.ips`: `EXC_BREAKPOINT SIGTRAP`, "Swift runtime
failure: arithmetic overflow" in `HNSWWorkspace.reserve(nodeCount:ef:)` <
`HNSWWorkspace.withScratch` < `HNSWGraph.search(query:limit:ef:...)` < `HNSWIndex.search`: the
`ef + 2` of the workspace, with `ef = max(efSearch, Int.max)`. A trap, so no assertion message.

### Step design

1. `HNSW/HNSWConfiguration.swift`: name the bound the product already applies to every breadth
   (`efSearch`, `efEntry`, `efConstruction` are clamped to 4,096 in three places and in
   `HNSWIndex.search`): `public static let maximumSearchBreadth = 4_096`, and use it in those
   clamps. Check: `swift build`, the configuration tests still pass.
2. `HNSW/HNSWGraph.swift`, `search(...)`: `let wanted = min(limit, liveCount,
   HNSWConfiguration.maximumSearchBreadth)`; `breadth = max(ef, wanted)`; return at most
   `wanted`. No arithmetic on the caller's `limit` before the clamp, so `Int.max` cannot
   overflow. Document in `HNSWIndex.search` and `SemanticIndex.nearest` that a search returns at
   most the live vectors, and never more than `maximumSearchBreadth`.
3. `HNSW/HNSWIndex.swift`, `HNSW/HNSWWorkspace.swift`: a test-only accessor
   (`scratchEntryCapacity`) that reports the entries the workspace holds, so the test can
   assert the scratch is sized by the index, not by the limit.

Where the spec's bound of section 10 (50 HNSW neighbours) is applied: core's
`SearchLimits.semanticNeighbours` asks for 50 (and up to 200 for constrained queries, the
documented departure of C2-m03-semantic-13 the core owner is changing). The semantic product
does not clamp to 50 itself: that would silently cut the 200 core asks for today and change
results behind core's back. It clamps to what can be returned (the live count) and to the
product's hard breadth bound (4,096). See "Needed elsewhere".

## C2-m03-semantic-04 — WordPiece misfiles `##` pieces that start with a combining mark

### Confirmed

`WordPieceTokenizer.init(entries:...)` (`Tokenization/WordPieceTokenizer.swift:120-126`) splits
the vocabulary with `entry.piece.hasPrefix(prefix)` and `dropFirst(prefix.count)`. Both work on
`Character`s: in `"##" + U+0902` the second `#` and the mark form one grapheme, so `hasPrefix("##")`
is `false` and the piece lands in the word-initial table, where `split` never looks for a
continuation.

### Failure before

Run alone: `Executed 1 test, with 9 failures (0 unexpected) in 0.083 (0.083) seconds`, among them

```
Findings_SemanticTests.swift:83: error: ... XCTAssertEqual failed: ("[1]") is not equal to ("[4, 5]") - cased 'कं'
Findings_SemanticTests.swift:83: error: ... XCTAssertEqual failed: ("[1]") is not equal to ("[4, 6]") - cased 'कि'
Findings_SemanticTests.swift:83: error: ... XCTAssertEqual failed: ("[1]") is not equal to ("[7, 8]") - cased 'हिंदी'
Findings_SemanticTests.swift:94: error: ... XCTAssertEqual failed: ("[1]") is not equal to ("[4, 6]") - uncased 'कि'
```

Every word that needs a `##` + mark continuation came back as `[UNK]` (id 1), where the reference
algorithm written in the test spells it. The uncased anusvara case passes on the old code too,
because accent stripping removes the mark before it is looked up.

### Step design

1. `Tokenization/WordPieceTokenizer.swift`, `init(entries:...)`: compare and cut the prefix on
   UTF-8 bytes (`entry.piece.utf8.starts(with: prefix.utf8)`, `dropFirst(prefix.utf8.count)`),
   which is what the reference tokenizer does (it works on code points, and the prefix is
   ASCII). Check: the test's cased, uncased and `tokenizer.json` cases agree with the reference
   algorithm written in the test.

## C2-m03-semantic-05 — a cancelled upsert leaves untracked vectors in the index

### Confirmed

`SemanticIndex.store(_:)` (`SemanticIndex.swift:413-439`) calls `HNSWIndex.insert(contentsOf:)`,
which checks cancellation every 128 insertions and keeps what it inserted. The throw skips
`provisionalVectors = all` and the `upsertedAtRuntime`/`removedAtRuntime` bookkeeping, so the
first 128·k vectors of the batch are in the index but unknown to it: the provisional refit
rebuilds from `provisionalVectors` without them, and a locale switch does not carry them.

### Failure before

Run alone: `Executed 1 test, with 4 failures (0 unexpected) in 0.286 (0.286) seconds`

```
Findings_SemanticTests.swift:141: error: XCTAssertEqual failed: ("138") is not equal to ("10") - a refused batch stores nothing
Findings_SemanticTests.swift:144: error: XCTAssertFalse failed - 'cancelled-0' belongs to the refused batch
Findings_SemanticTests.swift:144: error: XCTAssertFalse failed - 'cancelled-127' belongs to the refused batch
Findings_SemanticTests.swift:144: error: XCTAssertFalse failed - 'cancelled-199' belongs to the refused batch
```

(138 = 10 kept + the 128 vectors inserted before the cancellation check; `cancelled-127` and
`cancelled-199` are among the first 128 in id order.)

### Step design

The spec sets no cancellation semantics for upserts (section 11 rule 4 covers search loops);
core reports a cancelled upsert as "item vectors were refused", so the state that matches the
report is "nothing stored". Chosen: the bulk insertion is all or nothing.

1. `HNSW/HNSWIndex.swift`, `insert(contentsOf:)`: for a batch longer than the 128-row check
   interval (a shorter one has no cancellation point), keep the store and the graph values as
   they were before the loop (`let checkpoint = (store, graph)`, both are value types) and
   restore them when the loop throws. Copy-on-write means the checkpoint costs nothing until a
   row actually changes, so core's repeated upserts of unchanged vectors stay free; a batch
   that does change rows pays one copy of the mutable arrays while it runs. Document the
   semantics ("a bulk insertion that fails leaves the index as it was") and that callers
   serialize their changes, as `SemanticIndex` does. Check: the test's cancelled batch of 200
   leaves `count` 10 and no tombstone; the uncancelled repeat stores 200; the refit keeps them.
2. `SemanticIndex.swift`: the doc of `upsert(_:)` says a cancelled upsert stores nothing.

## C2-m03-semantic-07 — tombstone bits beyond the row/node count are accepted

### Confirmed

`QuantizedVectorStore.init(data:)` (`Vector/QuantizedVectorStore.swift:275, 292-295`) and
`HNSWGraph.decode` (`HNSW/HNSWGraph.swift:399, 423-424`) compare the live or deleted count with
`Bitset.population`, which counts every bit of every word, the bits above the row or node
count in the last word included. Nothing requires those to be zero; `upsert` appends at
ordinal `count`, so the next row lands on the phantom bit.

### Failure before

Run alone: `Executed 1 test, with 2 failures (0 unexpected) in 0.072 (0.072) seconds`

```
Findings_SemanticTests.swift:185: error: XCTAssertThrowsError failed: did not throw an error - a tombstone beyond the rows
Findings_SemanticTests.swift:202: error: XCTAssertThrowsError failed: did not throw an error - a tombstone beyond the nodes
```

Both crafted files (one tombstone moved from row 10 to bit 50 of a 50-row vector file; bit 50
set and the deleted count set to 1 in a 50-node graph file) were accepted.

### Step design

1. `Support/BinaryCoding.swift`, `Bitset`: `func hasBits(from count: Int) -> Bool`, true when
   any bit at an index of `count` or more is set (the tail of the word at `count >> 6` and every
   later word). Check: unit behaviour through the two decoders below.
2. `Vector/QuantizedVectorStore.swift`, `init(data:)`: after the population check, throw
   `corruptFile("the vector file tombstones a row it does not hold")` when
   `tombstones.hasBits(from: rowCount)`.
3. `HNSW/HNSWGraph.swift`, `decode(_:)`: the same for `deleted` and `nodeCount`
   ("the graph file tombstones a node it does not hold"). Check: both crafted files of the test
   are refused with `corruptFile`; the honest ones still load; the damaged-file tests of both
   formats still pass.

## C2-m03-semantic-08 — canonically equivalent ids are two ids to the vector store

### Confirmed

`SearchableID` equality is `String` equality, i.e. canonical equivalence. `QuantizedVectorStore`
looks appended rows up in a Swift dictionary (canonical) but base rows by a byte-wise binary
search over the sorted ordinals (`baseOrdinal(of:)`, `:683-700`), so an id stored in a file as
NFC is not found under its NFD spelling: `contains` says no, `upsert` appends a second live row,
`remove` of the other spelling leaves the first row live.

### Failure before

Run alone: `Executed 1 test, with 7 failures (0 unexpected) in 0.075 (0.075) seconds`

```
Findings_SemanticTests.swift:235: error: XCTAssertTrue failed - the decomposed spelling finds the composed row
Findings_SemanticTests.swift:236: error: XCTAssertEqual failed: ("nil") is not equal to ("Optional(0)")
Findings_SemanticTests.swift:240: error: XCTAssertTrue failed
Findings_SemanticTests.swift:244: error: XCTAssertEqual failed: ("3") is not equal to ("2")
Findings_SemanticTests.swift:246: error: XCTAssertEqual failed: ("2") is not equal to ("1") - one vector, returned once
Findings_SemanticTests.swift:255: error: XCTAssertEqual failed: ("2") is not equal to ("1")
```

The store opened from the file does not find the NFD spelling, the index appends a third row for
it, a search returns the item twice, and the removal through the NFC spelling leaves two rows.
The runtime-only set (a dictionary overlay) already behaved.

### Step design

The brief asks to key ids by their NFC form until the core owner decides whether `SearchableID`
normalizes at construction. Keying is done on lookup, without rewriting the spelling that is
stored or returned: core's lexical index resolves semantic matches by bytes (`IndexSegment`,
C1-s01-contracts-11), so a store that returned the NFC spelling for an id a host spells NFD
would make every semantic match of that host's items vanish, worse than today's duplicate row.

1. `Vector/QuantizedVectorStore.swift`, `baseOrdinal(of:)`: look the raw bytes up first; on a
   miss, when the id is not plain ASCII, look its NFC form up and then its NFD form (each only
   when its bytes differ from the raw ones). The overlay dictionary and `build`'s dedup are
   already canonical. `upsert` through the other spelling therefore finds the row, compares
   codes and replaces (storing the spelling the host used last); `remove` finds it too.
   Document: "ids are compared as `SearchableID` compares them, by canonical equivalence; the
   spelling stored is the one the host used last". Check: the test's shipped NFC row is found,
   replaced once and removed through the NFD spelling; the runtime set keeps one vector.

## C2-m03-semantic-11 — an unusable locale set reloads, and may rebuild, the active base set

### Confirmed

`setLocale` (`SemanticIndex.swift:208-234`) proceeds whenever the resolved tag differs from
`activeSet`; `load` falls back to `open(catalog.base)` when the localized set fails, which
re-maps the base and, without a graph file, rebuilds the graph (about a millisecond per vector
on the reference device); `guard loaded.languageTag != activeSet` then discards it, inside
`exclusively`, so every upsert and removal waits for the wasted build.

### Failure before

Run alone, with the `vectorSetLoadCount` instrumentation of step 1 in place and nothing else:
`Executed 1 test, with 2 failures (0 unexpected) in 0.139 (0.140) seconds`

```
Findings_SemanticTests.swift:293: error: XCTAssertEqual failed: ("4") is not equal to ("1") - the base set stays in use: it is neither re-mapped nor rebuilt
Findings_SemanticTests.swift:303: error: XCTAssertEqual failed: ("4") is not equal to ("1")
```

Three switches to the garbage `de` set loaded (and rebuilt, the base has no graph file) the base
three times, each discarded; the switch to `fr`, which resolves to the base, did not.

### Step design

1. `SemanticIndex.swift`: an internal diagnostic `vectorSetLoadCount` (sets opened or built
   since creation), set to 1 by the catalog initializer and incremented by `setLocale` when a
   set was loaded. This is the observable the test uses; it is instrumentation, added first so
   the test fails on the audited behaviour (three switches to the garbage `de` set count three
   loads of the base).
2. `SemanticIndex.swift`, `load(...)`: a `keepingBaseWhenActive:` flag; when the resolution, or
   the fallback after a failed localized set, is the base set and the caller already has the
   base active, return `nil` without opening anything. `setLocale` passes `activeSet == nil`
   and returns on `nil`; the catalog initializer passes `false`. Check: the test's three
   switches to `de` and one to `fr` leave the load count at 1, the base active and the runtime
   vector present.

## C2-m03-semantic-12 — removals are recorded only for the active set

### Confirmed

`remove(_:)` (`SemanticIndex.swift:189-202`) adds to `removedAtRuntime` only the ids
`index.remove(contentsOf:)` returns, which are the ones the active set held. An id held only by
another locale's set is live again after `setLocale` switches to it.

### Failure before

Run alone: `Executed 1 test, with 4 failures (0 unexpected) in 0.073 (0.074) seconds`

```
Findings_SemanticTests.swift:337: error: XCTAssertFalse failed - removed while another set was active, still removed
Findings_SemanticTests.swift:341: error: XCTAssertEqual failed: ("10") is not equal to ("9")
Findings_SemanticTests.swift:343: error: XCTAssertNotEqual failed: ("Optional(it-only)") is equal to ("Optional(it-only)")
Findings_SemanticTests.swift:349: error: XCTAssertFalse failed
```

### Step design

1. `SemanticIndex.swift`, `remove(_:)`: record every requested id, not only the removed ones:
   `removedAtRuntime.formUnion(ids)`, `upsertedAtRuntime.subtract(ids)`,
   `provisionalVectors[id] = nil` for all of them. The set grows with the ids a host removes,
   which it already does for every id the active set held. Check: the test removes `it-only`
   while the base is active and finds it gone after the switch to the Italian set, and after a
   switch away and back.

## C2-m03-semantic-01 — model budgets enforced as on-disk size, not resident memory

### Confirmed

`SemanticLimits.embeddingModelBudget`/`rerankerModelBudget` (`SemanticError.swift:78-83`) are
documented as on-disk budgets and both adapters compare `loader.footprint(modelURL)`, a sum of
file sizes, with `sizeBudget` before loading (`CoreMLEmbeddingProvider.swift:147-162`,
`CoreMLCrossEncoder.swift:133-148`). Nothing measures the loaded model. Section 15.2 lists the
80 MB and 60 MB under "Memory (resident)" as "model, loaded"; the iOS 15 conversion route
expands the 8-bit weights at load (`ztron_conversion.py:373-374`).

### Failure before

Run alone, with the API surface of steps 1-4 in place and no check: `Executed 1 test, with 4
failures (0 unexpected) in 3.391 (3.391) seconds`

```
Findings_SemanticTests.swift:379: error: failed - a model over its resident budget must be refused
Findings_SemanticTests.swift:386: error: XCTAssertFalse failed - the model is released
Findings_SemanticTests.swift:388: error: XCTAssertEqual failed: ("1") is not equal to ("0")
Findings_SemanticTests.swift:390: error: XCTAssertGreaterThanOrEqual failed: ("0") is less than ("50331648") - the measurement is reported even when the model is refused
```

A stand-in model holding 48 MB of touched memory (30 MB "on disk") loaded under a 16 MB resident
budget, stayed loaded, and nothing was measured.

### Step design

The spec's wording (15.5): a model that cannot meet its budget is not shipped, and the engine
runs the channels it can afford. Chosen: the loaded model is measured and, over its resident
budget, released and refused with an error that names both figures, so core skips the channel
(degraded) as it does for any provider failure. The on-disk check stays as the pre-load guard.

1. `Support/ProcessMemory.swift` (new): `physicalFootprint()`, `phys_footprint` from
   `task_info(TASK_VM_INFO)`, the figure the fixtures' `Measure.footprint()` reads; the product
   cannot import the fixtures, so it has its own. Check: the test's 32 MB of touched ballast
   grows it by at least 30 MB.
2. `CoreML/SequenceModel.swift`, `SequenceModelLoader`: a `residentFootprint` closure with that
   default, so tests can observe the measurement and production needs no change.
3. `SemanticError.swift`: `modelResidentOverBudget(bytes:budget:)` with its description; the
   budgets' docs name both quantities (15.2 and 15.5).
4. `CoreMLEmbeddingProvider.Configuration` and `CoreMLCrossEncoder.Configuration`:
   `residentBudget` (default: the model's budget), and a `residentFootprint` diagnostic on both
   adapters (what the last load added; `nil` before the first load). Steps 1-4 are API surface
   with no behaviour; the test compiles against them and fails.
5. Both `load()`: read the footprint before the tokenizer and model are created and after;
   store the delta, log it (`Logger.semantic`), throw `modelResidentOverBudget` when it exceeds
   the budget, leaving the model and tokenizer unassigned so they are released. The embedding
   provider measures the model alone on a reload that kept its tokenizer, documented. Check:
   the test's 48 MB stand-in model is refused under a 16 MB budget and released, loads under
   the default budget with a footprint between 48 MB and 112 MB, and the cross-encoder behaves
   the same.
6. Found by the test's first run and confirmed with a 20-line probe: the allocator keeps a freed
   large block resident and hands it to the next request of the same size, so the second
   stand-in model measured a delta of 0 (`free: 0 MB; realloc 48MB: +0 MB; alloc 56MB more:
   +56 MB`). Two consequences, both implemented: a refused model is not loaded again in the
   process (a retry would reuse the freed memory and read lower; `refusedResident` makes the
   refusal sticky), and the test uses distinct, increasing sizes (40, 48, 56, 64 MB). The
   `residentFootprint` doc says the first load of a process is the honest measurement.

### Passes after

`Executed 1 test, with 0 failures (0 unexpected) in 0.279 (0.280) seconds`; the whole target:
184 tests, 0 failures, 3 skipped.

## C2-m03-semantic-09 — `TokenizerLoader` approximates where its contract says it refuses

### Confirmed

`TokenizerLoader.swift:124-128` promises "An unsupported file is refused rather than tokenized
approximately", while `byte_fallback` is never read, a WordPiece file with `"normalizer": null`
gets BERT's uncased normalization (`:266-267`), `Nmt` is mapped to the NFKC reproduction
(`:305-306`), an unknown post-processor type falls back to a default template (`:405-406`) and
a `Sequence` entry without a type is dropped (`:296`, `compactMap`).

### Failure before

Run alone: `Executed 1 test, with 7 failures (0 unexpected) in 3.377 (3.378) seconds`

```
Findings_SemanticTests.swift:452: error: XCTAssertTrue failed - 'the normalizer 'Mystery' is not supported' names byte_fallback
Findings_SemanticTests.swift:452: error: XCTAssertTrue failed - 'the normalizer 'Mystery' is not supported' names post-processor 'ByteLevel'
Findings_SemanticTests.swift:452: error: XCTAssertTrue failed - 'the normalizer 'Mystery' is not supported' names pre-tokenizer 'ByteLevel'
Findings_SemanticTests.swift:471: error: XCTAssertEqual failed: ("[22]") is not equal to ("[34, 35]") - caf + ##é: the accent stays
Findings_SemanticTests.swift:472: error: XCTAssertEqual failed: ("[20]") is not equal to ("[36]") - the case stays
Findings_SemanticTests.swift:473: error: XCTAssertEqual failed: ("[22]") is not equal to ("[1]")
Findings_SemanticTests.swift:478: error: XCTAssertNotEqual failed: ("[5]") is equal to ("[5]") - no compatibility decomposition
```

The file with four unsupported features was refused for the first one only; the WordPiece file
without a normalizer lowercased and stripped (`café` → `cafe` = 22); `Nmt` applied NFKC.

### Step design

1. `Tokenization/TextNormalization.swift`: a `.nmt` case, SentencePiece's whitespace and
   control-character rules without NFKC (what `.sentencePiece` applies after NFKC; the shared
   code is factored into `nmtNormalized`). Check: the test's `Nmt` file keeps full-width letters
   apart from ASCII ones and still cleans a control character and a no-break space.
2. `Tokenization/TokenizerLoader.swift`, `tokenizer(fromTokenizerJSON:)`: a pre-pass
   `unsupportedFeatures(root:model:)` that lists, in file order, `byte_fallback`, every
   normalizer, pre-tokenizer or post-processor whose type is not implemented or missing
   (`Sequence`s walked), and a model type other than Unigram/WordPiece; one
   `tokenizerUnavailable` names them all. The supported sets are named constants. Check: the
   test's file with four unsupported features is refused with all four in the message, and the
   same vocabulary without them loads.
3. Same file, `wordPiece(root:model:added:)`: a missing or `null` normalizer applies none
   (`.sequence([])`), as the reference does; `"Nmt"` maps to `.nmt`. BERT's uncased defaults
   stay with `vocab.txt` files. Check: `café` keeps its accent and `Hello` its case.
4. Same file: the doc comment states exactly what is implemented, what is refused, and the one
   reproduction that remains (`Precompiled` taken as `nmt_nfkc`; a `nmt_nfkc_cf` map cannot be
   told apart). The default template of a file without a post-processor (asserted by an existing
   test) is documented as the family layout, not changed.

## C2-m03-semantic-10 — items embedded on device get the query prefix

### Confirmed

`embedMissing` (`SemanticIndex.swift:269`) encodes item text through `encodeQuery`;
`CoreMLEmbeddingProvider.encode` prepends `configuration.queryPrefix` to every text
(`:125-127`); the `EmbeddingProvider` protocol has a single `encode`, so nothing can ask for the
document form of an asymmetric model.

### Failure before

Run alone, with the API surface of step 1 in place: `Executed 1 test, with 1 failure (0
unexpected) in 6.976 (7.031) seconds`

```
Findings_SemanticTests.swift:506: error: XCTAssertEqual failed: ("Optional([2, 20, 17, 5, 6, 3, 0, ...])") is not equal to ("Optional([2, 21, 18, 5, 6, 3, 0, ...])") - an item is encoded as a document
```

The item's window carries `hello ,` (ids 20, 17: the query prefix) where `world .` (21, 18: the
document prefix) is expected.

### Step design

1. `EmbeddingProvider.swift`: `encodeDocument(_:locale:)` with a protocol-extension default that
   calls `encode`, so every conformer (the test fake, a host's provider) keeps compiling and
   symmetric models behave as before. `CoreMLEmbeddingProvider.Configuration.documentPrefix`
   (default empty). Surface only; the test compiles and fails.
2. `CoreML/CoreMLEmbeddingProvider.swift`: `encode` and `encodeDocument` share a private
   `encode(_:prefix:)`; the query call uses `queryPrefix`, the document call `documentPrefix`.
3. `SemanticIndex.swift`: `embedMissing` encodes through a private `encodeDocument` that applies
   the same checks as `encodeQuery` (shared `checked(_:)`); docs say items are documents.
4. `Scripts/semantic/convert_embedding_model.py`: `--document-prefix`, recorded in the manifest
   as `document_prefix` next to `query_prefix`, so a host configures both from the manifest.
   Checked with `--help` (the parser builds before PyTorch is imported); the conversion itself
   cannot run here (no model, no PyTorch, no coremltools).

## C2-m03-semantic-14 — documentation drift in the semantic scripts and adapters

### Confirmed

`CoreMLEmbeddingProvider.swift:4`, `CoreMLCrossEncoder.swift:5`, `convert_embedding_model.py:8,
24`, `convert_cross_encoder.py:8, 28`, `ztron_conversion.py:260` and
`test_vocabulary_pruning.py:4` name `Scripts/convert_*.py`, `Scripts/requirements.txt` and
`Scripts/test_vocabulary_pruning.py`; none exists, the files are under `Scripts/semantic/`.
`CoreMLCrossEncoder.swift:9-10` says "the passage giving way when the pair is too long" where
`PairTruncation` cuts the longer text first. `.github/workflows/*.yml` never run
`test_vocabulary_pruning.py`.

### Failure before

Run alone: `Executed 1 test, with 9 failures (0 unexpected) in 3.571 (3.572) seconds`: eight
mentions of paths that do not exist (`Scripts/convert_embedding_model.py` ×2,
`Scripts/convert_cross_encoder.py` ×2, `Scripts/requirements.txt` ×3,
`Scripts/test_vocabulary_pruning.py`), for example

```
Findings_SemanticTests.swift:540: error: XCTAssertTrue failed - Sources/ZTronSearchEngineSemantic/CoreML/CoreMLEmbeddingProvider.swift mentions Scripts/convert_embedding_model.py, which does not exist
Findings_SemanticTests.swift:548: error: XCTAssertFalse failed - PairTruncation cuts the longer text first
```

### Step design

1. The test scans the two adapters, the four scripts and the README for `Scripts/...` paths and
   asserts each exists, and that the truncation sentence is gone. It fails on the audited text.
2. Fix the eight mentions to `Scripts/semantic/...`, and the cross-encoder doc to the rule the
   code applies ("cutting the longer text first; a query is never cut for a passage longer than
   itself"). Check: the test; `python3 Scripts/semantic/test_vocabulary_pruning.py` runs green
   from the repository root (it needs only the standard library, so it was run here).
3. CI cannot be changed from this worktree (another agent owns the test gates): the step to add
   is under "Needed elsewhere".

## C2-m03-semantic-06 — the "not a gate" isotropic HNSW test enforces the latency gate

### Confirmed

`HNSWRecallTests.testRecallOnIsotropicTopicsIsReportedAndRecoversWithBreadth` (`:117-127`) is
documented "Not a gate" and calls `measure(count: 20_000, shape: .isotropic, efSearch: 256)`;
`measure` asserts `coldP95 < allowed` on every call (`:218-226`), at four times the spec's
breadth on a data shape the spec does not budget. It failed in both release runs of the
verification (0.942 and 0.952 ms cold p95 against 0.833 ms).

### Failure before

n.a.: a test-integrity finding. The demonstration is the verification's release runs
(`Verification/_runs/c2-release-semantic-large.log:137`: `XCTAssertLessThan failed:
("0.0009419170091859996") is not less than ("0.0008333333333333334") - top-50 search, cache-cold
p95`, EXIT 1), not a unit test; writing a test that asserts a test does not assert would be
circular.

### Step design

1. `Tests/ZTronSearchEngineSemanticTests/HNSWRecallTests.swift`, `measure(...)`: a
   `gatesLatency: Bool = true` parameter; the latency assertion runs only when it is `true`,
   the print line reports the latency in every case. The gates on the diffuse and tight sets are
   untouched (they keep asserting, and never with a widened budget).
2. Same file, the isotropic test: pass `gatesLatency: false` for both runs and say so in its doc
   ("latency is reported, not asserted").
3. Run `ZTRON_SEMANTIC_LARGE=1 swift test -c release -Xswiftc -enable-testing --filter
   ZTronSearchEngineSemanticTests` once and record the numbers with `uptime`; the machine is
   shared, so the numbers are indicative.

### Release run (indicative)

Run on an export of commit `9d8f36d` (the fix of 06), 2026-11-20 09:22–09:26, `uptime` at the
start `load averages: 40.32 79.23 94.61`, at the end `227.57 133.41 110.08` (8 cores; other
agents' builds and my own debug builds ran alongside). Zero compiler warnings in the release
build. `Executed 184 tests, with 2 failures (0 unexpected) in 166.578 s`, EXIT 1.

| run | recall@10 vs INT8 / vs Float | cache-cold p50 / p95 | asserted? |
|---|---|---|---|
| diffuse 100k × 384 (gate) | 0.9940 / 0.9824 | 0.369 / 0.565 ms | yes, passed (budget 0.833 ms) |
| tight 100k × 384 (gate) | 0.9996 / 0.9826 | 0.506 / 3.366 ms | yes, **failed** (0.833 ms) |
| diffuse 20k × 384 (gate) | 0.9940 / 0.9851 | 0.399 / 0.975 ms | yes, **failed** (0.833 ms) |
| tight 20k × 384 (gate) | 0.9999 / 0.9847 | 0.279 / 0.488 ms | yes, passed |
| isotropic 20k, efSearch 64 (not a gate) | 0.9200 / 0.9040 | 0.589 / 2.205 ms | reported only |
| isotropic 20k, efSearch 256 (not a gate) | 0.9978 / 0.9661 | 0.892 / 2.116 ms | reported only |
| between two topics, 20k | 0.9338 (efEntry 64) vs 0.6756 (classic) | – | recall gate, passed |

What the run shows for this finding: the isotropic runs no longer fail the step (2.1–2.2 ms cold
p95 would have failed the old assertion by a wide margin); they report. The two failures are the
real gates, on the realistic sets, on a machine whose load average passed 200 during the run
(`c2-release-semantic-large.log` saw the same gates pass with cold p95 0.82 ms at load 6–10; the
skeptic's re-measurement saw 0.45 ms). Recall is unaffected (every recall gate passes with
margin, 0.994/0.9996 against brute force). The budgets were not widened; the latency gates are
expected to pass on a quiet machine and only a run on the reference device settles them.

### Second release run, quieter machine (indicative)

On an export of commit `c242a7c` (every fix of this report), 2026-11-20 10:26–10:30, `uptime`
at the start `load averages: 4.44 6.58 15.86`, at the end `7.61 6.92 13.39`. Zero compiler
warnings. `Executed 218 tests, with 0 failures (0 unexpected) in 103.392 s`, EXIT 0 (the three
large tests ran, nothing skipped).

| run | recall@10 vs INT8 / vs Float | cache-cold p50 / p95 | asserted? |
|---|---|---|---|
| diffuse 100k × 384 (gate) | 0.9940 / 0.9824 | 0.374 / 0.610 ms | yes, passed (budget 0.833 ms) |
| tight 100k × 384 (gate) | 0.9996 / 0.9826 | 0.390 / 0.657 ms | yes, passed |
| diffuse 20k × 384 (gate) | 0.9940 / 0.9851 | 0.325 / 0.430 ms | yes, passed |
| tight 20k × 384 (gate) | 0.9999 / 0.9847 | 0.266 / 0.349 ms | yes, passed |
| isotropic 20k, efSearch 64 (not a gate) | 0.9200 / 0.9040 | 0.387 / 0.618 ms | reported only |
| isotropic 20k, efSearch 256 (not a gate) | 0.9978 / 0.9661 | 0.672 / 1.010 ms | reported only: 1.010 ms would have failed the old assertion and the step with it |
| between two topics, 20k | 0.9338 (efEntry 64) vs 0.6756 (classic) | – | recall gate, passed |

Vector file 38.0 MB and graph file 13.1 MB at 100k (section 15.2 budgets 40 and 20 MB). The
recall figures are identical to the first run and to the verification's: the D169 change to the
HNSW pruning (ties and in-degree protection) did not move recall on the realistic sets.

## D1 — the embedding model's identity is a host-supplied string

### Confirmed

`CoreMLEmbeddingProvider.modelID` is `configuration.modelID`, a string the host supplies
(`CoreMLEmbeddingProvider.swift:51-63, 102`); vector and graph files record it and
`QuantizedVectorStore.open(_:expecting:)` compares only that (`SemanticIndex.swift:94-95`).
New weights under the same id are accepted.

### Failure before

Run alone, with the API surface of steps 1–3 in place (fingerprint always `nil`/0, no
computation): `Executed 1 test, with 3 failures (0 unexpected) in 0.325 (0.325) seconds`

```
Findings_SemanticTests.swift:586: error: XCTAssertNotNil failed
Findings_SemanticTests.swift:604: error: XCTAssertNotEqual failed: ("nil") is equal to ("nil")
Findings_SemanticTests.swift:607: error: failed - new weights under the same id must be refused
```

### Step design

1. `Vector/QuantizedVectorStore.swift`: `modelFingerprint: UInt64` (0 = unknown) on the store,
   written into the header's reserved 64-bit field (format version 1 writers wrote 0 there,
   readers never read it: compatible both ways), carried by `build`, `init`, `compacted()` and
   `encoded()`. `Expectation.modelFingerprint: UInt64?`; `open` throws
   `modelContentMismatch(expected:found:)` when both the file and the expectation carry a
   non-zero fingerprint and they differ. A file without one (written before this change) still
   opens.
2. `SemanticError.swift`: the new case and its description; a host acts on it like
   `modelMismatch` (discard the files, rebuild).
3. `EmbeddingProvider.swift`: `modelFingerprint() async throws -> UInt64?` with a default of
   `nil`, so conformers keep compiling and files written for them carry 0.
4. `CoreML/CoreMLEmbeddingProvider.swift`: hashes the model's files (relative path, size and
   content, `Fingerprint.hash`, memory-mapped) on the actor's own queue, once per process,
   cached; never 0 (0 is "unknown").
5. `SemanticIndex.swift`: the catalog initializer asks the provider for its fingerprint and
   puts it in the expectation; the runtime path fetches it lazily when a set is created and
   when an empty index is saved, so saved files carry it. `HNSWIndex.init(modelID:...)` takes it
   through to the store.
6. Test: a stand-in `.mlmodelc` directory, an index saved with provider A, reopened with a
   provider over the same bytes (loads) and over one changed byte (`modelContentMismatch`); a
   file written without a fingerprint opens under any provider.

The cost: one sequential read of the model's files per process when the first vector set is
opened, off the cooperative pool. That read is what makes the check honest; a size-and-name
digest would miss new weights of the same size.

## D2 — the conversion scripts are unpinned

### Failure before

Run alone: `Executed 1 test, with 16 failures (0 unexpected) in 0.173 (0.174) seconds`, e.g.

```
Findings_SemanticTests.swift:633: error: XCTAssertTrue failed - 'torch>=2.1' is not an exact pin
Findings_SemanticTests.swift:633: error: XCTAssertTrue failed - 'numpy' is not an exact pin
Findings_SemanticTests.swift:634: error: XCTAssertFalse failed - 'coremltools>=7.2' is a range
```

and neither script takes `--revision`.

### Step design

1. `Scripts/semantic/requirements.txt`: exact pins (`==`) for every requirement, with the
   Python version they were chosen for, and a note on how to bump them (change the pin, re-run
   a conversion, compare the verification cosine/score against the previous manifest). The
   versions are a consistent set as of the pinning; they could not be installed or run here
   (no network for pip, no models): said so in the file.
2. `convert_embedding_model.py`, `convert_cross_encoder.py`: `--revision` (a commit hash or tag
   of the Hugging Face repository), passed to every `from_pretrained`, recorded in the manifest
   and in the parameters the model id is derived from, so a conversion from another revision
   gets another id. Default `None` (the repository's main branch), documented as the unpinned
   case.
3. Test: the requirements file pins every non-comment line with `==` (a repository-level
   check, cheap, fails on the audited file); `--help` of both scripts lists `--revision` (run
   from the shell: the parsers build before PyTorch is imported).

## B1 — semantic tombstones are never compacted automatically

### Failure before

Run alone, with the `AutomaticCompaction` configuration in place and not acted on: `Executed 1
test, with 3 failures (0 unexpected) in 0.184 (0.184) seconds`

```
Findings_SemanticTests.swift:667: error: XCTAssertEqual failed: ("80") is not equal to ("0") - compacted on removal
Findings_SemanticTests.swift:678: error: XCTAssertEqual failed: ("140") is not equal to ("60")
Findings_SemanticTests.swift:684: error: XCTAssertEqual failed: ("160") is not equal to ("0") - compacted on replacement
```

### Step design

Spec is silent; chosen: compaction when tombstones are a documented share of the rows and
there are enough of them to be worth a rebuild, inside the change that crossed the threshold
(so the state a host observes after its call is compact), with a configuration to tune or
disable it.

1. `SemanticIndex.swift`, `Configuration`: `automaticCompaction: AutomaticCompaction`
   (`tombstoneShare` 0.25, `minimumTombstones` 1,024 by default; `.never` disables). Doc: a
   rebuild costs about a millisecond per vector on the reference device and holds changes, not
   searches, back while it runs; searches read the set in use until the compact one is swapped in.
2. `store(_:)` and `remove(_:)`: after the change, `compactIfNeeded()`; `remove` logs a failure
   instead of throwing (its signature does not throw).
3. Test: a set of 300 with the threshold lowered to 50 compacts on removal and on replacement,
   the survivors are still found; the default leaves a small set's tombstones alone.

## B2 — quantization ranges are fixed at fit time; compaction copies codes without refitting

### Failure before

Run alone: `Executed 1 test, with 6 failures (0 unexpected) in 0.242 (0.242) seconds`

```
Findings_SemanticTests.swift:727: error: XCTAssertNotEqual failed: ("VectorQuantization(offsets: [0.0, ...], scales: [0.001968504, ...])") is equal to (... the same ...) - the ranges were refitted
Findings_SemanticTests.swift:728: error: XCTAssertGreaterThanOrEqual failed: ("0.25") is less than ("0.9")
Findings_SemanticTests.swift:736: error: XCTAssertLessThanOrEqual failed: ("0.65") is greater than ("0.0009862363") - dimension 0
```

Compaction kept the ±0.25 ranges, and the vector given again was still clamped 0.65 off.

(After the fix, a first run of the test failed 44 assertions of mine that demanded every old row
stay within one old step; the documented guarantee is half the old step plus half the new one,
which the test now asserts. The errors seen, 0.00197–0.00203, were inside that bound, 0.0022.)

### Step design

Decoded codes cannot say what a clamped component was, so a refit needs the raw values. Chosen:
the store records, per dimension, the extremes of every raw vector it is given (`build`'s
sample and every `upsert`: two vDSP calls per vector), and `compacted()` refits when the data
allows: enough live rows for a fit, and either raw extremes recorded, or no live code at the
clamp limit (then the decoded extremes are within half a step of the real ones). The refit
streams: decoded extremes per dimension, then each live row decoded and re-encoded, never the
whole set in `Float`.

1. `Vector/VectorQuantization.swift`: `fitted(minima:maxima:sampleCount:headroom:)`, the second
   half of `fitted(to:...)`, which now calls it.
2. `Vector/QuantizedVectorStore.swift`: `observedMinima`/`observedMaxima` kept in memory (not
   persisted; a store opened from a file starts without them); `compacted(refitting
   minimumSampleCount:)`; `compacted()` keeps its signature and refits with the default sample
   count. The quantization and the step error after a refit are documented (a re-encoded row
   gains at most half the new step of error).
3. `HNSW/HNSWIndex.swift`, `SemanticIndex.swift`: pass the configured sample count through.
4. Test: a store with a narrow fixed range clamps a vector (error > 0.5 on a component);
   `compacted()` widens the range to cover what was observed; the same vector re-upserted is
   then within half a step; rows that were inside the range stay within a step of their values.

## Two-lens verification of 2026-11-20 (`Verification/TWO_LENS_VERIFICATION_2026-11-20.md`)

The 32 entries whose primary file is in this product
(`Verification/fixes/new-findings/semantic.md`), in severity order. "covered by" means a fix
above already removes the defect; the test named after the entry asserts the entry's own
scenario (adapted from the report's probe) and passed on the first run against the fixed code,
which is recorded as "n.a. (covered)" in the failed-before column.

| D-id | severity | lens | test | failed before? | status |
|---|---|---|---|---|---|
| D141 | medium | B | `test_D141_continuationPiecesStartingWithAnyMarkOrModifierAreFound` | n.a. (covered) | covered by C2-m03-semantic-04 |
| D169 | medium | B | `test_D169_identicalVectorsInsertedTogetherStayReachable` | yes: 58/200 and 76/200 duplicates found, 142 and 124 orphans | fixed |
| D170 | medium | B | `test_D170_aFailedBatchLeavesTheBookkeepingConsistentWithTheIndex` | n.a. (covered) | covered by C2-m03-semantic-05 |
| D171 | medium | B | `test_D171_aHugeLimitReturnsEverythingWithoutGrowingTheWorkspace` | n.a. (covered) | covered by C2-m03-semantic-03 |
| D172 | medium | B | `test_D172_aDamagedIDTableIsRefusedAtOpen` | yes: all six crafted tables accepted | fixed |
| D173 | medium | B | `test_D173_normalizationFormsOfAnIDAreOneRow` | n.a. (covered) | covered by C2-m03-semantic-08 |
| D174 | medium | B | `test_D174_aWiderQuantizationIsRefusedBeforeEncoding` | n.a. (covered) | covered by C2-m03-semantic-02 |
| D175 | medium | B | `test_D175_aSampleWithoutSpreadKeepsTheUniformRange` | yes: scales 3.9e-9, −0.5 round-trips to 0.4999995, range 0.048 | fixed |
| D181 | medium | B (also service) | `test_D181_oneMalformedVectorDoesNotCostTheBatchItsVectors` | yes: the batch threw `32 dimensions, expected 64` (with `upsertValid` stubbed onto the strict form) | fixed on this side; core must call `upsertValid` (Needed elsewhere) |

Full target after the mediums: `Executed 197 tests, with 3 tests skipped and 0 failures`.

| D-id | severity | lens | test | failed before? | status |
|---|---|---|---|---|---|
| D32 | low | both | `test_D32_scriptPathsInTheScriptsExist` | n.a. (covered) | covered by C2-m03-semantic-14 |
| D33 | low | both | `test_D33_nonSpecialAddedTokensAreRefusedByName` | yes: a non-special added token loaded | partial: `byte_fallback` (by 09) and non-special added tokens are refused by name; a `Precompiled` map other than `nmt_nfkc` cannot be told apart without the reference map, which is not available offline, and stays documented in `TokenizerLoader` |
| D99 | low | A | `test_D99_aSetInAnotherScriptFallsBackToTheBaseSet` | yes, 5 assertions: `zh-Hans` served `zh-Hant-TW`, `zh-TW`, `zh-Hant`; `sr-Latn` served `sr-Cyrl-RS` | fixed |
| D106 | low | A | `test_D106_theProviderEncodesDocumentsWithTheDocumentPrefix` | n.a. (covered) | covered by C2-m03-semantic-10 |
| D108 | low | A | `test_D108_cancellationIsCheckedBeforeEveryInsertionOfAnInterruptibleBatch` | yes: interval 128; 128 rows linked after a pre-cancelled insert | fixed (checks before every insertion of an interruptible batch and of a build; the search inside an insertion still does not check, so no node is left half-linked, documented) |
| D109 | low | A | `test_D109_aStoredVerdictIsNotReusedOnASmallerDevice` | yes, 5 assertions: the restored verdict enabled the stage on a 2 GB device | fixed |
| D111 | low | A | n.a. | n.a. | info-documented: the budgets are binary megabytes, the unit the fixtures' `PerformanceBudget` and the scripts use throughout the package, and the specification writes "MB" without defining it; `SemanticLimits` now says so and gives the 4.9% difference. Changing the unit is a package-wide decision (fixtures, scripts, tests), not this product's |
| D113 | low | A | `test_D113_theCrossEncodersLoadedMemoryIsGated` | n.a. (covered) | covered by C2-m03-semantic-01 |
| D120 | low | A | n.a. | n.a. | info-documented: `TextTokenizing.tokenize` says the reference extracts special tokens spelled in text and that a pipeline computing item vectors must encode with `split_special_tokens=True` (or keep such spellings out of item text) to agree with on-device vectors. The injection guard stays on both paths: the spec's item text is a deterministic composition the host controls |
| D195 | low | B | `test_D195_idsOutsideTheVocabularyAreRefused` | yes, 3 assertions (a template id of 999, a negative WordPiece id, a negative added-token id all loaded) | fixed |
| D196 | low | B | `test_D196_addedSpecialTokensAreNeverProducedFromText` | yes: `cat [MASK]` → `[5, 4]` | fixed |
| D197 | low | B | `test_D197_malformedSequenceStepsAreRefused` | n.a. (covered) | covered by C2-m03-semantic-09 |
| D198 | low | B | `test_D198_aNullNormalizerAppliesNoNormalization` | n.a. (covered) | covered by C2-m03-semantic-09 |
| D199 | low | B | `test_D199_anInvalidationDuringPersistenceWins` | yes: 163 bytes stayed persisted; the next launch reused them | fixed |
| D200 | low | B | `test_D200_aTaskCancelledDuringTheLoadDoesNotPredict` | yes: the prediction ran (count 1) | fixed |
| D201 | low | B | `test_D201_percentileOfANaNFractionIsTheSlowestSample` | crash: `Fatal error: Double value cannot be converted to Int because it is either infinite or NaN` | fixed |
| D202 | low | B | `test_D202_thePairCountIsClampedThroughItsSetter` | crash: `Fatal error: Index out of range` | fixed |
| D224 | low | B | Python: `PublishingTests` in `Scripts/semantic/test_vocabulary_pruning.py` (run here, 15 tests OK) | n.a. (the scripts cannot run a conversion here) | fixed: both scripts convert into the work directory and `publish()` only after `enforce_budget` and `write_tokenizer`; `py_compile` clean |
| D259 | low | B | `test_D259_aReopenedProvisionalSetIsRefittedWhenItReachesTheSampleCount` | yes, 8 assertions: the reopened set kept the uniform range at 500 rows | fixed |
| D260 | low | B | `test_D260_anEmbeddedBatchIsStoredThroughACancellation` | yes: 128 of 160 embedded items stored | fixed |
| D261 | low | B | with D108 (`insertionCheckInterval` ≤ 16 asserted) | yes (interval 128) | fixed: 16-insertion chunks, and the `SemanticIndex` doc says what a search waits for |
| D270 | info | B | `test_D270_paddingRowsDoNotPoisonTheMean` | yes: `[nan, ...]` pooled | fixed |
| D271 | info | B | `test_D271_theTruncationDocumentationMatchesTheRule` | n.a. (covered) | covered by C2-m03-semantic-14 |
| D43 (coordinator's addition: the gate's memory floor vs reported memory) | medium | A | `test_D43_memoryIsCountedAsTheDeviceIsSold` | yes, 4 assertions: 5.29 GiB read as 5, 7.25 GiB as 8 → 7, the 6 GB device refused a 6 GB floor | fixed |
| D8 (core's entry; this side's hook) | high (core) | both | `test_D8_theModelCanBeLoadedOutsideAQuery` | n.a. (the defect is core's race; the hook is new) | hook provided: `SemanticIndex.prepareModel()`, `EmbeddingProvider.prepare()`; core must call it (Needed elsewhere) |

Full target after the lows, D43 and D8: `Executed 218 tests, with 3 tests skipped and 0 failures`.

### Notes on the low entries

- **D33** (byte fallback: covered by 09). Non-special added tokens are now listed among the
  unsupported features. The remaining approximation is the `Precompiled` character map: the
  loader takes it to be `nmt_nfkc` (NFKC + SentencePiece's whitespace rules), which is the map
  of every SentencePiece model this package targets; telling an `nmt_nfkc_cf` map apart would
  need the reference map's bytes to compare against, which this machine does not have (no
  Hugging Face library, no network use). The doc comment says exactly that.
- **D99**: the matcher's answer counts only when the language and the script agree; scripts are
  read from the tags as given because `Locale.canonicalLanguageIdentifier` drops a language's
  default script (`sr-Cyrl-RS` → `sr-RS`). Chinese without a script subtag is read by region
  (TW, HK, MO → Hant). Core's `LanguageTag.chain` (the core owner's fallback-chain finding) and
  this resolver should eventually share one script-aware rule: Needed elsewhere.
- **D108, D261**: `HNSWIndex.insertionCheckInterval` is 16 (was 128): a bulk insertion longer
  than that is checkpointed (05), checks cancellation before every insertion and yields every
  16; a build does the same. The search inside one insertion still runs with `checksCancellation:
  false`, so a node is never left half-linked; the type doc says so, and `SemanticIndex`'s doc no
  longer claims searches never wait: they wait for at most the insertion in progress and one
  chunk, plus the quantization of a set being created.
- **D109**: a reused verdict that enables the stage is held against the memory threshold again
  (persisting `insufficientMemory` when it fails), and the live fingerprint carries the device
  model (`hw.machine`, `hw.model` on a Mac): verdicts written before carry none and are measured
  again once. The three-argument `fingerprint(appVersion:appBuild:systemVersion:)` stays, as the
  format of those old verdicts.
- **D199**: `invalidate()` bumps a generation; a verdict is persisted only under the generation
  its decision started in, and a write an invalidation overtook is undone. The test parks the
  gate's clock reading between the invalidation check and the write, as the report's probe does.
- **D259**: a set reopened with the uniform range and fewer rows than the sample count is
  provisional; when a batch takes it to the sample count the ranges are refitted first, from the
  stored rows and the batch's own values (`compacted(refitting:observing:)`), and the batch is
  then stored at the fitted precision (asserted per component against half the new step). With
  that, B2's "worth it" rule was set at a step shrinking by a quarter (it was by half, which a
  64-dimension unit-vector fit does not reach).
- **D260**: both the periodic and the final `storeMissing` run in a task of their own, like the
  failure path did; the test cancels the caller quietly while the fifth batch is being stored
  (a refit at a sample count of 150) and finds all 160 items stored.
- **D43**: `wholeGigabytes` rounds up to the next whole gigabyte when the shortfall is within 12%
  of it (the figure core's device gate uses), down otherwise: 1.96, 2.76, 3.68, 5.29 and 7.25 GiB
  read as 2, 3, 4, 6 and 8; a device reporting just over 5 GiB reads as 5. A 4 GB device still
  fails a 6 GB floor (asserted through the gate), a 6 GB device measures.
- **D8** is core's: `SearchService.semanticPhase` starts the cap timer and the encode together,
  and the first encode loads the model. This side cannot move the load out of the race, but now
  offers `SemanticIndex.prepareModel()` (and `prepare()` on both Core ML adapters, with the usual
  budget checks and nothing encoded) for core to call when the service is prepared or comes to
  the foreground, outside any query.

### D169 — identical or near-identical vectors inserted together become unreachable

Confirmed: `select` (`HNSWOperation.swift:347-355`) prunes a candidate only when it is strictly
closer to a chosen node than to the pivot, so exact ties are all "diverse"; `connect`'s
insertion sort keeps arrival order among equal distances, so the new node sorts last and is the
one dropped when a full list of identical rows is re-selected. Failure before (test run alone):
`consecutive: ("76") is not equal to ("200")`, `only duplicates: ("58") is not equal to
("200")`, `124`/`142` level-0 nodes with no incoming link.

Design (spec is silent on duplicates; chosen for a guarantee rather than a heuristic):
1. `HNSWOperation.connect`: ties on distance go to the most recent node (the new node sorts
   first among equals); `settleTies` orders the insertion's search results the same way. A run
   of identical vectors then links up as a chain: each node keeps links from the ones inserted
   after it.
2. `HNSWGraph` keeps per-node bottom-layer in-degrees once links are in memory (counted from the
   blocks when a mapped graph is first changed; never persisted, so graph files are unchanged).
3. `connect` on the bottom layer never drops a link that is its target's only incoming one: the
   dropped node takes the place of the lowest-ranked chosen node that has another incoming link
   (or of the new node, which finds its own link elsewhere). `link` ends by placing a node that
   every neighbour pruned into its nearest neighbour's list, in place of a link whose target has
   another. The one pathological case, a block whose links are all sole links, keeps the
   selection (documented).
4. Test: 600 random + 200 identical, 200 identical alone, interleaved, and 200 near-identical
   (noise 0.002) vectors: the HNSW search finds every duplicate the exhaustive search does, and
   every node but the first has an incoming link; through `SemanticIndex`, 300 items plus 120
   sharing a vector: `nearest(limit: 1000)` returns all 420 once.

### D172 — a damaged id-offset table is accepted at open

Confirmed: `init(data:)` checked the last offset only. Failure before: six crafted 3-row files
(offsets `[0, 3, 2, 3]`, an offset past the blob, a first offset of 1, a sorted ordinal beyond
the rows, a repeated ordinal, ordinals out of id order) all opened. Design: at open, the offsets
must ascend from 0 to the blob length, and the sorted ordinals must name every live row once,
in ascending id order (a pass over the id tables, which the type doc now states; the vectors
are still untouched; the open-maps test's resident bound holds). Any violation is `corruptFile`.

### D175 — a sample without spread collapses the ranges

Confirmed: `fitted` floored a range at `max(widest * 0.02, 1e-6)`, so identical vectors gave a
step of 3.9e-9. Failure before: `scales: [3.937008e-09, ...]`, `("0.4999995") is not equal to
("-0.5")`, a never-moving dimension's range `0.0478` instead of at least 0.25. Design (the
report's suggestion, both parts): `VectorQuantization.minimumSampleSpread` (0.05): a sample whose
components stay within that of each other on every dimension is not fitted, the uniform range is
returned; `minimumFittedRange` (0.25, an eighth of the uniform range): no fitted dimension is
narrower, so a dimension that never moved in the sample still stores unit-vector components that
move within 0.125 of it. With B2, a set that fell back to the uniform range is refitted at its
first compaction once real spread has been seen. The `SemanticIndex` end-to-end assertion of the
test (500 vectors stored after 300 identical ones keep cosine ≥ 0.99 with their originals) passed
on the audited code as well and is a guard, not the evidence.

### D181 — one malformed vector refuses the whole batch

Confirmed: `upsert` validates every vector first and throws on the first bad one. Failure before
(with `upsertValid` stubbed onto `upsert`): `caught error: "32 dimensions, expected 64"`. Design:
`SemanticIndex.upsertValid(_:) -> [SearchableID: String]` stores every vector of the right
length with a direction and returns the refused ids with the reason; `upsert` keeps its
all-or-nothing contract because it is what core's `SemanticSearching` boundary names and what the
existing tests assert. Core's `upsertVectors` should call `upsertValid` and report the refused
ids as the items' loss, not the context's: see "Needed elsewhere".

## Needed elsewhere

For the owner of the test gates (CI):
- Run the pruning and publishing unit tests of the conversion scripts, which need only the
  standard library, in the `unit` job of `.github/workflows/ci.yml`, from the repository root:
  `python3 Scripts/semantic/test_vocabulary_pruning.py` (15 tests, under a second). They cover
  the vocabulary pruning the 80/60 MB budgets depend on (C2-m03-semantic-14) and the publish
  step (D224).
- The quality-targets step `HNSW recall and latency at 100,000 vectors` no longer carries the
  isotropic run's latency assertion (C2-m03-semantic-06). Its two real latency gates failed here
  on a machine at load 200+ and must be read on a quiet runner (or the device); the numbers of
  both release runs are in the 06 section.

For the owner of core (`Sources/ZTronSearchEngine`):
- **D181**: `SearchService.upsertVectors` should call `SemanticIndex.upsertValid(_:)` instead of
  `upsert(_:)` so one malformed item vector costs that item its semantic reach, not the context.
  The boundary `SemanticSearching` is core's: add `func upsertValid(_ vectors: [SearchableID:
  [Float]]) async throws -> [SearchableID: String]` with a protocol-extension default that calls
  `upsert` and, on error, returns every id with the error's description, so other providers keep
  compiling; `SemanticIndex` implements it already (reasons are plain strings so core needs no
  type from this product). Report the refused ids as those items' loss in the diagnostics.
- **D8**: the model load runs inside `semanticPhase`'s 300 ms race and each cold query counts a
  breach. This product offers `SemanticIndex.prepareModel()` (loads with the budget checks, encodes
  nothing). Core should add `func prepare() async throws` to `SemanticSearching` (default: nothing)
  and call it when the service is prepared and when the app comes to the foreground, outside any
  query; and not count a timeout toward `breachesBeforeDisable` while the model was loading
  (`prepareModel` run just before the first query, or a load-in-progress signal, both work). The
  cross-encoder has `prepare()` too for the rerank cap (D179).
- **C2-m03-semantic-03 / C2-m03-semantic-13**: the semantic index now clamps a search's limit to
  the live vectors and to `HNSWConfiguration.maximumSearchBreadth` (4,096); it does not clamp to
  the spec's 50, because core asks for up to 200 for constrained queries today. When the
  constrained-query change lands, `SearchLimits.semanticNeighbours` (50) is the one place that
  applies section 10's bound; nothing on this side needs to change for it.
- **C2-m03-semantic-08 / D173 / report #21**: `QuantizedVectorStore` finds a mapped row under
  the NFC and NFD spellings of its id and keeps the spelling the host used last. If
  `SearchableID` normalizes to NFC at construction, this stays correct (every spelling arrives
  NFC); until then, core's byte-wise `LexicalIndex.resolve` and this product agree on ids the
  host spells consistently, and this product no longer duplicates rows when it does not.
- **D99**: `VectorSetCatalog.resolve` now rejects a same-language set in another script, with a
  small rule of its own (script subtag, or region for Chinese). Core's `LanguageTag.chain` is the
  place for one shared, script-aware fallback chain; when it exists this resolver should call it.
- **D1**: vector files now record a content fingerprint of the embedding model
  (`EmbeddingProvider.modelFingerprint()`, computed by `CoreMLEmbeddingProvider` from the model's
  files once per process). A host that ships its own `EmbeddingProvider` may return one; `nil`
  keeps the old behaviour (id string only).
- **C2-m03-semantic-01**: the Core ML adapters now release and refuse a model whose load adds more
  than its resident budget to the process footprint (`SemanticError.modelResidentOverBudget`,
  sticky for the process). Core treats it like any provider failure (channel degraded); a host
  that wants the old on-disk-only behaviour sets `residentBudget` higher.

For the owner of the chat and MLX gates (D43): the rerank gate counts memory with the same rule
as core's device gate (round up within a 12% reservation): `RerankCalibrationGate.wholeGigabytes`
is public and can be shared.

For the owner of the fixtures: `PerformanceBudget.embeddingModelBytes`/`rerankerModelBytes`
(80/60 MiB) are now what the adapters enforce at load, so `PerformanceTests` can assert them
against `residentFootprint` once a model is available on a device.

## Final proof

All at commit `c242a7c` (every fix) on 2026-11-20, machine load 4–9 (quiet compared with the
day before).

- `swift build` and `swift build --build-tests`: zero warnings after every step; the release
  build of the exported tree: zero warnings.
- The semantic target, debug: `Executed 218 tests, with 3 tests skipped and 0 failures
  (0 unexpected)` (the 3 skipped are the large runs, on request only).
- Thread Sanitizer on the findings tests (`swift test --sanitize=thread --filter
  Findings_SemanticTests`, own build directory): `Executed 46 tests, with 0 failures
  (0 unexpected) in 9.798 s`, EXIT 0, no ThreadSanitizer report; `uptime` 6.50 → 8.67. The
  actor, the stores, the gate and the adapters are all exercised by those tests.
- Release, `ZTRON_SEMANTIC_LARGE=1`: `Executed 218 tests, with 0 failures (0 unexpected) in
  103.392 s`, EXIT 0, numbers in the 06 section.
- The whole `swift test` (every target, debug, `uptime` 11.02 → 5.22), EXIT 0, zero `error:` or
  `warning:` lines:
  - `ZTronSearchFixturesTests`: `Executed 68 tests, with 1 test skipped and 0 failures (0 unexpected) in 34.513 s`
  - `ZTronSearchEngineUITests`: `Executed 61 tests, with 0 failures (0 unexpected) in 7.734 s`
  - `ZTronSearchEngineTests`: `Executed 279 tests, with 18 tests skipped and 0 failures (0 unexpected) in 276.098 s`
  - `ZTronSearchEngineSemanticTests`: `Executed 218 tests, with 3 tests skipped and 0 failures (0 unexpected) in 44.577 s`

  Every skipped test is one of the targets' own on-request runs, unchanged by this work: the
  three `ZTRON_SEMANTIC_LARGE=1` runs, the fixtures' `ZTRON_FIXTURES_DISTRACTORS` set, core's
  `ZTRON_TUNE_SIGNALS=1` sweep and its 17 `PerformanceTests`, which assert budgets on release
  builds only.
