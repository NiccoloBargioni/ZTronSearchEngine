# Fixes: ZTronSearchEngineAssetKit and ZTronSearchEngineSQLite

Findings of `Verification/REPORT.md` owned by the two adapter packages, fixed with a
failing-test-then-fix protocol on branch `worktree-agent-a81232b1e95091f13` (a worktree of commit
`1473763`: the audited `cee4620` plus one documentation commit). Core (`Sources/`) and the
workflows are untouched; `/Users/admin/Documents/ZTronAssetKit` is untouched.

Machine: a shared Mac; `uptime` load averages between 16 and 729 during this work, noted next to
every timing. ZTronAssetKit is checked out next to the repository, so inside a worktree the
adapter is built with `ZTRON_ASSETKIT_PATH=/Users/admin/Documents/ZTronAssetKit`.

Tests: `Adapters/ZTronSearchEngineAssetKit/Tests/ZTronSearchEngineAssetKitTests/Findings_AssetKitTests.swift`
and `Adapters/ZTronSearchEngineSQLite/Tests/ZTronSearchEngineSQLiteTests/Findings_SQLiteTests.swift`,
named after the finding ids. Probe programs (standalone Swift, system SQLite 3.54.0 and
Foundation) whose output is quoted below are under the session scratchpad, not committed.

## Status

| Finding | Severity | Package | Test method | Failed before? | Fix steps | Passes after? | Full package result | Status |
|---|---|---|---|---|---|---|---|---|
| Report #1: C2-m05-adapters-02, C1-s05-chat-03 | high | AssetKit | `test_C2_m05_adapters_02_aRetryAfterLeavingWifiResumesWithinTheFile` (+3 scripted `_02` tests) | yes: the retry's request had `resume == nil` | 8 | yes | 111 tests, 0 failures (two runs); TSan 111 tests, 0 failures, no report; 0 warnings | fixed |
| C1-s05-chat-04 (adapter side) | medium | AssetKit | `test_C1_s05_chat_04_aDownloadContinuesWhileNobodyObservesIt` | yes: `availability` answered `.missing`, the transfer was cancelled | same mechanism | yes | as above | fixed in the adapter; core side is another agent's |
| C2-m05-adapters-03 | medium | SQLite | `test_C2_m05_adapters_03_aChangeOnABaseTableReachesTheSubscribersOfTheView`, `…_aViewBackedContextRefreshesWhenItsBaseTableChanges`, `…_aWriteToAVirtualTableReachesItsSubscribers` | yes (3 tests, 7 assertions) | 4 | yes | 89 tests, 0 failures (2 release-only tests skipped in debug); TSan the same, no report; 0 warnings | fixed |
| C2-m05-adapters-07 | low | SQLite | `test_C2_m05_adapters_07_anUpdateThatChangesTheRowidDoesNotLeaveAGhost`, `…_theIndexFollowsARenumberedRow` | yes: `rowIDs: [30]` only, count 4, ghost `tools#3` | 5 | yes | as above | fixed, with a documented gap (statement prepared in an earlier transaction) |
| C2-m05-adapters-09 | low | SQLite | `test_C2_m05_adapters_09_theMissingSentinelSurvivesNSShowNonLocalizedStrings` | n.a. in-process (Foundation reads the default at launch); reproduced with a probe run with `-NSShowNonLocalizedStrings YES` | 1 | yes | as above | fixed |
| C2-m05-adapters-10 | none | SQLite | `test_C2_m05_adapters_10_aBindingSQLiteSwiftCannotMapDoesNotTrap` | crash: `SQLiteBindings.swift:37: Fatal error: SQLite.swift cannot bind a value of type Rogue.` | 2 | yes | as above | fixed |
| C2-m05-adapters-15 | low | SQLite | n.a. (comment) | n.a. | 1 | n.a. | as above | fixed |
| C2-m05-adapters-16 | low | SQLite | `test_C2_m05_adapters_16_theReadmeSampleIsTheCodeTheTestRuns` | yes: README block vs no marked region | 3 | yes | as above | fixed |
| Report #14: C1-s06-quality-04, C2-m05-adapters-01, C2-m06-tests-gates-10 (adapter side) | medium | SQLite | `DatabaseTargetsTests.testSection159TargetsOverSQLite` (release) and the new `testSection159IncrementalPathProfile` (release, asserts nothing) | the targets test fails the upsert p95 at load 92–300 (49.7 ms, 30.6 ms vs 8.33 ms allowed; 294 ms at load 200–300) and passes at load 24–60 (8.15 ms) | 2 | n.a.: nothing of the adapter's to fix; the profile places the adapter at about 0.3 ms of the path and the rest in core's apply path and scheduling (numbers below) | as above | partial: measured and placed; the CI change is another agent's; core's share is another agent's (C2-m02-query-service-09/-11) |
| Aging risk A5 | medium | SQLite | `test_A5_aWriteThroughAnotherConnectionIsNotReportedByTheHook` (documents), `test_A5_aReadAfterAForeignWriteRefreshesTheSubscribedTables` | the first passed (it documents the hook's silence); the second failed: `[]` instead of two refreshes | 3 | yes | as above | fixed (detection at the next block) |
| Aging risk F5 | low–medium | SQLite | n.a. | n.a. | 0 | n.a. | — | decided: manifest unchanged, README says why |
| Aging risk F6: C2-m05-adapters-12 | low | AssetKit / CI | n.a. | n.a. | — | — | — | job text in "Needed elsewhere" |

Commits on the branch (`git log --oneline main..HEAD`), oldest first; the commit of this report
follows them:

```
712a617 SQLite adapter: views, virtual tables, renumbering and foreign writes reach the change stream
fa87bc9 SQLite adapter tests: replace the stale "expected to fail against core" comment
95180dc AssetKit adapter: hold the files in transit so a retry resumes and a download continues unobserved
da820dd SQLite adapter tests: profile the incremental path next to the section 15.9 targets
4b2a64d AssetKit adapter: a session's requests stay with the engine while its hold stands
```

---

## Report #1 — C2-m05-adapters-02, C1-s05-chat-03 (high): a retry restarts the in-transit file

### Confirmed

In ZTronAssetKit `1baccd6`: `FetchOperation.download` left its loop on a refused lane, a resolve
failure, a contradicted blob or the reader's cancellation, and `group.cancelAll()` withdrew every
`resolve` waiter; `SyncEngine.retire` (EngineJobs.swift:442) abandoned the `.downloading` job
(`handle.cancel()`, "Stop, discarding the partial", TransferUpdate.swift:62), and `removeJob`
dropped its resume point; a new job adopts a resume point only from `launchResumes`
(EngineJobs.swift:167), filled by launch reconciliation (EngineLifecycle.swift:427).

Two engine facts decided the design:

- A `.prefetch`-kind interest (`AssetClient.prefetch(_:priority:)`, a `PrefetchHandle`) is never
  answered on a lane park (`failFastError` answers waiters and ensures only, EngineJobs.swift:875),
  survives failed attempts until the lane's cap (`countFailedAttempt`, EngineFailures.swift), and
  `recordGroup` claims the content synchronously at registration, so "from this turn until the
  group's join reaches a member or the group is released, no release, waiter withdrawal or caller
  cancellation retires the job of the content the member names" (EngineCommands.swift:216).
- A prefetch group registered before the manifest is applied joins nothing (`joinMember` returns
  when `applied.entry(for:)` is nil; `claimNewlyListed` only claims), which is the case on the
  first fetch of a fresh store.
- The engine reads a resume point after a pause and a transient failure (`resumePoint(after:)`,
  EngineFailures.swift), not after an `.offline` failure (EngineFailures.swift:84-107); and a
  waiter that joins a job `.failed(.whenOnline)` is answered `.offline` at once
  (`failFastJoiner`, EngineJobs.swift:267).

### Failing test before the fix

`Findings_AssetKitTests.swift`, `RealHost` over the real engine, origin in memory extended to
resume (`MemoryOrigin.swift`: `supportsResume: true`, a sidecar written after every chunk, a
`.pause` keeps the partial and answers `.paused(resumable: true)`, a request with a resume point
continues the earlier partial through `StagingSink.continuePartial`). Run at load 59–86:

```
Findings_AssetKitTests.swift:52: error: -[… test_C2_m05_adapters_02_aRetryAfterLeavingWifiResumesWithinTheFile] : XCTAssertEqual failed: ("nil") is not equal to ("Optional(1024)") - the retry continues the partial from the first quarter instead of starting the file over
Findings_AssetKitTests.swift:53: error: -[… test_C2_m05_adapters_02_aRetryAfterLeavingWifiResumesWithinTheFile] : XCTAssertEqual failed: ("nil") is not equal to ("Optional(c-41b034bd…1-3.part)")
Test Case '-[… test_C2_m05_adapters_02_aRetryAfterLeavingWifiResumesWithinTheFile]' failed (5.549 seconds).
```

The scenario is the finding's own: `.wifiOnly` on the prefetch lane, the weights a quarter in,
the device turns cellular, the fetch fails `.policy`; back on Wi-Fi the retry's request for the
weights carried no resume point, so the file started at byte 0.

### Steps (written before the implementation)

1. `ModelAssetClient.swift`: `ModelAssetHold` (`cancel()`) and the requirement
   `hold(_:on:) async throws(AssetError) -> any ModelAssetHold`, default implementation holding
   nothing (source compatibility for other conformers); `AssetClient` answers with `prefetch` +
   `awaitRegistration()`; `PrefetchHandle: ModelAssetHold`.
2. `AssetKitModelAssetProvider.swift`: `UnobservedTransfers` (`.continued` default, `.withdrawn`
   the old behaviour) as an initializer parameter, passed to `FetchOperation`.
3. `FetchCoordinator.swift`: a `Hold` per key (the hold, its identifiers, a `ProgressLedger`, an
   observer task); `inheritedLedger(for:)`, `install(_:identifiers:for:ledger:)`,
   `settleHold(for:ledger:remaining:keep:client:)`, `releaseHolds(of:)` from `cancelFetches(of:)`
   and `reject(_:)`; `progress(of:)` answers from holds while no session runs.
4. `FetchOperation.download`: register the hold for the pending identifiers after `subscribe`
   and before the resolves; register it again once on the first progress or stored file (the
   manifest is applied by then); seed the ledger from the coordinator; settle the hold at loop
   exit before `group.cancelAll()`. Release on a contradicted blob before the purge.
5. `ScriptedAssetClient`: `hold(_:on:)` records `.hold`, returns a hold whose `cancel` records
   `.releaseHold`; census gains `holds` and `releasedHolds`.
6. Revise the existing tests that asserted the old withdraw-everything behaviour (list below).
7. New scripted tests for the hold's lifetime; README and doc comments.
8. Whole package, then TSan.

Four details added while proving it, each after a run showed the gap (the scripted tests of the
hold were run in loops of six to eight until they held, and their waits are time-limited and
print the client's census when they fail, so a hang names its state):

- The hold calls carry the session's id, so a session that is unwinding after a newer one
  started for the same key, or one that `evict(_:)` ended, cannot replace or settle the hold
  (`FetchCoordinator.owns(_:session:)`). The coordinator remembers the session whose last
  reader left until its task has finished (`unwinding`), because an eviction can land in that
  window: three runs out of six put a hold back after `evict(_:)` before the coordinator marked
  unwinding sessions as evicted too (census at the hang: `heldResolves: 4, subscribers: 1,
  holds: 1`).
- A session that ends unconfirmed (its reader left before the engine had shown it knows the
  entries) registers the hold once more before it ends, which closes the window on a fresh store
  where the first registration, made before the manifest was applied, held nothing.
- The session's `resolve` requests are tasks of their own, not children of its task group. When
  the session ends with its hold kept, they stay with the engine until it answers them, and the
  coordinator's hold owns them from then on (released with the hold, in `evict(_:)`, on
  `.checksum`, or when the files are stored). The reason is a window the engine documents itself:
  a prefetch group's join can be deferred behind the engine's follow barrier, and the claim ends
  then, so a waiter withdrawn in that window retires the job ("a transfer stopped and started
  again", `EngineCommands.swift`, `joinMember`); one debug run at load 65–226 hit it (the engine
  recorded a `.cancel` for the weights after the reader left). A kept waiter bridges the window;
  the hold covers the cases where the engine answers the waiter (device offline, attempt cap).
  So, with `.continued`, a cancelled stream stops the observation and nothing else; with
  `.withdrawn`, and whenever nothing is kept, the requests are cancelled and awaited before the
  session ends, so a purge that follows finds nothing in flight.

Decided where the spec is silent: the hold is not time-limited. It ends when the files are
stored, when the bytes must not be fetched again (`.checksum`), in `evict(_:)`, which is the
boundary's only stop, and after an `.offline` the origin reported while the device's own path
was satisfied (the engine would answer every retry `.offline` until a path change and keeps no
resume point for that failure, so nothing is lost by releasing; without known conditions, or
with the path unsatisfied, the hold stays and the engine continues at the network edge). A host
that wants a cancelled stream to stop the bandwidth passes `unobservedTransfers: .withdrawn`.

### Passing after

```
Test Case '-[… test_C2_m05_adapters_02_aRetryAfterLeavingWifiResumesWithinTheFile]' passed (0.821 seconds).
Test Case '-[… test_C1_s05_chat_04_aDownloadContinuesWhileNobodyObservesIt]' passed (0.859 seconds).
Test Case '-[… test_C2_m05_adapters_02_aClientThatCannotHoldDoesNotFailTheFetch]' passed
Test Case '-[… test_C2_m05_adapters_02_anOfflineFailureOnASatisfiedPathReleasesTheHold]' passed
Test Case '-[… test_C2_m05_adapters_02_theHoldIsReleasedWhenTheBytesMustNotBeFetchedAgainOrTheModelIsEvicted]' passed
Test Case '-[… test_C2_m05_adapters_02_theHoldIsRegisteredBeforeTheFirstRequestAndOutlivesTheWaiters]' passed
```

The real-engine test now observes two requests for the weights, the second with
`resume.offset == 1024` and `resume.previous` equal to the first attempt's partial name, the
stored bytes equal to the fixture, and every small file requested once.

Whole package on the final code, debug, twice in a row (load 7–40): `Executed 111 tests, with 0
failures (0 unexpected) in 28.801 s` and `… in 17.294 s`; Thread Sanitizer (load 23–32):
`Executed 111 tests, with 0 failures (0 unexpected) in 18.132 s`, no ThreadSanitizer report;
every source and test file touched and rebuilt: 0 warnings. (Earlier full runs showed the
windows described above: a run at load 300–490 failed two cancellation tests because the reader
left before the session had processed its first signal; one at load 65–226 failed `_04` and
`testCancellingTheReaderLeavesTheTransferToTheEngine` through the engine's deferred join; and
the eviction-during-unwinding window failed the scripted eviction test in three runs of six.
The late registration, the kept requests and the unwinding bookkeeping closed them. The `_04`
test also reads the stream to a known byte count before dropping it, so its expected count is
exact.)

### Existing tests revised (behaviour changed by design, not weakened)

| Test | Before | After |
|---|---|---|
| `SharingAndEvictionTests.testCancellingTheOnlyReaderWithdrawsEveryRequest` → `…LeavesTheRequestsAndTheHoldWithTheEngine` | waited `cancelledResolves == 4 && subscribers == 0`, asserted `.missing` | waits `holds == 1`, asserts the four requests still wait (`heldResolves == 4`, none cancelled), the hold names every file and `availability` reports `.downloading(bytes: 0, …)`; a new `testWithdrawnTransfersLeaveNoHold` keeps the old assertions under `.withdrawn` |
| `SharingAndEvictionTests.testDroppingAStreamWithoutReadingItWithdrawsEveryRequest` → `…LeavesTheRequestsWithTheEngine` | waited `cancelledResolves == 4 && subscribers == 0` | waits `holds == 1`, asserts the requests still wait |
| `SharingAndEvictionTests.testAFetchAfterACancelledOneStartsAgain` | waited `cancelledResolves == 3` | waits `heldResolves == 3 && holds == 1`; the rest unchanged (`7` requests in all) |
| `PolicyTests.testWifiOnlyFailsWithPolicyOnACellularNetworkAndWithdrawsItsRequests` → `…AndLeavesItsRequestsParked` | waited `heldResolves == 0 && subscribers == 0`, asserted `.missing` | waits `heldResolves == 4 && holds == 1`, asserts `.downloading(bytes: 0, …)`: the parked jobs and their requests stay with the engine |
| `PolicyTests.testWifiOnlyStopsWhenTheNetworkTurnsCellularDuringTheDownload` | waited `cancelledResolves == 3 && subscribers == 0` | waits `heldResolves == 3 && holds == 1` and asserts the three files in transit are held and nothing was cancelled |
| `FetchTests.testAFetchThatFailedResumesWithTheFilesItStored` | `.missing` between the attempts | `.downloading(bytes: 3597, …)` and the weights held (no conditions were reported, so the device may be offline) |
| `FetchTests.testClientErrorsMapToTheFourBoundaryErrors` | waited `heldResolves == 0 && subscribers == 0` for every error | for `.checksum`: no hold, no observer, the three other requests cancelled; for the others: one hold, one observer stream, the three requests still waiting |
| `RealClientTests.testCancellingTheReaderCancelsTheTransfer` → `…LeavesTheTransferToTheEngine` | asserted the engine cancelled the transfer and `.missing` | asserts no stop and the weights stored; a new `testWithdrawnTransfersAreCancelledWithTheReader` keeps the old assertions under `.withdrawn` |
| `RealClientTests.testWifiOnlyOnACellularNetworkSendsNoRequest` | `.missing` | `.downloading(bytes: 0, …)`, still no request to the origin |

Unchanged and still passing: `testEvictStopsARunningFetch` (an eviction withdraws the requests),
`testTheOtherRequestsAreWithdrawnBeforeAMismatchedDownloadIsDeleted` (the hold is released and
the requests are withdrawn and awaited before the purge; `heldResolvesAtPurge == [0]`),
`testWifiOnlyStopsItsTransferWhenTheNetworkTurnsCellular`,
`testAFetchThatFailedResumesWithTheFilesTheStoreKept` (conditions say Wi-Fi, so the origin's
`.offline` releases the hold and the retry starts a fresh job, as before).

### Files

`Sources/…/ModelAssetClient.swift`, `FetchCoordinator.swift`, `FetchOperation.swift`,
`AssetKitModelAssetProvider.swift`, `Diagnostics.swift` (`Operation.hold`), `README.md`;
`Tests/…/Support/MemoryOrigin.swift`, `Support/ScriptedAssetClient.swift`, `Support/TestSupport.swift`,
`FetchTests.swift`, `PolicyTests.swift`, `SharingAndEvictionTests.swift`, `RealClientTests.swift`,
`Findings_AssetKitTests.swift`.

## C1-s05-chat-04 (medium), adapter side

Same mechanism. Before: the reader's cancellation cancelled the transfer and `availability`
answered `.missing`:

```
Findings_AssetKitTests.swift:84: error: -[… test_C1_s05_chat_04_aDownloadContinuesWhileNobodyObservesIt] : failed - the download should still be reported while it continues, got missing
```

After: with nobody reading, `availability(of:)` answers `.downloading(bytes: 4621, of: 7593)`
from the hold's observer, the gated transfer completes with no stop recorded, the weights are
stored, and `availability` ends `.available`. What the bridge still cannot offer, documented in
the README (limit 3 of "The open question" and "Limits"): the background `URLSession`. The lanes
that report progress run in the foreground session, and a resumed request never runs in the
background session, so continuation holds while the process runs, not while it is suspended.
The core side (`ChatService.removeObserver` cancels the preparation when the last observer
leaves during `.fetching`) is another agent's; with this bridge that cancellation only stops the
observation, and the next `prepare()` joins the running download.

## C2-m05-adapters-03 (medium): view and virtual-table sources are never refreshed

Confirmed with a probe (authorizer and update hook on SQLite 3.54.0): an `UPDATE` of a view's
base table reports the base table; an INSTEAD OF trigger on the view reports the base table; an
FTS5 insert reports `tool_index_content`, `tool_index_docsize`, `tool_index_data`; FTS4 reports
`_content`, `_docsize`, `_stat`, `_segdir`. The authorizer reports, while `SELECT * FROM
"published_tools" LIMIT 0` is compiled, `READ(tools, id, main, published_tools)` for every base
column and `READ(published_tools, id, main, -)` for the view's own columns; for `joined`, both
`tools` and `tips`; for a virtual table only `READ(tool_index, title)`.

Before (load 33–42):

```
Findings_SQLiteTests.swift:37: error: … test_C2_m05_adapters_03_aChangeOnABaseTableReachesTheSubscribersOfTheView : XCTAssertEqual failed: ("[]") is not equal to ("[SearchDatabaseChange(table: "published_tools", rowIDs: nil)]") - a write to the base table refreshes the view
Findings_SQLiteTests.swift:45: error: … XCTAssertEqual failed: ("[]") is not equal to ("[SearchDatabaseChange(table: "published_tools", rowIDs: nil)]") - a write through the view's trigger refreshes the view
Findings_SQLiteTests.swift:89: error: … test_C2_m05_adapters_03_aViewBackedContextRefreshesWhenItsBaseTableChanges : XCTAssertTrue failed - the view-backed context must pick up the renamed row
Findings_SQLiteTests.swift:91: error: … XCTAssertTrue failed - a row that entered the view must become searchable
Findings_SQLiteTests.swift:109: error: … test_C2_m05_adapters_03_aWriteToAVirtualTableReachesItsSubscribers : XCTAssertEqual failed: ("0") is not equal to ("1") - one commit, one change: []
Findings_SQLiteTests.swift:110: error: … XCTAssertEqual failed: ("nil") is not equal to ("Optional("tool_index")")
Findings_SQLiteTests.swift:116: error: … XCTAssertEqual failed: ("[]") is not equal to ("["tool_index"]")
```

Decision (spec 9.2 rule 5, source docs "the table, view or virtual table"): refresh a
view-backed source as a whole on every commit that touched a table the view reads (a view has no
rowid; core reads a `rowIDs == nil` change as a whole-table refresh), and a virtual-table source
on every commit that touched a shadow table, row by row when the FTS3/4/5 `_content`/`_docsize`
or R*Tree `_rowid` shadow reported rowids (they are the virtual table's), as a whole otherwise.
Base tables come from the authorizer's `SQLITE_READ` callbacks, SQLite's documented way to learn
what a view reads; shadow tables from the `<name>_` prefix (`PRAGMA table_list` needs 3.37, past
the iOS 15 floor). Resolved when the subscriptions change and after a block whose statements
changed the schema (the authorizer sees `CREATE/DROP/ALTER TABLE`, `CREATE/DROP VIEW`,
`CREATE/DROP VTABLE`).

Steps: 1. authorizer in `ConfinedConnection` (install at open, unset at close and deinit,
`SQLITE_OK` always); 2. `ChangeTracker` routes (`rows`/`whole`/`touched` per source, pending per
source, `rowIDs` nil when `whole` or only `touched`); 3. `ConfinedConnection.resolveSchema`
(`sqlite_master` lookup with `COLLATE NOCASE`, `tablesRead(by:)`, virtual table by `CREATE
VIRTUAL TABLE` prefix, `rowIDAlias(of:)` from `PRAGMA table_info`); 4. docs (`SearchTableSource`
init, `SQLiteRowID`, `changes(in:)`, README "Declaring a source" and "Changes",
`ExpressionRenderingTests` comment).

After: the three tests pass (`0.002 s`, `0.085 s`, `0.020 s`); whole package 88 tests, 0
failures, 1 skipped (the release-only targets test), under TSan the same, no report.

## C2-m05-adapters-07 (low): an UPDATE that changes the rowid leaves a ghost

`sqlite3_preupdate_hook` is exported by Apple's libsqlite3 at run time (`dlsym` finds it on this
Mac) but declared in neither the macOS nor the iOS SDK header, and SQLite.swift 0.16/0.17 does
not expose it; calling an undeclared symbol is not something this adapter does. The authorizer
does report the statement at compile time (probe): `UPDATE t SET id = 30 WHERE id = 1` →
`UPDATE t.id`; `SET rowid = …`, `SET _rowid_ = …`, `SET oid = …` → `UPDATE t.ROWID`; an UPSERT's
`DO UPDATE SET id = 50` → `UPDATE t.id`; a CTE's UPDATE too. `PRAGMA table_info` gives the alias
(`id INTEGER pk 1`).

Before:

```
Findings_SQLiteTests.swift:139: error: … test_C2_m05_adapters_07_anUpdateThatChangesTheRowidDoesNotLeaveAGhost : XCTAssertTrue failed - the old rowid must be covered: SearchDatabaseChange(table: "tools", rowIDs: Optional(Set([30])))
Findings_SQLiteTests.swift:152: error: … the old rowid 2 must be covered: SearchDatabaseChange(table: "tools", rowIDs: Optional(Set([20])))
Findings_SQLiteTests.swift:152: error: … the old rowid 1 must be covered: SearchDatabaseChange(table: "tools", rowIDs: Optional(Set([10])))
Findings_SQLiteTests.swift:187: error: … test_C2_m05_adapters_07_theIndexFollowsARenumberedRow : XCTAssertTrue failed - the renumbered row must be found under its new id only
Findings_SQLiteTests.swift:189: error: … XCTAssertEqual failed: ("4") is not equal to ("3") - no ghost document under the old id
Findings_SQLiteTests.swift:191: error: … XCTAssertNil failed: "SearchDocument(id: tools#3, … title: Optional("astrolabe") …"
```

Steps: 1. the authorizer's `SQLITE_UPDATE(table, column)` goes to
`ChangeTracker.statementUpdates(column:of:)`, which marks a subscribed table "renumbering" when
the column is `rowid` or its alias; 2. `rowChanged` takes the operation and makes an update of a
renumbering table a whole-table change; `transactionWillCommit`/`transactionDidRollBack` clear
the marks; 3. the alias is read when the routes are resolved; 4. README list of unreported
writes and `changes(in:)` doc name the gap; 5. both tests pass, and an ordinary update after the
renumbering still reports its rowids.

Gap, documented: a statement compiled in an earlier transaction and run again (a host-cached
`Statement`) is not seen by the authorizer in the transaction that runs it. `reportUnknownChanges`
covers it.

## C2-m05-adapters-09 (low): the uppercased sentinel

Foundation reads `NSShowNonLocalizedStrings` at launch: setting the default at run time has no
effect (probe), so no in-process test can flip it. Probe launched with `-NSShowNonLocalizedStrings
YES` (before/after values of the sentinel):

```
default: missing -> "\u{01}ZTRONSEARCHENGINESQLITE.MISSING\u{01}"      // the old sentinel, uppercased: the comparison failed, the resolver returned it
after set true: greeting -> "Hello"
after set true: letterless sentinel -> true                             // "\u{1}\u{1F}\u{1}\u{1F}" comes back unchanged
```

Fix: the sentinel is `"\u{1}\u{1F}\u{1}\u{1F}"` (no letters; uppercasing leaves it unchanged) and
`internal`, so `test_C2_m05_adapters_09_theMissingSentinelSurvivesNSShowNonLocalizedStrings`
asserts the invariant (`uppercased() == self`, no alphabetic scalar) and that a missing key is
still `nil`. The test needs the internal symbol, so it was added with the fix; the probe is the
before/after evidence.

## C2-m05-adapters-10 (none): `preconditionFailure` in a public initializer

Before, the test alone (load 18):

```
Test Case '-[… test_C2_m05_adapters_10_aBindingSQLiteSwiftCannotMapDoesNotTrap]' started.
ZTronSearchEngineSQLite/SQLiteBindings.swift:37: Fatal error: SQLite.swift cannot bind a value of type Rogue.
error: Process '…/xctest …' exited with unexpected signal
```

Steps: 1. `SearchBindingValue.init?(_:)` answers `nil` for a `Binding` conformance SQLite.swift
forbids; 2. the adapter's own call sites: `SearchSQL(expression)`, the table rendering and
`updatedAt` bind such a value as `.null` (the statement runs and matches nothing instead of
crashing, as SQLite.swift itself would), the row reader maps the unreachable case to `.null`
(SQLite.swift's cursor yields the five storage classes only). Source compatibility: a caller in
an optional context compiles unchanged; one that needs a non-optional adds `?? .null`. After:
`XCTAssertNil(SearchBindingValue(Rogue()))` and `SearchSQL(Expression<Int>("?", [Rogue()])).bindings == [.null]` pass.

## C2-m05-adapters-15 (low): stale comment

n.a. `EndToEndTests.swift` "Findings about core" → "Commits that land while the engine reads":
the three tests pass against core, which re-reads a table that changed while it was being read;
the comment says what they check and that a commit landing after the last page passes without
exercising the race.

## C2-m05-adapters-16 (low): README sample vs `ReadmeSampleTests`

Before:

```
Findings_SQLiteTests.swift:244: error: … test_C2_m05_adapters_16_theReadmeSampleIsTheCodeTheTestRuns : XCTAssertFalse failed - ReadmeSampleTests marks no region as the README's code
Findings_SQLiteTests.swift:247: error: … XCTAssertEqual failed: ("import SQLite … }") is not equal to ("") - the README's wiring sample and ReadmeSampleTests differ; change one and the other has to follow
```

Chosen: the check is generated from the code. `ReadmeSampleTests` marks the README's code with
two `// readme-sample:begin`/`end` regions (steps 1–2, steps 3–5); the test reads `README.md` and
`ReadmeSampleTests.swift` and asserts that the Swift block under "Wiring a host" equals the
de-indented regions joined by one blank line. To be identical, the sample now names the values
the test has to supply (`databaseURL`, `catalogBundle`, `configuration`, `AppSchema`) and uses
the bundle id `"catalog"`; the README says what they are. The table creation and the assertions
stay outside the regions. Steps: 1. regions in the test; 2. README block equal to them; 3. the
check test. After: both `ReadmeSampleTests.testHostWiringSample` and the check pass.

## Report #14 — C1-s06-quality-04, C2-m05-adapters-01, C2-m06-tests-gates-10 (adapter side)

The CI change (a release job for the adapter) is another agent's. Here: the release targets test
was run on this machine, and a profile test was added that times the adapter's part of the
incremental path against core's and the whole.

`swift test -c release -Xswiftc -enable-testing --filter DatabaseTargetsTests`, with `uptime`:

Run 1, load averages 205 → 290 (other agents' builds): everything but the index round trip over
by an order of magnitude (context creation 8291 ms vs 250 allowed, page p95 36.0 ms vs 6.67,
upsert p95 294 ms vs 8.33). Meaningless as a measurement; kept to show the machine's state.

Run 2, load 115 → 92:

```
PERF sqlite context creation from 10k rows, 3 string fields, 2 languages: 290.753 ms measured; budget 1500 ms on the reference device, 250.000 ms here (OVER)
PERF sqlite one page: read, resolve and project 500 rows (p95): 8.188 ms measured; budget 40 ms on the reference device, 6.667 ms here (OVER)
PERF sqlite 100 changed rows: p50 5.5 ms, worst 80.5 ms
PERF sqlite incremental upsert of 100 changed rows, after the commit (p95 of 40 commits): 49.689 ms measured; budget 50 ms on the reference device, 8.333 ms here (OVER)
PERF sqlite index round trip inside the host database, 10k documents: write: 19.183 ms measured; budget 400 ms on the reference device, 66.667 ms here (within)
PERF sqlite index round trip inside the host database, 10k documents: load: 1.773 ms measured; budget 250 ms on the reference device, 41.667 ms here (within)
```

Profile (`testSection159IncrementalPathProfile`, same run, 40 commits of 100 rows each):

```
PERF sqlite profile adapter: commit to change delivered (hooks, publication, stream): p50 0.030 ms, p95 0.111 ms, worst 0.161 ms
PERF sqlite profile adapter: read 100 rows by rowid (queue hop, prepare, bind, step, convert): p50 0.213 ms, p95 0.466 ms, worst 0.611 ms
PERF sqlite profile adapter: binding conversion of the 100 rows' cells: p50 0.035 ms, p95 0.058 ms, worst 0.088 ms
PERF sqlite profile core: project 100 rows (resolver, two languages, tokenization): p50 0.872 ms, p95 1.366 ms, worst 1.776 ms
PERF sqlite profile whole: commit to document searchable: p50 5.251 ms, p95 18.175 ms, worst 20.685 ms
```

Run 3, load 232 → 225:

```
PERF sqlite context creation from 10k rows, 3 string fields, 2 languages: 234.638 ms measured; budget 1500 ms on the reference device, 250.000 ms here (within)
PERF sqlite one page: read, resolve and project 500 rows (p95): 6.788 ms measured; budget 40 ms on the reference device, 6.667 ms here (OVER)
PERF sqlite 100 changed rows: p50 4.2 ms, worst 98.6 ms
PERF sqlite incremental upsert of 100 changed rows, after the commit (p95 of 40 commits): 30.552 ms measured; budget 50 ms on the reference device, 8.333 ms here (OVER)
PERF sqlite index round trip inside the host database, 10k documents: write: 11.935 ms measured; budget 400 ms on the reference device, 66.667 ms here (within)
PERF sqlite index round trip inside the host database, 10k documents: load: 1.500 ms measured; budget 250 ms on the reference device, 41.667 ms here (within)
PERF sqlite profile adapter: commit to change delivered (hooks, publication, stream): p50 0.036 ms, p95 0.155 ms, worst 0.164 ms
PERF sqlite profile adapter: read 100 rows by rowid (queue hop, prepare, bind, step, convert): p50 0.212 ms, p95 0.447 ms, worst 0.460 ms
PERF sqlite profile adapter: binding conversion of the 100 rows' cells: p50 0.037 ms, p95 0.038 ms, worst 0.038 ms
PERF sqlite profile core: project 100 rows (resolver, two languages, tokenization): p50 0.837 ms, p95 1.425 ms, worst 1.475 ms
PERF sqlite profile whole: commit to document searchable: p50 5.113 ms, p95 18.737 ms, worst 36.614 ms
```

Run 4, load 24 → 60 (the quietest moment of the session; the AssetKit suite was building and
running at the same time): the targets test **passed**, for the first time here:

```
PERF sqlite context creation from 10k rows, 3 string fields, 2 languages: 210.451 ms measured; budget 1500 ms on the reference device, 250.000 ms here (within)
PERF sqlite one page: read, resolve and project 500 rows (p95): 5.109 ms measured; budget 40 ms on the reference device, 6.667 ms here (within)
PERF sqlite 100 changed rows: p50 2.5 ms, worst 8.6 ms
PERF sqlite incremental upsert of 100 changed rows, after the commit (p95 of 40 commits): 8.152 ms measured; budget 50 ms on the reference device, 8.333 ms here (within)
PERF sqlite index round trip inside the host database, 10k documents: write: 6.742 ms measured; budget 400 ms on the reference device, 66.667 ms here (within)
PERF sqlite index round trip inside the host database, 10k documents: load: 1.034 ms measured; budget 250 ms on the reference device, 41.667 ms here (within)
PERF sqlite profile adapter: commit to change delivered (hooks, publication, stream): p50 0.055 ms, p95 0.150 ms, worst 0.526 ms
PERF sqlite profile adapter: read 100 rows by rowid (queue hop, prepare, bind, step, convert): p50 0.253 ms, p95 0.734 ms, worst 0.875 ms
PERF sqlite profile adapter: binding conversion of the 100 rows' cells: p50 0.033 ms, p95 0.110 ms, worst 0.308 ms
PERF sqlite profile core: project 100 rows (resolver, two languages, tokenization): p50 0.890 ms, p95 1.557 ms, worst 1.755 ms
PERF sqlite profile whole: commit to document searchable: p50 10.077 ms, p95 63.679 ms, worst 107.555 ms
```

(The profile ran first in that process, while the other package was compiling; the targets test
ran second, in the quieter half.) The upsert p95 of 8.15 ms against 8.33 ms allowed is the
intermittent pass the report describes; the three adapter figures are the same in every run to
within the noise, whatever the load.

Reading: of the whole path's p50 of 5.1–5.3 ms (10 ms in the loaded run 4), the adapter accounts for about 0.25 ms (the
change's delivery, 0.03 ms, and the read of the 100 rows through the confined queue, 0.21 ms,
of which the binding conversion is 0.035 ms): about 5 %, or 3 % of the 8.33 ms allowed here.
Core's projection of the rows is 0.9 ms (17 %); the remaining 4 ms is core's apply path
(`SearchService+Context.apply`: the rebuild lock, `mutateDocuments` into the index,
`rebalanceStrategy`, `schedulePersist`) and the scheduling of the change processor's task. The
p95 of the whole (18 ms) against the sum of the parts' p95 (about 2 ms) is scheduling latency
under a load average near 100: the adapter's own p95 values stay under 0.5 ms. The two adapter
steps that could be trimmed, the second queue hop of `perform` and the per-statement parameter
count, are microseconds and were left alone: no budget is won in the adapter. What this
confirms about the finding: the §15.9 upsert p95 misses on this host at this load, and the
miss is not the adapter's; the 10 ms the report measured and the 294/50 ms here are core's
apply path plus scheduling, which the other agent's work on `SearchRowProjector` and the
`SearchSQLComposer` date formatters (C2-m02-query-service-09/-11) addresses in part. The
context-creation miss (291 ms vs 250 ms at load 92–115) is in the same path (20 pages read,
projected and indexed).

The profile test skips in debug like the targets test, and asserts nothing: it exists to place
a missed budget, not to gate.

## Aging risk A5: the update hook misses writes from another connection

Probe (SQLite 3.54.0): `PRAGMA data_version` is unchanged by the connection's own commits, moves
on another connection's commit (rollback journal and WAL), stays constant inside an open read
transaction, and inside `BEGIN DEFERRED` before any read it already reflects a foreign commit.

Before:

```
Test Case '-[… test_A5_aWriteThroughAnotherConnectionIsNotReportedByTheHook]' passed (0.014 seconds).   // documents the limit
Findings_SQLiteTests.swift:296: error: … test_A5_aReadAfterAForeignWriteRefreshesTheSubscribedTables : XCTAssertEqual failed: ("[]") is not equal to ("[SearchDatabaseChange(table: "tips", rowIDs: nil), SearchDatabaseChange(table: "tools", rowIDs: nil)]") - every subscribed table is read again: the hook cannot say which one changed
```

Steps: 1. `ConfinedConnection.noteDataVersion` at the start of every `read`, `write` and
`withConnection` block while a stream is subscribed (one `PRAGMA data_version`, microseconds);
2. the baseline is taken when a stream subscribes; 3. a moved version publishes
`ChangeTracker.publishForeignChanges()`: one change without rowids per subscribed table, since
nothing says which changed. Cost on the §15.9 paths: one pragma per page read or changed-row
read. The first version of the test subscribed the marker pseudo-table too and read the foreign
refresh of the marker as the marker itself; the test now reads the stream change by change.
After: both tests pass (`0.524 s`, `0.007 s`).

## Aging risk F5: `from: "0.16.0"`

Decided: unchanged. "SQLite.swift 0.16+" is an open lower bound; the package resolves and is
tested against 0.17.0, and `.upToNextMinor(from: "0.16.0")` would refuse 0.17 and conflict with a
host that depends on it. The README "Requirements" says so; the protection against an untested
0.18 is CI's matrix (resolved version and 0.16.0), where a break shows as a red job.

## Regressions and sanitizers

- SQLite adapter, debug, after the fixes: `Executed 88 tests, with 1 test skipped and 0
  failures` (load 16–20; the skipped test is the release-only targets test); `swift test
  --sanitize=thread`: `Executed 88 tests, with 1 test skipped and 0 failures`, no ThreadSanitizer
  report (load 20–21). On the final code, with the profile test added: `Executed 89 tests, with 2
  tests skipped and 0 failures` (debug, load 213–272; the two skipped are the release-only
  targets and profile tests, which ran in release above). Every source and test file touched and
  rebuilt (`swift build --build-tests`): 0 warning lines (load 65–128).
- AssetKit adapter, final code, debug twice (load 7–40): `Executed 111 tests, with 0 failures`
  both times; Thread Sanitizer (load 23–32): `Executed 111 tests, with 0 failures`, no report;
  every file touched and rebuilt: 0 warnings. The TSan runs cover the fetch coordinator, the
  holds' observers, the kept requests and the session tasks (AssetKit) and the confined
  connection with its hooks and authorizer (SQLite).

## Needed elsewhere

### CI job for the AssetKit adapter (F6, C2-m05-adapters-12), for `.github/workflows/adapter-tests.yml`

The package resolves ZTronAssetKit by path (`../../../ZTronAssetKit`, or `ZTRON_ASSETKIT_PATH`).
ZTronAssetKit's manifest declares tools version 6.3 and uses `@concurrent`, so the runner's Xcode
must ship Swift 6.2 or later. Add the paths to both `on:` filters, and this job:

```yaml
on:
  push:
    branches: [main]
    paths:
      - "Adapters/ZTronSearchEngineSQLite/**"
      - "Adapters/ZTronSearchEngineAssetKit/**"
      - "Sources/ZTronSearchEngine/**"
      - "Package.swift"
      - ".github/workflows/adapter-tests.yml"
  pull_request:
    paths:
      - "Adapters/ZTronSearchEngineSQLite/**"
      - "Adapters/ZTronSearchEngineAssetKit/**"
      - "Sources/ZTronSearchEngine/**"
      - "Package.swift"
      - ".github/workflows/adapter-tests.yml"

jobs:
  assetkit-adapter:
    name: ZTronSearchEngineAssetKit
    runs-on: macos-latest
    timeout-minutes: 30
    env:
      # The adapter resolves ZTronAssetKit by path; the checkout below puts it where the
      # variable says, next to this repository's checkout.
      ZTRON_ASSETKIT_PATH: ${{ github.workspace }}/../ZTronAssetKit
    defaults:
      run:
        working-directory: Adapters/ZTronSearchEngineAssetKit
    steps:
      - name: Check out
        uses: actions/checkout@v4

      - name: Check out ZTronAssetKit next to the repository
        uses: actions/checkout@v4
        with:
          repository: <owner>/ZTronAssetKit        # the repository that holds ZTronAssetKit
          ref: 1baccd6                             # the commit the adapter was verified against
          path: ../ZTronAssetKit                   # actions/checkout refuses a path outside the
                                                   # workspace; see the note below
          token: ${{ secrets.ZTRON_ASSETKIT_TOKEN }}   # only when the repository is private

      - name: Toolchain
        run: swift --version

      - name: Resolve dependencies
        run: swift package resolve

      - name: Test
        run: swift test

      # The fetch coordinator, the holds' observers and the session tasks are what this run checks.
      - name: Test under Thread Sanitizer
        run: swift test --sanitize=thread
```

Note on the checkout path: `actions/checkout` requires `path` inside `$GITHUB_WORKSPACE`. Check
ZTronAssetKit out into `ZTronAssetKit/` inside the workspace instead and set
`ZTRON_ASSETKIT_PATH: ${{ github.workspace }}/ZTronAssetKit` (the adapter's manifest reads the
variable and takes any absolute path); with that, the relative default is not used and the two
checkouts need not be siblings. Pin ZTronAssetKit to the commit the adapter was built against
(`1baccd6` today) and bump it on purpose; the aging risk F6 is a dependency that can change
without a commit here.

### Core (another agent's)

- C1-s05-chat-04, core side: `ChatService.removeObserver` cancels the preparation when the last
  observer leaves during `.fetching`. With this bridge the cancellation stops only the stream, so
  no change is needed for the download to continue; what core could do is keep `lifecycle` as
  `.fetching` and let `gate()` show the `.downloading` the provider now reports while nobody
  observes, instead of `.idle`.
- `SearchDatabaseChange` carries no operation. A per-rowid operation (insert/update/delete) would
  let core remove a renumbered row's old document without a whole-table refresh; today the
  adapter refreshes the table as a whole on a renumbering update (C2-m05-adapters-07).

### ZTronAssetKit (read-only here)

- `SyncEngine.failed(_:epoch:request:error:)`, case `.offline` (EngineFailures.swift:84-107),
  does not read a resume point (`resumePoint(after:)` is called for `.transient` and
  `.insufficientSpace` and in `paused`). An attempt that ends `.offline` leaves its partial on
  disk but the next attempt starts over. Reading the sidecar there would give in-file resume for
  the device-offline case too; the bridge's hold already keeps the job for it.
- `failFastJoiner` (EngineJobs.swift:267) answers a waiter that joins a job `.failed(.whenOnline)`
  with `.offline` without consulting the current conditions. When the path is satisfied (the
  `.offline` came from the origin), re-queuing the job for the new waiter would let a retry
  proceed; the bridge works around it by releasing its hold in that case.
- `PrefetchHandle.cancel(after:)` is `package`-only. A public ordered release would let the
  bridge replace a hold without relying on the claim window between the new group's registration
  and its join.

---

# Second verification (TWO_LENS_VERIFICATION_2026-11-20.md)

23 entries have their primary file under the two adapters (7 medium, 15 low, 1 info). Worked in
severity order on the same branch; ZTronAssetKit stayed read-only. Machine shared with other
agents; `uptime` load averages between 3 and 206 during this work. Nothing in the report's
"Refuted findings" table was chased (it includes AG1-08, the unreported-writes list the spec
allows).

New tests: the `test_D…` methods in `Findings_SQLiteTests.swift` and `Findings_AssetKitTests.swift`,
adapted from the report's probes. SQLite suite: 93 debug tests (2 release-only skipped), TSan clean,
0 warnings. AssetKit suite: 120 debug tests, TSan clean (120, no ThreadSanitizer report), 0 warnings.

Final runs on the finished code (2026-11-20, `uptime` shown): SQLite debug 93/0 (load 9.7); AssetKit
debug 120/0 and TSan 120/0 with no report (load 9.7–9.8, 33 s and 31 s); SQLite release targets
alone at load 4.9–5.0: context creation 151.5 ms (budget 250 ms here), one page p95 4.23 ms (6.67),
incremental upsert p95 5.16 ms (8.33), round trip write 8.1 ms / load 1.75 ms (66.7 / 41.7), all
within; adapter share of commit-to-searchable p95 3.1 ms: hooks+publication p95 0.023 ms, read 100
rows p95 0.146 ms. The same release run made while the AssetKit TSan suite ran concurrently (load
~10–11, my own contention) measured 482 ms and 248 ms, over; nothing was loosened, the targets were
rerun alone.

| D-id | sev | lens | pkg | test | failed before? | status |
|---|---|---|---|---|---|---|
| D21 | medium | both | SQLite | `test_D21_aViewSourceHearsOfChangesToItsTable` | no (already fixed) | covered by C2-m05-adapters-03 |
| D44 | medium | A | AssetKit | `test_D44_aReFetchResumesWithinTheFile` | no (already fixed) | covered by C2-m05-adapters-02 |
| D45 | medium | A | AssetKit | n.a. | n.a. | not fixable here (ZTronAssetKit feature); documented |
| D46 | medium | A | AssetKit | n.a. | n.a. | not fixable here (ZTronAssetKit `NetworkAccess` per request); documented |
| D61 | medium | A | AssetKit | n.a. | n.a. | documented limit (verified by provenance, not re-hashed) |
| D162 | medium | B | SQLite | `test_D162_dropAndRecreateLeavesNoGhost`, `test_D162_dropLeavesNoRows` | yes (drop/recreate ghosts); rowid half covered by C2-m05-adapters-07 | fixed |
| D168 | medium | B | AssetKit | `test_D168_evictDuringATransferLeavesNothingStored` | yes | fixed |
| D29 | low | both | SQLite/CI | n.a. | n.a. | CI is the gates agent's; release command + profile already in this report |
| D79 | low | A | AssetKit | n.a. | n.a. | documented (ZTronAssetKit fetches the manifest on the bulk lane) |
| D118 | low | A | SQLite | count side via `test_D236_…` | yes (binds/reads cut at NUL) | documented in README; binding-count side fixed with D236 |
| D119 | low | A | SQLite | — | n.a. | partial: AG1 probes and the §15.9 profile measure these; release CI is the gates agent's |
| D236 | low | B | SQLite | `test_D236_parameterCountAgreesWithSQLiteOnNULAndBOM` | crash (SQLite.swift `bind` trap) | fixed |
| D250 | low | B | AssetKit | `test_D250_anOverflowingDescriptorIsRefusedNotTrapped` | crash (arithmetic overflow) | fixed |
| D251 | low | B | AssetKit | `test_D251_aFetchRequestedJustBeforeEvictIsStopped` | yes | fixed |
| D252 | low | B | AssetKit | `test_D252_cancelledEvictStillPurges` | yes | fixed |
| D253 | low | B | AssetKit | `test_D253_availabilityIsDownloadingWhileAFetchReplacesAFile` | yes | fixed |
| D254 | low | B | AssetKit | `test_D254_D255_caseFoldingCollisionsAreRefused` | yes | fixed |
| D255 | low | B | AssetKit | `test_D254_D255_caseFoldingCollisionsAreRefused` | yes | fixed |
| D256 | low | B | AssetKit | `test_D256_aFetchThatCannotDownloadDoesNotPurge` | yes | fixed |
| D257 | low | B | AssetKit | `test_D257_aReaderNeverSeesThePartialDirectory` | yes (under load) | fixed |
| D258 | low | B | AssetKit | n.a. | n.a. | not fixed (documented): lane chosen before device conditions are known |
| D269 | low | B | AssetKit/CI | n.a. | n.a. | CI is the gates agent's; job text already in this report's "Needed elsewhere" |
| D274 | info | B | SQLite | n.a. | n.a. | covered by C2-m05-adapters-15 (comment already rewritten) |
| D4 | high (cross-module) | both | core + resolver | n.a. | n.a. | reference resolver already returns `nil` for a missing key, never the key; core guard is the service branch's |

## Fixed, with new code

### D162 (medium) — drop/recreate leaves ghost documents
Before: a DROP+CREATE+INSERT in one transaction reports only the re-inserted rowids (report's
`Probe_find_B5_EndToEnd`/`Probe_find_B5_ChangeStream`), so the old documents stay; my
`test_D162_dropAndRecreateLeavesNoGhost` fails on the unfixed tracker (count stays 3). Fix
(`ConfinedConnection.authorize`, `ChangeTracker.tableSchemaChanged`): the authorizer reports a
`SQLITE_DROP_TABLE`/`SQLITE_ALTER_TABLE` of a watched table (directly, or a base table of a watched
view) and the tracker forces a whole-table change (`rowIDs: nil`) for the sources it feeds at the
commit, so core re-reads and the removed rows leave the index. The rowid half was already fixed
under C2-m05-adapters-07. `sqlite3_preupdate_hook` is still not used (exported at run time but in no
SDK header, not exposed by SQLite.swift). VACUUM renumbering stays silent and is now in the README's
`reportUnknownChanges` list.

### D236 (low) — SQLParameterCounter on NUL and BOM
Before: the counter scanned past a NUL and mis-tokenized a BOM, so `SELECT ?\0, ?` counted 2 vs
SQLite's 1 and SQLite.swift's `bind` trapped (crash). Fix: `SQLParameterCounter` stops at the first
NUL, and the session counts a template with any non-ASCII byte via `sqlite3_bind_parameter_count`
from its own compile (a probe of SQLite 3.54.0 settled the subtle BOM behaviour — `\u{FEFF}$a`→1,
`a\u{FEFF}b`→one identifier). `test_D236_…` asserts a throw where SQLite sees fewer parameters and a
run where counts agree, for NUL, BOM and a non-ASCII identifier.

### D250 (low) — descriptor size overflow
Before: `ModelAssetPlan` bounded no total; a descriptor summing past `Int64.max` trapped in `fetch`
(`plan.asset.totalBytes`). Fix: `ModelAssetPlan.init` sums with `addingReportingOverflow` and throws
`InvalidDescriptor`, so `fetch`/`availability` answer `.checksum`.

### D254 / D255 (low) — case-folding collisions
Before: names compared with `lowercased()`, so `ß.json`/`ss.json` (D255) and `Weights`/`weights`
(D254) passed; on APFS the first was `.diskFull` on every call, the second rebuilt every call. A
probe confirmed `folding(options: [.caseInsensitive])` matches APFS (ß==ss, ﬁ==fi, café≠cafe). Fix:
the plan folds every name and directory prefix, refuses names that fold together and a directory
spelled two ways.

### D256 (low) — purge before the policy is checked
Before: `FetchOperation.run` purged a stale/damaged blob before resolving the lane, so a `.wifiOnly`
fetch with no off-expensive lane deleted a file it could never re-fetch before failing `.policy`.
Fix: the lane is resolved (and `.never` refused) before any purge.

### D257 (low) — rebuild window
Before: `rebuild` removed the old directory then moved the staged one in, so a reader could see it
missing or half-built. Fix: an atomic `renamex_np(RENAME_SWAP)` (probe-confirmed), retried on a
transient `EINTR`/`EBUSY`/`EAGAIN` before the non-atomic fallback. `test_D257_…` (a reader thread
over 150 rebuilds) sees it complete every time; one first full-suite TSan run flaked before the
retry was added, stable since.

### D253 (low) — availability during a fetch with no progress yet
Before: `FetchCoordinator.progress(of:)` skipped a running session with no value, so `availability`
answered `.missing` during the pre-download phase. Fix: a running session with no progress counts as
`.downloading(0, total)`. `test_D253_…` (a gating client) sees `.downloading` during the purge.

### D251 (low) — a fetch requested just before evict
Before: `fetch` attaches in an unstructured task; an `evict` right after ran `cancelFetches` before
the session registered and did not stop the fetch. Fix: a lock-guarded per-asset eviction counter
`fetch` captures and the fetch's work aborts on when it changes; `evict` bumps it synchronously.
`test_D251_…` (40 iterations) sees every such fetch stopped.

### D252 (low) — cancelled evict
Before: `evict`'s unpin/purge inherited the caller's cancellation, so a cancelled evict kept the
pins and purged nothing. Fix: unpin and purge run in a `Task` of their own (no inherited
cancellation) and are awaited; `evict` then throws `CancellationError` if the caller was cancelled,
after the purge committed. `test_D252_…` sees `present == 0` and `pinnedBytes == 0`.

### D168 (medium) — evict purges before the fetch winds down
Before: `evict` purged at once, so a file published by ZTronAssetKit after the purge stayed stored
and the model came back available. Fix: `cancelFetches` returns the cancelled sessions' tasks;
`evict` awaits them, then in its purge task re-reads `locations(of:)` and purges again while any
re-stored file remains, bounded. `test_D168_…` (real engine) sees nothing stored and `.missing`.

## Documented or decided (no code change)

- **D45, D46 (medium).** Need a ZTronAssetKit feature the bridge cannot supply: per-asset byte
  progress on the background session (D45); per-request `NetworkAccess` so `.wifiOnly` works under
  `NetworkPolicy()`'s defaults (D46). README "The open question" / "Download policy" state them;
  in the prior report's "Needed elsewhere" too.
- **D61 (medium).** `.available` means the blob is named by the file's SHA-256 and the right size;
  the bridge does not re-hash 968 MB per launch/fetch, by design. A same-size in-place corruption
  passes until ZTronAssetKit's launch reconciliation (drops wrong-size) or `performMaintenance`
  (re-hashes). Literal "a retry re-verifies" would mean hashing the whole model each retry — the
  cost the design avoids. Documented limit; the spec wording is the tension.
- **D79 (low).** A model fetch of an unlisted model makes ZTronAssetKit fetch the manifest on the
  bulk lane, which under `.wifiOnly` may use cellular (model bytes stay off expensive networks).
  README "Limits".
- **D118 (low).** SQLite.swift binds/reads text as a C string, cutting at an embedded NUL; now
  stated in the README next to "passed through untouched" with the `.blob` advice. The binding-count
  side is fixed with D236.
- **D119 (low).** Non-blocking, resident-memory and ranking-parity are measured by the AG1 probes
  and the release profile added last cycle; the release CI step is the gates agent's (D29/D269).
- **D258 (low).** `.allowCellular` maps to the bulk lane, parked in Low Power, so it can fail where
  `.wifiOnly` downloads. A correct fix needs conditions-aware lane selection; the bridge picks the
  lane before subscribing to conditions. Documented, not fixed.
- **D29, D269 (low).** The workflow edits are the gates agent's; the release command and the full
  AssetKit CI job text are in this report's "Needed elsewhere".
- **D274 (info).** The `EndToEndTests` comment was already rewritten under C2-m05-adapters-15.
- **D4 (high, cross-module).** Core's `SearchRowProjector` guard is the service branch's; the
  adapter's `BundleLocalizedStringResolver` already returns `nil` for a missing key and never the
  key (pinned by its tests and C2-m05-adapters-09). No adapter change.
