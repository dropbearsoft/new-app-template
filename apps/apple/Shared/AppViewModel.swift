import AppCore
import Dispatch
import Observation

/// Main-actor ViewModel shared by the iOS and macOS apps.
///
/// Owns an `AppEngine` (injected for testability) and mirrors the latest
/// `SessionSnapshot` pushed from Rust background tasks. Call `start()` when the
/// UI appears and `stop()` when it goes away; `deinit` also clears the observer
/// as a safety net.
@Observable
@MainActor
final class AppViewModel {
    /// Most recent snapshot pushed by the Rust core.
    private(set) var snapshot: SessionSnapshot
    /// True while a connect/disconnect call is in flight (disables buttons).
    private(set) var isBusy = false
    /// Set when the last action failed; safe, localized, generic text only.
    private(set) var errorMessage: String?

    // `@ObservationIgnored`: implementation details that must not trigger
    // SwiftUI view updates.
    @ObservationIgnored private let engine: any AppEngineProtocol
    @ObservationIgnored private var isObserving = false

    /// Creates a ViewModel around `engine`.
    /// - Parameters:
    ///   - engine: The Rust engine (or a fake conforming to the generated protocol).
    ///   - userId: Used only for the placeholder snapshot shown before the
    ///     engine's first push arrives.
    init(engine: any AppEngineProtocol, userId: String) {
        self.engine = engine
        self.snapshot = SessionSnapshot(
            userId: userId,
            isConnected: false,
            tickCount: 0,
            statusMessage: ""
        )
    }

    /// Clears the observer so Rust drops its strong reference to the bridge.
    /// `deinit` is nonisolated, which is fine: `engine` is an immutable,
    /// `Sendable` handle and `clearObserver()` is thread-safe on the Rust side.
    deinit {
        engine.clearObserver()
    }

    /// Registers for state pushes. Idempotent; the engine immediately pushes
    /// its current snapshot.
    func start() {
        guard !isObserving else { return }
        isObserving = true
        engine.setObserver(observer: ObserverBridge(viewModel: self))
    }

    /// Unregisters from state pushes (breaks the cross-FFI reference).
    func stop() {
        guard isObserving else { return }
        isObserving = false
        engine.clearObserver()
    }

    /// Connects the session. The resulting snapshot arrives via the observer.
    func connect() async {
        await perform { engine in
            _ = try await engine.connect()
        }
    }

    /// Disconnects the session. The resulting snapshot arrives via the observer.
    func disconnect() async {
        await perform { engine in
            await engine.disconnect()
        }
    }

    /// Applies a snapshot pushed from Rust. Main actor only.
    fileprivate func apply(_ snapshot: SessionSnapshot) {
        self.snapshot = snapshot
    }

    /// Runs `action` with busy/error bookkeeping. Errors are mapped to a
    /// generic message; `CoreError` details are developer diagnostics.
    private func perform(_ action: (any AppEngineProtocol) async throws -> Void) async {
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            try await action(engine)
        } catch {
            errorMessage = String(localized: "Something went wrong. Please try again.")
        }
    }
}

/// Adapts the UniFFI `StateObserver` callback to the main-actor ViewModel.
///
/// `@unchecked Sendable`: Rust calls `onStateChanged` from arbitrary Tokio
/// worker threads. The only state is a `weak` reference written once in
/// `init` and dereferenced exclusively on the main thread, so no data race is
/// possible even though the compiler cannot prove it.
///
/// `weak` because Rust holds this bridge strongly; a strong reference back to
/// the ViewModel would form a cross-FFI retain cycle.
private final class ObserverBridge: StateObserver, @unchecked Sendable {
    private weak var viewModel: AppViewModel?

    /// Creates a bridge forwarding to `viewModel` without retaining it.
    init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    /// Called by Rust on a background thread; hops to the main actor.
    func onStateChanged(snapshot: SessionSnapshot) {
        // `DispatchQueue.main` (rather than `Task { @MainActor in }`) because
        // it is strictly FIFO: snapshots from different Rust threads are
        // applied in exactly the order Rust emitted them, so a late heartbeat
        // can never overwrite a newer "disconnected" snapshot.
        DispatchQueue.main.async { [weak viewModel] in
            MainActor.assumeIsolated {
                viewModel?.apply(snapshot)
            }
        }
    }
}
