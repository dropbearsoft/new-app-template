/// Build-time configuration read by the composition roots.
enum AppConfiguration {
    /// Placeholder identity used until real authentication exists.
    ///
    /// Debug-only: Release builds get an empty id, which the Rust core rejects
    /// with `CoreError.InvalidInput` on connect, so the demo identity can never
    /// ship. `MyAppTests` asserts this in both configurations.
    static let demoUserId: String = {
        #if DEBUG
        "demo-user"
        #else
        ""
        #endif
    }()
}
