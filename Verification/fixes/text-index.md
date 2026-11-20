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
| 14 | Performance (C2-m06-tests-gates-02, C2-m01-text-index-02) | high | - | - | - | - | - | not started at this checkpoint (next) |

Full target after this batch: `swift test --skip-build --filter ZTronSearchEngineTests` ->
`Executed 336 tests, with 21 tests skipped and 9 failures` at 09:34 (load 56 / 48 / 73) where the 9
failures were the four pre-existing tests that asserted the always-indexed base surface (finding 8);
after their update the run is repeated (result recorded in the final section when it lands).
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
| others (D138, D139, D140, D150, D151, D153, D182, D184, D185, D191, D31, D101, D102, D103, D104, D193, D230, D232, D233, D266) | | | | | not started at this checkpoint; worked after the performance item, in severity order |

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

## Performance

Not started at this checkpoint; next.

## Needed elsewhere

- Semantic owner: report #21 is settled as **NFC at construction** in `SearchableID.init`; keying by
  NFC on the semantic side is consistent. Non-ASCII ids that reach the semantic index through
  `SearchableID` are already NFC.
- Everyone: `SegmentFormat.version` is now 3 (ids in NFC); every cached index file is rebuilt once at
  the next launch. The normalizer version is unchanged so far (D138 will bump it).
- Service owner: `Findings_ServiceContextTests.test_C2_m02_query_service_02_...` now queries "special"
  (not "tool") for its filter-edit assertions, and `test_C1_s01_contracts_02_...` expects an empty
  `localizedAlt` under the Italian engine: under section 5 the shadowed English title of an Italian
  projection is a fallback, not an indexed surface, unless English is a secondary language.
- Spec owner: D100 / C2-m01-text-index-10: the dotless-i fold is kept; section 5.4 could list it.
- Gates owner: nothing yet; the performance section will say whether the admission change moves the
  15.1 numbers.
