import AppCore
import SwiftUI

/// macOS entry point and composition root.
@main
struct MyAppMacApp: App {
    /// Created once per process: SwiftUI instantiates the `@main` App struct a
    /// single time, so this is not re-run like `@State(initialValue:)` in a view.
    private let viewModel = AppViewModel(
        engine: AppEngine(userId: AppConfiguration.demoUserId),
        userId: AppConfiguration.demoUserId
    )

    var body: some Scene {
        // `Window` (not `WindowGroup`): exactly one window, so the shared
        // ViewModel's start()/stop() lifecycle maps to a single view.
        Window("MyApp", id: "main") {
            ContentView(viewModel: viewModel)
                .frame(minWidth: 420, minHeight: 360)
        }
        .windowResizability(.contentSize)
    }
}
