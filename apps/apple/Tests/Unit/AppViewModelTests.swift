import AppCore
import Foundation
import Testing
@testable import MyApp_macOS

/// Error that is not a `CoreError`, to exercise the unexpected-error path.
private struct UnexpectedError: Error {}

@MainActor
@Suite("AppViewModel")
struct AppViewModelTests {
    @Test func startPushesCurrentSnapshot() async {
        let engine = FakeEngine(userId: "alice")
        let viewModel = AppViewModel(engine: engine, userId: "alice")

        viewModel.start()
        await drainMainQueue()

        #expect(viewModel.snapshot.status == .idle)
        #expect(viewModel.snapshot.userId == "alice")
    }

    @Test func startIsIdempotentAndStopClearsObserver() {
        let engine = FakeEngine()
        let viewModel = AppViewModel(engine: engine, userId: "tester")

        viewModel.start()
        viewModel.start()
        viewModel.stop()

        #expect(engine.setObserverCount == 1)
        #expect(engine.clearObserverCount == 1)
        #expect(!engine.hasObserver)
    }

    @Test func connectAndDisconnectUpdateSnapshot() async {
        let engine = FakeEngine()
        let viewModel = AppViewModel(engine: engine, userId: "tester")
        viewModel.start()

        await viewModel.connect()
        await drainMainQueue()
        #expect(viewModel.snapshot.status == .connected)
        #expect(viewModel.snapshot.isConnected)
        #expect(!viewModel.isBusy)
        #expect(viewModel.errorMessage == nil)

        await viewModel.disconnect()
        await drainMainQueue()
        #expect(viewModel.snapshot.status == .disconnected)
        #expect(!viewModel.snapshot.isConnected)
    }

    @Test(arguments: [
        CoreError.InvalidInput(reason: "blank") as any Error,
        UnexpectedError() as any Error,
    ])
    func connectFailureShowsGenericError(error: any Error) async {
        let engine = FakeEngine()
        engine.failConnect(with: error)
        let viewModel = AppViewModel(engine: engine, userId: "tester")
        viewModel.start()

        await viewModel.connect()
        await drainMainQueue()

        #expect(viewModel.errorMessage != nil)
        #expect(!viewModel.isBusy)
        #expect(!viewModel.snapshot.isConnected)
    }

    @Test func successfulActionClearsPreviousError() async {
        let engine = FakeEngine()
        engine.failConnect(with: UnexpectedError())
        let viewModel = AppViewModel(engine: engine, userId: "tester")

        await viewModel.connect()
        #expect(viewModel.errorMessage != nil)

        await viewModel.disconnect()
        #expect(viewModel.errorMessage == nil)
    }
}

@Suite("Presentation and configuration")
struct PresentationTests {
    @Test func everyStatusHasADistinctLabel() {
        let labels = [SessionStatus.idle, .connected, .disconnected]
            .map { String(localized: $0.localizedLabel) }

        #expect(Set(labels).count == 3)
        #expect(labels.allSatisfy { !$0.isEmpty })
    }

    @Test func demoUserIdIsDebugOnly() {
        #if DEBUG
        #expect(AppConfiguration.demoUserId == "demo-user")
        #else
        #expect(AppConfiguration.demoUserId.isEmpty)
        #endif
    }
}
