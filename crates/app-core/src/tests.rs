//! Unit tests for the engine and the pure state module.

use std::sync::{Arc, Mutex};
use std::time::Duration;

use super::*;

/// Mock observer that records every snapshot it receives.
#[derive(Clone, Default)]
struct RecordingObserver {
    received: Arc<Mutex<Vec<SessionSnapshot>>>,
}

impl RecordingObserver {
    /// Returns a copy of every snapshot received so far, oldest first.
    fn snapshots(&self) -> Vec<SessionSnapshot> {
        self.received.lock().expect("observer lock").clone()
    }

    /// Returns the most recent snapshot, panicking if none was received.
    fn last(&self) -> SessionSnapshot {
        self.snapshots()
            .last()
            .cloned()
            .expect("at least one snapshot")
    }
}

impl StateObserver for RecordingObserver {
    fn on_state_changed(&self, snapshot: SessionSnapshot) {
        self.received.lock().expect("observer lock").push(snapshot);
    }
}

/// Creates an engine with a recording observer already attached.
fn engine_with_observer(user_id: &str) -> (AppEngine, RecordingObserver) {
    let engine = AppEngine::new(user_id.to_owned());
    let observer = RecordingObserver::default();
    engine.set_observer(Box::new(observer.clone()));
    (engine, observer)
}

#[tokio::test]
async fn connect_marks_session_connected() {
    let engine = AppEngine::new("alice".to_owned());

    let snapshot = engine.connect().await.expect("connect succeeds");

    assert_eq!(
        snapshot,
        SessionSnapshot {
            user_id: "alice".to_owned(),
            is_connected: true,
            tick_count: 0,
            status: SessionStatus::Connected,
        }
    );
}

#[tokio::test]
async fn connect_with_empty_user_id_returns_invalid_input() {
    for user_id in ["", "   "] {
        let (engine, observer) = engine_with_observer(user_id);

        let result = engine.connect().await;

        assert!(
            matches!(result, Err(CoreError::InvalidInput { .. })),
            "expected InvalidInput for {user_id:?}, got {result:?}"
        );
        // Only the initial push from set_observer; the failed connect must
        // neither notify nor change state.
        assert_eq!(observer.snapshots().len(), 1);
        assert!(!observer.last().is_connected);
    }
}

#[tokio::test]
async fn set_observer_pushes_current_snapshot_immediately() {
    let (_engine, observer) = engine_with_observer("alice");

    assert_eq!(
        observer.snapshots(),
        vec![state::initial("alice".to_owned())]
    );
}

#[tokio::test]
async fn connect_notifies_observer() {
    let (engine, observer) = engine_with_observer("alice");

    let snapshot = engine.connect().await.expect("connect succeeds");

    assert_eq!(observer.snapshots().len(), 2);
    assert_eq!(observer.last(), snapshot);
}

#[tokio::test(start_paused = true)]
async fn heartbeat_pushes_incrementing_ticks_every_interval() {
    let (engine, observer) = engine_with_observer("alice");
    engine.connect().await.expect("connect succeeds");

    // Paused clock: sleeping auto-advances virtual time deterministically.
    tokio::time::sleep(HEARTBEAT_INTERVAL * 3 + Duration::from_millis(100)).await;

    let ticks: Vec<u64> = observer
        .snapshots()
        .iter()
        .skip(2) // initial push + connect push
        .map(|s| s.tick_count)
        .collect();
    assert_eq!(ticks, vec![1, 2, 3]);
    assert!(observer.last().is_connected);
}

#[tokio::test(start_paused = true)]
async fn disconnect_stops_heartbeat_and_notifies() {
    let (engine, observer) = engine_with_observer("alice");
    engine.connect().await.expect("connect succeeds");
    tokio::time::sleep(HEARTBEAT_INTERVAL + Duration::from_millis(100)).await;

    engine.disconnect().await;
    let count_after_disconnect = observer.snapshots().len();
    tokio::time::sleep(HEARTBEAT_INTERVAL * 3).await;

    let last = observer.last();
    assert!(!last.is_connected);
    assert_eq!(last.status, SessionStatus::Disconnected);
    assert_eq!(last.tick_count, 1, "final tick count is preserved");
    assert_eq!(
        observer.snapshots().len(),
        count_after_disconnect,
        "no heartbeats after disconnect"
    );
}

#[tokio::test(start_paused = true)]
async fn reconnect_resets_tick_count_and_runs_single_heartbeat() {
    let (engine, observer) = engine_with_observer("alice");
    engine.connect().await.expect("first connect");
    tokio::time::sleep(HEARTBEAT_INTERVAL * 2 + Duration::from_millis(100)).await;

    let snapshot = engine.connect().await.expect("second connect");
    assert_eq!(snapshot.tick_count, 0);
    let before = observer.snapshots().len();
    tokio::time::sleep(HEARTBEAT_INTERVAL + Duration::from_millis(100)).await;

    // Exactly one new heartbeat proves the old loop was stopped.
    assert_eq!(observer.snapshots().len(), before + 1);
    assert_eq!(observer.last().tick_count, 1);
}

#[tokio::test(start_paused = true)]
async fn clear_observer_stops_notifications() {
    let (engine, observer) = engine_with_observer("alice");
    engine.connect().await.expect("connect succeeds");

    engine.clear_observer();
    let count = observer.snapshots().len();
    tokio::time::sleep(HEARTBEAT_INTERVAL * 2 + Duration::from_millis(100)).await;
    engine.disconnect().await;

    assert_eq!(observer.snapshots().len(), count);
}

#[tokio::test(start_paused = true)]
async fn dropping_engine_releases_observer() {
    let (engine, observer) = engine_with_observer("alice");
    engine.connect().await.expect("connect succeeds");

    drop(engine);
    // Let the aborted heartbeat task be reaped by the runtime.
    tokio::time::sleep(HEARTBEAT_INTERVAL * 2).await;

    // Only the test's own handle remains once the engine and its task are gone.
    assert_eq!(Arc::strong_count(&observer.received), 1);
}

#[test]
fn tick_is_ignored_when_disconnected() {
    let mut snapshot = state::initial("alice".to_owned());

    assert!(!state::tick(&mut snapshot));
    assert_eq!(snapshot.tick_count, 0);
}

#[test]
fn disconnect_preserves_tick_count() {
    let mut snapshot = state::initial("alice".to_owned());
    state::connect(&mut snapshot).expect("valid user");
    state::tick(&mut snapshot);

    state::disconnect(&mut snapshot);

    assert_eq!(snapshot.tick_count, 1);
    assert!(!snapshot.is_connected);
}

#[test]
fn initial_snapshot_is_idle() {
    let snapshot = state::initial("alice".to_owned());

    assert_eq!(snapshot.status, SessionStatus::Idle);
    assert!(!snapshot.is_connected);
}

#[test]
fn connect_sets_connected_status_and_disconnect_sets_disconnected() {
    let mut snapshot = state::initial("alice".to_owned());

    state::connect(&mut snapshot).expect("valid user");
    assert_eq!(snapshot.status, SessionStatus::Connected);

    state::disconnect(&mut snapshot);
    assert_eq!(snapshot.status, SessionStatus::Disconnected);
}
