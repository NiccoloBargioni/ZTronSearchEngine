import Foundation
import XCTest
import ZTronAssetKit
import ZTronSearchEngine
@testable import ZTronSearchEngineAssetKit

/// One test per finding of the verification (`Verification/REPORT.md`), named after the finding's
/// id. Each test failed against commit `cee4620` before its fix; see
/// `Verification/fixes/adapters-assetkit-sqlite.md` for the failure output.
///
/// The tests over the real engine use `RealHost` with an origin in memory that resumes like the
/// HTTP transport does over an origin that sends a validator: a stopped transfer leaves its
/// partial and a sidecar, and a request that carries a resume point continues the partial.
final class Findings_AssetKitTests: XCTestCase {
    /// A host that keeps the prefetch lane off cellular, so `.wifiOnly` has a lane.
    private let wifiOnlyPrefetch = NetworkPolicy(prefetchOnExpensive: false, prefetchOnConstrained: false)
    /// The three small files of `ModelFixture.standard()`.
    private static let small: Int64 = 937 + 2_048 + 512

    /// Waits until `predicate` holds for the scripted client's census, and fails with the census
    /// it saw last instead of hanging the test when it does not within 20 s.
    private static func settled(
        _ client: ScriptedAssetClient, _ what: String, file: StaticString = #filePath, line: UInt = #line,
        _ predicate: @escaping @Sendable (ScriptedAssetClient.Census) -> Bool
    ) async throws {
        do {
            try await withTimeLimit(20) { await client.wait(until: predicate) }
        } catch {
            let census = await client.census
            XCTFail("\(what): the census stayed at \(census)", file: file, line: line)
            throw error
        }
    }

    // MARK: Report #1 (C2-m05-adapters-02, C1-s05-chat-03): a retry resumes within the file

    /// The failure scenario of the finding: the device leaves Wi-Fi with the weights a quarter in,
    /// the `.wifiOnly` fetch fails with `.policy`, and the retry back on Wi-Fi must continue the
    /// partial, with a request from the first quarter on, not from byte 0.
    func test_C2_m05_adapters_02_aRetryAfterLeavingWifiResumesWithinTheFile() async throws {
        let model = ModelFixture.standard()
        let host = try await RealHost(for: self, network: wifiOnlyPrefetch, publishing: [model])
        let weights = host.remotePath(of: "model.safetensors", in: model)
        await host.origin.gate(weights)

        try await withTimeLimit {
            var first = host.provider.fetch(model.asset, policy: .wifiOnly).makeAsyncIterator()
            try await host.read(&first, until: Self.small + 1_024)

            await host.conditions.set(.cellular)
            let failed = await drain(&first)
            XCTAssertEqual(failed.modelError, .policy)
            await host.origin.wait { $0.active == 0 }
            let stops = await host.origin.stops
            XCTAssertEqual(stops.map(\.path), [weights])
            XCTAssertEqual(stops.map(\.control), [.pause], "the engine pauses a transfer its policy refuses; nobody cancels it")

            // Back on Wi-Fi: the retry.
            await host.origin.open(weights)
            await host.conditions.set(.wifi)
            let second = await collect(host.provider.fetch(model.asset, policy: .wifiOnly))

            let directory = try XCTUnwrap(second.directory, "the retry ended with \(String(describing: second.error))")
            XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent("model.safetensors")), model.data("model.safetensors"))
            let attempts = await host.origin.requests(for: weights)
            XCTAssertEqual(attempts.count, 2, "one attempt before leaving Wi-Fi, one after")
            XCTAssertEqual(attempts.last?.resume?.offset, 1_024, "the retry continues the partial from the first quarter instead of starting the file over")
            XCTAssertEqual(attempts.last?.resume?.previous, attempts.first?.partialName)
            for file in model.asset.files where file.name != "model.safetensors" {
                let requests = await host.origin.requests(for: host.remotePath(of: file.name, in: model))
                XCTAssertEqual(requests.count, 1, "\(file.name) was stored and never requested again")
            }
        }
    }

    /// The hold, step by step, over the scripted client: registered before the first request,
    /// registered again for what is still pending once the engine has shown it knows the files,
    /// kept after `.offline` without known conditions, `.policy` and a cancelled reader, and
    /// released once the files are stored.
    func test_C2_m05_adapters_02_theHoldIsRegisteredBeforeTheFirstRequestAndOutlivesTheWaiters() async throws {
        let harness = try Harness(for: self)
        let model = ModelFixture.standard()
        await harness.hold(model)
        let weights = model.identifier("model.safetensors")

        try await withTimeLimit {
            let reading = Task { await collect(harness.provider.fetch(model.asset, policy: .allowCellular)) }
            await harness.client.wait { $0.heldResolves == 4 }
            let calls = await harness.client.calls
            let firstHold = try XCTUnwrap(calls.firstIndex { if case .hold = $0 { return true } else { return false } })
            let firstResolve = try XCTUnwrap(calls.firstIndex { if case .resolve = $0 { return true } else { return false } })
            XCTAssertLessThan(firstHold, firstResolve, "the files are held before the engine is asked for them")
            XCTAssertEqual(calls[firstHold], .hold(Set(model.identifiers), .userInitiated))

            // The first stored file shows the engine knows the catalog entries: the hold is registered
            // again for the rest, and the earlier one released after it.
            await harness.client.complete(model.identifier("config.json"))
            await harness.client.wait { $0.stored == 1 && $0.releasedHolds == 1 && $0.holds == 1 }
            let after = await harness.client.calls
            XCTAssertTrue(after.contains(.hold(Set(model.identifiers).subtracting([model.identifier("config.json")]), .userInitiated)), "\(after)")
            XCTAssertTrue(after.contains(.releaseHold(Set(model.identifiers))), "\(after)")

            // The reader leaves: the requests and the hold stay, and the download is still reported.
            reading.cancel()
            _ = await outcome(of: reading)
            await harness.client.wait { $0.heldResolves == 3 && $0.holds == 1 && $0.subscribers == 1 }
            let afterLeaving = await harness.client.census
            XCTAssertEqual(afterLeaving.cancelledResolves, 0, "the requests stay with the engine")
            let held = await harness.client.heldIdentifiers
            XCTAssertTrue(held.contains(weights))
            let unobserved = await harness.provider.availability(of: model.asset)
            XCTAssertEqual(unobserved, .downloading(bytes: 937, of: model.asset.totalBytes))

            // A retry starts from the bytes the hold knew of, and the files are released once stored.
            await harness.scriptDeliveries(of: model)
            let retry = await collect(harness.provider.fetch(model.asset, policy: .allowCellular))
            XCTAssertNotNil(retry.directory, "the retry ended with \(String(describing: retry.error))")
            XCTAssertEqual(retry.values.first, .downloading(bytes: 937, of: model.asset.totalBytes))
            await harness.client.wait { $0.holds == 0 }
            let census = await harness.client.census
            XCTAssertEqual(census.subscribers, 0, "the hold's observer went with the hold")
        }
    }

    /// Bytes the origin does not hold are not held for a retry: `.checksum` releases the hold,
    /// so does a contradicted blob, and so does `evict(_:)`.
    func test_C2_m05_adapters_02_theHoldIsReleasedWhenTheBytesMustNotBeFetchedAgainOrTheModelIsEvicted() async throws {
        let model = ModelFixture.standard()
        let weights = model.identifier("model.safetensors")

        // ZTronAssetKit rejected the download.
        let rejecting = try Harness(for: self)
        await rejecting.scriptDeliveries(of: model)
        await rejecting.client.script(.fail(.integrityFailure), for: weights)
        let rejected = try await withTimeLimit {
            await collect(rejecting.provider.fetch(model.asset, policy: .allowCellular))
        }
        XCTAssertEqual(rejected.modelError, .checksum)
        try await Self.settled(rejecting.client, "hold after .integrityFailure") { $0.holds == 0 }

        // The catalog holds other bytes than the descriptor names.
        let contradicted = try Harness(for: self)
        await contradicted.scriptDeliveries(of: model)
        await contradicted.client.script(.deliver(bytes(4_096, seed: 99)), for: weights)
        let mismatch = try await withTimeLimit {
            await collect(contradicted.provider.fetch(model.asset, policy: .allowCellular))
        }
        XCTAssertEqual(mismatch.modelError, .checksum)
        try await Self.settled(contradicted.client, "hold after a contradicted blob") { $0.holds == 0 }
        let calls = await contradicted.client.calls
        let release = try XCTUnwrap(calls.lastIndex { if case .releaseHold = $0 { return true } else { return false } })
        let purge = try XCTUnwrap(calls.firstIndex { if case .purge = $0 { return true } else { return false } })
        XCTAssertLessThan(release, purge, "the hold goes before the mismatched bytes are deleted")

        // The host evicts the model while its download is held.
        let evicting = try Harness(for: self)
        await evicting.hold(model)
        try await withTimeLimit {
            let reading = Task { await collect(evicting.provider.fetch(model.asset, policy: .allowCellular)) }
            try await Self.settled(evicting.client, "requests and hold at start") { $0.heldResolves == 4 && $0.holds == 1 }
            reading.cancel()
            _ = await outcome(of: reading)
            try await Self.settled(evicting.client, "requests, hold and observer after the reader left") { $0.heldResolves == 4 && $0.holds == 1 && $0.subscribers == 1 }
            try await evicting.provider.evict(model.asset)
            // The eviction withdraws the requests and the hold, and the hold's observer with it.
            try await Self.settled(evicting.client, "everything withdrawn after evict") { $0.holds == 0 && $0.subscribers == 0 && $0.cancelledResolves == 4 }
        }
        let availability = await evicting.provider.availability(of: model.asset)
        XCTAssertEqual(availability, .missing)
    }

    /// `.offline` while the device's own path is satisfied comes from the origin: the hold is
    /// released, because the engine would answer every retry `.offline` until a path change and
    /// keeps no resume point for that failure. Without known conditions the hold stays.
    func test_C2_m05_adapters_02_anOfflineFailureOnASatisfiedPathReleasesTheHold() async throws {
        let model = ModelFixture.standard()
        let weights = model.identifier("model.safetensors")

        let onWifi = try Harness(for: self)
        await onWifi.hold(model)
        await onWifi.client.setConditions(.wifi)
        try await withTimeLimit {
            let reading = Task { await collect(onWifi.provider.fetch(model.asset, policy: .allowCellular)) }
            await onWifi.client.wait { $0.heldResolves == 4 }
            await onWifi.client.fail(weights, with: .offline)
            let record = await outcome(of: reading)
            XCTAssertEqual(record.modelError, .offline)
            try await Self.settled(onWifi.client, "hold after .offline on Wi-Fi") { $0.holds == 0 }
        }
        let afterWifi = await onWifi.provider.availability(of: model.asset)
        XCTAssertEqual(afterWifi, .missing)

        let noPath = try Harness(for: self)
        await noPath.hold(model)
        await noPath.client.setConditions(.offline)
        try await withTimeLimit {
            let reading = Task { await collect(noPath.provider.fetch(model.asset, policy: .allowCellular)) }
            await noPath.client.wait { $0.heldResolves == 4 }
            await noPath.client.fail(weights, with: .offline)
            let record = await outcome(of: reading)
            XCTAssertEqual(record.modelError, .offline)
            // The three requests still waiting and the hold stay with the engine.
            try await Self.settled(noPath.client, "requests and hold after .offline with no path") { $0.heldResolves == 3 && $0.holds == 1 && $0.subscribers == 1 }
            let census = await noPath.client.census
            XCTAssertEqual(census.cancelledResolves, 0)
        }
        let afterOffline = await noPath.provider.availability(of: model.asset)
        XCTAssertEqual(afterOffline, .downloading(bytes: 0, of: model.asset.totalBytes), "the engine keeps the jobs for the network's return")
    }

    /// A client that cannot hold (the default of the protocol) leaves the fetch to work as before.
    func test_C2_m05_adapters_02_aClientThatCannotHoldDoesNotFailTheFetch() async throws {
        let harness = try Harness(for: self)
        let model = ModelFixture.standard()
        await harness.scriptDeliveries(of: model)
        await harness.client.failHold(with: .shutDown)

        let record = try await withTimeLimit {
            await collect(harness.provider.fetch(model.asset, policy: .allowCellular))
        }

        XCTAssertNotNil(record.directory, "the stream ended with \(String(describing: record.error))")
        let diagnostics = await harness.diagnostics.entries()
        XCTAssertEqual(diagnostics, [.clientFailed(.hold, .shutDown, reportedAs: nil)])
    }

    // MARK: C1-s05-chat-04: the download continues while nobody observes it

    /// When the last reader of a fetch leaves, ZTronAssetKit keeps the transfer: the bytes arrive
    /// and are stored without an observer, and `availability(of:)` says so meanwhile.
    func test_C1_s05_chat_04_aDownloadContinuesWhileNobodyObservesIt() async throws {
        let model = ModelFixture.standard()
        let host = try await RealHost(for: self, publishing: [model])
        let weights = host.remotePath(of: "model.safetensors", in: model)
        await host.origin.gate(weights)
        let total = model.asset.totalBytes

        try await withTimeLimit {
            // The small files are stored and the first quarter of the weights arrived.
            var reader: AsyncThrowingStream<ModelAssetAvailability, any Error>.Iterator? = host.provider.fetch(model.asset, policy: .allowCellular).makeAsyncIterator()
            try await host.read(&reader!, until: Self.small + 1_024)
            await host.origin.wait { $0.waiting.contains(weights) && $0.active == 1 }

            // The screen goes away: the stream is dropped and nobody reads it any more.
            reader = nil

            let unobserved = await host.provider.availability(of: model.asset)
            guard case .downloading(let bytes, let of) = unobserved else {
                return XCTFail("the download should still be reported while it continues, got \(unobserved)")
            }
            XCTAssertEqual(of, total)
            XCTAssertEqual(bytes, Self.small + 1_024, "the bytes stored and in transit so far")

            await host.origin.open(weights)
            await host.origin.wait { $0.active == 0 }
            let stops = await host.origin.stops
            XCTAssertTrue(stops.isEmpty, "the transfer was neither paused nor cancelled: \(stops)")
            let weightsStored = await host.waitUntilStored([model.identifier("model.safetensors")])
            XCTAssertTrue(weightsStored, "the weights arrived with nobody observing")
            let requests = await host.origin.requests(for: weights)
            XCTAssertEqual(requests.count, 1, "one transfer, never restarted")

            // The snapshot `availability` reads may trail the commit by a moment.
            var latest = await host.provider.availability(of: model.asset)
            for _ in 0..<600 {
                if case .available = latest { break }
                try await Task.sleep(nanoseconds: 50_000_000)
                latest = await host.provider.availability(of: model.asset)
            }
            guard case .available(let directory) = latest else {
                return XCTFail("expected .available, got \(latest)")
            }
            XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent("model.safetensors")), model.data("model.safetensors"))
        }
    }

    // MARK: Two-lens findings (TWO_LENS_VERIFICATION_2026-11-20.md)

    /// D44 (medium, A14-07/AG2-01): a re-fetch in the same process resumes the in-transit file
    /// instead of restarting it. Covered by C2-m05-adapters-02; here a `.wifiOnly` fetch is
    /// interrupted by the network turning cellular (the engine parks the job and keeps the
    /// partial through the bridge's hold), and the retry on Wi-Fi continues from where it stopped.
    func test_D44_aReFetchResumesWithinTheFile() async throws {
        let model = ModelFixture.standard()
        let host = try await RealHost(for: self, network: wifiOnlyPrefetch, publishing: [model])
        let weights = host.remotePath(of: "model.safetensors", in: model)
        await host.origin.gate(weights)

        try await withTimeLimit {
            var first = host.provider.fetch(model.asset, policy: .wifiOnly).makeAsyncIterator()
            try await host.read(&first, until: Self.small + 1_024)
            await host.conditions.set(.cellular)
            let failed = await drain(&first)
            XCTAssertEqual(failed.modelError, .policy)
            await host.origin.wait { $0.active == 0 }

            await host.origin.open(weights)
            await host.conditions.set(.wifi)
            let second = await collect(host.provider.fetch(model.asset, policy: .wifiOnly))
            XCTAssertNotNil(second.directory, "the retry ended with \(String(describing: second.error))")
            let attempts = await host.origin.requests(for: weights)
            XCTAssertEqual(attempts.count, 2, "one attempt before, one after")
            XCTAssertEqual(attempts.last?.resume?.offset, 1_024, "the retry continues the partial, not from byte zero")
        }
    }

    /// D250 (low, B8-01): a descriptor whose file sizes sum past Int64.max is refused as a bad
    /// descriptor, so `fetch` answers `.checksum` instead of trapping on an arithmetic overflow.
    func test_D250_anOverflowingDescriptorIsRefusedNotTrapped() async throws {
        let harness = try Harness(for: self)
        let half = Int64.max / 2 + 1
        let asset = ModelAsset(
            id: "huge", revision: "r1",
            files: [
                ModelFile(name: "a.bin", byteCount: half, sha256: String(repeating: "ab", count: 32)),
                ModelFile(name: "b.bin", byteCount: half, sha256: String(repeating: "cd", count: 32)),
            ]
        )
        XCTAssertThrowsError(try ModelAssetPlan(asset: asset, identifier: AssetKitModelAssetProvider.defaultIdentifier))
        XCTAssertEqual(harness.provider.identifiers(of: asset), [], "the descriptor cannot be served")
        let availability = await harness.provider.availability(of: asset)
        XCTAssertEqual(availability, .failed(.checksum))
        let record = try await withTimeLimit {
            await collect(harness.provider.fetch(asset, policy: .allowCellular))
        }
        XCTAssertEqual(record.modelError, .checksum, "fetch answers .checksum, it does not trap")
    }

    /// D254/D255 (low, B8-06/B8-07): names or directory components that fold together on the
    /// store's volume (`ß`/`ss`, `Weights`/`weights`) are refused, so they never cause a rebuild
    /// on every call or a directory that can never be built.
    func test_D254_D255_caseFoldingCollisionsAreRefused() async throws {
        let folded = ModelFixture(id: "folded", revision: "r1", files: [("ß.json", bytes(10, seed: 1)), ("ss.json", bytes(20, seed: 2))])
        XCTAssertThrowsError(try ModelAssetPlan(asset: folded.asset, identifier: AssetKitModelAssetProvider.defaultIdentifier), "ß.json and ss.json fold together")

        let cased = ModelFixture(id: "cased", revision: "r1", files: [("Weights/a.bin", bytes(10, seed: 1)), ("weights/b.bin", bytes(20, seed: 2))])
        XCTAssertThrowsError(try ModelAssetPlan(asset: cased.asset, identifier: AssetKitModelAssetProvider.defaultIdentifier), "Weights/ and weights/ are one directory")

        // A descriptor whose names do not fold together is still accepted.
        let fine = ModelFixture(id: "fine", revision: "r1", files: [("weights/a.bin", bytes(10, seed: 1)), ("weights/b.bin", bytes(20, seed: 2))])
        XCTAssertNoThrow(try ModelAssetPlan(asset: fine.asset, identifier: AssetKitModelAssetProvider.defaultIdentifier))

        let harness = try Harness(for: self)
        let availability = await harness.provider.availability(of: cased.asset)
        XCTAssertEqual(availability, .failed(.checksum), "a descriptor the provider cannot lay out is .checksum, not .diskFull")
    }

    /// D256 (low, B8-08): a fetch that cannot download (`.never`, or `.wifiOnly` with no lane
    /// that stays off expensive networks) does not delete a stored copy it could never fetch
    /// again. The lane is resolved before any purge.
    func test_D256_aFetchThatCannotDownloadDoesNotPurge() async throws {
        for policy in [DownloadPolicy.never, .wifiOnly] {
            let harness = try Harness(for: self, network: NetworkPolicy())
            let model = ModelFixture.standard()
            try await harness.preload(model, only: ["config.json", "tokenizer.json", "tokenizer_config.json"])
            let weights = model.identifier("model.safetensors")
            let blob = try await harness.client.preload(bytes(4_096, seed: 99), for: weights, isStale: true)

            let record = try await withTimeLimit {
                await collect(harness.provider.fetch(model.asset, policy: policy))
            }
            XCTAssertEqual(record.modelError, .policy, "\(policy)")
            let calls = await harness.client.calls
            XCTAssertFalse(calls.contains(.purge(.scope(.identifiers([weights])))), "\(policy) purged a stored file it cannot replace")
            XCTAssertTrue(FileManager.default.fileExists(atPath: blob.path), "\(policy): the stale blob is kept")
        }
    }

    /// D253 (low, B8-05): `availability(of:)` answers `.downloading` while a fetch of the
    /// provider is running but has published no progress yet (here it is inside the purge of a
    /// stale file), not `.missing`.
    func test_D253_availabilityIsDownloadingWhileAFetchReplacesAFile() async throws {
        let scratch = try makeScratchDirectory(for: self)
        let inner = ScriptedAssetClient(root: scratch.appendingPathComponent("store", isDirectory: true))
        let client = GatedPurgeClient(inner: inner)
        let provider = AssetKitModelAssetProvider(client: client, directory: scratch.appendingPathComponent("Models", isDirectory: true))
        let model = ModelFixture.standard()
        for name in ["config.json", "tokenizer.json", "tokenizer_config.json"] {
            try await inner.preload(model.data(name), for: model.identifier(name))
        }
        let weights = model.identifier("model.safetensors")
        try await inner.preload(bytes(4_096, seed: 99), for: weights, isStale: true)
        await inner.script(.deliver(model.data("model.safetensors")), for: weights)

        let during = try await withTimeLimit {
            let reading = Task { await collect(provider.fetch(model.asset, policy: .allowCellular)) }
            await client.waitForHeldPurge()
            let during = await provider.availability(of: model.asset)
            await client.releasePurges()
            _ = await outcome(of: reading)
            return during
        }
        guard case .downloading = during else {
            return XCTFail("availability answered \(during) while a fetch was running")
        }
    }

    /// D257 (low, B8-09): a reader of the model directory never sees it missing or half-built
    /// while `availability(of:)` rebuilds it; the swap is atomic.
    func test_D257_aReaderNeverSeesThePartialDirectory() async throws {
        let harness = try Harness(for: self)
        let model = ModelFixture.standard()
        try await harness.preload(model)
        guard case .available(let directory) = await harness.provider.availability(of: model.asset) else {
            return XCTFail("expected .available")
        }
        let names = model.asset.files.map(\.name)
        let observer = DirectoryObserver(directory: directory, names: names)
        observer.start()
        for round in 0..<150 {
            // A stray file makes the directory "not already right", so it is rebuilt.
            try? Data("stray".utf8).write(to: directory.appendingPathComponent("stray-\(round).txt"))
            let again = await harness.provider.availability(of: model.asset)
            XCTAssertEqual(again, .available(directory))
        }
        let (complete, partial, empty) = observer.stop()
        XCTAssertEqual(partial + empty, 0, "a reader saw the directory without all of its links (complete \(complete), partial \(partial), none \(empty))")
    }

    /// D251 (low, B8-02): a fetch requested just before `evict`, whose attachment has not
    /// registered yet, is stopped by the eviction all the same.
    func test_D251_aFetchRequestedJustBeforeEvictIsStopped() async throws {
        for _ in 0..<40 {
            let harness = try Harness(for: self)
            let model = ModelFixture.standard()
            await harness.scriptDeliveries(of: model)

            let stream = harness.provider.fetch(model.asset, policy: .allowCellular)
            try await harness.provider.evict(model.asset)
            let record = try await withTimeLimit(30) { await collect(stream) }
            XCTAssertTrue(record.error is CancellationError, "the fetch outlived evict: \(String(describing: record.values.last))")
            let stored = await harness.client.storedIdentifiers
            XCTAssertTrue(stored.isEmpty, "the fetch downloaded after evict")
            let availability = await harness.provider.availability(of: model.asset)
            XCTAssertEqual(availability, .missing)
        }
    }

    /// D168 (medium, B8-03): `evict` during a transfer waits for the cancelled fetch to wind down
    /// and re-purges, so no file published during the wind-down stays stored and the model does
    /// not come back as available.
    func test_D168_evictDuringATransferLeavesNothingStored() async throws {
        let model = ModelFixture.standard()
        let host = try await RealHost(for: self, publishing: [model])
        let weights = host.remotePath(of: "model.safetensors", in: model)
        await host.origin.gate(weights)

        try await withTimeLimit(60) {
            let reading = Task { await collect(host.provider.fetch(model.asset, policy: .allowCellular)) }
            await host.origin.wait { $0.waiting.contains(weights) && $0.active == 1 }
            // The three small files are served; the weights wait at the gate. Let the gate open so
            // ZTronAssetKit may publish a file as the eviction runs.
            await host.origin.open(weights)
            try await host.provider.evict(model.asset)
            _ = await outcome(of: reading)

            try? await Task.sleep(nanoseconds: 300_000_000)
            let stored = await host.client.locations(of: model.identifiers)
            XCTAssertTrue(stored.isEmpty, "\(stored.count) of 4 files stayed stored after evict")
            let availability = await host.provider.availability(of: model.asset)
            XCTAssertEqual(availability, .missing)
        }
    }

    /// D252 (low, B8-04): `evict` from a task that is already cancelled still deletes the files,
    /// as its documentation promises.
    func test_D252_cancelledEvictStillPurges() async throws {
        let model = ModelFixture.standard()
        let host = try await RealHost(for: self, publishing: [model])
        try await withTimeLimit(60) {
            let first = await collect(host.provider.fetch(model.asset, policy: .allowCellular))
            XCTAssertNotNil(first.directory, "the stream ended with \(String(describing: first.error))")

            let outcome = await Task { () -> String in
                withUnsafeCurrentTask { $0?.cancel() }
                do { try await host.provider.evict(model.asset); return "returned" }
                catch { return "threw \(error)" }
            }.value

            try? await Task.sleep(nanoseconds: 300_000_000)
            let report = try await host.client.availability(scope: .identifiers(Set(model.identifiers)))
            print("D252: cancelled evict \(outcome); present after = \(report.present) of 4")
            XCTAssertEqual(report.present, 0, "the purge is committed all the same")
            let storage = try await host.client.storageReport()
            XCTAssertEqual(storage.pinnedBytes, 0, "the pins are removed too")
        }
    }

    // MARK: ZTronAssetKit B-7 (ADR-059): a store that could not be opened is tried again

    /// ZTronAssetKit's item B-7 (`docs/design/searchengine-boundary-items.md` section 7.5, there):
    /// a client whose store could not be opened once kept that failure until the app was
    /// relaunched, so every model stayed `.failed(.diskFull)` after the cause was gone. The bridge
    /// calls `start()` on every request, and since ADR-059 that call opens the store again.
    ///
    /// The cause here is a real one, a `.custom` base directory that does not exist yet. The test
    /// fails with ZTronAssetKit `5f5c96c`, the commit before the fix, and passes with `91d8668`.
    func test_startRecoversAfterTheStoreBecomesOpenable() async throws {
        let model = ModelFixture.standard()
        let host = try await RealHost(for: self, publishing: [model])
        // The client opens nothing before its first `start()`, so the base can still go away.
        try FileManager.default.removeItem(at: host.storeRoot)

        try await withTimeLimit(60) {
            do {
                try await host.client.start()
                XCTFail("the store opened without its base directory")
            } catch {
                XCTAssertEqual(error as? AssetError, .storageUnavailable(.ioFailure))
            }
            // While the cause lasts, the bridge reports it, on both of its calls.
            let whileMissing = await host.provider.availability(of: model.asset)
            XCTAssertEqual(whileMissing, .failed(.diskFull))
            let refused = await collect(host.provider.fetch(model.asset, policy: .allowCellular))
            XCTAssertEqual(refused.modelError, .diskFull)
            let requestsWhileMissing = await host.origin.requests
            XCTAssertTrue(requestsWhileMissing.isEmpty, "a client without a store requested model files")

            try FileManager.default.createDirectory(at: host.storeRoot, withIntermediateDirectories: true)

            // The same client and the same provider, with no relaunch.
            let recovered = await host.provider.availability(of: model.asset)
            XCTAssertEqual(recovered, .missing, "the next request opens the store")
            let record = await collect(host.provider.fetch(model.asset, policy: .allowCellular))
            let directory = try XCTUnwrap(record.directory, "the stream ended with \(String(describing: record.error))")
            XCTAssertEqual(try files(in: directory), ["config.json", "model.safetensors", "tokenizer.json", "tokenizer_config.json"])
            let after = await host.provider.availability(of: model.asset)
            XCTAssertEqual(after, .available(directory))
        }
    }
}

/// A `ModelAssetClient` whose `purge` blocks until the test releases it, so the provider can be
/// observed while a fetch is inside a purge (D253). Mirrors the finder's probe.
actor GatedPurgeClient: ModelAssetClient {
    nonisolated let inner: ScriptedAssetClient
    nonisolated var networkPolicy: NetworkPolicy { inner.networkPolicy }
    nonisolated var powerPolicy: PowerPolicy { inner.powerPolicy }

    private var held: [CheckedContinuation<Void, Never>] = []
    private var arrivalWaiters: [CheckedContinuation<Void, Never>] = []
    private var gating = true

    init(inner: ScriptedAssetClient) { self.inner = inner }

    func waitForHeldPurge() async {
        if !held.isEmpty { return }
        await withCheckedContinuation { arrivalWaiters.append($0) }
    }

    func releasePurges() {
        gating = false
        let waiting = held
        held = []
        waiting.forEach { $0.resume() }
    }

    func start() async throws(AssetError) { try await inner.start() }
    func locations(of identifiers: [AssetID]) async -> [AssetID: AssetLocation] { await inner.locations(of: identifiers) }
    func resolve(_ identifier: AssetID, priority: AssetPriority) async throws(AssetError) -> URL { try await inner.resolve(identifier, priority: priority) }
    func subscribe() async throws(AssetError) -> AsyncStream<AssetEvent> { try await inner.subscribe() }
    func hold(_ identifiers: Set<AssetID>, on priority: AssetPriority) async throws(AssetError) -> any ModelAssetHold { try await inner.hold(identifiers, on: priority) }
    func pin(_ identifiers: Set<AssetID>) async throws(AssetError) { try await inner.pin(identifiers) }
    func unpin(_ identifiers: Set<AssetID>) async throws(AssetError) { try await inner.unpin(identifiers) }

    func purge(_ request: PurgeRequest) async throws(AssetError) -> PurgeResult {
        if gating {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                held.append(continuation)
                let waiters = arrivalWaiters
                arrivalWaiters = []
                waiters.forEach { $0.resume() }
            }
        }
        return try await inner.purge(request)
    }
}

/// A background thread that counts how a reader sees the model directory during rebuilds (D257).
final class DirectoryObserver: @unchecked Sendable {
    private let directory: URL
    private let names: [String]
    private let lock = NSLock()
    private var stopped = false
    private var complete = 0
    private var partial = 0
    private var empty = 0
    private var thread: Thread?

    init(directory: URL, names: [String]) {
        self.directory = directory
        self.names = names
    }

    func start() {
        let thread = Thread { [self] in
            while !isStopped {
                let present = names.filter { FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path) }.count
                record(present)
            }
        }
        self.thread = thread
        thread.start()
    }

    func stop() -> (Int, Int, Int) {
        lock.lock()
        stopped = true
        lock.unlock()
        while thread?.isFinished == false { usleep(1_000) }
        lock.lock()
        defer { lock.unlock() }
        return (complete, partial, empty)
    }

    private var isStopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    private func record(_ present: Int) {
        lock.lock()
        if present == names.count { complete += 1 } else if present == 0 { empty += 1 } else { partial += 1 }
        lock.unlock()
    }
}
