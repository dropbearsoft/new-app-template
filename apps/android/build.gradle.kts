// Top-level build file: plugin versions only (see gradle/libs.versions.toml).
// No `org.jetbrains.kotlin.android`: AGP 9 compiles Kotlin itself and errors
// if that plugin is applied.
plugins {
    alias(libs.plugins.android.application) apply false
    alias(libs.plugins.kotlin.compose) apply false
    alias(libs.plugins.kotlin.serialization) apply false
}
