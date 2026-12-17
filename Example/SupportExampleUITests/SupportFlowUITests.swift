import XCTest

/// Opens support full screen with a provider that fails: the error state, its retry and the X.
final class SupportFlowUITests: XCTestCase {

    func testOpensFullScreenShowsTheErrorAndCloses() {
        let app = XCUIApplication()
        app.launchEnvironment["SUPPORT_EXAMPLE_FAIL"] = "1"
        app.launch()

        let row = app.buttons["support.row"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()

        XCTAssertTrue(app.staticTexts["support.error"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["support.retry"].exists)
        XCTAssertFalse(row.isHittable, "support covers the whole screen")

        app.buttons["support.close"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.isHittable)
    }

    func testRetryTriesAgain() {
        let app = XCUIApplication()
        app.launchEnvironment["SUPPORT_EXAMPLE_FAIL"] = "1"
        app.launch()
        app.buttons["example.open"].tap()
        let retry = app.buttons["support.retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.tap()
        XCTAssertTrue(app.buttons["support.retry"].waitForExistence(timeout: 5))
    }
}
