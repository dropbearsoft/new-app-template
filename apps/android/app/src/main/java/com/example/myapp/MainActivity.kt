package com.example.myapp

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import org.koin.androidx.compose.koinViewModel

/** Single activity hosting the Compose UI. */
class MainActivity : ComponentActivity() {

    /** Sets up edge-to-edge Compose content with light/dark Material 3 theming. */
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            MaterialTheme(colorScheme = if (isSystemInDarkTheme()) darkColorScheme() else lightColorScheme()) {
                // Activity-scoped ViewModel from Koin; survives configuration
                // changes and is shared by every Navigation 3 destination.
                AppNavigation(koinViewModel<AppViewModel>())
            }
        }
    }
}
