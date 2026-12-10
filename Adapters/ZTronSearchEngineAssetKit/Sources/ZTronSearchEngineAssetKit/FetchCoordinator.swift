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
/// (its last reader left, the network went away, the lane was parked), the hold stays and so do
/// the session's requests: the engine keeps the jobs with their partials and resume points,
/// continues them when it can, and the next session of the same key joins them instead of
/// starting the file in transit over. The hold is released when the files are stored, when the
/// bytes must not be fetched again (`.checksum`), when a later session replaces it, and in
/// `evict(_:)`; the requests are withdrawn with it. While a hold stands without a session, an
/// observer follows the client's events so that `progress(of:)`, and through it
/// `availability(of:)`, reports the download that goes on.
actor FetchCoordinator {
    typealias Continuation = AsyncThrowingStream<ModelAssetAvailability, any Error>.Continuation
    /// Reports the bytes stored so far and the total.
    typealias Report = @Sendable (_ bytes: Int64, _ total: Int64) async -> Void
    /// The work of a session, given how to report progress and the session's id, which the
    /// hold calls take so that a session that is unwinding cannot touch a newer session's hold.
    typealias Work = @Sendable (_ report: @escaping Report, _ session: UInt64) async -> FetchOutcome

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
        /// The requests (`resolve`) of the sessions that left: they wait with the engine until it
        /// answers them, and go when the hold goes.
        var requests: [Task<Void, Never>] = []
        /// Follows the client's events while no session runs.
        var observer: Task<Void, Never>?
        /// The identifiers the engine stored since the session left.
        var completed: Set<AssetID> = []

        /// Ends everything the hold keeps.
        func release() {
            observer?.cancel()
            for request in requests {
                request.cancel()
            }
            hold.cancel()
        }
    }

    private var sessions: [Key: Session] = [:]
    private var holds: [Key: Hold] = [:]
    /// The session of each key whose last reader left and whose task may still be unwinding.
    private var unwinding: [Key: UInt64] = [:]
    /// Sessions `cancelFetches(of:)` ended, running or unwinding: their unwinding must not put a
    /// hold back.
    private var evicted: Set<UInt64> = []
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
            let outcome = await work({ bytes, total in
                await self.publish(.downloading(bytes: bytes, of: total), for: key, session: id)
            }, id)
            self.finish(key, session: id, outcome: outcome)
        }
        sessions[key] = session
        return consumer
    }

    /// Removes a stream. The session of its key is cancelled when no stream is left: the work
    /// then leaves its requests and its hold with the engine, or withdraws the requests when
    /// nothing is kept (`FetchOperation.download`).
    func detach(_ consumer: UInt64, from key: Key) {
        guard sessions[key]?.consumers.removeValue(forKey: consumer) != nil else {
            return
        }
        if sessions[key]?.consumers.isEmpty == true, let session = sessions.removeValue(forKey: key) {
            unwinding[key] = session.id
            session.task?.cancel()
        }
    }

    /// The progress of the fetches of `asset` that are running now, whatever their policy, or
    /// of the downloads a hold keeps going without a fetch: the largest byte count any of them
    /// reported. A session that runs but has not reported yet (it is starting, inspecting the
    /// store or purging a stale file) still counts as downloading, so `availability(of:)` does
    /// not answer `.missing` while a fetch of this provider is running.
    func progress(of asset: ModelAsset) -> ModelAssetAvailability? {
        var best: (bytes: Int64, value: ModelAssetAvailability)?
        var runningWithoutProgress = false
        for (key, session) in sessions where key.asset == asset {
            guard let progress = session.progress, case .downloading(let bytes, _) = progress else {
                runningWithoutProgress = true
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
        if best == nil, runningWithoutProgress {
            return .downloading(bytes: 0, of: asset.totalBytes)
        }
        return best?.value
    }

    /// Stops every fetch of `asset` and releases its holds. The streams end by throwing
    /// `CancellationError`. Returns the cancelled sessions' tasks, so the caller can await their
    /// wind-down before it deletes the files (an in-flight ZTronAssetKit publication must settle
    /// first). The tasks must be awaited from outside the actor: a task ends by hopping back onto
    /// it.
    func cancelFetches(of asset: ModelAsset) -> [Task<Void, Never>] {
        var tasks: [Task<Void, Never>] = []
        for key in sessions.keys.filter({ $0.asset == asset }) {
            guard let session = sessions.removeValue(forKey: key) else {
                continue
            }
            evicted.insert(session.id)
            if let task = session.task {
                task.cancel()
                tasks.append(task)
            }
            for continuation in session.consumers.values {
                continuation.finish(throwing: CancellationError())
            }
        }
        // A session whose readers left may still be unwinding: it must not put a hold back either.
        for key in unwinding.keys.filter({ $0.asset == asset }) {
            if let id = unwinding.removeValue(forKey: key) {
                evicted.insert(id)
            }
        }
        releaseHolds(of: asset)
        return tasks
    }

    // MARK: - Holds

    /// The ledger a new session of `key` starts from: the one of the hold that stands, so the
    /// bytes it reports never fall below what `availability(of:)` said meanwhile.
    func inheritedLedger(for key: Key) -> ProgressLedger? {
        holds[key]?.ledger
    }

    /// Whether the session `id` of `key` may touch the key's hold: it is the session that runs,
    /// or it was the last one and is unwinding after its readers left. A session a newer one
    /// replaced may not, and neither may one that `evict(_:)` ended.
    func owns(_ key: Key, session id: UInt64) -> Bool {
        guard !evicted.contains(id) else {
            return false
        }
        return sessions[key].map { $0.id == id } ?? true
    }

    /// Keeps `hold` for `key` in place of the one that stood, which is released once the new one
    /// is in the table: the files are never without an interest in between. The requests the
    /// earlier hold kept pass to the new one; they are answered or withdrawn with it. A hold from
    /// a session a newer one replaced is released at once.
    func install(_ hold: any ModelAssetHold, identifiers: Set<AssetID>, for key: Key, session id: UInt64, ledger: ProgressLedger) {
        guard owns(key, session: id) else {
            hold.cancel()
            return
        }
        let previous = holds[key]
        holds[key] = Hold(hold: hold, identifiers: identifiers, ledger: ledger, requests: previous?.requests ?? [])
        previous?.observer?.cancel()
        previous?.hold.cancel()
    }

    /// A session of `key` ended with `remaining` files not received and `requests` for them still
    /// waiting. Its hold is released when there is nothing left to keep (the files are stored) or
    /// when the bytes must not be fetched again (`keep == false`), and the requests with it;
    /// otherwise it stays for `remaining`, takes the requests over, and an observer follows the
    /// download the engine goes on with and releases the hold once every remaining file is
    /// stored. Returns whether a hold stands for the key afterwards; when it does not, the caller
    /// withdraws its requests itself.
    @discardableResult
    func settleHold(
        for key: Key, session id: UInt64, ledger: ProgressLedger, remaining: Set<AssetID>, requests: [Task<Void, Never>], keep: Bool,
        client: any ModelAssetClient
    ) -> Bool {
        guard owns(key, session: id), var hold = holds[key] else {
            return false
        }
        guard keep, !remaining.isEmpty else {
            holds[key] = nil
            hold.release()
            return false
        }
        hold.identifiers = remaining
        hold.completed = []
        hold.ledger.merge(ledger)
        hold.requests += requests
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
        return true
    }

    /// Releases the holds of `asset` under every policy, and withdraws the requests they kept.
    func releaseHolds(of asset: ModelAsset) {
        for key in holds.keys.filter({ $0.asset == asset }) {
            holds.removeValue(forKey: key)?.release()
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
            // Everything the hold kept is stored: nothing is left to hold, and the requests were
            // answered.
            holds[key] = nil
            hold.release()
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
        evicted.remove(id)
        if unwinding[key] == id {
            unwinding[key] = nil
        }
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
