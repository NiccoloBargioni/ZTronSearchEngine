import Foundation
import ZTronAssetKit

/// An interest in assets that stands apart from any `resolve`: while it is held, ZTronAssetKit
/// keeps the assets' jobs, their transfers, partials and resume points, when every waiter has
/// withdrawn or a lane is parked, and continues them when it can. `AssetClient` answers it with
/// a `PrefetchHandle`.
public protocol ModelAssetHold: Sendable {
    /// Releases the interest. Idempotent.
    func cancel()
}

/// The part of ZTronAssetKit's `AssetClient` the bridge talks to.
///
/// `AssetClient` conforms in this package, so a host passes its client as is. Tests pass a
/// scripted conformer and run without a network or a store.
public protocol ModelAssetClient: Sendable {
    /// Which lanes may use which networks. Fixed for the client's lifetime.
    var networkPolicy: NetworkPolicy { get }
    /// Which lanes may run in Low Power Mode. Fixed for the client's lifetime.
    var powerPolicy: PowerPolicy { get }

    /// Opens the store and installs the first snapshot. Idempotent.
    func start() async throws(AssetError)

    /// The stored location of each identifier the client's current snapshot holds. Never
    /// downloads and does no file-system work.
    func locations(of identifiers: [AssetID]) async -> [AssetID: AssetLocation]

    /// The URL of the asset's blob, downloading it at `priority` when it is not stored. The
    /// caller's cancellation withdraws only this caller's interest.
    func resolve(_ identifier: AssetID, priority: AssetPriority) async throws(AssetError) -> URL

    /// An event stream that is registered before it is returned and replays the current device
    /// conditions.
    func subscribe() async throws(AssetError) -> AsyncStream<AssetEvent>

    /// Registers an interest in `identifiers` on `priority` that outlives any `resolve`, and
    /// returns once the engine holds it (``ModelAssetHold``). The bridge takes one per fetch, so
    /// that a reader's cancellation or a failed attempt leaves the file in transit to the engine
    /// instead of discarding it, and a retry resumes within the file.
    ///
    /// A conformer that cannot hold anything returns a hold that does nothing, which is the
    /// default: a retry then starts a file that was in transit over again.
    func hold(_ identifiers: Set<AssetID>, on priority: AssetPriority) async throws(AssetError) -> any ModelAssetHold

    /// Keeps the assets away from quota eviction. Persisted by the store.
    func pin(_ identifiers: Set<AssetID>) async throws(AssetError)

    /// Removes pins.
    func unpin(_ identifiers: Set<AssetID>) async throws(AssetError)

    /// Deletes stored assets.
    func purge(_ request: PurgeRequest) async throws(AssetError) -> PurgeResult
}

extension ModelAssetClient {
    /// Holds nothing. Conformers other than `AssetClient` get this unless they implement
    /// ``hold(_:on:)``; with it, a retry starts a file that was in transit over again.
    public func hold(_ identifiers: Set<AssetID>, on priority: AssetPriority) async throws(AssetError) -> any ModelAssetHold {
        NoHold()
    }
}

/// The hold of a client that cannot hold.
struct NoHold: ModelAssetHold {
    func cancel() {}
}

extension PrefetchHandle: ModelAssetHold {}

extension AssetClient: ModelAssetClient {
    /// `configuration.network`.
    public var networkPolicy: NetworkPolicy {
        configuration.network
    }

    /// `configuration.power`.
    public var powerPolicy: PowerPolicy {
        configuration.power
    }

    /// Reads the main-actor snapshot mirror once for every identifier (`AssetClient.lookup`).
    public func locations(of identifiers: [AssetID]) async -> [AssetID: AssetLocation] {
        await MainActor.run {
            var found: [AssetID: AssetLocation] = [:]
            for identifier in identifiers {
                if let location = self.lookup(identifier) {
                    found[identifier] = location
                }
            }
            return found
        }
    }

    /// A prefetch group on `priority`, returned once the engine registered it: from then on the
    /// engine claims the assets' content, so no waiter's withdrawal retires their jobs
    /// (`Sources/ZTronAssetSync/Engine/EngineCommands.swift`, `recordGroup`), and the group's
    /// interest keeps the jobs through parked lanes and retried attempts until the lane's
    /// attempt cap. The handle is released by `cancel()` or when it is deinitialized.
    public func hold(_ identifiers: Set<AssetID>, on priority: AssetPriority) async throws(AssetError) -> any ModelAssetHold {
        let handle = prefetch(identifiers.sorted { $0.rawValue < $1.rawValue }, priority: priority)
        try await handle.awaitRegistration()
        return handle
    }
}
