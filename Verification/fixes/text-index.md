# Text pipeline, lexical index, query planner, scan engine: fixes for the verification findings

Owner: the text pipeline (`Text/`), the lexical index (`Index/`), the query planner (`Query/`), the
scan engine (`Scan/ScanEngine.swift`), with `Projection/SearchProjector.swift` for C1-s01-contracts-09
and `Contracts/Searchable.swift` for report #21. Branch `worktree-agent-aef208658eb0f6850`, on top of
`main` plus the merged `findings-fixes` (`e4101ee`).

Baseline in this worktree before any change: `swift build` clean,
`swift test --filter ZTronSearchEngineTests` -> `Executed 317 tests, with 21 tests skipped and
0 failures` (2026-11-19 17:21, load averages 161 / 66 / 77 during the run).

Every "before" output below comes from one run of the new test class on the unfixed code
(2026-11-20 09:08, load averages 622 / 250 / 101; the two tests that trap were run alone).
Every "after" output comes from runs on 2026-11-20 between 09:16 and 09:35 (load averages 7 to 90).

## Status: the original list

| # | finding id | severity | test method (`Findings_TextIndexTests`) | failed before? | fix steps | passes after? | full target result | status |
|---|---|---|---|---|---|---|---|---|
| 1 | C2-m01-text-index-03 | medium | `test_C2_m01_text_index_03_corruptInnerTablesAreRejectedWhenTheSegmentOpens`, `..._aCorruptCachedFileIsDiscardedAtLoad`, `..._anAcceptedCorruptSegmentNeverTraps` | crash (signal 5, "Not enough bits to represent the passed value" in `IndexSegment.init`); 3 assertions; crash (signal 5, "Index out of range" in `IndexSearcher.score`) | 7 | yes (3 tests) | 336 tests, 0 failures (see below) | fixed |
| 2 | Report #21 (C1-s01-contracts-11, C2-m01-text-index-06) | low | `test_report_21_canonicallyEquivalentIDsAreOneIDToTheIndexAndToComparable` | yes (8 assertions) | 3 | yes | same run | fixed: ids are NFC at construction; segment format v3 |
| 3 | C2-m01-text-index-09 | low | `test_C2_m01_text_index_09_moreThan64ClausesKeepTheirMatchBits` | yes (both strategies dropped "tail") | 1 | yes | same run | fixed |
| 4 | C2-m01-text-index-08 | low | `test_C2_m01_text_index_08_filterOnlyPagesAreTheSameWhateverTheMergeHistory` | yes (page became m000...m004 after the merge) | 2 | yes | same run | fixed |
| 5 | C1-s01-contracts-03 | medium | `test_C1_s01_contracts_03_twoCharacterCJKTitlesAreFoundUnderAnotherCJKSegmenter` | yes (9 assertions, every cross-segmenter query empty) | 2 | yes | same run | fixed |
| 6 | C1-s01-contracts-05 | medium | `test_C1_s01_contracts_05_variantsOfTheActiveLanguageAreSecondaryLanguages` | yes (12 assertions) | 2 | yes | same run | fixed |
| 7 | C1-s01-contracts-08 | low | `test_C1_s01_contracts_08_theFallbackChainDoesNotCrossScripts` | yes (8 assertions) | 1 | yes | same run | fixed |
| 8 | C1-s01-contracts-09 | low | `test_C1_s01_contracts_09_shadowedBaseSurfacesFeedLocalizedAltOnlyUnderThePolicy` | yes (4 assertions) | 2 | yes | same run | fixed; four tests that codified the old behavior updated (listed below) |
| 9 | C2-m01-text-index-10 | low | `test_C2_m01_text_index_10_theBareRecipeBreaksTurkishQueriesSoTheDotlessIStepStays` | n.a.: the deviation is kept (passes before and after) | 0 | yes | same run | not fixable here: removing the step breaks Turkish queries; kept with the justification below |
| 10 | C2-m01-text-index-12 | low | `test_C2_m01_text_index_12_heavierFieldsAreAdmittedFirstWhenTheCandidateCapIsReached` | yes (top 5 were t000...t004) | 3 (shared with D136/D38) | yes | same run | fixed |
| 11 | C1-s03-engine-api-07 | low | `test_C1_s03_engine_api_07_scanScoringChecksCancellationEveryThousandPostings` | yes ("1 is less than 4") | 2 | yes | same run | fixed |
| 12 | C2-m01-text-index-11 | low | `TextPipelineTests.testTrigramFilterIsLossless` (seeded), `test_C2_m01_text_index_11_queriesAreAnsweredFromTheOldIndexWhileTheRebuildIsHeldOpen`, inner corruption by the #1 tests | n.a. (test-integrity finding) | 3 | yes | same run | fixed |
| 13 | C1-s01-contracts-10 remainder | low | `test_C1_s01_contracts_10_aFilterRecordUnknownToTheSchemaNeverMatches` | yes (3 assertions, both strategies matched `platform=watch`) | 1 | yes | same run | fixed |
| 14 | Performance (C2-m06-tests-gates-02, C2-m01-text-index-02) | high | `test_performance_aChunkedParallelBuildIsByteIdenticalToOneBuild` (results identical) | n.a. (measured, see Performance) | 5 | yes | 363 tests, 0 failures | partial: rebuild 1.1-1.4x faster, upsert 1.3-1.6x faster in A/B runs at load 8-12; both budgets still missed (rebuild 1.6-2.3x, upsert 2.5-3.6x over the scaled allowance) |

Full target results (`swift test --skip-build --filter ZTronSearchEngineTests`):
- after findings 1-13 (first batch), 09:34, load 56 / 48 / 73: `Executed 336 tests, with 21 tests
  skipped and 9 failures`, the 9 being the four pre-existing tests that asserted the always-indexed
  base surface (finding 8); after their update, 09:36 -> 09:40, load 15 -> 5: `Executed 345 tests,
  with 21 tests skipped and 0 failures`;
- after the performance work and the second verification's entries, 10:11 -> 10:16, load 8 -> 5.6:
  `Executed 363 tests, with 23 tests skipped and 0 failures` (the two new skips are the release-only
  measurement harness).
`swift build`: zero warnings after every step.

## Status: the second verification (TWO_LENS_VERIFICATION_2026-11-20)

| D-id | severity | lens | test | failed before? | status |
|---|---|---|---|---|---|
| D38 | high | A | `test_D38_fuzzyCorrectionsNeverPushExactMatchesOutOfTheLexicalList` | report probe (A4 crowding: lexical list 0 of 50 with fuzzy on); written with the fix | fixed with #10 (admission: lexical alternatives before fuzzy corrections) |
| D134 | high | B | `test_D134_offsetTablesAndAFullIDTableAreRejectedAtOpen`, `test_D134_aPostingNamingADocumentPastTheSegmentThrowsInsteadOfReadingOutOfBounds`, `test_D134_trigramRunsNamingTermsPastTheVocabularyAreIgnored` | report probes (accepted offsets, ASan heap overflow in `score`, trigram overflow); my #1 before-run trapped on the same tables | covered by #1 |
| D135 | high | B | (`TopSelector.accepts` guard; clamps by the service owner) | report probe | covered: the service owner's `didSet` clamps plus `TopSelector.accepts` returning false for a limit of zero or less; no dedicated test yet |
| D136 | high | B | `test_D136_theBestMatchIsAdmittedWhateverTheSegmentLayout` | report probe (B3: "best" missing after a later upsert) | fixed with #10 (admission by contribution, then id) |
| D22 | medium | both | `test_D22_scriptAndRegionalVariantsOfEarlierPreferencesStaySecondary` | same mechanism as #6 (failed before) | covered by #6 |
| D52 | medium | A | `test_D52_theChainRejectsWhatApplesMatcherRejects` | same mechanism as #7 (failed before) | covered by #7 |
| D148 | medium | B | `test_D148_hugeVarintLengthsInTheMetadataAndTheStoreThrowInsteadOfTrapping` | report probe (signal 5 on huge section offsets and string lengths); my #1 before-run trapped on the section table | covered by #1 |
| D149 | medium | B | `test_D149_anIDInAnotherNormalizationFormReplacesAndRemovesTheStoredDocument` | same mechanism as #21 (failed before) | covered by #2 |
| D152 | medium | B | `test_D152_matchAllListsAreTheSameForEveryUpsertHistory` | same mechanism as #4 (failed before) | covered by #4 |
| D154 | medium | B | `test_D154_D155_hugeCandidateAndExpansionLimitsNeitherTrapNorReserveByTheCap` | report probe (arithmetic overflow in `TopSelector.init`) | fixed with #10 |
| D155 | medium | B | same test | report probe (allocation failure in `prepareScratch`) | fixed with #10 |
| D194 | low | B | `test_D194_shadowedAndSecondaryKeywordsStayOneElementEach` | written with the fix | fixed with #8 |
| D231 | low | B | `test_D231_plansPastSixtyFourClausesKeepEveryMatchedDocument` | same mechanism as #3 (failed before) | covered by #3 |
| D85 | low | A | `test_C1_s01_contracts_10_aFilterRecordUnknownToTheSchemaNeverMatches` | - | covered by #13 for matching, by the service owner for logging; `document(for:)` still returns the stored record as projected (the record is ignored for matching, not erased from the projection) |
| D100 | low | A | `test_C2_m01_text_index_10_...` | - | info-documented: see #9 |
| D138 | medium | B | `test_D138_halfwidthKatakanaWithSoundMarksFoldToOneSpelling` | report probe (B1: ﾃﾞｰﾀ folded to [30C6 3099 30FC 30BF]); written with the fix | fixed; normalizer version 2 |
| D139 | medium | B | `test_D139_theChineseTokenizerFollowsTheScriptSubtagBeforeTheRegion` | report probe (B1: zh-Hans-HK -> zh-Hant) | fixed |
| D140 | medium | B | `test_D140_aBridgedStringTokenizesLikeANativeOneInLinearTime` | report probe (B1: 495 KB bridged text 16.5 s) | fixed |
| D150 | medium | B | `test_D150_aDocumentDecodedWithFewerLanguageTagsThanAltSurfacesIsStoredAndReadBack` | report probe (B2: round trip "unexpected end of data") | fixed |
| D151 | medium | B | `test_D151_aMergeDropsTheKindsAndFiltersOnlyDeletedDocumentsCarried` | report probe (B2: merged kinds [secret-kind, tool]) | fixed |
| D153 | medium | B | `test_D153_aWordHeldWholeByOneDocumentDoesNotHideItsBigramsInAnother` | report probe (B3: corpus {A, B} -> [A]) | fixed (the fallback is also planned when the word is rarer than its rarest bigram) |
| D182 | medium | B | `test_D182_malformedVectorsAreSkippedAndTheSemanticOrderStaysTotal` | report probe (BG1: NaN item ranks first) | fixed |
| D184 | medium | B | `test_D184_deletionsMadeWhileAMergeRunsAreCarriedOver` | report probe (BG2: large merge never lands under a stream) | fixed (deletions carried over; `mergeStatistics.dropped` stays 0) |
| D185 | medium | B | `test_D185_anUpsertDuringCompactionOrSavingIsNotHeldUpAndIsKept` | report probe (BG2: one upsert waits for a whole-index merge) | fixed (the lock is released for the merge and the write; a gated test proves the mutation lands meanwhile) |
| D191 | medium | B | `test_D191_aPersistedIndexWhoseSecondaryLanguagesDifferIsDiscarded` | report mutation (BG3) | fixed (test added here; also touches: gates) |
| D31 | low | both | `test_D31_moreThanThreePinsNeverDisplaceOrganicResults` | - | covered: the service owner's `didSet` clamp on `EditorialPolicy.maximumPins`; asserted here |
| D101 | low | A | `test_D101_theTokensOfAURLAreNeverFuzzedOrCompleted` | report probe (A4: "https://exemple.com/calk" found tool-calc) | fixed |
| D102 | low | A | - | - | not fixable here: the bounded distance is the optimal-string-alignment variant by design (the trigram filter's losslessness proof and the bit-parallel pattern assume it); the spec's "Damerau-Levenshtein" would need the unrestricted algorithm; for the spec owner |
| D103 | low | A | - | - | info-documented: the trailing-space rule ("the word is complete") is deliberate and tested (`TextPipelineTests.testLastTokenIsPrefixUnlessFollowedBySpaceOrAnIdentifier`); the spec owner decides whether 7.1 means the last token whatever follows it |
| D104 | low | A | - | - | partial / needs the service: a provider's failure is remembered only inside one `rank` or `applyingPins` call; across the phases of a query the service creates a ranker per `fuse`, so per-query memory belongs there |
| D193 | low | B | (asserted inside `test_D101_...`'s parse and `TextPipelineTests`) | report probe (B1: compound with U+2010 not exact-only) | fixed |
| D230 | low | B | - | - | not fixable here without a throwing build path: a segment of more than 65,535 kinds or 4 GB per section traps in `SegmentWriter`; both limits are far above the specification's 100k items; documented |
| D232 | low | B | `test_D232_aKindBoostForTheEmptyKindAppliesToEveryDocumentOfIt` | report probe (B3) | fixed |
| D233 | low | B | `test_D182_...` (the wrong-width first vector) | report probe (B4) | partial: `ScanEngine` takes the model's width and skips every other vector; the service has to pass `semantic.dimensions` (SearchService+Context.swift, not mine) for the width to be known before the first vector |
| D266 | low | B | `test_D266_resolveDropsARemovedSemanticNeighbour` | report mutation (BG3) | fixed (test added) |

## Findings

### 1. C2-m01-text-index-03 (with D134 and D148): corrupt inner tables

Confirmed on the baseline: `IndexSegment.init` trapped on a section offset of `UInt64.max`
(`Int(UInt64)`), accepted non-monotonic term, posting, store, id, filter and forward offset tables,
kind and filter ordinals out of range, a full id table and descending trigram keys; the readers then
indexed scratch arrays with ordinals decoded from the payloads.

Failure output before (two runs alone, one run of the load test):

```
Test Case '... test_C2_m01_text_index_03_corruptInnerTablesAreRejectedWhenTheSegmentOpens' started.
Swift/arm64e-apple-macos.swiftinterface:13900: Fatal error: Not enough bits to represent the passed value
error: Process '.../xctest ...' exited with unexpected signal code 5

Test Case '... test_C2_m01_text_index_03_anAcceptedCorruptSegmentNeverTraps' started.
Swift/ContiguousArrayBuffer.swift:695: Fatal error: Index out of range
error: Process '.../xctest ...' exited with unexpected signal code 5

Findings_TextIndexTests.swift:140: error: ... aCorruptCachedFileIsDiscardedAtLoad : failed - a segment whose kind table is overrun must not load
Findings_TextIndexTests.swift:144: error: ... XCTAssertFalse failed - the loader discards a file that fails to load
Findings_TextIndexTests.swift:146: error: ... XCTAssertEqual failed: ("5") is not equal to ("0")
```

(The first fuzz run after the table validation still trapped at `IndexSearcher.swift:861`,
`index[document]` with a negative ordinal from a first gap of zero; the unsigned compare below fixed it.)

Steps:
1. `ByteCoding.swift`, `ByteReader`: `varint()` rejects a tenth byte above 1; new `count()` rejects a
   length or element count larger than the bytes left; `string()` uses it. `IndexMetadata.decode` and
   `DocumentCodec.decode` read their counts with `count()`. Check: no trapping `Int(UInt64)` is left on
   a decode path; the existing persistence tests pass.
2. `ByteCoding.swift`: `readVarint` stops after five bytes (a `UInt32`), so a run of continuation
   bytes cannot walk past a section; a bounded `readVarint(_:_:before:)` for posting headers.
3. `IndexSegment.swift`, `init`: section offsets and lengths through `Int(exactly:)`, bounded by
   subtraction; then `validateTables`: every offset table starts at 0, never decreases and ends at its
   section's length (term, posting, id, store, filter, trigram, forward); every term has a posting
   header and a document frequency within the documents; the vocabulary is in ascending byte order;
   kind and filter ordinals are in range; id-hash entries point at documents and the table has an
   empty slot (so a probe ends); trigram keys ascend; the header totals equal the column sums of the
   field lengths. Payloads are not walked at open (that would read a whole memory-mapped file, spec
   section 10); the loops that decode them check every ordinal instead.
4. `IndexSegment.swift`, readers: `postingRange` checks the header it reads against the term's range
   and returns `nil` when inconsistent; `forEachTerm` stops at a term past the vocabulary;
   `ordinal(ofID:)` probes at most `idHashSlots` times.
5. `IndexSearcher.swift`: `admitCandidates` and `score` throw `corruptIndex` for a posting whose
   ordinal is negative or past the documents (one unsigned compare, folded into the existing
   end-of-interest test in `score`); the fuzzy list walks stop at a term past the vocabulary.
6. `SegmentMerger.swift`: postings and trigram runs stop at an ordinal past their maps.
7. Run the three tests; iterate on any trap the fuzz test finds (one found, see above).

Pass output after:

```
Test Case '... test_C2_m01_text_index_03_aCorruptCachedFileIsDiscardedAtLoad]' passed (0.008 seconds).
Test Case '... test_C2_m01_text_index_03_anAcceptedCorruptSegmentNeverTraps]' passed (0.620 seconds).
Test Case '... test_C2_m01_text_index_03_corruptInnerTablesAreRejectedWhenTheSegmentOpens]' passed (0.005 seconds).
	 Executed 3 tests, with 0 failures (0 unexpected) in 0.632 (0.633) seconds
```

The fuzz test flips a bit, or writes 0x00 or 0xFF, at 600 seeded positions of a serialized segment;
whatever still opens is searched (exact, prefix, fuzzy, phrase, filter-only and constrained
queries), read by id, completed, listed, mutated, compacted and serialized again.

Regressions: none (full target below). Files: `Index/ByteCoding.swift`, `Index/IndexSegment.swift`,
`Index/IndexSearcher.swift`, `Index/SegmentMerger.swift`, `Index/DocumentAnalysis.swift`.

No format change for this finding. Cost at open: the table checks read the fixed-width tables once
(a few MB for 100k documents), not the payload sections; measured in the performance section.

### 2. Report #21 (C1-s01-contracts-11, C2-m01-text-index-06, D149): canonically equivalent ids

Confirmed: `caf\u{00E9}` and `cafe\u{0301}` were equal but `<` disagreed, and the index kept two
documents and missed `contains`, `document(for:)` and `remove` across the spellings.

Failure output before:

```
Findings_TextIndexTests.swift:198: error: ... XCTAssertFalse failed - Comparable must agree with ==
Findings_TextIndexTests.swift:199: error: ... XCTAssertEqual failed: ("[99, 97, 102, 195, 169]") is not equal to ("[99, 97, 102, 101, 204, 129]")
Findings_TextIndexTests.swift:204: error: ... XCTAssertTrue failed - the index must find the id in its other spelling
Findings_TextIndexTests.swift:206: error: ... XCTAssertNotNil failed
Findings_TextIndexTests.swift:209: error: ... XCTAssertEqual failed: ("2") is not equal to ("1") - the two spellings are one document
Findings_TextIndexTests.swift:211: error: ... XCTAssertEqual failed: ("Optional(2)") is not equal to ("Optional(1)")
Findings_TextIndexTests.swift:214: error: ... XCTAssertEqual failed: ("1") is not equal to ("0") - a removal by the other spelling removes the document
Findings_TextIndexTests.swift:224: error: ... XCTAssertEqual failed: ("1") is not equal to ("0")
```

Decision: **normalize to NFC at construction** (the simplest of the two options; the semantic owner
keys by NFC already). Steps:
1. `Contracts/Searchable.swift`: `SearchableID.init(_:)` maps a raw value with any non-ASCII byte
   through `precomposedStringWithCanonicalMapping`; ASCII ids are untouched (the common case: a scan
   over the bytes, no conversion; a probe measured 43 ms for 200k conversions against 2.5 ms for the
   scan). `init(from:)` routes through it. Doc comment states the rule.
2. `Index/IndexSegment.swift`: `SegmentFormat.version` 2 -> 3 ("ids are stored in NFC"), so a cached
   file written with other spellings is rebuilt (`LexicalIndex.load` throws `versionMismatch` and
   discards it).
3. Test passes; `StrategyParityTests` (persisted index round trip) pass in the full run.

Pass output after: `test_report_21_canonicallyEquivalentIDsAreOneIDToTheIndexAndToComparable passed (0.002 seconds)`.
Files: `Contracts/Searchable.swift`, `Index/IndexSegment.swift`.

### 3. C2-m01-text-index-09 (D231): more than 64 clauses

Confirmed: 86 distinct katakana planned 82 bigram clauses; the document holding only the last two
was dropped by both strategies.

Failure output before: `Findings_TextIndexTests.swift:248: error: ... XCTAssertEqual failed: ("["head"]") is not equal to ("["head", "tail"]") - a document that matches only the clauses past the 64th must not be dropped` (twice: indexed and scan).

Step: `QueryPlan.matchBit(_:)` gives clauses from the 64th on the last bit instead of none; used by
the planner's `requiredMask`, by `IndexSearcher.score` and by `ScanEngine.search`. The mask is a
pre-filter; required phrases are verified on the text, so sharing a bit loses nothing.

Pass output after: `test_C2_m01_text_index_09_moreThan64ClausesKeepTheirMatchBits passed (0.014 seconds)`.
Files: `Query/QueryPlanner.swift`, `Index/IndexSearcher.swift`, `Scan/ScanEngine.swift`.

### 4. C2-m01-text-index-08 (D152): filter-only pages and merge history

Confirmed with a candidate cap of 50: page 1 was a000...a004 before three tier-2 batches merged,
m000...m004 after.

Failure output before: `Findings_TextIndexTests.swift:281: error: ... XCTAssertEqual failed: ("["m000", "m001", "m002", "m003", "m004"]") is not equal to ("["a000", "a001", "a002", "a003", "a004"]") - the first page of a filter-only query must not depend on the segment order`.

Steps:
1. `IndexSearcher.Selection`: a bounded binary heap of (segment, ordinal, key) whose root is the worst
   kept entry; `idPrecedes` compares two documents' id bytes.
2. The match-all branch offers every live document that passes the constraints and keeps the `limit`
   smallest ids (spec section 7 tie-break: equal scores order by id, which is also what the scan
   strategy returns). Cost: one id comparison per matching document beyond the first `limit`.

Pass output after: `test_C2_m01_text_index_08_filterOnlyPagesAreTheSameWhateverTheMergeHistory passed (0.018 seconds)`.
Files: `Index/IndexSearcher.swift`.

### 5. C1-s01-contracts-03: two-character CJK words across segmenters

Confirmed with NLTokenizer: 地図 is `[地, 図]` under zh-Hans and zh-Hant, 地图 is `[地, 图]` under
zh-Hant and ja, 地圖 is `[地, 圖]` under zh-Hans and ja; the field indexed as one word was never found.

Failure output before (9 assertions), for example:

```
Findings_TextIndexTests.swift:362: error: ... XCTAssertEqual failed: ("[]") is not equal to ("["ja-map"]") - Japanese title under a Simplified Chinese engine
Findings_TextIndexTests.swift:373: error: ... XCTAssertEqual failed: ("[]") is not equal to ("["zh-map"]") - Simplified title under a Japanese engine
Findings_TextIndexTests.swift:377: error: ... XCTAssertEqual failed: ("[]") is not equal to ("["tw-map"]") - Traditional title under a Simplified engine
```

Steps:
1. `Query/QueryParser.swift`: a free-text word of one unspaced character gets as `bigramFallback` the
   bigram tokens that straddle it and its unspaced neighbours (the tokenizer already emits them, the
   parser used to drop them); words of three or more characters keep their own bigrams.
2. `Query/QueryPlanner.swift`: a fallback bigram already planned for an earlier word (two adjacent
   single characters share one straddling bigram) is matched but not added twice.

The fallback still fires only when the single character has no alternative of its own (section 5,
rule 5: bigrams exist so segmentation differences do not matter); same-language queries plan exactly
as before (`InternationalizationTests.testCJKBigramTokenizationAndPrefixMatching` passes unchanged).

Pass output after: `test_C1_s01_contracts_03_twoCharacterCJKTitlesAreFoundUnderAnotherCJKSegmenter passed (0.014 seconds)`.
Files: `Query/QueryParser.swift`, `Query/QueryPlanner.swift`.

### 6. C1-s01-contracts-05 (D22): script and regional variants as secondary languages

Confirmed: `ResolvedLanguages(active: "pt-PT", secondary: ["pt-PT", "pt-BR"]).secondary` was `[]`,
and a pt-PT engine with `.explicit(["pt-BR"])` never indexed "Ponto de ônibus".

Failure output before (12 assertions), for example:

```
Findings_TextIndexTests.swift:384: error: ... XCTAssertEqual failed: ("[]") is not equal to ("["pt-BR"]")
Findings_TextIndexTests.swift:399: error: ... XCTAssertTrue failed - the other variant's surface feeds localizedAlt: ["Bus stop"]
Findings_TextIndexTests.swift:406: error: ... XCTAssertEqual failed: ("[]") is not equal to ("["stop"]") - a query typed in the second installed variant still hits (section 5, rule 3)
```

Steps:
1. `Text/LanguageTag.swift`, `ResolvedLanguages.init`: de-duplicate secondary tags by canonical tag,
   dropping only the active tag and repeats (spec 5.3: "the other entries in preferredLanguages").
2. `Projection/SearchProjector.swift`: a secondary language's surface feeds `localizedAlt` whenever it
   did not win the primary field (value comparison) instead of skipping every tag the active chain
   consumed; Apple's chain for pt-PT over [pt-PT, pt-BR] holds both, so the old rule hid pt-BR.

Pass output after: `test_C1_s01_contracts_05_variantsOfTheActiveLanguageAreSecondaryLanguages passed (0.019 seconds)`.
Files: `Text/LanguageTag.swift`, `Projection/SearchProjector.swift`.

### 7. C1-s01-contracts-08 (D52): the chain across scripts

Confirmed with `Bundle.preferredLocalizations` probes (scratch, 2026-11-20): over `[zh-Hans, en]`
Apple answers `en` for zh-Hant-TW, zh-TW and zh-HK; over `[zh, en]` it answers `en` for zh-Hant-TW
and `zh` for zh-CN; over `[sr, en]` it answers `en` for sr-Latn-RS and `sr` for sr-Cyrl-RS; over
`[pt-BR, en]` it answers `pt-BR` for pt-PT. With nothing else on offer (`[zh-Hans]` alone, or with
"Base", "und", "fr") it answers the arbitrary first entry, which the old code took for a match.

Failure output before (8 assertions), for example:

```
Findings_TextIndexTests.swift:422: error: ... XCTAssertEqual failed: ("["zh-Hans"]") is not equal to ("[]")
Findings_TextIndexTests.swift:427: error: ... XCTAssertEqual failed: ("["zh-Hant", "zh"]") is not equal to ("["zh-Hant"]") - the bare entry is Simplified, not a fallback for Traditional
Findings_TextIndexTests.swift:437: error: ... XCTAssertEqual failed: ("Optional("地图")") is not equal to ("Optional("Map")") - the base surface is the fallback when only another script is localized
```

Step: `LanguageTag.chain` puts the development language, English, on offer whenever it is not the
wanted language, so Apple's no-match answer is told apart from a match; an answer counts only when
it is one of the available tags and of the wanted language; the bare-language entry is appended only
when Apple accepts it for the preference (it refuses `zh` for zh-Hant-TW and prefers a regional
variant to it). Regions still cross. The static `chain(available:preference:)` tests of
`InternationalizationTests` pass unchanged.

Pass output after: `test_C1_s01_contracts_08_theFallbackChainDoesNotCrossScripts passed (0.001 seconds)`.
Files: `Text/LanguageTag.swift`.

### 8. C1-s01-contracts-09 (D194): shadowed base surfaces under the policy

Confirmed: under `ResolvedLanguages(active: "it")` the shadowed English title and text were in
`localizedAlt`, and an Italian `.none` engine found "frozen harbor".

Failure output before:

```
Findings_TextIndexTests.swift:457: error: ... XCTAssertEqual failed: ("["Frozen Harbor", "Layout of the harbor."]") is not equal to ("[]") - SecondaryLanguages.none: ...
Findings_TextIndexTests.swift:460: error: ... XCTAssertEqual failed: ("["Frozen Harbor", "Layout of the harbor.", "凍った港", "港の地図。"]") is not equal to ("["凍った港", "港の地図。"]") - only the secondary language's surfaces
Findings_TextIndexTests.swift:461: error: ... XCTAssertEqual failed: ("[Optional("en"), Optional("en"), Optional("ja"), Optional("ja")]") is not equal to ("[Optional("ja"), Optional("ja")]")
Findings_TextIndexTests.swift:472: error: ... XCTAssertEqual failed: ("["harbor"]") is not equal to ("[]") - under .none the shadowed base is not indexed
```

Decision (the spec is explicit enough: section 5 "the base surface is only a fallback", section 6
"secondary-language surfaces", 5.3 "the other entries in preferredLanguages"): a shadowed base
surface is a surface in the base language, so it feeds `localizedAlt` exactly when the policy covers
that language: under `.all`, or when a secondary language is the base language (`en-GB` covers an
English base). Under `.none` nothing but the active locale's surfaces is indexed. The unknown base
language (`searchLanguage == nil`) is covered only by `.all`.

Steps:
1. `Projection/SearchProjector.swift`: `covers(_:)` decides the shadowed base surfaces; keywords are
   appended one element each (D194), for the base and for secondary languages, so a phrase never
   matches across two keywords.
2. `Contracts/SearchEngineConfiguration.swift`: the `.none` doc comment states the rule.
3. Four tests codified the old behavior and now assert the policy: `InternationalizationTests
   .testLocalizedTitleWinsOverTheBaseTitleForTheActiveLocale` (empty under no secondary language, the
   old expectation under `secondary: ["en"]`), `InternationalizationTests.testLocalizedTitleWinsInSearch`
   (the Italian engine now has English as a second installed language, so the two surfaces still
   compete and the assertions are unchanged), `DatabaseSourceTests.testLiteralLocalizedKeyAndPerRowFieldsInOneRow`
   (`["凍った港"]`, language `ja`), `Findings_ServiceContextTests.test_C1_s01_contracts_02_...`
   (`localizedAlt == []` under the Italian engine) and `test_C2_m02_query_service_02_...` (its
   filter-edit queries search "special", a surface t0 still has under the Italian projection, instead
   of the shadowed English title). `RelevanceTests` (debug) are run in the final section: the golden
   set's cross-language queries use base-only items and its localized-title queries the localized
   title, so the change does not reach the gates.

Pass output after: `test_C1_s01_contracts_09_shadowedBaseSurfacesFeedLocalizedAltOnlyUnderThePolicy passed (0.003 seconds)`;
`InternationalizationTests`: `Executed 17 tests, with 0 failures`.
Files: `Projection/SearchProjector.swift`, `Contracts/SearchEngineConfiguration.swift`, and the four tests.

### 9. C2-m01-text-index-10 (D100): the dotless-i step

Spec section 5 rule 4 is exactly "NFKC, then folding(.caseInsensitive, .diacriticInsensitive,
.widthInsensitive, locale)". The engine adds one step: U+0131 folds to `i`. Measured with Foundation
(scratch probe, 2026-11-20): under `tr` the recipe folds "İstanbul" and "ISTANBUL" to "ıstanbul" but
"istanbul" to "istanbul"; under `en` it folds "IŞIK" to "isik" but "ışık" to "ısık". Removing the step
therefore breaks `InternationalizationTests.testQueryNormalizationFollowsTheFoldingRules` ("istanbul"
and "ISTANBUL" must find the Turkish item) and every Turkish query typed without the dot. **Kept**,
with the justification in the type's doc comment; `test_C2_m01_text_index_10_theBareRecipeBreaksTurkishQueriesSoTheDotlessIStepStays`
documents the incoherence of the bare recipe and that everything else is exactly the recipe. The
spec owner may want to amend 5.4 (D100's first option).

### 10. C2-m01-text-index-12 (with D136, D38, D154, D155): candidate admission

Confirmed: with ocrText weighted 50 and title 0.01 and a cap of 50, 100 title matches filled the
pool and the five OCR documents were never scored.

Failure output before: `Findings_TextIndexTests.swift:303: error: ... XCTAssertEqual failed: ("["t000", "t001", "t002", "t003", "t004"]") is not equal to ("["o0", "o1", "o2", "o3", "o4"]") - the matches of the heaviest field are admitted before the cap is reached`.

Design (spec section 10 bounds the scored candidates at 2,000; section 9.1 rule 3 wants identical
ranking across strategies; section 7 keeps the channels independent): when the postings exceed the
cap, the candidates are chosen by what they can score, never by where they are stored.

Steps:
1. `Query/QueryPlanner.swift`: `PlannedClause.lexicalMaximumDocumentFrequency` (admission is decided
   without the fuzzy corrections); `TopSelector` reserves `min(limit, 64) + 1` and `accepts` nothing
   under a limit of zero or less.
2. `Index/IndexSearcher.swift`, `admitCandidates`: clause by clause (required, then rarest lexical),
   lexical alternatives before fuzzy corrections, fields in descending profile weight, and inside one
   posting list the documents with the largest BM25F contribution first, ties by id, through the
   bounded `Selection` heap. The whole list is read when it holds more than the remaining slots.
3. `search` / `prepareScratch`: the cap is `min(limits.lexicalCandidates, documents)`, so a limit of
   `.max` scores every candidate without reserving by the cap; an oversized scratch from an earlier
   query is trimmed.

Cost: admission reads every posting list of the clauses it visits until the pool is full, where it
used to stop at the cap inside a list; linear in the postings of the query. Measured against the
15.1 budgets in the performance section.

Pass output after: `test_C2_m01_text_index_12_heavierFieldsAreAdmittedFirstWhenTheCandidateCapIsReached passed (0.009 seconds)`;
`test_D136_theBestMatchIsAdmittedWhateverTheSegmentLayout`, `test_D38_fuzzyCorrectionsNeverPushExactMatchesOutOfTheLexicalList`,
`test_D154_D155_hugeCandidateAndExpansionLimitsNeitherTrapNorReserveByTheCap` pass.
Files: `Index/IndexSearcher.swift`, `Query/QueryPlanner.swift`.

### 11. C1-s03-engine-api-07: scan cancellation cadence

Confirmed: 3 documents of 1,501 entries each, one checkpoint for 4,503 postings.

Failure output before: `Findings_TextIndexTests.swift:319: error: ... XCTAssertGreaterThanOrEqual failed: ("1") is less than ("4") - section 11 rule 4: a checkpoint at least every 1,000 postings`.

Steps:
1. `Scan/ScanEngine.swift`: `search` takes a `checkpoint` closure (default `Task.checkCancellation`)
   and exposes `postingCount`, so a test can count the checkpoints (no behavior change; the finding's
   test failed with this step alone).
2. The scoring loop counts every entry it walks or skips and calls the checkpoint at least every
   1,000, plus once before the loop (a search in an already cancelled task still throws at once).

Pass output after: `test_C1_s03_engine_api_07_scanScoringChecksCancellationEveryThousandPostings passed (0.012 seconds)`.
Files: `Scan/ScanEngine.swift`.

### 12. C2-m01-text-index-11: weak or nondeterministic tests

Steps:
1. `TextPipelineTests.testTrigramFilterIsLossless` draws its 4,000 pairs from
   `SeededGenerator(seed: 0x7E57_7219)` with the fixtures' own `index(below:)` and `int(in:)`, so a
   failure is reproduced by running the test again.
2. `test_C2_m01_text_index_11_queriesAreAnsweredFromTheOldIndexWhileTheRebuildIsHeldOpen`: a database
   context (the one source whose rebuild goes through a connection) behind the service owner's
   `GatedConnection`; the locale change is held inside its row read, five rounds of queries are
   answered from the old index meanwhile ("frozen" hits, "porto" does not, the generation is still
   `en`), a 20 s watchdog turns a hang into a failure instead of a deadlock, and after the gate opens
   the new index answers. Nothing sleeps to decide anything.
3. Inner corruption is covered by the three #1 tests (every table, payload ordinals, load path).

Pass output after: `test_C2_m01_text_index_11_... passed (0.007 seconds)`; `TextPipelineTests` pass in the full run.
Files: `Tests/ZTronSearchEngineTests/TextPipelineTests.swift`, `Findings_TextIndexTests.swift`.

### 13. C1-s01-contracts-10 remainder (D85): records the schema cannot decode

Spec 4.1: "typed cases are rebuilt with `Filter.init?(key:value:)` at query time ... unknown filter
records are ignored". Confirmed: `HardConstraints` compared raw records, so
`.string(key: "platform", value: "watch")` matched a stored `platform=watch` that `CatalogFilter`
cannot rebuild, in both strategies.

Failure output before:

```
Findings_TextIndexTests.swift:335: error: ... XCTAssertFalse failed - an unknown stored record is ignored, so nothing satisfies the key
Findings_TextIndexTests.swift:341: error: ... XCTAssertEqual failed: ("["watch"]") is not equal to ("[]") - indexed: the stored record is unknown to this build
Findings_TextIndexTests.swift:346: error: ... XCTAssertEqual failed: ("["watch"]") is not equal to ("[]") - scan: the same
```

Decision: a stored record this build cannot rebuild can match nothing; the only query record that
could equal it is one the schema cannot rebuild either, so the check is made on the query side.
Step: `Query/BM25F.swift`, `HardConstraints.init<Schema>`: a query filter whose record
`Schema.Filter(key:value:)` cannot rebuild gives its key an empty value set, which nothing satisfies;
`SegmentConstraints` and `ScanEngine` compare against the same sets, so both strategies agree.
Decodable escape-hatch records (`tier=pro`) still match.

Pass output after: `test_C1_s01_contracts_10_aFilterRecordUnknownToTheSchemaNeverMatches passed (0.002 seconds)`.
Files: `Query/BM25F.swift`.

## The second verification's entries that needed new code

All "before" evidence for these is the report's own probes (adapted as the tests named in the
table); the tests were written together with the fixes. After: `Findings_TextIndexTests`
`Executed 44 tests, with 0 failures` (10:09, load 6.7 / 13.5 / 34), and the index, parity, text,
ranking, highlighter and fuzzy classes `Executed 95 tests, with 0 failures`.

### D138 (with the normalizer version bump)

`SearchNormalizer.normalize` returns the folded string recomposed (NFC) on the non-ASCII path, so
"ﾃﾞｰﾀ" and "データ" are one spelling and the function is idempotent; `SearchNormalizer.version` is
2, so every persisted index is rebuilt once. `TextPipelineTests.testWidthFolding` still holds.

### D139

`TokenizerSession.languageKey(for:)` splits the tag into subtags: Hans or Hant decides, then a
Traditional region (TW, HK, MO), then Simplified.

### D140

`DocumentTokenizer.add` tokenizes a native, contiguous copy of each surface (`makeContiguousUTF8`),
so NLTokenizer, the apostrophe and connector byte walks and the span offsets are constant-time on
a string bridged from Objective-C. The test tokenizes a 60,000-word bridged text with spans and
checks the spans equal the native text's; the quadratic version took tens of seconds.

### D150

`DocumentCodec.encode` writes exactly one language entry per `localizedAlt` element (nil when the
document carries fewer tags), which is what `decode` reads. Well-formed documents encode as before.

### D151

`SegmentMerger` fills the merged kind and filter tables as live documents reference them, in
document order, so a value only deleted documents carried is gone and the result is byte for byte
the segment a build of the survivors gives (the test compares the bytes).

### D153

`QueryPlanner` plans the bigram fallback of an unspaced-script word also when fewer documents hold
the word as a token than hold its rarest bigram (other documents hold it inside a longer token);
a word every document holds whole plans exactly as before, so same-language queries do not move.

### D182 and D233 (partial)

`ScanEngine` skips a vector with a non-finite value, a zero norm or another width than the model's
(`vectorDimensions`, given by the caller, else the first valid vector's), and `RankFusion.precedes`
orders a NaN score last, so the sort stays total. The service has to pass the model's width for a
wrong-width first vector not to set it (SearchService+Context.swift is not mine).

### D184

`SegmentMerger.mergeWithMapping` returns, per input, the merged ordinal of every input ordinal.
`LexicalIndex.install(_:mergedFrom:)` compares each input's tombstones with the snapshot the merge
read, maps the deletions made meanwhile and deletes them in the merged entry (statistics stay
exact: `IndexEntry.delete` reads the merged forward list), so a merge that ran aside is installed
instead of dropped and redone; it is dropped only when an input entry vanished altogether.
`mergeStatistics` (inline, offActor, installed, carried, dropped / retried) records it.

### D185

`compact`, `save`, `serialized` and `compactedSegment` take the mutation lock only to snapshot the
entries and the metadata; the merge (and the file write) run without it; then the result installs
with carried-over deletions. A `save` that raced a mutation keeps the newer segments in memory and
records the snapshot's revision as persisted, so the next save writes again. The gated test pauses
a compaction and a save between snapshot and merge (`setPauseBeforeCompaction`, tests only),
performs an upsert and a removal meanwhile, and checks both land, are kept after the install, and
that the file holds the snapshot's state until the next save.

### D191

Tests only: a persisted index whose `secondaryLanguages` or `includesAllLanguages` differ from the
expected metadata is refused by `load(from:expecting:)` and the file discarded.

### D101

`QueryParser.urlSpans(in:)` finds the runs without whitespace that hold `://`, or a dotted host
followed by a `/` path; every token inside one matches exactly only (section 7.2).

### D193, D232, D135

`ScriptClass.isExactOnly` treats U+2010 and U+2011 as connectors; `ResultRanker.rank` starts its
kind-boost cache empty; `TopSelector.accepts` accepts nothing under a limit of zero or less (the
service owner's clamps keep the limits above zero).

### Thread Sanitizer

`swift test --sanitize=thread --scratch-path .build-tsan --filter 'Findings_TextIndexTests|IndexMaintenanceTests'`
(10:11 -> 10:13, load 8 / 12 / 30): `Executed 62 tests, with 0 failures`, no ThreadSanitizer report
(the first batch alone, 09:36: 28 tests, 0 failures, no report).

### Hooks for the gates owner (additive)

- `LexicalIndex.mergeStatistics`: `inline`, `offActor`, `installed`, `carried`, `dropped`
  (`retried` reads `dropped`), `@testable` internal, incremented where a merge runs on or off the
  actor and where its result is installed, carried or dropped.
- `QueryPlanner`: the bigram-fallback path accumulates `timings.lookup` before its `continue`, so a
  bigram clause's lookups reach `LexicalTimings.prefixLookup`.

## Performance (C2-m06-tests-gates-02, C2-m01-text-index-02; aging risk B5)

Budgets (spec 15.1, scaled by 6 on this Mac): locale rebuild of 100k items 2 s -> 333 ms here;
incremental upsert 0.1 ms per document -> 0.0167 ms here. Every number below carries the `uptime`
printed next to it; the machine was shared with other agents' builds throughout, so ratios between
runs made minutes apart are what count, not absolute values.

### Before (this branch after findings 1-13, release, `swift test -c release -Xswiftc -enable-testing --filter PerformanceTests`)

09:40 -> 09:42, load averages 7.6 / 19 / 51 at the start and 7.3 / 16 / 46 at the end:

- lexical rebuild on locale change, 100k items (worst of 2): **659 ms** (allowed 333; 2.0x)
- incremental upsert, new documents: **0.051 ms** per document (allowed 0.0167; 3.1x); replaced:
  **0.066 ms** (3.9x); one call upserting 100 documents p50 5.9 ms; NLTokenizer alone 0.014 ms per
  document of 57 words
- the admission change of finding 10 against the 15.1 budgets: prefix lookup 0.003 ms (0.5 allowed),
  BM25F scoring 0.159 ms (0.5), fuzzy expansion 0.344 ms (1.0), first snapshot 1.07 ms (2.0): within
- the same five tests on the pre-change snapshot `e4101ee` (09:47 -> 09:49, load 12 -> 188: another
  agent's build landed mid-run): rebuild 1,376 ms, upsert 0.059 / 0.074 ms, scoring 0.069 ms, so no
  before/after ratio can be read off that run; the DB-source gates (`testDatabaseSources`, not mine)
  failed on both snapshots under load.

Phase breakdown (`TextIndexMeasurements`, release, `ZTRON_MEASURE=1`, 09:43 -> 09:44, load 3.6 / 12
/ 41 -> 3.5 / 11 / 40), 20,445 of 100,420 items carry localizations:

| phase | one thread | as the index runs it |
|---|---|---|
| filter the localized items (service) | 19.8 ms | - |
| projection under the new languages (service) | 69.8 ms | 45.6 ms (8 chunks) |
| NLTokenizer alone, 1,170,608 words | 323.6 ms | - |
| `DocumentTokenizer.tokenize` (NLTokenizer + normalization + interning) | 513.0 ms | 170.3 ms (5 chunks of 4,096) |
| `SegmentBuilder.build` | 134.2 ms (one batch) / 189.6 ms (5 chunks) | in the chunk tasks |
| `SegmentMerger.merge` of the 5 chunk segments | 85.8 ms | serial |
| `IndexSegment` open (the new table validation) of the 22.7 MB result | 1.1 ms | - |
| `LexicalIndex.mutate` end to end (compare, build, mark the old versions) | - | 256.5 ms |
| `setLocale` it / de, as the service runs it (no concurrent queries) | - | 331 / 492 ms |

So inside the index the tokenizer dominates (513 ms of CPU, 63% NLTokenizer which the spec
mandates), it ran on 5 cores at most, and the merge, the comparison with the stored versions and
the marking of the old versions were serial; the service adds about 75 ms (filter, projection,
fingerprint) and the performance test's probe queries, which hit the same actor and cores while the
rebuild runs, add the rest (659 ms there against 331-492 ms here).

### Steps (all in `Index/LexicalIndex.swift` and `Index/ByteCoding.swift`)

1. `LexicalIndex.chunkRanges(count:)`: a batch is cut into about two chunks per core (never under 32
   documents each) instead of fixed chunks of 4,096, so a 20k rebuild uses every core and a
   100-document upsert is tokenized in three parallel chunks instead of one task. `build` uses it
   for every batch above the inline limit; the chunk segments are merged as before.
2. `difference` (the byte comparison with the stored versions) runs in parallel chunks for batches
   above 1,024 documents; `Bitset.formUnion` combines the per-chunk "present" sets of a replacement.
3. `apply`: the marking of the old versions (`deleting`) runs alongside the build instead of after
   it; both only read the snapshot the mutation lock keeps still.
4. The de-duplication of a batch stays on the actor up to 1,024 documents (one actor hop less per
   100-document upsert).
5. Proof: `test_performance_aChunkedParallelBuildIsByteIdenticalToOneBuild` (the merged chunks are,
   section by section and byte for byte, the segment one build gives; a locale-style replacement
   answers seven queries with the same ids and scores as a fresh index); the existing
   `IndexMaintenanceTests` byte-for-byte merge test; the full target.

### After: two A/B runs, A = the branch before the performance work (commit `3084087`, a scratch copy), B = this tree

Both sides release, back to back, twice per run, so each pair shares the load of its minute. The
machine was never quiet (load averages 8 to 12 during the pairs, another agent's debug tests
running alongside the second run), so no budget is claimed; the ratios are what the runs show.

| | A/B run 1, 10:00 -> 10:01, load 9.7 to 12.5 | A/B run 2, 10:17 -> 10:20, load 7.9 to 11.6 |
|---|---|---|
| `PerformanceTests` rebuild, worst of 2 (A / B) | 709 / 567 ms, 576 / 527 ms | 1,107 / 774 ms, 918 / 744 ms |
| `PerformanceTests` upsert, new documents, per document (A / B) | 0.052 / 0.041, 0.051 / 0.041 ms | 0.076 / 0.090, 0.080 / 0.060 ms |
| `PerformanceTests` upsert, replaced documents, per document (A / B) | 0.069 / 0.049, 0.066 / 0.049 ms | 0.119 / 0.112, 0.110 / 0.073 ms |
| one call upserting 100 documents, p50 (A / B) | 6.2 / 4.3, 6.0 / 4.3 ms | 8.8 / 9.1, 9.0 / 6.6 ms |
| harness: upsert of 2,000 documents in calls of 100, amortized (A / B) | 0.048 / 0.036, 0.047 / 0.042 ms | 0.085 / 0.054, 0.084 / 0.054 ms |
| harness: `LexicalIndex.mutate` of the 20,445 changed documents (A / B) | 287 / 483 ms, 292 / 341 ms | 578 / 406 ms, 404 / 425 ms |
| harness: `setLocale` it / de (A ; B) | 366 / 556 ; 547 / 1,171 and 363 / 527 ; 415 / 507 ms | 599 / 893 ; 508 / 747 and 485 / 778 ; 511 / 754 ms |

Run 1 measured an intermediate state (sixteen chunks each built into its own segment, a 16-way
merge): the tokenization gained, the merge lost (`SegmentMerger.merge` of 16 inputs 213 / 197 ms
against 88 / 87 ms for 5), which is why the chunks are now built four batches to a segment before
the merge (run 2 and the committed code). Read as ratios:

- locale rebuild, the gate's own number: 1.25x, 1.09x (run 1) and 1.43x, 1.23x (run 2) faster;
  still **1.6x to 2.3x over** the 333 ms allowed here.
- incremental upsert: 1.27x / 1.41x (run 1) and, in run 2, 0.84x / 1.06x then 1.33x / 1.51x
  (the first pair of run 2 fell into the other target's test run); the harness, which times the
  index alone, 1.33x / 1.12x (run 1) and 1.57x / 1.56x (run 2); still **2.5x to 3.6x over** the
  0.0167 ms allowed here. The NLTokenizer floor alone is 0.014 ms per document here, 85% of
  that allowance, and the specification mandates NLTokenizer.
- the 15.1 stage budgets after the admission change: prefix lookup, BM25F scoring, fuzzy
  expansion, first snapshot all within (see "Before"); cold start 5.5 ms against 41.7 ms allowed
  at 09:42 (a 373 ms outlier at 09:56 under a load average of 150 was load, not the table checks,
  which open the 22.7 MB segment in 1.1 to 1.2 ms in the harness).

What remains, in order of size, for the rebuild: the tokenizer (513 ms of CPU for 20k documents,
63% of it NLTokenizer; interning and normalization make the rest), the serial merge of the chunk
segments (86 ms for 5 inputs), the service's own phases (filter 20 ms, projection 46 ms,
fingerprint; SearchService+Context.swift is being reworked by its owner), and the probe queries
of the performance test that share the actor and the cores with the rebuild. For the upsert: the
same tokenizer, and the per-call cost of a 100-document segment (build 0.7 ms, actor hops).
Neither budget is met on this machine; the measurements were never taken below a load of 7.

## Needed elsewhere

- Semantic owner: report #21 is settled as **NFC at construction** in `SearchableID.init`; keying by
  NFC on the semantic side is consistent. Non-ASCII ids that reach the semantic index through
  `SearchableID` are already NFC.
- Everyone: two version bumps, each rebuilding every cached index once at the next launch:
  `SegmentFormat.version` 2 -> 3 (ids in NFC) and `SearchNormalizer.version` 1 -> 2 (the folded
  text is recomposed). The SQLite adapter's stored segments go through the same `IndexSegment`
  check, so they rebuild too.
- Service owner (SearchService+Context.swift, not touched here):
  - `Findings_ServiceContextTests.test_C2_m02_query_service_02_...` now queries "special" (not
    "tool") for its filter-edit assertions, and `test_C1_s01_contracts_02_...` expects an empty
    `localizedAlt` under the Italian engine: under section 5 the shadowed English title of an
    Italian projection is a fallback, not an indexed surface, unless English is a secondary language.
  - D233: `ScanEngine.init` takes `vectorDimensions:`; pass `semantic.dimensions` where the scan
    engine is built so a wrong-width first vector cannot set the width.
  - D104: a provider that threw is remembered only inside one `rank` / `applyingPins` call; per-query
    memory needs one `ResultRanker` per query passed through the phases.
  - `ResolvedLanguages.secondary` now keeps script and regional variants of the active language; the
    projector indexes any secondary surface that did not win a field (finding 6).
- Service owner, found while running every target: `ZTronSearchEngineUITests.LintTests
  .testNothingBlocksTheCooperativePool` fails on the merged baseline itself (`e4101ee`), not on
  anything here: `SearchService+Context.swift:877, :903, :906` use `DispatchGroup` (commit
  `f85019c`, the parallel fingerprint digest), which the lint of section 11 rule 7 flags. The other
  three targets: `ZTronSearchFixturesTests` and `ZTronSearchEngineSemanticTests` 0 failures,
  `ZTronSearchEngineUITests` that one failure (10:15 -> 10:19, load 6 -> 9.5).
- Gates owner: the two hooks (`LexicalIndex.mergeStatistics` with `inline` / `offActor` /
  `installed` / `carried` / `dropped` and `retried`; the planner's lookup timing on the bigram
  fallback path) are in. D191's tests sit in `Findings_TextIndexTests` (not in
  `StrategyParityTests`). The admission change (finding 10, D136, D38) reads whole posting lists
  when the candidate cap is exceeded; the 15.1 stage budgets stayed within on this machine (BM25F
  scoring p95 0.159-0.200 ms against 0.5 ms allowed, up from 0.069 ms on the pre-change snapshot
  under a heavier load): worth a look on the reference device.
- Spec owner: D100 / C2-m01-text-index-10 (the dotless-i fold is kept; 5.4 could list it);
  D102 (optimal-string-alignment distance stands in for Damerau-Levenshtein); D103 (a trailing
  space ends prefix expansion by design).
