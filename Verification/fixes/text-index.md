# Text pipeline, lexical index, query planner, scan engine: fixes for the verification findings

Checkpoint written 2026-11-20 at the coordinator's request, before any finding was fixed. The
status table is updated after every finding; the sections below it are filled in as each one lands.

Baseline in this worktree (main + `findings-fixes` merged, commit `e4101ee`): `swift build` clean,
`swift test --filter ZTronSearchEngineTests` -> `Executed 317 tests, with 21 tests skipped and
0 failures` (2026-11-19 17:21, load averages 161 / 66 / 77 during the run).

## Status

| # | finding id | severity | test method | failed before? | fix steps | passes after? | full target result | status |
|---|---|---|---|---|---|---|---|---|
| 1 | C2-m01-text-index-03 | medium | `test_C2_m01_text_index_03_corruptInnerTablesAreRejectedWhenTheSegmentOpens`, `..._aCorruptCachedFileIsDiscardedAtLoad`, `..._anAcceptedCorruptSegmentNeverTraps` | tests written, not yet run | - | - | - | in progress: tests written; validation not implemented |
| 2 | Report #21 (C1-s01-contracts-11, C2-m01-text-index-06) | low | `test_report_21_canonicallyEquivalentIDsAreOneIDToTheIndexAndToComparable` | tests written, not yet run | - | - | - | in progress: decision taken (NFC at construction), not implemented |
| 3 | C2-m01-text-index-09 | low | `test_C2_m01_text_index_09_moreThan64ClausesKeepTheirMatchBits` | tests written, not yet run | - | - | - | in progress |
| 4 | C2-m01-text-index-08 | low | `test_C2_m01_text_index_08_filterOnlyPagesAreTheSameWhateverTheMergeHistory` | tests written, not yet run | - | - | - | in progress |
| 5 | C1-s01-contracts-03 | medium | `test_C1_s01_contracts_03_twoCharacterCJKTitlesAreFoundUnderAnotherCJKSegmenter` | tests written, not yet run | - | - | - | in progress |
| 6 | C1-s01-contracts-05 | medium | `test_C1_s01_contracts_05_variantsOfTheActiveLanguageAreSecondaryLanguages` | tests written, not yet run | - | - | - | in progress |
| 7 | C1-s01-contracts-08 | low | `test_C1_s01_contracts_08_theFallbackChainDoesNotCrossScripts` | tests written, not yet run | - | - | - | in progress |
| 8 | C1-s01-contracts-09 | low | `test_C1_s01_contracts_09_shadowedBaseSurfacesFeedLocalizedAltOnlyUnderThePolicy` | tests written, not yet run | - | - | - | in progress |
| 9 | C2-m01-text-index-10 | low | `test_C2_m01_text_index_10_theBareRecipeBreaksTurkishQueriesSoTheDotlessIStepStays` | n.a. (the deviation is kept; see below) | - | - | - | in progress: decision taken (keep, documented) |
| 10 | C2-m01-text-index-12 | low | `test_C2_m01_text_index_12_heavierFieldsAreAdmittedFirstWhenTheCandidateCapIsReached` | tests written, not yet run | - | - | - | in progress |
| 11 | C1-s03-engine-api-07 | low | `test_C1_s03_engine_api_07_scanScoringChecksCancellationEveryThousandPostings` | tests written, not yet run | - | - | - | in progress: checkpoint hook added to `ScanEngine.search` (no behavior change yet) |
| 12 | C2-m01-text-index-11 | low | (TextPipelineTests seed; a gated locale-overlap test; inner corruption covered by #1) | - | - | - | - | not started |
| 13 | C1-s01-contracts-10 remainder | low | `test_C1_s01_contracts_10_aFilterRecordUnknownToTheSchemaNeverMatches` | tests written, not yet run | - | - | - | in progress |
| 14 | Performance (C2-m06-tests-gates-02, C2-m01-text-index-02) | high | - | - | - | - | - | not started |

## Findings

(filled in per finding as each one lands)

## Performance

(not started)

## Needed elsewhere

- Semantic owner: the id decision for report #21 is **NFC at construction** (`SearchableID.init`
  normalizes non-ASCII raw values with `precomposedStringWithCanonicalMapping`); keying by NFC on
  the semantic side is consistent with it. Not yet implemented at this checkpoint.
