package com.example.myapp

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import org.koin.core.module.dsl.viewModel
import org.koin.core.qualifier.named
import org.koin.dsl.module
import uniffi.app_core.AppEngine

/** Placeholder until real authentication exists. */
private const val DEMO_USER_ID = "demo-user"

/** Qualifier for the process-lifetime scope used for teardown work. */
val ApplicationScope = named("applicationScope")

/**
 * Koin composition root. All wiring lives here so business logic and
 * ViewModels only see constructor parameters (no service-locator calls).
 */
val appModule = module {
    // Outlives every ViewModel, so work started in onCleared() (after
    // viewModelScope is cancelled) can still finish.
    single<CoroutineScope>(ApplicationScope) { CoroutineScope(SupervisorJob() + Dispatchers.Default) }

    // A fresh engine per ViewModel: the ViewModel closes it in onCleared(),
    // so it must not be a shared singleton.
    viewModel {
        AppViewModel(
            engine = AppEngine(DEMO_USER_ID),
            userId = DEMO_USER_ID,
            teardownScope = get(ApplicationScope),
        )
    }
}
