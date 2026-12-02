package com.example.myapp

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import uniffi.app_core.AppEngineInterface
import uniffi.app_core.SessionSnapshot
import uniffi.app_core.SessionStatus
import uniffi.app_core.StateObserver

/** UI-only state layered on top of the Rust snapshot. */
data class UiState(
    /** Latest snapshot pushed by the Rust core. */
    val snapshot: SessionSnapshot,
    /** True while connect/disconnect is in flight. */
    val isBusy: Boolean = false,
    /** True when the last action failed; the UI shows a generic, localized message. */
    val hasError: Boolean = false,
)

/**
 * Bridges the Rust [AppEngineInterface] to Compose.
 *
 * @param engine the Rust engine (or a fake implementing the generated interface).
 * @param userId shown in the placeholder snapshot until the first push arrives.
 * @param teardownScope outlives this ViewModel; used to finish `disconnect()`
 *   after [onCleared], when `viewModelScope` is already cancelled.
 */
class AppViewModel(
    private val engine: AppEngineInterface,
    userId: String,
    private val teardownScope: CoroutineScope,
) : ViewModel() {

    private val _state = MutableStateFlow(
        UiState(SessionSnapshot(userId = userId, isConnected = false, tickCount = 0uL, status = SessionStatus.IDLE)),
    )

    /** Observable UI state; collect with `collectAsState()`. */
    val state: StateFlow<UiState> = _state.asStateFlow()

    /**
     * Receives pushes on Rust Tokio threads. [MutableStateFlow.update] is
     * thread-safe, so no dispatcher hop is required. Kept as a private object
     * so the ViewModel does not expose `StateObserver` publicly.
     */
    private val observer = object : StateObserver {
        override fun onStateChanged(snapshot: SessionSnapshot) {
            _state.update { it.copy(snapshot = snapshot) }
        }
    }

    init {
        engine.setObserver(observer)
    }

    /** Connects the session; the resulting snapshot arrives via the observer. */
    fun connect() = perform { engine.connect() }

    /** Disconnects the session; the resulting snapshot arrives via the observer. */
    fun disconnect() = perform { engine.disconnect() }

    /** Runs [action] with busy/error bookkeeping on `viewModelScope`. */
    private fun perform(action: suspend () -> Unit) {
        _state.update { it.copy(isBusy = true, hasError = false) }
        viewModelScope.launch {
            val failed = try {
                action()
                false
            } catch (e: CancellationException) {
                throw e // Never swallow cancellation; it must propagate.
            } catch (e: Exception) {
                // Typed CoreException or an unexpected internal error from the
                // bindings: either way the UI shows generic localized text. Details
                // are diagnostics and must not be logged (may hold user data).
                true
            }
            _state.update { it.copy(isBusy = false, hasError = failed) }
        }
    }

    /**
     * Clears the observer first (breaks the Rust -> Kotlin reference), then
     * disconnects and frees the native engine on [teardownScope].
     */
    override fun onCleared() {
        engine.clearObserver()
        teardownScope.launch {
            engine.disconnect()
            // Free the Rust object deterministically; its Drop aborts any task.
            (engine as? AutoCloseable)?.close()
        }
    }
}
