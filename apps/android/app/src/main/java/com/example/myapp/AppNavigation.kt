package com.example.myapp

import androidx.compose.material3.adaptive.ExperimentalMaterial3AdaptiveApi
import androidx.compose.material3.adaptive.navigation3.ListDetailSceneStrategy
import androidx.compose.material3.adaptive.navigation3.rememberListDetailSceneStrategy
import androidx.compose.runtime.Composable
import androidx.lifecycle.viewmodel.navigation3.rememberViewModelStoreNavEntryDecorator
import androidx.navigation3.runtime.NavKey
import androidx.navigation3.runtime.entryProvider
import androidx.navigation3.runtime.rememberNavBackStack
import androidx.navigation3.runtime.rememberSaveableStateHolderNavEntryDecorator
import androidx.navigation3.ui.NavDisplay
import kotlinx.serialization.Serializable

// Navigation 3 destinations. They are @Serializable so rememberNavBackStack
// can save the back stack across configuration changes and process death.

/** Home: session status and controls (the list pane on wide windows). */
@Serializable
data object HomeRoute : NavKey

/** About: app information (the detail pane on wide windows). */
@Serializable
data object AboutRoute : NavKey

/**
 * Navigation 3 host. The app owns the back stack as plain state; [NavDisplay]
 * renders it, and the Material 3 Adaptive [ListDetailSceneStrategy] shows Home
 * and About side by side on wide windows (tablets, unfolded foldables) or one
 * at a time on phones, falling back to a single-pane scene automatically.
 *
 * @param viewModel the activity-scoped session ViewModel. It is resolved
 *   outside [NavDisplay] on purpose: the ViewModel-store decorator gives each
 *   entry its own scope, and the session must outlive any single destination.
 */
// opt-in: ListDetailSceneStrategy is still experimental in adaptive-navigation3 1.3.
@OptIn(ExperimentalMaterial3AdaptiveApi::class)
@Composable
fun AppNavigation(viewModel: AppViewModel) {
    val backStack = rememberNavBackStack(HomeRoute)
    NavDisplay(
        backStack = backStack,
        onBack = { backStack.removeLastOrNull() },
        entryDecorators = listOf(
            rememberSaveableStateHolderNavEntryDecorator(),
            rememberViewModelStoreNavEntryDecorator(),
        ),
        sceneStrategies = listOf(rememberListDetailSceneStrategy()),
        entryProvider = entryProvider {
            entry<HomeRoute>(
                metadata = ListDetailSceneStrategy.listPane(detailPlaceholder = { DetailPlaceholder() }),
            ) {
                MainScreen(
                    viewModel = viewModel,
                    // Guard against stacking duplicate About entries on repeated taps.
                    onOpenAbout = { if (backStack.lastOrNull() != AboutRoute) backStack.add(AboutRoute) },
                )
            }
            entry<AboutRoute>(metadata = ListDetailSceneStrategy.detailPane()) {
                AboutScreen(onClose = { backStack.remove(AboutRoute) })
            }
        },
    )
}
