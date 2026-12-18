import XCTest

/// The native screens on the demo service (in memory, no network): hub, votes, composer, thread,
/// the error state and the fast entry points.
@MainActor
final class SupportFlowUITests: XCTestCase {

    private func launch(failing: Bool = false, banner: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SUPPORT_EXAMPLE_BANNER"] = banner ? "1" : "0"
        if failing { app.launchEnvironment["SUPPORT_EXAMPLE_FAIL"] = "1" }
        if banner { app.launchArguments += ["-SupportKit.shownReplies", "()"] }
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    private func waitFor(_ app: XCUIApplication, _ id: String, timeout: TimeInterval = 5) -> XCUIElement {
        let found = element(app, id)
        XCTAssertTrue(found.waitForExistence(timeout: timeout), "\(id) never showed up")
        return found
    }

    func testTheRowOpensTheHub() {
        let app = launch()
        waitFor(app, "support.row").tap()

        for id in ["support.action.problem", "support.action.idea", "support.action.question",
                   "support.conversation.1042", "support.vote.1"] {
            _ = waitFor(app, id)
        }
        waitFor(app, "support.done").tap()
        XCTAssertTrue(element(app, "support.row").waitForExistence(timeout: 5))
    }

    func testAVoteToggles() {
        let app = launch()
        waitFor(app, "support.row").tap()
        let vote = waitFor(app, "support.vote.1")
        let before = vote.label
        vote.tap()
        let deadline = Date().addingTimeInterval(5)
        while vote.label == before, Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.2)) }
        XCTAssertNotEqual(vote.label, before)
    }

    func testTheIdeaComposerSuggestsSimilarIdeas() {
        let app = launch()
        waitFor(app, "example.idea").tap()
        let field = waitFor(app, "support.composer.text")
        field.tap()
        field.typeText("dark")
        _ = waitFor(app, "support.similar.vote.2")
        waitFor(app, "support.composer.cancel").tap()
        XCTAssertTrue(element(app, "example.idea").waitForExistence(timeout: 5))
    }

    func testTheThreadAsksIfItSolvedIt() {
        let app = launch()
        waitFor(app, "example.thread").tap()
        _ = waitFor(app, "support.thread.text")
        waitFor(app, "support.csat.yes").tap()
        _ = waitFor(app, "support.csat.thanks")
    }

    func testOfflineOffersARetry() {
        let app = launch(failing: true)
        waitFor(app, "support.row").tap()
        let retry = waitFor(app, "support.retry")
        retry.tap()
        XCTAssertTrue(element(app, "support.retry").waitForExistence(timeout: 5))
    }

    func testTheToolbarButtonOpensTheHub() {
        let app = launch()
        waitFor(app, "support.toolbar").tap()
        _ = waitFor(app, "support.action.problem")
    }

    func testPresentWorksFromOutsideSwiftUI() {
        let app = launch()
        waitFor(app, "example.present").tap()
        _ = waitFor(app, "support.composer.text")
    }

    func testAReplyIsAnnouncedAndOpensTheThread() {
        let app = launch(banner: true)
        waitFor(app, "support.banner", timeout: 8).tap()
        _ = waitFor(app, "support.thread.text")
    }
}
