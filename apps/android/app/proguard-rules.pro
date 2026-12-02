# JNA (used by UniFFI-generated Kotlin bindings) relies on reflection.
-dontwarn java.awt.*
-keep class com.sun.jna.** { *; }
-keep class * implements com.sun.jna.** { *; }

# UniFFI-generated bindings: structures/callbacks are accessed reflectively by JNA.
-keep class uniffi.app_core.** { *; }
