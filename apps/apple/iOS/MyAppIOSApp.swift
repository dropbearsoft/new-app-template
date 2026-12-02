import AppCore
import SwiftUI

/// iOS entry point and composition root.
@main
struct MyAppIOSApp: App {
    /// Created once per process: SwiftUI instantiates the `@main` App struct a
    /// single time, so this is not re-run like `@State(initialValue:)` in a view.
    private let viewModel = AppViewModel(
        engine: AppEngine(userId: AppConfiguration.demoUserId),
        userId: AppConfiguration.demoUserId
    )

    var body: some Scene {
        // Single scene (UIApplicationSupportsMultipleScenes = false): the
        // shared ViewModel's start()/stop() is tied to this one window.
        WindowGroup {
            ContentView(viewModel: viewModel)
        }
    }
}
