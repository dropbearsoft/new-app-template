import XCTest

/// End-to-end flow against the real Rust core: connect, observe heartbeats,
/// disconnect.
final class MyAppUITests: XCTestCase {
    /// Stop at the first failure; later steps depend on earlier ones.
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testConnectReceivesHeartbeatsThenDisconnects() {
        let app = XCUIApplication()
        app.launch()

        let connect = app.buttons["connectButton"]
        let disconnect = app.buttons["disconnectButton"]
        XCTAssertTrue(connect.waitForExistence(timeout: 10))
        XCTAssertTrue(connect.isEnabled)
        XCTAssertFalse(disconnect.isEnabled)

        connect.tap()
        XCTAssertTrue(waitUntil(disconnect, isEnabled: true))
        XCTAssertFalse(connect.isEnabled)

        // The heartbeat ticks every 2 s; within 6 s the count must pass 0.
        let ticks = app.descendants(matching: .any)["tickCount"].firstMatch
        let ticked = NSPredicate(format: "label MATCHES %@ OR value MATCHES %@", ".*[1-9].*", ".*[1-9].*")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: ticked, evaluatedWith: ticks)], timeout: 6), .completed)

        disconnect.tap()
        XCTAssertTrue(waitUntil(connect, isEnabled: true))
        XCTAssertFalse(disconnect.isEnabled)
    }

    /// Waits up to 5 s for `element.isEnabled` to equal `isEnabled`.
    @MainActor
    private func waitUntil(_ element: XCUIElement, isEnabled: Bool) -> Bool {
        let predicate = NSPredicate(format: "isEnabled == %@", NSNumber(value: isEnabled))
        return XCTWaiter.wait(for: [expectation(for: predicate, evaluatedWith: element)], timeout: 5) == .completed
    }
}
