//! Shared, platform-agnostic business logic exported to Swift, Kotlin and C#
//! through UniFFI proc-macros.
//!
//! The public surface is intentionally small:
//! * [`AppEngine`] — the object native ViewModels own.
//! * [`SessionSnapshot`] — an immutable value snapshot pushed to the UI.
//! * [`StateObserver`] — a *synchronous* callback interface the UI implements
//!   to receive snapshots from background Tokio tasks.
//!
//! Pure state transitions live in [`state`]; this file only handles locking,
//! task lifecycle and FFI concerns.

// UniFFI's proc-macros generate the FFI scaffolding without `unsafe` in this
// crate's own source, so the whole core can forbid it.
#![forbid(unsafe_code)]
// Production-only guards; tests may unwrap/expect freely.
#![cfg_attr(
    not(test),
    warn(
        clippy::unwrap_used,
        clippy::expect_used,
        clippy::panic,
        clippy::todo,
        clippy::unimplemented,
        clippy::dbg_macro,
        clippy::too_many_lines,
        clippy::cognitive_complexity
    )
)]

mod state;

#[cfg(test)]
mod tests;

use std::sync::{Arc, PoisonError, RwLock};
use std::time::Duration;

use tokio::sync::Mutex;
use tokio::task::JoinHandle;

uniffi::setup_scaffolding!();

/// Delay between two heartbeats pushed while connected.
pub(crate) const HEARTBEAT_INTERVAL: Duration = Duration::from_secs(2);

/// Typed errors returned across the FFI boundary.
///
/// Native code should map these to localized, user-facing text; the `reason`
/// strings are developer diagnostics, not UI copy.
#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum CoreError {
    /// The caller supplied a value that fails validation.
    #[error("invalid input: {reason}")]
    InvalidInput {
        /// Developer-facing description of what was invalid.
        reason: String,
    },
}

/// Lifecycle state of a session.
///
/// A typed code rather than display text: each native UI maps it to its own
/// localized label, so no user-facing copy lives in the core.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum SessionStatus {
    /// Engine created but never connected.
    Idle,
    /// Connected and receiving heartbeats.
    Connected,
    /// Explicitly disconnected by the user.
    Disconnected,
}

/// Immutable snapshot of the session, copied by value across the FFI boundary
/// so native code never shares mutable Rust state.
#[derive(Clone, Debug, PartialEq, uniffi::Record)]
pub struct SessionSnapshot {
    /// Identifier of the signed-in user this engine was created for.
    pub user_id: String,
    /// Whether the heartbeat loop is currently running.
    pub is_connected: bool,
    /// Heartbeats received since the last successful `connect`.
    pub tick_count: u64,
    /// Lifecycle state; native UIs localize it for display.
    pub status: SessionStatus,
}

/// Callback interface implemented by native UI code to receive state pushes.
///
/// Methods MUST stay synchronous and return `()`: async or fallible callbacks
/// break code generation for some targets. Calls arrive on arbitrary
/// background threads, so implementations must hop to their UI thread
/// themselves and must not block.
#[uniffi::export(callback_interface)]
pub trait StateObserver: Send + Sync {
    /// Called with the latest snapshot after every state change.
    fn on_state_changed(&self, snapshot: SessionSnapshot);
}

/// Observer handle shared between the engine and its heartbeat task.
///
/// `Arc<Box<dyn ..>>` because UniFFI hands us a `Box<dyn StateObserver>`;
/// wrapping it in an `Arc` lets us clone the handle out of the lock cheaply.
type SharedObserver = Arc<Box<dyn StateObserver>>;

/// Slot holding the currently registered observer, if any.
type ObserverSlot = Arc<RwLock<Option<SharedObserver>>>;

/// Returns a clone of the registered observer without keeping the lock.
///
/// Lock poisoning is recovered from deliberately: the guarded critical
/// sections only clone or assign an `Option<Arc<_>>`, so a poisoned lock can
/// never hold a half-written value.
fn current_observer(slot: &RwLock<Option<SharedObserver>>) -> Option<SharedObserver> {
    slot.read().unwrap_or_else(PoisonError::into_inner).clone()
}

/// Pushes `snapshot` to the registered observer, if any.
///
/// The observer `Arc` is cloned out of the lock first, so no lock is held
/// while foreign code runs (which might re-enter the engine).
fn notify(slot: &RwLock<Option<SharedObserver>>, snapshot: SessionSnapshot) {
    if let Some(observer) = current_observer(slot) {
        observer.on_state_changed(snapshot);
    }
}

/// The engine owned by each native ViewModel / window.
///
/// Locking rules (see `AGENTS.md`):
/// * `state` is a Tokio mutex held only for short, await-free mutations.
///   Observers are always notified *after* it is released.
/// * `observer` is a `std` lock that is never held across `.await` or while
///   calling into foreign code.
/// * `heartbeat_task` is a Tokio mutex held for the whole of `connect` /
///   `disconnect`, which serializes lifecycle operations.
#[derive(uniffi::Object)]
pub struct AppEngine {
    /// Current session state, shared with the heartbeat task.
    state: Arc<Mutex<SessionSnapshot>>,
    /// Registered UI observer, shared with the heartbeat task.
    observer: ObserverSlot,
    /// Handle of the running heartbeat loop, if connected.
    heartbeat_task: Mutex<Option<JoinHandle<()>>>,
}

#[uniffi::export(async_runtime = "tokio")]
impl AppEngine {
    /// Creates an idle, disconnected engine for `user_id`.
    ///
    /// The id is validated lazily by [`AppEngine::connect`], so construction
    /// never fails and is cheap enough to call from a UI thread.
    #[uniffi::constructor]
    pub fn new(user_id: String) -> Self {
        Self {
            state: Arc::new(Mutex::new(state::initial(user_id))),
            observer: Arc::new(RwLock::new(None)),
            heartbeat_task: Mutex::new(None),
        }
    }

    /// Registers `observer`, replacing any previous one, and immediately
    /// pushes the current snapshot to it.
    ///
    /// Never blocks: if a state mutation is in flight the initial push is
    /// skipped, because that mutation reads the observer slot *after*
    /// releasing the state lock and will therefore notify this observer.
    pub fn set_observer(&self, observer: Box<dyn StateObserver>) {
        let observer: SharedObserver = Arc::new(observer);
        // Store first: the "in-flight mutation will notify us" guarantee
        // above depends on this ordering.
        *self
            .observer
            .write()
            .unwrap_or_else(PoisonError::into_inner) = Some(Arc::clone(&observer));

        let snapshot = match self.state.try_lock() {
            Ok(guard) => guard.clone(),
            Err(_busy) => return, // see doc comment: the lock holder notifies us.
        };
        observer.on_state_changed(snapshot);
    }

    /// Drops the registered observer.
    ///
    /// Call on ViewModel / window teardown: the Rust side holds a strong
    /// reference to the foreign object, so forgetting this leaks the UI
    /// object across the FFI boundary (a cross-language retain cycle).
    pub fn clear_observer(&self) {
        *self
            .observer
            .write()
            .unwrap_or_else(PoisonError::into_inner) = None;
    }

    /// Validates the session, marks it connected, notifies the observer and
    /// starts a heartbeat that increments `tick_count` every 2 seconds.
    ///
    /// Calling it while already connected restarts the heartbeat and resets
    /// the counter.
    ///
    /// # Errors
    /// [`CoreError::InvalidInput`] if `user_id` is blank; state is unchanged
    /// and no heartbeat is started.
    pub async fn connect(&self) -> Result<SessionSnapshot, CoreError> {
        let mut task = self.heartbeat_task.lock().await;
        stop_heartbeat(&mut task).await;

        let snapshot = {
            let mut guard = self.state.lock().await;
            state::connect(&mut guard)?;
            guard.clone()
        };
        notify(&self.observer, snapshot.clone());

        *task = Some(tokio::spawn(heartbeat_loop(
            Arc::clone(&self.state),
            Arc::clone(&self.observer),
        )));
        Ok(snapshot)
    }

    /// Stops the heartbeat, marks the session disconnected and pushes the
    /// final snapshot to the observer. Safe to call when not connected.
    pub async fn disconnect(&self) {
        let mut task = self.heartbeat_task.lock().await;
        // Awaiting the aborted task guarantees no stale heartbeat snapshot
        // can reach the observer after the "disconnected" one below.
        stop_heartbeat(&mut task).await;

        let snapshot = {
            let mut guard = self.state.lock().await;
            state::disconnect(&mut guard);
            guard.clone()
        };
        notify(&self.observer, snapshot);
    }
}

impl Drop for AppEngine {
    /// Aborts the heartbeat when the foreign side releases the engine; the
    /// task only holds `Arc`s to state and observer, not to the engine, so it
    /// would otherwise keep running (and keep the observer alive) forever.
    fn drop(&mut self) {
        if let Some(handle) = self.heartbeat_task.get_mut().take() {
            handle.abort();
        }
    }
}

/// Aborts the heartbeat task in `slot` (if any) and waits until it has
/// actually finished.
async fn stop_heartbeat(slot: &mut Option<JoinHandle<()>>) {
    if let Some(handle) = slot.take() {
        handle.abort();
        // Intentionally ignored: the result is `Err(cancelled)` in the normal
        // case, or a panic that tokio already contained inside the task.
        // Either way the task is gone, which is all we need here.
        let _ = handle.await;
    }
}

/// Background loop: every [`HEARTBEAT_INTERVAL`], records a tick and pushes
/// the new snapshot. Exits on its own if the session is no longer connected.
async fn heartbeat_loop(state: Arc<Mutex<SessionSnapshot>>, observer: ObserverSlot) {
    loop {
        tokio::time::sleep(HEARTBEAT_INTERVAL).await;
        let snapshot = {
            let mut guard = state.lock().await;
            if !state::tick(&mut guard) {
                return;
            }
            guard.clone()
        };
        notify(&observer, snapshot);
    }
}
