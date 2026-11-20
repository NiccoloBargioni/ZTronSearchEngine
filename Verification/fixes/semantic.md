# Fixes — semantic product (`Sources/ZTronSearchEngineSemantic`)

Findings of `Verification/REPORT.md` for module m03-semantic (cycle 2) and the aging risks D1, D2,
B1, B2 of `Verification/AGING_RISKS.md`, fixed with the failing-test-then-fix protocol. Every
test is in `Tests/ZTronSearchEngineSemanticTests/Findings_SemanticTests.swift`, one method per
finding, named after its id. The code before the fixes is commit `cee4620` plus the
documentation-only commit `1473763`.

The machine was shared with other builds and simulators while this was done (load averages of
40–230 on 8 cores); every timing below is indicative, and `uptime` is quoted next to it.

## Status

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
| C2-m03-semantic-01 | medium | `test_C2_m03_semantic_01_aModelOverItsResidentBudgetIsReleasedAndRefused` | yes, 4 assertions (API surface stubbed) | 5 (4 done: surface; 1 left: the check in `load()`) | _not yet_ | _pending_ | in progress |
| C2-m03-semantic-09 | low | `test_C2_m03_semantic_09_unsupportedTokenizerFeaturesAreRefusedByName` | yes, 7 assertions | 4 (0 done) | _not yet_ | _pending_ | in progress |
| C2-m03-semantic-10 | low | `test_C2_m03_semantic_10_itemsEmbeddedOnDeviceGetTheDocumentPrefix` | yes, 1 assertion (API surface stubbed) | 4 (1 done: surface) | _not yet_ | _pending_ | in progress |
| C2-m03-semantic-14 | low | `test_C2_m03_semantic_14_documentedScriptPathsExist` | yes, 9 assertions | 3 (1 done: the test) | _not yet_ | _pending_ | in progress |
| C2-m03-semantic-06 | low | n.a. (test-integrity: the fix is in `HNSWRecallTests`) | n.a. | designed, not started | | | not started |
| D1 (model content fingerprint) | aging, medium | _planned_ | | designed, not started | | | not started |
| D2 (pinned conversions) | aging, medium | _planned_ | | designed, not started | | | not started |
| B1 (automatic compaction) | aging, medium | _planned_ | | designed, not started | | | not started |
| B2 (refit on compaction) | aging, low–medium | _planned_ | | designed, not started | | | not started |

Checkpoint at commit "Fix C2-m03-semantic-05, -07, -08, -11, -12; WIP ..." (2026-11-20): the tree
builds with zero warnings; the four "in progress" tests fail by design until their fix commits.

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

## Needed elsewhere

_pending_
