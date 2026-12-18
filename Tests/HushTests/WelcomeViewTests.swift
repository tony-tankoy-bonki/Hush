import XCTest
@testable import Hush

final class WelcomeViewTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "HushTests.Welcome"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testShownOnFirstLaunchOnly() {
        XCTAssertTrue(WelcomeView.shouldShow(defaults: defaults, arguments: []))
        WelcomeView.markShown(defaults: defaults)
        XCTAssertFalse(WelcomeView.shouldShow(defaults: defaults, arguments: []))
    }

    func testScreenshotLaunchesSkipIt() {
        for arg in ["--show-settings", "--show-alerts-prompt", "--preview-tabs",
                    "--offline-preview", "--preview-suggestions"] {
            XCTAssertFalse(WelcomeView.shouldShow(defaults: defaults, arguments: ["Hush", arg]), arg)
        }
    }

    func testShowWelcomeArgumentForcesIt() {
        WelcomeView.markShown(defaults: defaults)
        XCTAssertTrue(WelcomeView.shouldShow(defaults: defaults, arguments: ["Hush", "--show-welcome"]))
    }

    /// The alerts prompt uses its own key, so the two never share state.
    func testUsesItsOwnKey() {
        XCTAssertNotEqual(WelcomeView.shownKey, AlertsPromptView.shownKey)
    }
}
