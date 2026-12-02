package com.example.myapp

import uniffi.app_core.AppEngineInterface
import uniffi.app_core.SessionSnapshot
import uniffi.app_core.SessionStatus
import uniffi.app_core.StateObserver

/**
 * Test double for the generated [AppEngineInterface], so ViewModel tests run
 * on the JVM without the Rust library or its background heartbeat.
 */
class FakeEngine(userId: String = "tester") : AppEngineInterface {
    /** Thrown by [connect] when set. */
    var connectFailure: Exception? = null

    /** Currently registered observer, if any. */
    var observer: StateObserver? = null
        private set

    /** Number of [setObserver] calls. */
    var setObserverCount = 0
        private set

    /** Number of [clearObserver] calls. */
    var clearObserverCount = 0
        private set

    /** Number of [disconnect] calls. */
    var disconnectCount = 0
        private set

    private var snapshot = SessionSnapshot(userId, isConnected = false, tickCount = 0uL, status = SessionStatus.IDLE)

    /** Stores the observer and pushes the current snapshot, like the real engine. */
    override fun setObserver(observer: StateObserver) {
        setObserverCount++
        this.observer = observer
        observer.onStateChanged(snapshot)
    }

    /** Drops the observer. */
    override fun clearObserver() {
        clearObserverCount++
        observer = null
    }

    /** Marks the fake connected and notifies, or throws [connectFailure]. */
    override suspend fun connect(): SessionSnapshot {
        connectFailure?.let { throw it }
        return update(snapshot.copy(isConnected = true, tickCount = 0uL, status = SessionStatus.CONNECTED))
    }

    /** Marks the fake disconnected and notifies. */
    override suspend fun disconnect() {
        disconnectCount++
        update(snapshot.copy(isConnected = false, status = SessionStatus.DISCONNECTED))
    }

    /** Stores [next] and pushes it to the observer. */
    private fun update(next: SessionSnapshot): SessionSnapshot {
        snapshot = next
        observer?.onStateChanged(next)
        return next
    }
}
