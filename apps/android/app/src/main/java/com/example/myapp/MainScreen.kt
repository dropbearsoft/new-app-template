package com.example.myapp

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.adaptive.currentWindowAdaptiveInfoV2
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import uniffi.app_core.SessionSnapshot
import uniffi.app_core.SessionStatus
import androidx.window.core.layout.WindowSizeClass

/**
 * Stateful entry: collects [AppViewModel.state], picks a layout from the
 * Material 3 Adaptive window size class, and forwards events.
 */
@Composable
fun MainScreen(viewModel: AppViewModel) {
    val state by viewModel.state.collectAsState()
    val windowSizeClass = currentWindowAdaptiveInfoV2().windowSizeClass
    val isWide = windowSizeClass.isWidthAtLeastBreakpoint(WindowSizeClass.WIDTH_DP_MEDIUM_LOWER_BOUND)
    MainContent(
        state = state,
        isWide = isWide,
        onConnect = viewModel::connect,
        onDisconnect = viewModel::disconnect,
    )
}

/**
 * Stateless, previewable/testable content.
 *
 * @param isWide true on medium+ widths (tablets, foldables, landscape): the
 *   status card and the controls are laid out side by side instead of stacked.
 */
@Composable
fun MainContent(state: UiState, isWide: Boolean, onConnect: () -> Unit, onDisconnect: () -> Unit) {
    Scaffold { padding ->
        Column(
            modifier = Modifier.fillMaxSize().padding(padding).padding(24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(
                stringResource(R.string.app_name),
                style = MaterialTheme.typography.headlineLarge,
                modifier = Modifier.semantics { heading() },
            )
            if (isWide) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(32.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    StatusCard(state.snapshot, Modifier.widthIn(max = 420.dp))
                    Controls(state, onConnect, onDisconnect)
                }
            } else {
                StatusCard(state.snapshot, Modifier.fillMaxWidth())
                Controls(state, onConnect, onDisconnect)
            }
        }
    }
}

/** Read-only presentation of the Rust snapshot. */
@Composable
private fun StatusCard(snapshot: SessionSnapshot, modifier: Modifier = Modifier) {
    Card(modifier = modifier) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            // Text (not just color) conveys the connection state.
            Text(
                stringResource(if (snapshot.isConnected) R.string.state_connected else R.string.state_disconnected),
                style = MaterialTheme.typography.titleMedium,
                color = if (snapshot.isConnected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.testTag("connectionState").semantics { liveRegion = LiveRegionMode.Polite },
            )
            LabeledValue(stringResource(R.string.label_status), stringResource(snapshot.status.labelRes()), "statusMessage")
            LabeledValue(stringResource(R.string.label_ticks), snapshot.tickCount.toString(), "tickCount")
            LabeledValue(stringResource(R.string.label_user), snapshot.userId, "userId")
        }
    }
}

/**
 * Localized label for a core status. The Rust core sends a typed code, never
 * user-facing copy, so all wording lives in string resources.
 */
@StringRes
internal fun SessionStatus.labelRes(): Int = when (this) {
    SessionStatus.IDLE -> R.string.status_idle
    SessionStatus.CONNECTED -> R.string.status_connected
    SessionStatus.DISCONNECTED -> R.string.status_disconnected
}

/**
 * Error text plus Connect/Disconnect buttons, disabled (with a progress
 * indicator) while an action runs.
 */
@Composable
private fun Controls(state: UiState, onConnect: () -> Unit, onDisconnect: () -> Unit) {
    Column(
        verticalArrangement = Arrangement.spacedBy(16.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        if (state.hasError) {
            Text(
                stringResource(R.string.error_generic),
                color = MaterialTheme.colorScheme.error,
                modifier = Modifier.testTag("errorMessage"),
            )
        }
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            Button(
                onClick = onConnect,
                enabled = !state.isBusy && !state.snapshot.isConnected,
                modifier = Modifier.testTag("connectButton"),
            ) { Text(stringResource(R.string.action_connect)) }
            OutlinedButton(
                onClick = onDisconnect,
                enabled = !state.isBusy && state.snapshot.isConnected,
                modifier = Modifier.testTag("disconnectButton"),
            ) { Text(stringResource(R.string.action_disconnect)) }
        }
        if (state.isBusy) {
            val busyLabel = stringResource(R.string.busy_indicator)
            CircularProgressIndicator(
                modifier = Modifier.size(24.dp).testTag("busyIndicator").semantics { contentDescription = busyLabel },
            )
        }
    }
}

/** One "label: value" row, merged into a single accessibility node. */
@Composable
private fun LabeledValue(label: String, value: String, tag: String) {
    Row(
        modifier = Modifier.fillMaxWidth().testTag(tag).semantics(mergeDescendants = true) {},
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(label, style = MaterialTheme.typography.bodyMedium)
        Text(value, style = MaterialTheme.typography.bodyLarge)
    }
}
