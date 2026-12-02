//! Pure domain logic for a session.
//!
//! Everything here is synchronous, deterministic and free of FFI, locking and
//! async concerns, so it can be unit-tested directly and reused by any shell.

use crate::{CoreError, SessionSnapshot, SessionStatus};

/// Builds the snapshot for a freshly created, not-yet-connected engine.
pub(crate) fn initial(user_id: String) -> SessionSnapshot {
    SessionSnapshot {
        user_id,
        is_connected: false,
        tick_count: 0,
        status: SessionStatus::Idle,
    }
}

/// Checks that `user_id` contains at least one non-whitespace character.
///
/// # Errors
/// Returns [`CoreError::InvalidInput`] when the id is empty or blank.
pub(crate) fn validate_user_id(user_id: &str) -> Result<(), CoreError> {
    if user_id.trim().is_empty() {
        return Err(CoreError::InvalidInput {
            reason: "user_id must not be empty".to_owned(),
        });
    }
    Ok(())
}

/// Validates the session and transitions it into the connected state.
///
/// Resets `tick_count` so each connection starts counting from zero.
///
/// # Errors
/// Returns [`CoreError::InvalidInput`] when the session's `user_id` is blank;
/// the snapshot is left untouched in that case.
pub(crate) fn connect(snapshot: &mut SessionSnapshot) -> Result<(), CoreError> {
    validate_user_id(&snapshot.user_id)?;
    snapshot.is_connected = true;
    snapshot.tick_count = 0;
    snapshot.status = SessionStatus::Connected;
    Ok(())
}

/// Records one heartbeat. Returns `false` (and changes nothing) when the
/// session is not connected, so a late heartbeat can never resurrect it.
pub(crate) fn tick(snapshot: &mut SessionSnapshot) -> bool {
    if !snapshot.is_connected {
        return false;
    }
    // Saturating: a u64 tick counter will never realistically overflow, but
    // wrapping back to zero would be a silent logic error if it ever did.
    snapshot.tick_count = snapshot.tick_count.saturating_add(1);
    true
}

/// Transitions the session into the disconnected state, keeping the final
/// `tick_count` so the UI can still show how long the session lasted.
pub(crate) fn disconnect(snapshot: &mut SessionSnapshot) {
    snapshot.is_connected = false;
    snapshot.status = SessionStatus::Disconnected;
}
