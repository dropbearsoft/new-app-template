package com.example.myapp

import org.junit.Assert.assertEquals
import org.junit.Test

/** Proves the demo identity exists only in debug builds (run for both variants). */
class BuildConfigTest {
    @Test
    fun demoUserIdIsDebugOnly() {
        val expected = if (BuildConfig.DEBUG) "demo-user" else ""
        assertEquals(expected, BuildConfig.DEMO_USER_ID)
    }
}
