package com.example.myapp

import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import uniffi.app_core.CoreException
import uniffi.app_core.SessionStatus

@OptIn(ExperimentalCoroutinesApi::class)
class AppViewModelTest {
    private val dispatcher = UnconfinedTestDispatcher()

    /** viewModelScope runs on Dispatchers.Main, which the JVM lacks. */
    @Before
    fun setUp() = Dispatchers.setMain(dispatcher)

    /** Restores Dispatchers.Main so tests stay isolated. */
    @After
    fun tearDown() = Dispatchers.resetMain()

    /** Builds a ViewModel whose teardown work runs on [scope]. */
    private fun viewModel(engine: FakeEngine, scope: TestScope) =
        AppViewModel(engine = engine, userId = "tester", teardownScope = scope)

    @Test
    fun initRegistersObserverAndReceivesInitialPush() = runTest(dispatcher) {
        val engine = FakeEngine("alice")

        val vm = viewModel(engine, this)

        assertEquals(1, engine.setObserverCount)
        assertEquals(SessionStatus.IDLE, vm.state.value.snapshot.status)
        assertEquals("alice", vm.state.value.snapshot.userId)
    }

    @Test
    fun connectAndDisconnectUpdateState() = runTest(dispatcher) {
        val vm = viewModel(FakeEngine(), this)

        vm.connect()
        advanceUntilIdle()
        assertEquals(SessionStatus.CONNECTED, vm.state.value.snapshot.status)
        assertFalse(vm.state.value.isBusy)
        assertFalse(vm.state.value.hasError)

        vm.disconnect()
        advanceUntilIdle()
        assertEquals(SessionStatus.DISCONNECTED, vm.state.value.snapshot.status)
    }

    @Test
    fun typedCoreErrorSetsGenericError() = runTest(dispatcher) {
        val engine = FakeEngine().apply { connectFailure = CoreException.InvalidInput("blank") }
        val vm = viewModel(engine, this)

        vm.connect()
        advanceUntilIdle()

        assertTrue(vm.state.value.hasError)
        assertFalse(vm.state.value.isBusy)
        assertFalse(vm.state.value.snapshot.isConnected)
    }

    @Test
    fun unexpectedErrorSetsGenericErrorInsteadOfCrashing() = runTest(dispatcher) {
        val engine = FakeEngine().apply { connectFailure = IllegalStateException("internal") }
        val vm = viewModel(engine, this)

        vm.connect()
        advanceUntilIdle()

        assertTrue(vm.state.value.hasError)
        assertFalse(vm.state.value.isBusy)
    }

    @Test
    fun successfulActionClearsPreviousError() = runTest(dispatcher) {
        val engine = FakeEngine().apply { connectFailure = IllegalStateException("internal") }
        val vm = viewModel(engine, this)
        vm.connect()
        advanceUntilIdle()

        vm.disconnect()
        advanceUntilIdle()

        assertFalse(vm.state.value.hasError)
    }

    @Test
    fun clearingViewModelClearsObserverAndDisconnects() = runTest(dispatcher) {
        val engine = FakeEngine()
        // A real ViewModelStore: clear() runs the genuine onCleared() path.
        val store = ViewModelStore()
        val factory = viewModelFactory { initializer { viewModel(engine, this@runTest) } }
        ViewModelProvider.create(store, factory)[AppViewModel::class]

        store.clear()
        advanceUntilIdle()

        assertEquals(1, engine.clearObserverCount)
        assertNull(engine.observer)
        assertEquals(1, engine.disconnectCount)
    }
}
