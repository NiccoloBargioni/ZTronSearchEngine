import Foundation
import ZTronAssetKit
import ZTronSearchEngine

/// How the work of one fetch ended.
enum FetchOutcome: Sendable, Hashable {
    /// Every file is stored, verified and linked in this directory.
    case available(URL)
    case failed(ModelAssetError)
    /// The work was stopped before it could end: its last consumer left, the asset was evicted,
    /// or ZTronAssetKit cancelled the request.
    case cancelled
}

/// Shares one running fetch among every stream that asks for the same asset under the same
/// policy, stops the work when the last of those streams is gone, and keeps the hold that leaves
/// the files in transit to ZTronAssetKit meanwhile.
///
/// Fetches of one asset under different policies are separate sessions: each asks ZTronAssetKit
/// on its own lane and judges the network by its own policy. They still share every transfer,
/// because ZTronAssetKit runs one transfer per content however many callers wait
/// (`README.md:138-139` of ZTronAssetKit).
///
/// **Holds.** A session registers a `ModelAssetHold` for the files it has to download before it
/// asks for the first one (`FetchOperation.download`). When the session ends without the files
/// (its last reader left, the network went away, the lane was parked), the hold stays: the engine
/// keeps the jobs with their partials and resume points, continues them when it can, and the
/// next session of the same key joins them instead of starting the file in transit over. The
/// hold is released when the files are stored, when the bytes must not be fetched again
/// (`.checksum`), when a later session replaces it, and in `evict(_:)`. While a hold stands
/// without a session, an observer follows the client's events so that `progress(of:)`, and
/// through it `availability(of:)`, reports the download that goes on.
actor FetchCoordinator {
    typealias Continuation = AsyncThrowingStream<ModelAssetAvailability, any Error>.Continuation
    /// Reports the bytes stored so far and the total.
    typealias Report = @Sendable (_ bytes: Int64, _ total: Int64) async -> Void
    typealias Work = @Sendable (_ report: @escaping Report) async -> FetchOutcome

    struct Key: Hashable, Sendable {
        let asset: ModelAsset
        let policy: DownloadPolicy
    }

    private struct Session {
        /// Tells this session from an earlier one of the same key whose task is still unwinding.
        let id: UInt64
        var task: Task<Void, Never>?
        var consumers: [UInt64: Continuation] = [:]
        /// The last `.downloading` value, replayed to a stream that attaches later.
        var progress: ModelAssetAvailability?
    }

    private struct Hold {
        let hold: any ModelAssetHold
        /// The catalog assets the hold keeps: what was not stored when it was registered, then
        /// what the session that left it had not received.
        var identifiers: Set<AssetID>
        /// The bytes of the model on the device, carried on from the session that left the hold.
        var ledger: ProgressLedger
        /// Follows the client's events while no session runs.
        var observer: Task<Void, Never>?
        /// The identifiers the engine stored since the session left.
        var completed: Set<AssetID> = []
    }

    private var sessions: [Key: Session] = [:]
    private var holds: [Key: Hold] = [:]
    /// Assets whose stored bytes contradicted their descriptor: not fetched again by this
    /// provider until they are evicted.
    private var rejected: Set<ModelAsset> = []
    private var lastToken: UInt64 = 0

    // MARK: - Streams

    /// Adds a stream to the session of `key`, starting `work` when no session runs. Returns the
    /// token `detach` takes.
    func attach(_ continuation: Continuation, to key: Key, work: @escaping Work) -> UInt64 {
        lastToken += 1
        let consumer = lastToken
        if sessions[key] != nil {
            if let progress = sessions[key]?.progress {
                continuation.yield(progress)
            }
            sessions[key]?.consumers[consumer] = continuation
            return consumer
        }
        lastToken += 1
        let id = lastToken
        var session = Session(id: id)
        session.consumers[consumer] = continuation
        // The task starts on this actor, so it cannot report before the session is in the table.
        session.task = Task {
            let outcome = await work { bytes, total in
                await self.publish(.downloading(bytes: bytes, of: total), for: key, session: id)
            }
            self.finish(key, session: id, outcome: outcome)
        }
        sessions[key] = session
        return consumer
    }

    /// Removes a stream. The session of its key is cancelled when no stream is left, which
    /// withdraws every request the work made of ZTronAssetKit; the session's hold stays.
    func detach(_ consumer: UInt64, from key: Key) {
        guard sessions[key]?.consumers.removeValue(forKey: consumer) != nil else {
            return
        }
        if sessions[key]?.consumers.isEmpty == true {
            sessions.removeValue(forKey: key)?.task?.cancel()
        }
    }

    /// The progress of the fetches of `asset` that are running now, whatever their policy, or
    /// of the downloads a hold keeps going without a fetch: the largest byte count any of them
    /// reported.
    func progress(of asset: ModelAsset) -> ModelAssetAvailability? {
        var best: (bytes: Int64, value: ModelAssetAvailability)?
        for (key, session) in sessions where key.asset == asset {
            guard let progress = session.progress, case .downloading(let bytes, _) = progress else {
                continue
            }
            if best.map({ bytes > $0.bytes }) ?? true {
                best = (bytes, progress)
            }
        }
        for (key, hold) in holds where key.asset == asset && sessions[key] == nil {
            let bytes = hold.ledger.bytes
            if best.map({ bytes > $0.bytes }) ?? true {
                best = (bytes, .downloading(bytes: bytes, of: asset.totalBytes))
            }
        }
        return best?.value
    }

    /// Stops every fetch of `asset` and releases its holds. The streams end by throwing
    /// `CancellationError`.
    func cancelFetches(of asset: ModelAsset) {
        for key in sessions.keys.filter({ $0.asset == asset }) {
            guard let session = sessions.removeValue(forKey: key) else {
                continue
            }
            session.task?.cancel()
            for continuation in session.consumers.values {
                continuation.finish(throwing: CancellationError())
            }
        }
        releaseHolds(of: asset)
    }

    // MARK: - Holds

    /// The ledger a new session of `key` starts from: the one of the hold that stands, so the
    /// bytes it reports never fall below what `availability(of:)` said meanwhile.
    func inheritedLedger(for key: Key) -> ProgressLedger? {
        holds[key]?.ledger
    }

    /// Keeps `hold` for `key` in place of the one that stood, which is released once the new one
    /// is in the table: the files are never without an interest in between. A hold for a key
    /// whose session is gone already is released at once.
    func install(_ hold: any ModelAssetHold, identifiers: Set<AssetID>, for key: Key, ledger: ProgressLedger) {
        guard sessions[key] != nil else {
            hold.cancel()
            return
        }
        let previous = holds.updateValue(Hold(hold: hold, identifiers: identifiers, ledger: ledger), forKey: key)
        previous?.observer?.cancel()
        previous?.hold.cancel()
    }

    /// A session of `key` ended with `remaining` files not received. Its hold is released when
    /// there is nothing left to keep (the files are stored) or when the bytes must not be fetched
    /// again (`keep == false`); otherwise it stays for `remaining`, with `ledger` and an observer
    /// that follows the download the engine goes on with and releases the hold once every
    /// remaining file is stored.
    func settleHold(for key: Key, ledger: ProgressLedger, remaining: Set<AssetID>, keep: Bool, client: any ModelAssetClient) {
        guard var hold = holds[key] else {
            return
        }
        guard keep, !remaining.isEmpty else {
            holds[key] = nil
            hold.hold.cancel()
            return
        }
        hold.identifiers = remaining
        hold.completed = []
        hold.ledger.merge(ledger)
        hold.observer?.cancel()
        hold.observer = Task { [weak self] in
            // Not the session's task: that one may be cancelled, this hold outlives it.
            guard let events = try? await client.subscribe() else {
                return
            }
            for await event in events {
                guard let self, !Task.isCancelled else {
                    return
                }
                switch event {
                case .transferProgress(let identifier, let progress):
                    await self.observed(progress.received, for: identifier, key: key)
                case .assetAvailable(let identifier, _):
                    await self.observedCompletion(of: identifier, key: key)
                default:
                    break
                }
            }
        }
        holds[key] = hold
    }

    /// Releases the holds of `asset` under every policy.
    func releaseHolds(of asset: ModelAsset) {
        for key in holds.keys.filter({ $0.asset == asset }) {
            guard let hold = holds.removeValue(forKey: key) else {
                continue
            }
            hold.observer?.cancel()
            hold.hold.cancel()
        }
    }

    /// Whether a hold stands for `key`. For the tests.
    func holds(_ key: Key) -> Bool {
        holds[key] != nil
    }

    private func observed(_ received: Int64, for identifier: AssetID, key: Key) {
        guard var hold = holds[key], sessions[key] == nil else {
            return
        }
        if hold.ledger.record(received, for: identifier) {
            holds[key] = hold
        }
    }

    private func observedCompletion(of identifier: AssetID, key: Key) {
        guard var hold = holds[key], hold.identifiers.contains(identifier) else {
            return
        }
        _ = hold.ledger.complete(identifier)
        hold.completed.insert(identifier)
        if hold.completed.isSuperset(of: hold.identifiers) {
            // Everything the hold kept is stored: nothing is left to hold.
            holds[key] = nil
            hold.observer?.cancel()
            hold.hold.cancel()
        } else {
            holds[key] = hold
        }
    }

    // MARK: - Rejected assets

    /// Remembers that the catalog contradicts the descriptor and releases the asset's holds: its
    /// bytes are not downloaded again by this provider.
    func reject(_ asset: ModelAsset) {
        rejected.insert(asset)
        releaseHolds(of: asset)
    }

    func isRejected(_ asset: ModelAsset) -> Bool {
        rejected.contains(asset)
    }

    func forgetRejection(of asset: ModelAsset) {
        rejected.remove(asset)
    }

    // MARK: - Session results

    private func publish(_ progress: ModelAssetAvailability, for key: Key, session id: UInt64) {
        guard sessions[key]?.id == id else {
            return
        }
        sessions[key]?.progress = progress
        guard let consumers = sessions[key]?.consumers else {
            return
        }
        for continuation in consumers.values {
            continuation.yield(progress)
        }
    }

    private func finish(_ key: Key, session id: UInt64, outcome: FetchOutcome) {
        guard sessions[key]?.id == id, let session = sessions.removeValue(forKey: key) else {
            return
        }
        for continuation in session.consumers.values {
            switch outcome {
            case .available(let directory):
                continuation.yield(.available(directory))
                continuation.finish()
            case .failed(let error):
                continuation.finish(throwing: error)
            case .cancelled:
                continuation.finish(throwing: CancellationError())
            }
        }
    }
}
