# Fixes: service, search contexts, database projection and public contracts

Findings of `Verification/REPORT.md` (cycles 1 and 2) owned by the service, context,
database-projection and contracts module, fixed with a failing-test-then-fix protocol on the
branch `worktree-agent-a94c2e046b9aa6dd1`. Every test lives in
`Tests/ZTronSearchEngineTests/Findings_ServiceContextTests.swift`, one method per finding, named
after the id. "Failed before" is the run of that method alone on the code before its fix
(outputs under the per-finding sections); "full target" is `swift test --filter
ZTronSearchEngineTests` after the fix.

Machine: a shared Mac under heavy concurrent load the whole time (load averages between about 30
and 890 are noted next to every timing). No budget was loosened because of it.

## Status

| # | Finding | Severity | Test method | Failed before? | Fix steps | Passes after? | Full target | Status |
|---|---|---|---|---|---|---|---|---|
| 1 | Report #3 (C1-s01-contracts-01, C1-s03-engine-api-03, C2-m01-text-index-04, C2-m02-query-service-02) | high | `test_C2_m02_query_service_02_fingerprintCoversEverythingTheProjectionReads`, `..._02_staleWindowClosesAtReadiness` | yes (16 assertions) | 4 | yes | 284 passed after 1-4; 306 passed final | fixed; provisional adoption, digest verified in the background (see finding 1) |
| 2 | C2-m02-query-service-01 | high | `test_C2_m02_query_service_01_databaseContextReadsItsRowsAfterAdoptingAPersistedIndex`, `..._databaseStorageIsRePersistedAfterIncrementalChangesUnderTheDefaultID` | yes (14 + 1 assertions) | 5 | yes | 284 passed | fixed; two existing tests and one adapter test changed, see below |
| 3 | C1-s03-engine-api-01 | high | `test_C1_s03_engine_api_01_mutationsDuringARebuildAreReplayedOntoTheNewIndex` | yes | 6 | yes | 284 passed | fixed |
| 4 | C1-s03-engine-api-04 | medium | `test_C1_s03_engine_api_04_upsertDuringScanToIndexPromotionIsKept` | yes | (with 3) | yes | 284 passed | fixed |
| 5 | Report #10 (C1-s03-engine-api-05, C2-m01-text-index-07) | medium | `test_C1_s03_engine_api_05_hugeLimitWithACursorDoesNotTrap` | crash (signal 5) | 3 | yes | see below | fixed |
| 6 | Report #11 (C1-s02-retrieval-02/-03, C1-s03-engine-api-06, C2-m01-text-index-05, C2-m02-query-service-13) | medium | `test_C1_s02_retrieval_02_profileAndLimitSettersClamp`, `test_C2_m01_text_index_05_zeroLimitsSetAfterInitDoNotTrapTheIndexedStrategy` | yes (18 assertions) / crash (index out of range) | 2 | yes | see below | fixed |
| 7 | C2-m02-query-service-17 | low | `test_C2_m02_query_service_17_zeroLimitYieldsNoCursor` | yes (4 assertions) | (with 5) | yes | see below | fixed |
| 8 | C1-s01-contracts-02 / C1-s03-engine-api-02 | medium | `test_C1_s01_contracts_02_aKeyEqualToItsResolvedValueIsAResolvedString` | yes (6 assertions) | 1 | yes | see below | fixed |
| 9 | C2-m02-query-service-04 | medium | `test_C2_m02_query_service_04_aLiteralNextToAKeyInTheSameRoleStaysInItsField` | yes (6 assertions) | 3 | yes | see below | fixed |
| 10 | C2-m02-query-service-12 | low | `test_C2_m02_query_service_12_literalFieldsKeepTheirDeclaredLanguageNextToAKeyedField` | yes (2 assertions) | 2 | yes | see below | fixed |
| 11 | C2-m02-query-service-11 | low | `test_C2_m02_query_service_11_keysAreResolvedOnlyInTheLanguagesTheProjectionUses` | yes (3 assertions) | 1 | yes | see below | fixed; measured below |
| 12 | C2-m02-query-service-09 | medium | `test_C2_m02_query_service_09_textDatesOfEveryShapeParseThroughTheRowProjector` | n.a. (a performance finding: the behaviour was right, the cost was not; measured below) | 2 | yes | 304 passed final | fixed; measured below |
| 13 | C2-m02-query-service-19 | low | `test_C2_m02_query_service_19_aMissingResolverForAKeyedFieldIsReported` | yes (2 assertions) | 2 | yes | see below | fixed (diagnostic, not a throw; see the decision) |
| 14 | C1-s01-contracts-07 | medium | `test_C1_s01_contracts_07_idCollisionsInAContextAreReported` | yes (2 assertions) | 2 | yes | see below | fixed |
| 15 | C2-m02-query-service-14 | low | `test_C2_m02_query_service_14_aNonFiniteRerankScoreDegradesTheRerankInsteadOfPublishingNaN` | yes (4 assertions) | 2 | yes | see below | fixed |
| 16 | C1-s02-retrieval-01 / C2-m03-semantic-13 | medium / low | `test_C1_s02_retrieval_01_constrainedSemanticQueriesKeepTheirMatchesWithinTheBound` | yes (1 assertion) | 2 | yes | see below | fixed (rounds in core; boundary unchanged) |
| 17 | C1-s02-retrieval-04 | low | `test_C1_s02_retrieval_04_shortUnspacedQueriesSkipTheSemanticPhase` | yes (7 assertions) | 1 | yes | see below | fixed |
| 18 | C1-s02-retrieval-05 | low | `test_C1_s02_retrieval_05_rerankPassageOfUnspacedTextIsTheFirstSixtyFourTokens` | yes (3 assertions) | 1 | yes | see below | fixed |
| 19 | C1-s01-contracts-06 | low | `test_C1_s01_contracts_06_localeChangeCancelsTheSearchInFlightWhileNewSearchesUseTheOldIndex` | n.a. (spec-conformant: the liveness table decides, see below) | 0 | yes (conformance test) | see below | no code change |
| 20 | C1-s01-contracts-10 | low | `test_C1_s01_contracts_10_unknownFilterRecordsOfAnAdoptedIndexAreLogged` | yes (1 assertion) | 2 | yes | see below | partial: logging done; raw-record matching of a schema's escape hatch noted for the Index/Query owner |

## Finding 1 — Report #3: the persisted index of a memory context is validated against its content

Ids: C1-s01-contracts-01, C1-s03-engine-api-03, C2-m01-text-index-04, C2-m02-query-service-02 (high).

Confirmed on `cee4620`: `SearchService+Context.swift` `fingerprint(of:)` mixed only id, kind, the
UTF-8 lengths of text and title, and `updatedAt`; `prepare` memory-mapped the previous launch's file
when that fingerprint matched and skipped projection altogether.

Failure before (`test_C2_m02_query_service_02_fingerprintCoversEverythingTheProjectionReads`, run
alone, load average about 660):

```
Findings_ServiceContextTests.swift:100: XCTAssertEqual failed: ("[]") is not equal to ("["t0"]") - a keyword edit must not be served from the stale file
Findings_ServiceContextTests.swift:101: XCTAssertEqual failed: ("[]") is not equal to ("["t0"]") - a same-length text edit must not be served from the stale file
Findings_ServiceContextTests.swift:102: XCTAssertEqual failed: ("[]") is not equal to ("["t0"]") - a localization added by an update must be indexed
Findings_ServiceContextTests.swift:103: XCTAssertEqual failed: ("["t0"]") is not equal to ("[]") - the removed keyword must not match
Findings_ServiceContextTests.swift:106: XCTAssertEqual failed: ("[]") is not equal to ("["t0"]") - a filter edit must not be served from the stale file
Findings_ServiceContextTests.swift:109: XCTAssertEqual failed: ("["t0"]") is not equal to ("[]") - the stale filter record must be gone
Findings_ServiceContextTests.swift:115: XCTAssertNotEqual failed: ("258-d6f0716b784caec0-997f9f585831d61c") is equal to ("258-d6f0716b784caec0-997f9f585831d61c")
... (caption, OCR text, language, keywords, filters, same-length title, same-length text, localizations: 9 more "is equal to" failures)
Executed 1 test, with 16 failures
```

Steps:

1. `SearchService+Context.swift`, `fingerprint(of:)` and a new `ContentDigest` enum: digest every surface
   the projection reads (id, kind, text, title, keywords, caption, OCR text, language, every
   localization sorted by tag with title, text, keywords and caption, every filter record sorted,
   `updatedAt`), each field under a tag byte and a length so fields cannot run into one another,
   FNV-1a 64 over the UTF-8 bytes finished with the SplitMix64 mixer; items combined by sum and by
   xor of a re-mixed value, plus the count, so the order of the items does not matter. Nothing
   seeded per process (`Hasher` is). Checked by the test's fingerprint assertions and `swift build`.
2. Measure the cost on 100k synthetic items in a release build next to a full projection
   (`test_measure_fingerprintCostOn100kSyntheticItems`, see Measurements).

Passes after: `test_C2_m02_query_service_02_... passed (0.196 seconds)`.

3. First measurement: the digest cost 211 ms for 100k items on the synchronous `init(context:)`
   path (sequential), against the 250 ms cold-start budget of 15.1. A parallel digest with thread
   workers waiting on a `DispatchGroup` cut it to 110-145 ms but failed the UI target's lint
   (`LintTests.testNothingBlocksTheCooperativePool`, section 11 rule 7: no `DispatchGroup`), and
   `DispatchQueue.concurrentPerform` gives Sendable warnings under Swift 6 while the lint also forbids
   `nonisolated(unsafe)` and `@unchecked Sendable`. Both were dropped for step 4.
4. Provisional adoption with background verification (integration request). The persisted file
   carries `<quick>|<digest>`: the quick fingerprint (count, ids, kinds, UTF-8 lengths of text and
   title, dates) is cheap and decides at `init` whether the file is memory-mapped; the service then
   answers queries on return. The full digest is verified in a detached `.utility` task through
   `withTaskGroup` over slices of 8,192 items (cancellation checked every 1,024), off the actor and
   with no Dispatch primitive; a match marks the service ready, a mismatch reports `.indexDiscarded`
   and rebuilds and swaps exactly as a database context reconciles its rows after adopting.
   `waitUntilReady()` now means "the digest has been verified and any rebuild it called for has
   landed". A file whose quick fingerprint does not match (or that carries no digest part, such as
   one written before this change) is not adopted: the items are indexed before `init` returns, as
   before. `persistIndex` refreshes the file's identity from the current items before every save, so
   the next launch adopts the file after incremental `index()`/`remove()` calls too (this also fixes
   D161 of the second verification). The finding test awaits readiness before asserting fresh
   results and says so in its doc comment; `test_C2_m02_query_service_02_staleWindowClosesAtReadiness`
   shows the window: a query right after `init` may answer from the file as written, after readiness
   the edit is in, the rebuild is reported, the rewritten file is adopted and verified silently by
   the next launch, and an unchanged file is not written again.

Cold start (15.1, 250 ms to search-ready from a memory-mapped index), release build, 100,420 items
(`SyntheticCorpus.combined(seed: 7, count: 100_000)`) with a matching persisted file, best of 3
(`test_measure_coldStartOfA100kMemoryContextWithAMatchingFile`):

| Code | `init(context:)` returns after | `waitUntilReady()` after | Load average at start / end |
|---|---|---|---|
| before the rework (full digest at init, thread workers) | 376.3 ms | 376.3 ms | 2.0 / 550 (other agents restarted during the run) |
| after (quick fingerprint at init, digest verified in the background) | 78.4 ms | 208.2 ms | 12.4 / 33.9 |

Files: `Sources/ZTronSearchEngine/Service/SearchService+Context.swift`.

## Finding 2 — C2-m02-query-service-01: a database context reconciles a persisted index with its rows

Severity high. Confirmed on `cee4620`: `adoptPersistedIndex` validated with an empty fingerprint and
`rebuildLocked` returned right after a successful adoption, so no row was read until the first change
on a table; `schedulePersist` skipped `.database` storage under the default context id.

Failure before (`test_C2_m02_query_service_01_databaseContextReadsItsRowsAfterAdoptingAPersistedIndex`,
both storages, excerpt):

```
Findings_ServiceContextTests.swift:178: XCTAssertEqual failed: ("[]") is not equal to ("["tools#5000"]") - an insert made offline is indexed (files(...))
Findings_ServiceContextTests.swift:179: XCTAssertEqual failed: ("[]") is not equal to ("["tools#1"]") - an update made offline is indexed (files(...))
Findings_ServiceContextTests.swift:180: XCTAssertEqual failed: ("["tools#2"]") is not equal to ("[]") - a row deleted offline is gone (files(...))
Findings_ServiceContextTests.swift:182: XCTAssertNil failed: "SearchDocument(id: tools#2, ...)" - files(...)
Findings_ServiceContextTests.swift:183: XCTAssertEqual failed: ("[]") is not equal to ("["tip-new"]") - the memory item handed in is indexed (files(...))
Findings_ServiceContextTests.swift:184: XCTAssertEqual failed: ("["tip-old"]") is not equal to ("[]") - a persisted memory item that was not handed in is gone (files(...))
Findings_ServiceContextTests.swift:187: XCTAssertTrue failed - the rows are read again (files(...))
... the same 7 failures for database(tablePrefix: "zts")
Executed 1 test, with 14 failures
```

and (`..._databaseStorageIsRePersistedAfterIncrementalChangesUnderTheDefaultID`):

```
Findings_ServiceContextTests.swift:209: XCTAssertTrue failed - an incremental change must be re-persisted to the index tables
```

Decision from the specification: 9.2 rule 4 (memory arrays and tables "yield one document set"),
rule 5 (`refresh()` re-reads every source) and the public documentation of `init(context:)` and
`waitUntilReady()` ("returns once every source of the context has been read") say the rows decide
what is searchable; 9.2 rule 6 and 15.9 make the persisted index a fast start, not a substitute.
`DatabaseSourceTests.testIndexInDatabaseRoundTrip` asserted "loaded from the index tables, rows not
re-read" and `testGenerationsSwapAtomically` asserted that a memory item of a previous service
(`extra`, in no source of the new context) survives adoption (count 901): both encoded the defect and
were changed (rows are read and reconciled; the count is the 900 rows). The adapter's
`EndToEndTests.testIndexPersistsInsideTheHostDatabaseAndIsAdoptedByTheNextService` encoded it too
("a service that still finds them can only have them from the index it loaded") and was changed to
the specified behaviour; see "Files changed outside the list".

Steps:

1. `rebuildLocked`: adopt the persisted index (queries are answered from it at once) and go on to
   read every source; `install` → `LexicalIndex.replaceAll` compares every document byte for byte
   and tokenizes only what differs, removing what no source holds. Checked by the new test.
2. `schedulePersist`: `.database` storage persists whatever the context id (the table prefix names
   the tables); `.files` keeps the named-id requirement.
3. `persistIndex` (`.database`): track the index revision written or adopted and skip the write when
   nothing changed; `LexicalIndex.apply`: a replacement that changed nothing under equal metadata
   does not bump the revision, so `save(to:)` stays a no-op after a no-change reconciliation
   (`testIndexInDatabaseRoundTrip` asserts no `INSERT INTO "zts_postings"` on the second launch).
4. `adoptPersistedIndex` doc: a starting point reconciled by the caller. `deinit` still cancels the
   1 s persist debounce: with reconciliation (database) and the full-content fingerprint (memory) a
   skipped auto-persist can no longer serve stale results, and hosts that want the index to commit
   with their data call `persist()` at sync time (9.2 rule 6).
5. Change the two core tests and the adapter test named above.

Passes after: `..._databaseContextReadsItsRowsAfterAdoptingAPersistedIndex passed (0.313 seconds)`,
`..._databaseStorageIsRePersistedAfterIncrementalChangesUnderTheDefaultID passed (1.086 seconds)`;
`DatabaseSourceTests`: 31 tests, 0 failures.

Note for the adapter owner: `DatabaseTargetsTests` (release only) times the "index round trip:
load" target as `waitUntilReady()` of the adopting service; that now includes reading the 10k rows
(the 1.5 s context-creation target), while queries are served from the adopted index from the moment
it is loaded. The 250 ms target should be measured at search-readiness (first answered query), not
at `waitUntilReady()`.

Files: `Sources/ZTronSearchEngine/Service/SearchService+Context.swift`,
`Sources/ZTronSearchEngine/Service/SearchService.swift` (`databasePersistedRevision`),
`Sources/ZTronSearchEngine/Index/LexicalIndex.swift` (`apply`: revision only when something
changed), `Tests/ZTronSearchEngineTests/DatabaseSourceTests.swift`,
`Adapters/ZTronSearchEngineSQLite/Tests/ZTronSearchEngineSQLiteTests/EndToEndTests.swift`.

## Findings 3 and 4 — C1-s03-engine-api-01 and -04: mutations during a rebuild or a promotion survive

Severity high / medium. Confirmed on `cee4620`: `upsert`, `remove` and `replaceMemory` neither took
the rebuild lock nor were replayed; `rebuildLocked` snapshotted `memoryItems`, read the sources, and
installed the snapshot wholesale (`replaceAll` with `removingAbsent`), undoing whatever landed in
between. `rebalanceStrategy` promoted from a snapshot of the scan engine and swapped it in after an
`await` guarded only by a count comparison.

Failure before:

```
Findings_ServiceContextTests.swift:237: XCTAssertEqual failed: ("[]") is not equal to ("["mem-new"]") - an upsert during the rebuild is kept
(test_C1_s03_engine_api_01_mutationsDuringARebuildAreReplayedOntoTheNewIndex failed, 4.950 seconds)
Findings_ServiceContextTests.swift:286: XCTAssertEqual failed: ("Optional("Tool 7")") is not equal to ("Optional("Quokka")") - the edit made during the promotion must not be lost
Findings_ServiceContextTests.swift:287: XCTAssertEqual failed: ("[]") is not equal to ("["t7"]")
(test_C1_s03_engine_api_04_upsertDuringScanToIndexPromotionIsKept failed, 2.412 seconds)
```

The first test places the mutations deterministically: a `GatedConnection` test double forwards to
the fake database but holds every read until the test opens the gate, so `index`, `remove` and
`replace(items:)` run while `refresh()` is suspended inside its read (no sleeping). The second makes
the promotion long (501 documents with 300-word texts), observes it in flight (`usesScanStrategy &&
count == 501` holds only while the index is being built aside) and issues the edit then.

Steps:

1. `SearchService.swift`: a `mutationGate` (`AsyncLock`) and a `rebuildJournal: [JournalEntry]?`
   (`.upsert(items)`, `.remove(ids)`, `.replace(items, removed:)`), with `journal(_:)` and
   `acquireMutationGate()`.
2. `upsert`: remember and journal the items before anything suspends; project; take the gate;
   re-project when a locale change swapped the languages meanwhile; collisions, mutate, vectors and
   `rebalanceStrategy` under the gate.
3. `remove`: forget, journal, mutate under the gate.
4. `SearchService+Context.swift` `replaceMemory`: journal `.replace(items, removed:)`, project, then
   install or mutate-and-rebalance under the gate (re-projecting on a languages change).
5. `rebuildLocked`: open the journal right before the memory snapshot; after the sources are read,
   take the gate, close the journal and `replay` it onto the documents (last state per id wins,
   journaled items projected under the rebuild's languages, embeddings follow), then install or
   patch the index under the gate. `apply(change)` takes the gate around its mutate-and-rebalance.
6. `rebalanceStrategy`: always runs under the gate, so the count heuristic goes; only "still scan" is
   checked before the swap. Lock order: `rebuildLock` then `mutationGate`, never the reverse, and
   nothing takes `rebuildLock` while holding the gate.

Passes after: `test_C1_s03_engine_api_01_... passed (0.004 seconds)`,
`test_C1_s03_engine_api_04_... passed (0.760 seconds)`.

Files: `Sources/ZTronSearchEngine/Service/SearchService.swift`,
`Sources/ZTronSearchEngine/Service/SearchService+Context.swift`.

Full core target after findings 1-4 (load average 140 to 890, 6 min 33 s):
`Executed 284 tests, with 18 tests skipped and 0 failures (0 unexpected) in 388.139 seconds`
(the 18 skipped are the budget and large-corpus tests that skip in debug).

## Finding 5 — Report #10: paging arithmetic with a huge limit and a cursor

Ids: C1-s03-engine-api-05, C2-m01-text-index-07 (medium). Confirmed on `cee4620`: `ScanIndex.snapshot`
and `SearchService.snapshot(of:)` computed `start + max(0, limit)`; `suggestions` computed `limit * 4`
and `limit + 1`.

Failure before (`test_C1_s03_engine_api_05_hugeLimitWithACursorDoesNotTrap`, run alone): the process
died:

```
error: Process '.../xctest -XCTest ZTronSearchEngineTests.Findings_ServiceContextTests/test_C1_s03_engine_api_05_hugeLimitWithACursorDoesNotTrap ...' exited with unexpected signal code 5
```

Steps:

1. `SearchPipeline.page(count:offset:limit:)`: one page computation shared by both strategies, clamped
   without overflow (`limit >= count - start ? count : start + limit`).
2. `SearchService.snapshot(of:)` and `ScanIndex.snapshot(for:)` use it.
3. `suggestions(for:limit:)`: the limit is bounded at `SearchService.maximumSuggestions` (1,024) before
   `limit * 4` and `limit + 1` are formed; the public signature is unchanged.

Passes after: `test_C1_s03_engine_api_05_... passed (0.042 seconds)`.

Files: `Sources/ZTronSearchEngine/Service/SearchPipeline.swift`,
`Sources/ZTronSearchEngine/Service/SearchService.swift`, `Sources/ZTronSearchEngine/Scan/ScanIndex.swift`.

## Finding 6 — Report #11: public setters keep the initializers' clamps

Ids: C1-s02-retrieval-02, C1-s02-retrieval-03, C1-s03-engine-api-06, C2-m01-text-index-05,
C2-m02-query-service-13 (medium). Confirmed on `cee4620`: every clamp lived in an initializer only.

Failure before: `test_C1_s02_retrieval_02_profileAndLimitSettersClamp` (18 failures), excerpt:

```
Findings_ServiceContextTests.swift:331: XCTAssertEqual failed: ("6") is not equal to ("3") - at most 3 pins per query (section 8)
Findings_ServiceContextTests.swift:335: XCTAssertEqual failed: ("Optional(64)") is not equal to ("Optional(32)") - at most 32 reranked (section 7.4)
Findings_ServiceContextTests.swift:339: XCTAssertEqual failed: ("Optional(5.0)") is not equal to ("Optional(1.0)")
Findings_ServiceContextTests.swift:345: XCTAssertEqual failed: ("0") is not equal to ("1")            (lexicalCandidates)
Findings_ServiceContextTests.swift:359: XCTAssertEqual failed: ("0") is not equal to ("1") - LIMIT 0 would page forever
```

and `test_C2_m01_text_index_05_zeroLimitsSetAfterInitDoNotTrapTheIndexedStrategy`, run alone, the
process died:

```
Swift/ContiguousArrayBuffer.swift:695: Fatal error: Index out of range
error: Process '.../xctest -XCTest ...test_C2_m01_text_index_05_zeroLimitsSetAfterInitDoNotTrapTheIndexedStrategy ...' exited with unexpected signal code 5
```

Steps:

1. `RankingProfile.swift`: `EditorialPolicy.maximumPins`, `RerankSpec.topN` and `.blend` clamp in
   `didSet` as in their initializers (an observer that assigns its own property does not recurse).
2. `SearchEngineConfiguration.swift`: the same for every `SearchLimits` field and for
   `breachesBeforeDisable`, the three minimum lengths, `scanThreshold` and `databasePageSize`
   (`databasePageSize = 0` made the row reader loop forever: C1-s03-engine-api-06).

The API is unchanged: the properties stay `public var` with the same types.

Passes after: `test_C1_s02_retrieval_02_... passed (0.001 seconds)`,
`test_C2_m01_text_index_05_... passed (0.012 seconds)`.

Files: `Sources/ZTronSearchEngine/Contracts/RankingProfile.swift`,
`Sources/ZTronSearchEngine/Contracts/SearchEngineConfiguration.swift`.

## Finding 7 — C2-m02-query-service-17: a zero limit cannot page forever

Severity low. Confirmed: with `limit = 0`, `end == start` and `nextCursor = SearchCursor(offset: start)`
whenever documents remained.

Failure before (`test_C2_m02_query_service_17_zeroLimitYieldsNoCursor`):

```
Findings_ServiceContextTests.swift:393: XCTAssertNil failed: "SearchCursor(offset: 0)" - a page of zero hits cannot advance: there is no next page
Findings_ServiceContextTests.swift:398: XCTAssertNil failed: "SearchCursor(offset: 0)"
Findings_ServiceContextTests.swift:402: XCTAssertNil failed: "SearchCursor(offset: 0)"
Findings_ServiceContextTests.swift:405: XCTAssertNil failed: "SearchCursor(offset: 0)"
```

Decision (the specification leaves `limit` unconstrained): a limit of zero or less yields an empty
page and no cursor, since a page that cannot advance has no next page (9 rule 8, "paging continues
the final snapshot's list"); clamping to 1 would return a hit the host did not ask for. Implemented
in `SearchPipeline.page` (finding 5, step 1).

Passes after: `test_C2_m02_query_service_17_... passed (0.047 seconds)`.

## Finding 8 — C1-s01-contracts-02 / C1-s03-engine-api-02: a key whose string equals the key is resolved

Severity medium. Confirmed: `SearchRowProjector` skipped every resolved string equal to its key
(`string != value`), a guard against resolvers that echo missing keys.

Failure before (`test_C1_s01_contracts_02_aKeyEqualToItsResolvedValueIsAResolvedString`):

```
Findings_ServiceContextTests.swift:453: XCTAssertEqual failed: ("Optional("Impostazioni")") is not equal to ("Optional("Settings")") - the base language's string stands although it equals the key
Findings_ServiceContextTests.swift:454: XCTAssertEqual failed: ("nil") is not equal to ("Optional("en")")
Findings_ServiceContextTests.swift:457: XCTAssertEqual failed: ("nil") is not equal to ("Optional("Bluetooth")") - a single-language identity entry is a resolved string, not an unresolved key
Findings_ServiceContextTests.swift:458: XCTAssertEqual failed: ("[]") is not equal to ("["screens#1"]")
Findings_ServiceContextTests.swift:459: XCTAssertEqual failed: ("[]") is not equal to ("["screens#2"]")
Findings_ServiceContextTests.swift:468: XCTAssertEqual failed: ("Optional([])") is not equal to ("Optional(["Settings"])") - the shadowed base surface stays reachable
```

Decision: the boundary returns `String?`, so `nil` is the one sign of an unresolved key (9.2 rule 3
"an unresolved key indexes nothing"); the reference adapter already returns `nil`. A resolver that
echoes keys violates the boundary and is the host's to fix; the engine no longer second-guesses
resolved strings.

Step: 1. `SearchRowProjector.project`: drop the equality guard (part of the rewrite of finding 9).

Passes after: `test_C1_s01_contracts_02_... passed`.

## Finding 9 — C2-m02-query-service-04: a literal next to a key in the same role

Severity medium. Confirmed: the base language's resolved string was written into
`searchLocalizations[base]`, so `SearchProjector` saw the base surface (literal plus key string) as
shadowed and demoted it to `localizedAlt` under the base locale.

Failure before (`test_C2_m02_query_service_04_aLiteralNextToAKeyInTheSameRoleStaysInItsField`):

```
Findings_ServiceContextTests.swift:500: XCTAssertEqual failed: ("Optional("Frozen Harbor")") is not equal to ("Optional("Lanterns light the frozen harbor.\nFrozen Harbor")")
Findings_ServiceContextTests.swift:501: XCTAssertEqual failed: ("Optional(["harbor", "dock"])") is not equal to ("Optional(["lantern", "festival", "harbor", "dock"])")
Findings_ServiceContextTests.swift:502: XCTAssertEqual failed: ("Optional(["Lanterns light the frozen harbor.\nFrozen Harbor", "lantern, festival, harbor, dock"])") is not equal to ("Optional([])") - no secondary language, base locale: localizedAlt is empty
Findings_ServiceContextTests.swift:510: XCTAssertEqual failed: (ranking fingerprint of the row) is not equal to (that of the same item in memory) - lanterns
Findings_ServiceContextTests.swift:517: XCTAssertEqual failed: ("Optional("Porto Ghiacciato")") is not equal to ("Optional("Lanterns light the frozen harbor.\nPorto Ghiacciato")")
Findings_ServiceContextTests.swift:518: XCTAssertEqual failed: ("Optional(["porto", "molo"])") is not equal to ("Optional(["lantern", "festival", "porto", "molo"])")
```

Steps:

1. `SearchRowProjector.project`: collect every field as a part (a literal with its tag, or a key with
   its string per language); the base surface of a role is its parts in field order, each in its
   base language.
2. The base language's strings are the base surface itself and never a localization of it; a
   localization in another language holds the role's literals next to the key's string in that
   language (base string as the per-field fallback), so a literal is never shadowed by a language
   switch and nothing is demoted under the base locale.
3. Keep the row ranking identical to the same item in memory (asserted by `RankingFingerprint`).

Passes after: `test_C2_m02_query_service_04_... passed`.

## Finding 10 — C2-m02-query-service-12: literal fields keep their declared language

Severity low. Confirmed: the row item had one `searchLanguage`, set only when every field agreed.

Failure before (`test_C2_m02_query_service_12_literalFieldsKeepTheirDeclaredLanguageNextToAKeyedField`):

```
Findings_ServiceContextTests.swift:539: XCTAssertEqual failed: ("nil") is not equal to ("Optional("fr")") - the literal keeps the language tag the host declared (section 9.2, rule 3)
Findings_ServiceContextTests.swift:542: XCTAssertEqual failed: ("Optional("en")") is not equal to ("Optional("fr")")
```

Steps:

1. `SearchRowProjector.swift`: an internal `FieldLanguageSearchable` capability
   (`searchFieldLanguages: SearchFieldLanguages`, one tag per base surface); row items conform and
   tag each role with the unique tag of its parts (a literal's declared tag, a key's base language),
   `nil` when they disagree. `SearchFieldLanguages` gets an internal per-role subscript.
2. `SearchProjector.project`: read the per-field tags when the item carries them, for the surfaces
   and for the shadowed base surfaces moved to `localizedAlt`; memory items are unchanged
   (`searchLanguage` for every surface).

A first after-run still failed at line 542 with `matchedLanguage == "en"`: the test's query "hôtel"
folds to "hotel", which the English title "Harbor Hotel" also holds, and the Highlighter reports the
heaviest matching field (title 8.0 over text 1.0), correctly. The query was changed to "lanternes",
a word only the French body holds, and the assertion on `matchedField == .text` added; the code was
not touched for it.

Passes after: `test_C2_m02_query_service_12_... passed (0.010 seconds)`.

## Finding 11 — C2-m02-query-service-11: keys are resolved only in the languages the projection uses

Severity low (performance). Confirmed: every keyed field was resolved in every catalog language.

Failure before (`test_C2_m02_query_service_11_keysAreResolvedOnlyInTheLanguagesTheProjectionUses`):

```
Findings_ServiceContextTests.swift:570: XCTAssertEqual failed: ("["ja", "de", "fr", "en", "it"]") is not equal to ("["en"]") - en: only the base, active, fallback and secondary languages are resolved
Findings_ServiceContextTests.swift:570: XCTAssertEqual failed: ("["ja", "de", "fr", "en", "it"]") is not equal to ("["it", "ja", "en"]") - it: ...
Findings_ServiceContextTests.swift:570: XCTAssertEqual failed: ("["ja", "de", "fr", "en", "it"]") is not equal to ("["en", "de"]") - de-CH: ...
```

Step: 1. `SearchRowProjector.catalog(_:resolver:session:)`: per catalog and pass, the languages the
projection reads: the catalog's base (first) language, the active language's fallback chain, the
secondary languages' chains, and every language under `.all`; keys are resolved in these only.
One consequence: when the base language lacks a key, the stand-in is the first *needed* language in
catalog order that has it, not the first of all languages (the specification requires no stand-in
at all: "an unresolved key indexes nothing").

Passes after: `test_C2_m02_query_service_11_... passed`. Measured below.

## Finding 12 — C2-m02-query-service-09: text dates parse through one parser per pass

Severity medium (performance). Confirmed: `SearchDateParser.date(from:)` built one
`ISO8601DateFormatter` per option set tried, per value.

Failed before: n.a. — the behaviour was right (`test_C2_m02_query_service_09_textDatesOfEveryShapeParseThroughTheRowProjector`
passed before and after, covering the five text shapes rows carry); the cost is what the finding
is about, and a budget assertion on this machine would be noise. Measured below instead.

Steps:

1. `SearchSQLComposer.swift`: `SearchDateParser` becomes a struct that keeps the formatters it has
   needed; `SearchRowProjector.Session` carries one per projection pass and the row projector parses
   `updatedAt` through it (`dateValue(using:)`); `dateValue` keeps working for other callers.
   Formatters are not `Sendable`, so nothing is shared across tasks and no `@unchecked Sendable` is
   needed.
2. After the measurement (one cached formatter still costs 55-85 µs per value, a 500-row page's
   whole 40 ms budget): `SearchDateParser.canonicalDate` parses the shapes SQLite and SQLite.swift
   write (`YYYY-MM-DD`, an optional `T` or space and `HH:MM:SS`, fractional seconds, `Z` or an
   hour-minute offset; no zone is UTC, as `CURRENT_TIMESTAMP` is) with integer arithmetic and
   days-from-civil, strictly (an impossible day or hour is refused); anything else still goes to the
   cached formatter, whose leniency is unchanged. The test checks eight shapes against known epochs
   and the parser against the formatter wherever the formatter answers.

## Finding 13 — C2-m02-query-service-19: a missing resolver is a programmer error, reported

Severity low. Confirmed: `SearchError.missingLocalizedStringResolver` was declared and never thrown;
a missing resolver was visible only as `unresolvedLocalizationKey` at debug level, per key per row.

Failure before (`test_C2_m02_query_service_19_aMissingResolverForAKeyedFieldIsReported`):

```
Findings_ServiceContextTests.swift:620: XCTAssertNotNil failed - the context violates 'localizedStrings is required when any field is a localized key' (section 9.2): [... .unresolvedLocalizationKey(key: "map.harbor", table: Optional("Maps"), language: "en")]
Findings_ServiceContextTests.swift:621: XCTAssertEqual failed: ("nil") is not equal to ("Optional(true)") - a debug assertion, like the other programmer errors
```

Decision from the specification: 9.2 says `localizedStrings` is "required when any field is a
localized key": a host that leaves it out made a programmer error, and the specification's pattern
for those (section 9 rule 6, section 4) is a debug assertion plus a degraded release behaviour, not a
throw; `SearchService.init(context:)` cannot throw. So: a new programmer-error diagnostic
`SearchDiagnostic.missingLocalizedStringResolver(table:)` reported once per table read (the row
reader knows the table), debug-asserted when `assertsOnProgrammerError` is on; literal fields are
indexed, keyed fields index nothing. `SearchError.missingLocalizedStringResolver` stays declared
(removing a public case breaks sources) and its documentation says the engine does not throw it.
Adding a case to `SearchDiagnostic` is source-compatible for the adapters: none of them switches over
it (checked by grep).

Steps:

1. `SearchEngineConfiguration.swift` / `Diagnostics.swift`: the case, its description, `isProgrammerError`.
2. `SearchService+Context.swift` `read(_:on:languages:rowIDs:)`: report when the table has a keyed
   field (`SearchStringField.isKeyed`) and the context has no resolver.

Passes after: `test_C2_m02_query_service_19_... passed`.

Files (findings 8-13): `Sources/ZTronSearchEngine/Database/SearchRowProjector.swift`,
`Sources/ZTronSearchEngine/Database/SearchSQLComposer.swift`,
`Sources/ZTronSearchEngine/Projection/SearchProjector.swift`,
`Sources/ZTronSearchEngine/Contracts/SearchDocument.swift`,
`Sources/ZTronSearchEngine/Contracts/DatabaseBoundary.swift`,
`Sources/ZTronSearchEngine/Contracts/SearchEngineConfiguration.swift`,
`Sources/ZTronSearchEngine/Contracts/SearchHit.swift`, `Sources/ZTronSearchEngine/Support/Diagnostics.swift`,
`Sources/ZTronSearchEngine/Service/SearchService+Context.swift`.

Regression after findings 8-13 (run with the row-projection suites, load average about 150-310):
`Findings_ServiceContextTests` 6 tests, `DatabaseSourceTests` 31, `InternationalizationTests` 17,
`CoreCorrectnessTests` 26, `SnapshotPipelineTests` 26: `Executed 106 tests, with 1 failure` — the one
failure was finding 10's query word, fixed in the test as described, after which the test passed.

## Finding 14 — C1-s01-contracts-07: id collisions inside a context are reported

Severity medium. Confirmed: `prepare` and `replaceMemory` ran `lastOccurrences` before projection,
so the projector's duplicate check never saw the collision; `reportKindCollisions` returned early
above 512 documents.

Failure before (`test_C1_s01_contracts_07_idCollisionsInAContextAreReported`):

```
Findings_ServiceContextTests.swift:649: XCTAssertEqual failed: ("0") is not equal to ("3") - scan creation, indexed creation and replace(items:) each report the collision: []
Findings_ServiceContextTests.swift:650: XCTAssertTrue failed - a cross-kind collision in a batch above 512 documents is reported
```

Steps:

1. `SearchService.lastOccurrences(_:reporter:)` reports `.duplicateID` for every repeated id (a
   programmer error: debug-asserts when `assertsOnProgrammerError` is on, as the other programmer
   errors do); `prepare` and `replaceMemory` pass their reporter.
2. `reportKindCollisions`: the 512-document guard goes; the check is one id lookup per document of
   the batch against what the index holds (`rawKinds(of:)`), cheap next to the upsert itself.

Passes after: `test_C1_s01_contracts_07_idCollisionsInAContextAreReported passed (0.155 seconds)`.

## Finding 15 — C2-m02-query-service-14: a non-finite cross-encoder score is a failed rerank

Severity low. Confirmed: `rerankPhase` accepted any score list of the right length and
`SearchPipeline.reranked` min-max normalized it; NaN broke the sort and the mapped scores.

Failure before (`test_C2_m02_query_service_14_aNonFiniteRerankScoreDegradesTheRerankInsteadOfPublishingNaN`,
with `StubReranker` scoring one passage NaN, then one +inf):

```
Findings_ServiceContextTests.swift:669: XCTAssertNotEqual failed: ("Optional(ZTronSearchEngine.SearchPhase.reranked)") is equal to ("Optional(ZTronSearchEngine.SearchPhase.reranked)") - a reranker that answers NaN has failed; the fused order stands
Findings_ServiceContextTests.swift:670: XCTAssertEqual failed: ("Optional(false)") is not equal to ("Optional(true)")
Findings_ServiceContextTests.swift:672: XCTAssertTrue failed - map-harbor was published with score nan
Findings_ServiceContextTests.swift:679: XCTAssertEqual failed: ("Optional(false)") is not equal to ("Optional(true)")
```

Steps:

1. `rerankPhase`: scores are accepted only when every one is finite; otherwise the rerank is
   reported as degraded ("a score that is not a number") and the fused order stands as final, as
   after any rerank failure (15.5).
2. `SearchPipeline.reranked`: a non-finite score in the head returns the documents unchanged, as a
   defence for direct callers.

Passes after: `test_C2_m02_query_service_14_aNonFiniteRerankScoreDegradesTheRerankInsteadOfPublishingNaN passed (0.012 seconds)`.

## Finding 16 — C1-s02-retrieval-01 / C2-m03-semantic-13: constrained semantic queries keep their matches

Severity medium / low. Confirmed: a constrained query asked `nearest(to:limit:)` for
`min(50 * 4, max(50, 200)) = 200` neighbours and `LexicalIndex.resolve` dropped the violators, so a
selective filter kept about 200 x (its share) matches and the over-fetch exceeded the 50-neighbour
bound of section 10.

Failure before (`test_C1_s02_retrieval_01_constrainedSemanticQueriesKeepTheirMatchesWithinTheBound`;
230 maps outrank 30 tools in the stub's embedding space, the query is constrained to tools):

```
Findings_ServiceContextTests.swift:697: XCTAssertEqual failed: ("[]") is not equal to ("["t15", "t20", ... 30 tool ids]") - every semantic match that satisfies the hard constraint is kept (section 8)
```

Design, where the specification is silent (section 8 wants constraints applied before retrieval,
the boundary takes only a vector and a count, section 10 bounds the work at 50 neighbours): fetch in
rounds. Every query asks for `semanticNeighbours` (50); the neighbours are resolved against the
constraints; a constrained query whose survivors fall short of 50 asks again for four times as many
(200, 800) while the channel still returned a full page, up to `constrainedNeighbourCeiling` (16) x
50 = 800; the semantic hard cap (300 ms) bounds the rounds in time, as before. An unconstrained query
never asks for more than 50 (asserted through `StubSemantic.requestedLimits`). The boundary
`SemanticSearching` is unchanged, so the adapters are untouched; a constrained `nearest` on the
boundary would be the better design and is noted for the semantic module's owner.

Steps:

1. `semanticPhase`: the work task encodes, then loops `nearest` + `index.resolve` with the rule
   above; the race yields `.resolved([RankedDocument])` (the scan path still yields `.vector`).
2. `SearchLimits.semanticNeighbours` doc updated to describe the rounds.

Passes after: `test_C1_s02_retrieval_01_constrainedSemanticQueriesKeepTheirMatchesWithinTheBound passed (0.030 seconds)`.

## Finding 17 — C1-s02-retrieval-04: short unspaced-script queries skip the semantic phase

Severity low. Confirmed: `isSemanticEligible` held for any query containing an unspaced script,
whatever its length.

Failure before (`test_C1_s02_retrieval_04_shortUnspacedQueriesSkipTheSemanticPhase`):

```
Findings_ServiceContextTests.swift:718: XCTAssertEqual failed: ("2") is not equal to ("1") - 港
Findings_ServiceContextTests.swift:720: XCTAssertEqual failed: ("Optional(false)") is not equal to ("Optional(true)") - 港
Findings_ServiceContextTests.swift:721: XCTAssertEqual failed: ("Optional(false)") is not equal to ("Optional(true)") - 港: shorter than 3 characters, the semantic phase is skipped with degraded set (section 9, rule 2)
... the same three for 神殿
Findings_ServiceContextTests.swift:724: XCTAssertEqual failed: ("2") is not equal to ("0") - a query shorter than 3 characters is never encoded (section 10)
```

Step: 1. `SearchPipeline.prepare`: `isSemanticEligible` uses the character count alone (section 9
rule 2, section 10); the lexical minimum keeps its unspaced-script exemption, so one ideograph still
searches lexically.

Passes after: `test_C1_s02_retrieval_04_shortUnspacedQueriesSkipTheSemanticPhase passed (0.019 seconds)`.

## Finding 18 — C1-s02-retrieval-05: the rerank passage of unspaced text is bounded

Severity low. Confirmed: `passage(for:)` split on whitespace and kept 64 pieces; unspaced text is one
piece.

Failure before (`test_C1_s02_retrieval_05_rerankPassageOfUnspacedTextIsTheFirstSixtyFourTokens`):

```
Findings_ServiceContextTests.swift:737: XCTAssertLessThan failed: ("2520") is not less than ("2520") - the passage is the first 64 tokens, not the whole text (section 7.4)
Findings_ServiceContextTests.swift:738: XCTAssertLessThanOrEqual failed: ("2520") is greater than ("256") - a token of Japanese is a few characters
Findings_ServiceContextTests.swift:744: XCTAssertLessThan failed: ("2040") is not less than ("2040")   (Thai)
```

Step: 1. `SearchPipeline.passage(of:language:tokens:)`: the tokenizer's words (NLTokenizer with the
field's language), cut after the 64th word's range, so Latin text still gives the first 64 words
(RankingTests' passage test is unchanged) and Japanese or Thai text is cut like any other.

Passes after: `test_C1_s02_retrieval_05_rerankPassageOfUnspacedTextIsTheFirstSixtyFourTokens passed (0.274 seconds)`.

## Finding 19 — C1-s01-contracts-06: setLocale and the search in flight

Severity low. The code does what the finding says: `setLocale` calls `cancel()`, the in-flight stream
ends without a final snapshot. Section 5.7 says in-flight searches keep using the old index; the
liveness table of section 11 says "search tasks are cancelled on dismissal, reset and locale change".
The table decides (as instructed): cancellation is required, so the behaviour stands and no code was
changed. `test_C1_s01_contracts_06_localeChangeCancelsTheSearchInFlightWhileNewSearchesUseTheOldIndex`
documents the decided behaviour and the part of 5.7 that does hold (a search started while the rebuild
runs is answered from the old index, and the rebuild is a new generation); it passed before and after
(`passed (0.012 seconds)`).

## Finding 20 — C1-s01-contracts-10: unknown filter records of an adopted index are logged

Severity low. Confirmed: `unknownFilter` was reported only at projection; an index file or database
generation adopted at launch was never checked.

Failure before (`test_C1_s01_contracts_10_unknownFilterRecordsOfAnAdoptedIndexAreLogged`; a file
written with a `platform=vr` record is adopted by a memory context, and another by a database
context):

```
Findings_ServiceContextTests.swift:826: XCTAssertEqual failed: ("0") is not equal to ("2") - section 4.1: an unknown filter record in a loaded index is logged, once per adoption: []
```

Steps:

1. `LexicalIndex.storedFilterRecords()`: the distinct filter records of the segments (the segment's
   filter table; no document is read).
2. `SearchService+Context.swift` `reportUnknownFilterRecords(_:reporter:)`: every record this
   build's `Schema.Filter` does not rebuild is logged once as `.unknownFilter` under
   `SearchDiagnostic.persistedIndexID`, on both adoption paths (`prepare` for memory contexts,
   `adoptPersistedIndex` for database contexts).

On "typed filters are never rebuilt at query time": matching compares raw records (`HardConstraints`),
which is equivalent to rebuilding the typed case for every query a typed schema can form, except the
`.string(key:value:)` escape hatch of a schema like `CatalogFilter`, which can equal an unknown stored
record. Ignoring unknown stored records during matching needs the segment's filter table in
`IndexSearcher`/`SegmentConstraints` (the Index and Query modules), so it is noted for their owner
rather than done here.

Passes after: `test_C1_s01_contracts_10_unknownFilterRecordsOfAnAdoptedIndexAreLogged passed (0.879 seconds)`.

All 22 finding tests together after every fix (debug, load average about 240): `Findings_ServiceContextTests`: `Executed 25 tests, with 3 tests skipped and 0 failures (0 unexpected) in 38.732 seconds` (the 3 skipped are the release-only measurement methods).

## Regressions

- SQLite adapter (`cd Adapters/ZTronSearchEngineSQLite && swift test`, debug, with every fix in the
  working tree, load average about 350): `Executed 78 tests, with 1 test skipped and 0 failures
  (0 unexpected) in 4.764 seconds` (the skipped test is `DatabaseTargetsTests`, release only). The
  adapter's `EndToEndTests.testIndexPersistsInsideTheHostDatabaseAndIsAdoptedByTheNextService` is
  the changed test (finding 2).
- Full core target after every fix (`swift test --filter ZTronSearchEngineTests`, debug, load
  average 7.6 to 115): `Executed 304 tests, with 21 tests skipped and 0 failures (0 unexpected) in
  209.874 seconds`: the 279 tests of the target before this work plus the 25 new methods; the 21
  skipped are the 18 budget and large-corpus tests that skip in debug and the 3 release-only
  measurement methods.
  An intermediate full run had one failure, `IndexMaintenanceTests.testAConstrainedQueryAsksForMoreNeighboursAndKeepsTheOnesAllowed`,
  which asserted the direct ask for 200 neighbours that finding 16 replaces; it now asserts the rounds
  (50, then 200) and passes.
- Thread Sanitizer on the new tests (`swift test --sanitize=thread --filter Findings_ServiceContextTests`),
  run twice, before and after the thread-worker digest (load averages 173 and 25): `Executed 25
  tests, with 3 tests skipped and 0 failures (0 unexpected)`, no ThreadSanitizer report either time.
- Zero warnings: every `swift build` and `swift build --build-tests` in this work printed none; the
  one build that did (three Sendable warnings from a `concurrentPerform` closure in the first parallel
  digest) was replaced before anything was committed.
- After the provisional-adoption rework (2026-11-20, load averages 9 to 250): `swift build` zero
  warnings and none of the lint's tokens in the engine sources; `Findings_ServiceContextTests` +
  `SearchContextTests`: `Executed 41 tests, with 4 tests skipped and 0 failures`; UI target
  (`swift test --filter ZTronSearchEngineUITests`, the lint included): `Executed 61 tests, with 0
  failures`; core target: `Executed 306 tests, with 22 tests skipped and 0 failures (0 unexpected) in
  215.478 seconds`; TSan on the finding tests: `Executed 27 tests, with 4 tests skipped and 0
  failures`, no race report; SQLite adapter: `Executed 78 tests, with 1 test skipped and 0 failures`.

## Measurements (release build, `ZTRON_MEASURE=1 swift test -c release --filter Findings_ServiceContextTests/test_measure`)

This Mac has 8 cores and was shared the whole time; the load average at the start of each run is
given. Nothing was tuned to it.

Fingerprint of 100,420 items (`SyntheticCorpus.combined(seed: 7, count: 100_000)`, best of 5),
against the rebuild a stale file would need (`prepare` without a file: projection, then tokenization
and segment build of the same documents):

| Run | Load average | Fingerprint | Rebuild instead |
|---|---|---|---|
| sequential digest (first version) | 238.7 | 210.9 ms | projection alone 380.0 ms (not timed further) |
| parallel digest, 8 workers | 19.6 | 110.4 ms | 308.0 + 3,601.5 = 3,909.6 ms |
| parallel digest, thread workers (committed) | 233.9 | 145.4 ms | 1,389.3 + 8,927.7 = 10,317.1 ms |

The fingerprint is 27 to 70 times cheaper than the rebuild it avoids. Against the 250 ms cold-start
budget of 15.1 see the note under finding 1.

Row projection of 10k rows with 3 keyed fields and a 5-language catalog (cached dictionary resolver,
best of 3, `waitUntilReady()` from `init`): resolving every catalog language (what the projector did
for every configuration before finding 11; reproduced with `.all`) 806 to 833 ms with 150,000 resolver
calls; resolving the needed languages only (`.none`: the base language) 262 to 293 ms with 30,000
calls. Context creation 2.9 times faster, at load averages 10 to 234.

Text dates, 10k values alternating SQLite.swift's `yyyy-MM-dd'T'HH:mm:ss.SSS` and
`CURRENT_TIMESTAMP`'s `YYYY-MM-DD HH:MM:SS` (two runs, load 10 and 234): a formatter per value (the
former code) 3,376 to 3,639 ms, 338 to 364 µs per value; one cached formatter 556 to 595 ms, 55.6 to
59.5 µs per value; the parser 0.8 to 1 ms, 0.08 µs per value. Per 500-row page that is 170-180 ms,
then 28-30 ms, then 0.04 ms for the dates alone, against the 40 ms page budget of 15.9.

## Files changed outside the list

- `Tests/ZTronSearchEngineTests/TestSupport.swift`: `StubSemantic` records the `limit` of every
  `nearest(to:limit:)` call (`requestedLimits`), two lines, so finding 16's test can hold the service
  to the 50-neighbour bound.
- `Adapters/ZTronSearchEngineSQLite/Tests/ZTronSearchEngineSQLiteTests/EndToEndTests.swift`:
  `testIndexPersistsInsideTheHostDatabaseAndIsAdoptedByTheNextService` asserted the defect of finding 2
  (rows deleted while nobody listened were still served from the adopted index until the first
  change). It now asserts the specified behaviour: the adopting service reconciles with the rows
  (one kept, one inserted offline: count 2, the deleted row gone, the inserted one found), writes the
  reconciled index as a new generation, and keeps applying changes incrementally.
- `Tests/ZTronSearchEngineTests/DatabaseSourceTests.swift` is in the list; the two changed tests are
  described under finding 2.

## For other owners

- Semantic module: a constrained `nearest` on the `SemanticSearching` boundary (a predicate or the
  allowed ids) would let HNSW apply the hard constraints during traversal; core now fetches in rounds
  (finding 16) and would use such a method if it existed.
- Index/Query modules: unknown filter records of an adopted index are now logged (finding 20), but
  matching still compares raw records, so a schema's raw escape hatch (`CatalogFilter.string`) can
  equal a stored record this build does not know; ignoring those records needs the segment's filter
  table in `SegmentConstraints`.
- Adapter (SQLite): `DatabaseTargetsTests` measures the "index round trip: load" target with
  `waitUntilReady()`, which now includes reading the rows after adoption; the 250 ms target belongs
  at search-readiness (first answered query).
- Everyone: new public API, all additive: `SearchDiagnostic.missingLocalizedStringResolver(table:)`
  (a programmer error), `SearchDiagnostic.persistedIndexID`, `SearchService.maximumSuggestions`;
  clamps now hold on the public setters of `EditorialPolicy`, `RerankSpec`, `SearchLimits` and the
  bounded `SearchEngineConfiguration` fields; `SearchQuery.limit <= 0` yields no cursor.

## Second part: the two-lens verification (2026-11-20 list, finished 2026-12-15)

The second verification (`Verification/TWO_LENS_VERIFICATION_2026-11-20.md`, an independent
spec lens A and a spec-blind lens B) handed this module 68 entries
(`Verification/fixes/new-findings/service.md`: 7 high, 32 medium, 25 low, 4 info), plus four
boundary items other owners asked for (D233, D104, D181, D8's `prepare()`). Every entry has a
test named after its id in `Tests/ZTronSearchEngineTests/Findings_TwoLensTests.swift` (64 methods
named after an entry, plus `test_lexicalDebounceIsExposed` for the UI owner's request; D114 is
tested with D156, the four info entries have none). Commits on
`worktree-agent-a94c2e046b9aa6dd1`:

| Commit | Content |
|---|---|
| `6c4b53c` | Provisional adoption of a memory context's index file (integration request; also D161) |
| `cfc2fe5` | High: D6, D8, D179 fixed; tests for D2, D3, D4, D39, D137 (already fixed by the first part) |
| `65241dd` | Medium: 22 fixed; tests for 9 covered by earlier fixes |
| `ee95825` | Low: 13 fixed, 2 documented on the code; tests for 7 covered by earlier fixes |
| `09e5c1e` | Boundary items D233, D104, D181, D8 (`prepare()` may throw) |
| `d67fabf` | 2026-12-15: three regressions of this round fixed, two tests brought in line with the specification (below) |

Outcome: 41 fixed, 1 partial (D183), 20 covered by an earlier fix (test only), 2 documented on
the code (D116, D262), 4 info entries left as specification amendments (D121, D122, D131, D132).

The agent that did this round was cut off before it wrote this section or ran the whole suite.
On 2026-12-15 the branch head failed 14 tests that `main` passed. Each failure was judged against
the specification:

| Failing test(s) | Cause | Verdict | Change |
|---|---|---|---|
| `RelevanceTests` (6: paraphrase, cross-language, reranked head, signals, final snapshot, reranked stage) | `index(_:)` removed the channel's vector of every item indexed with `embedding == nil` (D178 fix). The relevance harness ships its vectors in the store, as section 2 allows (`embedding`: "nil when the vector ships in the vector store"), so the service wiped them and recall fell to 0.0. | code regressed | The vector is dropped only where the item's own vector is the only source: a scan context's `scanEmbeddings` (section 9.1 rule 4), and changed database rows (`apply`). That matches the verifier's narrowed D178. An indexed context keeps the store's vector. |
| `SnapshotPipelineTests` (2: three semantic breaches, three rerank breaches) | D8/D179 excused the first cap breach after every launch as a cold model load, even once `prepare()` had loaded the model, so four breaches were needed to disable a channel | code regressed (section 15.5: three consecutive breaches) | A breach is excused only while the model may still be loading: after a launch or an unload, before `prepare()` returned. An epoch bumped at every unload keeps a late `prepare()` from marking a reloaded-cold model warm. `test_D8_…` and `test_D179_…` still pass. |
| `IndexMaintenanceTests.testRefusedVectorsAreReportedAndTheItemsStayFindable` | D233 drops a wrong-width vector at projection, before the provider can refuse it. The report said "dropped", not "refused". | code (wording) | The report now reads "the vector of … was refused: it has 3 dimensions, the model produces 8; dropped", like the upsert refusal it replaces. Behaviour (reported, item findable) was already right. |
| `DatabaseSourceTests` (4: snapshots, quoting and binding order, one SELECT shape, one transaction per page) | D163: the composer now ends every host fragment's line, so a trailing `--` comment cannot swallow `LIMIT`/`OFFSET` | test outdated | Section 9.2 rule 1's one shape is unchanged; only the whitespace differs. The snapshots expect the line breaks, and the probes look for `"\nLIMIT "`. |
| `Findings_ServiceContextTests.test_C1_s01_contracts_10_…` | The database index the test wrote carried no context identity, so D6 (rightly) discarded it and only one adoption logged the unknown record | test outdated | The test writes `CatalogService.sourcesIdentity(contextID:sources:)` as the fingerprint, as the context itself does. Still one `unknownFilter` report per adoption. |

After `d67fabf` the branch's core target ran `Executed 371 tests, with 22 tests skipped and 0
failures` (debug, `swift test`). One UI test,
`AttachmentModifierTests.testZTronSuggestionsDrivesUpdatesOnlyAtOrAboveTheMinimumLength`, failed
once in that run and passed three times alone; it is timing-sensitive under load. The merge into
`main` is described in its merge commit.

Boundary items:

- D233: an item vector whose width is not `semantic.dimensions` is dropped and reported where
  items are projected, before a scan engine sees it. Main's `ScanEngine.init(vectorDimensions:)`
  (text-index owner) does the same at the engine. The branch's
  `Scan/ScanEngine+VectorDimensions.swift` shim was deleted in the merge.
- D104: one `ResultRanker` per query, with the failed signal providers remembered for the rest of
  the query (`Fusion.swift` gained additive `inout` overloads). `ScanIndex` does the same for its
  single snapshot.
- D181: `SemanticSearching.upsertValid(_:)`, with a default implementation. The service stores the
  valid vectors and reports the refused ids: eight by name, the rest counted.
- D8: `prepare()` on `SemanticSearching` and `Reranking` is `async throws`, with no-op defaults. A
  failed load is noted through `reporter.debug`, and the query path loads lazily.

Entries:

| Id | Severity | Lens | Title (shortened) | Outcome | Test |
|---|---|---|---|---|---|
| D2 | high | both | Memory mutations are not serialized with whole-set rebuilds: a rebuild installs documents from a memoryItems snapshot taken before its … | test only: covered by an earlier fix | `test_D2_anUpsertDuringALocaleRebuildIsProjectedUnderTheNewLocale` |
| D3 | high | both | A database context adopts its persisted index at launch without checking it against the rows, so rows changed since it was written stay … | test only: covered by an earlier fix | `test_D3_rowsChangedWhileNobodyListenedAreReconciledAfterAdoption` |
| D4 | high | both | The row projector discards any resolved localized string that equals its key, so source-text-keyed .strings tables (genstrings style) … | test only: covered by an earlier fix | `test_D4_sourceTextKeyedCatalogKeepsItsDevelopmentLanguageSurface` |
| D6 | high | both | A .database(tablePrefix:) index is keyed only by prefix and adopted without checking the context id or source definition, so contexts … | fixed `cfc2fe5`; `contracts_10` test now writes the identity (see below) | `test_D6_aPersistedDatabaseIndexIsAdoptedOnlyByTheContextThatWroteIt` |
| D8 | high | both | The embedding-model load or reload runs inside the 300 ms semantic hard cap, so a cold query whose load takes longer than about 280 ms … | fixed `cfc2fe5`, cold-start rule corrected 2026-12-15 (see below) | `test_D8_aColdModelLoadInsideTheCapIsNotCountedAsABreach` |
| D39 | high | A | The memory-context index file fingerprint covers only ids, kinds, text/title lengths and updatedAt, so edits that leave those unchanged … | test only: covered by an earlier fix | `test_D39_keywordAndFilterEditsThatKeepEveryLengthAreIndexed` |
| D137 | high | B | rebalanceStrategy installs an index built from an older scan snapshot whenever the document count still matches, discarding updates made … | test only: covered by an earlier fix | `test_D137_aRemovalAndAnAdditionDuringThePromotionBothSurvive` |
| D16 | medium | both | Context memory items and replace(items:) are de-duplicated by lastOccurrences before projection, so duplicate or cross-kind colliding … | test only: covered by an earlier fix | `test_D16_collidingIDsAmongAContextsItemsAreReported` |
| D17 | medium | both | Paging-window and suggestion-limit arithmetic overflows and traps for limits near Int.max (results/page(after:)/ScanIndex with a cursor … | test only: covered by an earlier fix | `test_D17_hugeLimitsPageWithoutATrap` |
| D18 | medium | both | A table read failure during refresh() or a full rebuild drops that table's documents from the index, and the shrunken index is persisted | fixed `65241dd` | `test_D18_aFailedTableReadDuringRefreshKeepsTheTablesDocuments` |
| D19 | medium | both | setLocale compares the request with `languages`, which changes only when a rebuild finishes, so switching back during an in-flight … | fixed `65241dd` | `test_D19_switchingTheLocaleAndBackKeepsTheLastRequest` |
| D20 | medium | both | Applied commits can be missing from the persisted index: the pending 1 s debounced persist is cancelled when the service is released, … | fixed `65241dd` | `test_D20_persistWaitsForTheChangesCommittedBeforeIt` |
| D24 | medium | both | A CancellationError thrown by the semantic or rerank provider while the search is live is treated as search cancellation, ending the … | fixed `65241dd` | `test_D24_aProviderCancellationWhileTheSearchIsLiveDegradesAndPublishesFinal` |
| D25 | medium | both | databasePageSize is clamped to at least 1 only in init, so 0 or a negative value set through the public setter makes the composer emit … | test only: covered by an earlier fix | `test_D25_zeroPageSizeSetThroughTheSetterStillLoads` |
| D48 | medium | A | The first change-stream commit after adopting a persisted index re-reads every table, rebuilds and re-persists the whole index instead … | test only: covered by an earlier fix | `test_D48_theFirstCommitAfterAdoptionIsIncremental` |
| D53 | medium | A | A host-owned LexicalIndex mutated through SearchService is saved with empty embedding model id and locale metadata, and … | fixed `65241dd` | `test_D53_aHostOwnedIndexCarriesTheServicesMetadataWhenMutated` |
| D54 | medium | A | Editorial pins are chosen only inside the fused list already cut to retainedHits (200), so a pinned item ranked lower is never pinned | fixed `65241dd` | `test_D54_aPinnedItemBeyondTheRetainedCutIsPinned` |
| D55 | medium | A | Semantic nearest-neighbour retrieval ignores hard constraints: constrained queries over-fetch 200 neighbours and post-filter them, … | test only: covered by an earlier fix | `test_D55_aSelectiveKindConstraintKeepsItsSemanticMatches` |
| D56 | medium | A | RerankSpec.topN and blend are clamped only in init; through the setters topN can exceed 32, blend leave 0...1, and a negative topN traps | test only: covered by an earlier fix | `test_D56_rerankSpecSettersClamp` |
| D57 | medium | A | Under reranking .auto each SearchService starts with an unknown gate and asks it only after its first semantic snapshot, so that query … | fixed `65241dd` | `test_D57_aKnownVerdictRerankTheFirstQueryOfANewService` |
| D58 | medium | A | Scan contexts upsert and remove their vectors in the injected semantic (HNSW) index, which their queries never use | fixed `65241dd` | `test_D58_aScanContextLeavesTheInjectedSemanticStoreUntouched` |
| D59 | medium | A | System notification observers (locale change, memory warning, foreground) are started lazily by the first query or mutation, not by the … | fixed `65241dd` | `test_D59_notificationsAreObservedFromInit` |
| D60 | medium | A | After three whole-table reads overtaken by commits, the last OFFSET-paged read stands and rows its pages skipped are never re-read | fixed `65241dd` | `test_D60_aTableThatRestsAfterOvertakenReadsIsReadOnceMore` |
| D156 | medium | B | refresh() on a service over a host-loaded index replaces the whole index with only the memory items once any item went through … | fixed `65241dd` | `test_D156_refreshOnAHostLoadedIndexKeepsTheHostsDocuments` |
| D157 | medium | B | TimeInterval settings converted with UInt64(seconds * 1e9) trap for infinite, NaN or very large values (idle unload, debounces, hard caps) | fixed `65241dd` | `test_D157_nonFiniteIntervalsNeverTrap` |
| D158 | medium | B | refresh() and the initial database load capture `languages` before acquiring the rebuild lock, reverting a locale change that was in flight | fixed `65241dd` | `test_D158_refreshQueuedBehindALocaleRebuildKeepsTheRequestedLocale` |
| D159 | medium | B | Incremental change bookkeeping removes an id from TableState.ids when its old rowid vanishes even though the id moved to another rowid … | fixed `65241dd` | `test_D159_anIDThatMovedRowsIsStillRemovedByALaterDeletion` |
| D160 | medium | B | A context mixing memory items and database sources adopts its persisted index with an empty fingerprint, never checking the memory items | test only: covered by an earlier fix | `test_D160_memoryItemsOfAMixedContextAreReconciledAfterAdoption` |
| D161 | medium | B | A persisted memory-context index keeps the fingerprint of the init-time items after runtime index()/remove(), so the next launch adopts … | fixed by `6c4b53c` (the file identity is refreshed before every save) | `test_D161_aFilePersistedAfterRuntimeMutationsMatchesTheItemsItHolds` |
| D163 | medium | B | The composer appends LIMIT/OFFSET on the same line as the host's fragments, so a fragment ending in a -- comment swallows them, every … | fixed `65241dd`; SQL snapshots updated 2026-12-15 (see below) | `test_D163_aTrailingLineCommentCannotSwallowThePaging` |
| D176 | medium | B | Whole-set rebuilds drop vanished rows from the lexical index but never remove their vectors from the semantic index | fixed `65241dd` | `test_D176_aRebuildRemovesTheVectorsOfVanishedRows` |
| D177 | medium | B | Vectors removed at runtime return at the next launch: the service persists the lexical index but never the vectors, and setup does not … | fixed `65241dd` | `test_D177_theSemanticChannelPersistsWithTheIndex` |
| D178 | medium | B | An item or row whose text changes keeps the vector of its old text, and SemanticIndex.embedMissing never re-embeds it | fixed `65241dd`, narrowed 2026-12-15 to rows and scan items (see below) | `test_D178_anUpdatedRowOrItemDropsItsStaleVector` |
| D179 | medium | B | A cold cross-encoder load runs inside the 400 ms rerank hard cap; when that load exceeds the cap, three consecutive cold reranks disable … | fixed `cfc2fe5`, cold-start rule corrected 2026-12-15 (see below) | `test_D179_aColdRerankerLoadInsideTheCapIsNotCountedAndKeepsTheVerdict` |
| D180 | medium | B | The first-use rerank calibration runs while searches continue, charges waits behind query encodes to the reranker, and persists a … | fixed `65241dd` | `test_D180_theCalibrationPassWaitsForAQuietMoment` |
| D183 | medium | B | Every mutation of a scan-strategy context rebuilds and re-tokenizes the whole ScanEngine on the actor (O(n) per upsert) | partial `65241dd`: off-actor build; the in-place ScanEngine update is the text-index owner's | `test_D183_scanMutationsStayCorrect` |
| D186 | medium | B | The persist debounce restarts on every change with no maximum delay, so a steady change stream postpones persistence indefinitely | fixed `65241dd` | `test_D186_aSteadyChangeStreamStillPersistsWithinTheMaximumDelay` |
| D187 | medium | B | Idle compaction of a non-persisting service folds a memory-mapped, host-loaded segment into a resident heap copy | fixed `65241dd` | `test_D187_idleCompactionLeavesAMappedSegmentAlone` |
| D189 | medium | B | No test deletes database rows in a context above the scan threshold, so regressions that drop deletions on the indexed path go undetected | test only: covered by an earlier fix | `test_D189_deletionsOnTheIndexedPathAreApplied` |
| D90 | low | A | The cross-batch kind-collision check is skipped for index/upsert batches larger than 512 documents | test only: covered by an earlier fix | `test_D90_crossKindCollisionsAreCheckedInLargeBatches` |
| D91 | low | A | A setProfile that removes the rerank spec while a query awaits its semantic phase ends the stream on a non-final semantic snapshot | fixed `ee95825` | `test_D91_aProfileSwappedMidQueryKeepsTheQueryConsistent` |
| D92 | low | A | Queries shorter than minimumSemanticQueryLength run the semantic and rerank phases when they contain a CJK or Thai character | test only: covered by an earlier fix | `test_D92_twoIdeographsSkipTheSemanticPhase` |
| D93 | low | A | A query made only of a quoted phrase counts as having no free text and skips the semantic phase with degraded set | fixed `ee95825` | `test_D93_aQuotedPhraseAloneRunsTheSemanticPhase` |
| D94 | low | A | An item whose Filter type differs from Schema.Filter is reported only when its filter set is non-empty | fixed `ee95825` | `test_D94_aForeignFilterTypeIsReportedEvenWhenEmpty` |
| D95 | low | A | setLocale cancels the in-flight search, so its stream ends without a snapshot instead of finishing on the old index | test only: covered by an earlier fix | `test_D95_localeChangeCancelsTheSearchInFlightAsTheLivenessTableRequires` |
| D96 | low | A | setLocale on a service over a host-loaded index switches resolvedLanguages to the new locale while the index keeps the old projection | test only: covered by an earlier fix | `test_D96_localeChangeOnAHostLoadedIndexWithoutItemsKeepsItsLanguages` |
| D97 | low | A | The row projector pools the language tags of a row's fields into one item language, so any literal field whose tag disagrees with the … | test only: covered by an earlier fix | `test_D97_aLiteralFieldKeepsItsTagNextToAKeyedField` |
| D98 | low | A | SearchEngineConfiguration.default is a stored static, so the locale it carries is Locale.current captured once per process | fixed `ee95825` | `test_D98_theDefaultConfigurationReadsTheCurrentLocale` |
| D105 | low | A | Editorially suppressed items are still offered as title suggestions by suggestions(for:limit:) | fixed `ee95825` | `test_D105_suppressedItemsAreNotSuggested` |
| D107 | low | A | SearchService never forwards its starting locale to the semantic channel, so the starting locale's vector set is never loaded | fixed `ee95825` | `test_D107_theStartingLocaleReachesTheSemanticChannel` |
| D110 | low | A | The cross-encoder passage is cut at 64 whitespace-separated words, so text-only hits in unspaced scripts are passed whole instead of the … | test only: covered by an earlier fix | `test_D110_unspacedPassageIsCut` |
| D112 | low | A | Rerank calibration loads and runs the cross-encoder while the embedding model is still resident, including on devices that then fail | fixed `65241dd` with D180 | `test_D112_theEmbeddingModelIsUnloadedBeforeCalibration` |
| D114 | low | A | The public SearchContextID.default doubles as the internal host-owned-index sentinel, so a context whose id is "default" is never persisted | fixed `65241dd` with D156 (`ownsSources` flag) | `test_D156_refreshOnAHostLoadedIndexKeepsTheHostsDocuments` |
| D115 | low | A | Change-stream upserts are not checked for id collisions with memory items or other tables: no duplicateID is reported and the colliding … | fixed `ee95825` | `test_D115_aRowCollidingWithAMemoryItemIsReportedAndTheItemComesBack` |
| D116 | low | A | The semantic and rerank phases run search-scoped work and timers in unstructured Tasks | documented on the code (the two inference races are unstructured by design); spec amendment | — |
| D117 | low | A | A reported commit whose rowid re-read fails is reported and discarded with no retry, so the document stays stale | fixed `ee95825` | `test_D117_aFailedRowReReadIsRetried` |
| D234 | low | B | SearchQuery.init folds .kind/.filter token constraints into the stored kinds/filters, so a token removed later keeps constraining the query | fixed `ee95825` | `test_D234_aRemovedTokenStopsConstraining` |
| D235 | low | B | ScanIndex.snapshot/hits called from a cancelled task swallow the CancellationError and return an empty final snapshot | fixed `65241dd` (ScanIndex path without the cancellation check; `checkpoint: {}` after the merge) | `test_D235_scanIndexAnswersInACancelledTask` |
| D237 | low | B | The composer concatenates host fragments without renumbering parameters, so a ?NNN parameter, or a :name reused across fragments, breaks … | fixed `ee95825` | `test_D237_numberedPlaceholdersInFragmentsAreRefused` |
| D238 | low | B | SearchTableSource.derivedName strips only the outer delimiters of a qualified or aliased table template, yielding a name that is neither … | fixed `ee95825` | `test_D238_derivedTableNames` |
| D262 | low | B | A SemanticIndex shared by several services mixes their vectors: other contexts' items take neighbour slots and one service's remove or … | documented on the code (one semantic channel per service) | — |
| D263 | low | B | SearchLimits.semanticNeighbours has no upper bound: values near Int.max trap on `neighbours * 4` and in the HNSW search, and large … | fixed `ee95825` | `test_D263_aHugeNeighbourLimitDoesNotTrapTheService` |
| D264 | low | B | With .database index storage every persist re-merges and rewrites the entire index, even when nothing changed | test only: covered by an earlier fix | `test_D264_anUnchangedDatabaseIndexIsNotWrittenAgain` |
| D265 | low | B | Change coalescing merges only with the last queued entry, so interleaved multi-table commits are applied one change at a time | fixed `ee95825` | `test_D265_queuedChangesAreCoalescedPerTable` |
| D121 | info | A | Core imports os and Semantic imports os and simd, outside the section 2 framework lists | not changed: spec amendment (section 2 framework list) | — |
| D122 | info | A | The Reranking protocol is declared in core, not in ZTronSearchEngineSemantic as the section 2 table lists it | not changed: spec amendment (section 2 table) | — |
| D131 | info | A | The specification's [any Searchable<Schema.Kind>] spellings (index(_:), replace(items:), SearchContext items/init, SearchSource.memory, … | not changed: spec amendment (iOS 15 floor spelling) | — |
| D132 | info | A | A context with database sources is not ready when init returns; a query issued before the rows load gets a final empty snapshot that is … | not changed, open: a host can await `waitUntilReady()` before the first query | — |
