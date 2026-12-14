package com.example.myapp

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp

/**
 * About destination: app description and version.
 *
 * @param onClose pops this destination off the back stack. System back and
 *   predictive back do the same through [androidx.navigation3.ui.NavDisplay].
 */
@Composable
fun AboutScreen(onClose: () -> Unit) {
    Scaffold { padding ->
        Column(
            modifier = Modifier.fillMaxSize().padding(padding).padding(24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Text(
                stringResource(R.string.about_title),
                style = MaterialTheme.typography.headlineMedium,
                modifier = Modifier.testTag("aboutTitle").semantics { heading() },
            )
            Text(stringResource(R.string.about_body), style = MaterialTheme.typography.bodyLarge)
            Text(
                stringResource(R.string.about_version, BuildConfig.VERSION_NAME),
                style = MaterialTheme.typography.bodyMedium,
                modifier = Modifier.testTag("aboutVersion"),
            )
            TextButton(onClick = onClose, modifier = Modifier.testTag("closeAboutButton")) {
                Text(stringResource(R.string.action_close))
            }
        }
    }
}

/** Shown in the empty detail pane on wide windows until a detail is opened. */
@Composable
fun DetailPlaceholder() {
    Box(Modifier.fillMaxSize().padding(24.dp), contentAlignment = Alignment.Center) {
        Text(
            stringResource(R.string.detail_placeholder),
            style = MaterialTheme.typography.bodyLarge,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
            modifier = Modifier.testTag("detailPlaceholder"),
        )
    }
}
