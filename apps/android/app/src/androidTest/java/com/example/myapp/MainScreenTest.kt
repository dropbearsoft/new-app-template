package com.example.myapp

import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** End-to-end flow through MainActivity, Koin and the real Rust core. */
@RunWith(AndroidJUnit4::class)
class MainScreenTest {
    @get:Rule
    val compose = createAndroidComposeRule<MainActivity>()

    @Test
    fun connectReceivesHeartbeatsThenDisconnects() {
        val status = hasTestTag("statusMessage")
        compose.waitUntil(5_000) { compose.onAllNodes(status and hasText("Idle", substring = true)).fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithTag("connectButton").assertIsEnabled()
        compose.onNodeWithTag("disconnectButton").assertIsNotEnabled()

        compose.onNodeWithTag("connectButton").performClick()
        compose.waitUntil(5_000) { compose.onAllNodes(status and hasText("Connected", substring = true)).fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithTag("connectButton").assertIsNotEnabled()

        // The heartbeat ticks every 2 s; within 6 s the count must pass 0.
        val ticked = hasTestTag("tickCount") and hasText("1", substring = true)
        compose.waitUntil(6_000) { compose.onAllNodes(ticked).fetchSemanticsNodes().isNotEmpty() }

        compose.onNodeWithTag("disconnectButton").performClick()
        compose.waitUntil(5_000) { compose.onAllNodes(status and hasText("Disconnected", substring = true)).fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithTag("connectButton").assertIsEnabled()
        compose.onNodeWithTag("userId").assertIsDisplayed()
    }

    @Test
    fun aboutOpensThroughNavigation3AndCloses() {
        val aboutTitle = hasTestTag("aboutTitle")
        compose.onAllNodes(aboutTitle).assertCountEquals(0)

        compose.onNodeWithTag("aboutButton").performClick()
        compose.waitUntil(5_000) { compose.onAllNodes(aboutTitle).fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithTag("aboutVersion").assertIsDisplayed()

        compose.onNodeWithTag("closeAboutButton").performClick()
        compose.waitUntil(5_000) { compose.onAllNodes(aboutTitle).fetchSemanticsNodes().isEmpty() }
        compose.onNodeWithTag("connectButton").assertIsDisplayed()
    }
}
