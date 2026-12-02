import AppCore
import Foundation

/// Test double for the generated `AppEngineProtocol`, so ViewModel tests run
/// without the Rust core or its background heartbeat.
///
/// `@unchecked Sendable`: the protocol requires `Sendable`, and every mutable
/// property is only touched while holding `lock`.
final class FakeEngine: AppEngineProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var observer: StateObserver?
    private var snapshot: SessionSnapshot
    private var connectFailure: Error?
    private var setObserverCalls = 0
    private var clearObserverCalls = 0

    /// Creates an idle fake for `userId`.
    init(userId: String = "tester") {
        snapshot = SessionSnapshot(userId: userId, isConnected: false, tickCount: 0, status: .idle)
    }

    /// Makes the next `connect()` calls throw `error`.
    func failConnect(with error: Error) {
        lock.withLock { connectFailure = error }
    }

    /// Number of `setObserver` calls so far.
    var setObserverCount: Int { lock.withLock { setObserverCalls } }

    /// Number of `clearObserver` calls so far.
    var clearObserverCount: Int { lock.withLock { clearObserverCalls } }

    /// Whether an observer is currently registered.
    var hasObserver: Bool { lock.withLock { observer != nil } }

    /// Stores the observer and pushes the current snapshot, like the real engine.
    func setObserver(observer: StateObserver) {
        let current = lock.withLock {
            setObserverCalls += 1
            self.observer = observer
            return snapshot
        }
        observer.onStateChanged(snapshot: current)
    }

    /// Drops the observer.
    func clearObserver() {
        lock.withLock {
            clearObserverCalls += 1
            observer = nil
        }
    }

    /// Marks the fake connected and notifies, or throws the configured failure.
    func connect() async throws -> SessionSnapshot {
        if let failure = lock.withLock({ connectFailure }) {
            throw failure
        }
        return update { $0.isConnected = true; $0.tickCount = 0; $0.status = .connected }
    }

    /// Marks the fake disconnected and notifies.
    func disconnect() async {
        _ = update { $0.isConnected = false; $0.status = .disconnected }
    }

    /// Applies `change`, then notifies the observer outside the lock.
    private func update(_ change: (inout SessionSnapshot) -> Void) -> SessionSnapshot {
        let (next, current) = lock.withLock {
            change(&snapshot)
            return (snapshot, observer)
        }
        current?.onStateChanged(snapshot: next)
        return next
    }
}

/// Waits until every block already queued on the main queue has run. The
/// ViewModel applies snapshots via `DispatchQueue.main.async` (FIFO), so this
/// guarantees earlier pushes are visible.
@MainActor
func drainMainQueue() async {
    await withCheckedContinuation { continuation in
        DispatchQueue.main.async { continuation.resume() }
    }
}
