import XCTest

final class LaunchPerformanceUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    @MainActor
    func testColdLaunchReachesTheWelcomeScreen() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetState"]

        measure(metrics: [XCTApplicationLaunchMetric()]) {
            app.launch()
            app.terminate()
        }

        app.launch()
        XCTAssertTrue(app.buttons["Rozpocznij"].waitForExistence(timeout: 10))
    }
}
