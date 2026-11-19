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
}
