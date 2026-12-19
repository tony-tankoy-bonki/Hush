import XCTest
import UserNotifications
@testable import Hush

final class NativeFixesTests: XCTestCase {
    /// Very large videos are left out instead of being handed to the page whole.
    func testVideosOverAHundredMegabytesAreLeftOut() {
        XCTAssertEqual(NativePhotoPicker.maxVideoBytes, 100 * 1024 * 1024)
        XCTAssertFalse(NativePhotoPicker.isTooLarge(videoBytes: 20 * 1024 * 1024))
        XCTAssertFalse(NativePhotoPicker.isTooLarge(videoBytes: NativePhotoPicker.maxVideoBytes))
        XCTAssertTrue(NativePhotoPicker.isTooLarge(videoBytes: NativePhotoPicker.maxVideoBytes + 1))
    }

    /// The alerts switch never looks on while iOS has notifications off.
    func testAlertsSwitchGoesOffOnlyWhenIOSDenies() {
        XCTAssertTrue(MessageAlerts.shouldSwitchOff(enabled: true, status: .denied))
        XCTAssertFalse(MessageAlerts.shouldSwitchOff(enabled: false, status: .denied))
        XCTAssertFalse(MessageAlerts.shouldSwitchOff(enabled: true, status: .authorized))
        XCTAssertFalse(MessageAlerts.shouldSwitchOff(enabled: true, status: .notDetermined))
        XCTAssertFalse(MessageAlerts.shouldSwitchOff(enabled: true, status: .provisional))
    }

    /// Search shares one session that keeps no cookies of its own (they're
    /// sent by hand from the web view's sign-in).
    func testSearchSessionIsSharedAndKeepsNoCookies() {
        XCTAssertTrue(AccountSearchClient.session === AccountSearchClient.session)
        let config = AccountSearchClient.session.configuration
        XCTAssertNil(config.httpCookieStorage)
        XCTAssertFalse(config.httpShouldSetCookies)
    }
}
