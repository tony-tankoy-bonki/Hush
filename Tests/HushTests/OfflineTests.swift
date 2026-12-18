import XCTest
@testable import Hush

final class OfflineTests: XCTestCase {
    private func err(_ code: Int, domain: String = NSURLErrorDomain) -> NSError {
        NSError(domain: domain, code: code)
    }

    func testConnectivityCodesAreOffline() {
        for code in [NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut,
                     NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorDataNotAllowed,
                     NSURLErrorInternationalRoamingOff] {
            XCTAssertTrue(OfflinePolicy.isConnectivityError(err(code)), "code \(code)")
        }
    }

    func testOtherErrorsAreNotOffline() {
        for code in [NSURLErrorCancelled, NSURLErrorBadURL, NSURLErrorServerCertificateUntrusted,
                     NSURLErrorUnsupportedURL, NSURLErrorBadServerResponse] {
            XCTAssertFalse(OfflinePolicy.isConnectivityError(err(code)), "code \(code)")
        }
        // Same number, different domain: not a network error.
        XCTAssertFalse(OfflinePolicy.isConnectivityError(err(NSURLErrorNotConnectedToInternet, domain: "WebKitErrorDomain")))
    }

    func testCancellationIsDetected() {
        XCTAssertTrue(OfflinePolicy.isCancellation(err(NSURLErrorCancelled)))
        XCTAssertFalse(OfflinePolicy.isCancellation(err(NSURLErrorTimedOut)))
        XCTAssertFalse(OfflinePolicy.isCancellation(err(NSURLErrorCancelled, domain: "WebKitErrorDomain")))
    }

    func testFullWhenNothingIsOnScreen() {
        XCTAssertEqual(OfflinePolicy.style(for: err(NSURLErrorNotConnectedToInternet), hasContent: false, committed: false), .full)
    }

    func testCapsuleWhenAPageIsThere() {
        XCTAssertEqual(OfflinePolicy.style(for: err(NSURLErrorTimedOut), hasContent: true, committed: false), .capsule)
        XCTAssertEqual(OfflinePolicy.style(for: err(NSURLErrorNetworkConnectionLost), hasContent: false, committed: true), .capsule)
    }

    func testNoStyleForCancelledOrNonNetworkErrors() {
        XCTAssertNil(OfflinePolicy.style(for: err(NSURLErrorCancelled), hasContent: false, committed: false))
        XCTAssertNil(OfflinePolicy.style(for: err(NSURLErrorBadURL), hasContent: true, committed: true))
    }

    func testControllerShowsAndClearsOffline() {
        let c = WebController()
        c.navigationFailed(nil, error: err(NSURLErrorCancelled))
        XCTAssertNil(c.offline)
        c.navigationFailed(nil, error: err(NSURLErrorBadURL))
        XCTAssertNil(c.offline)
        c.navigationFailed(nil, error: err(NSURLErrorNotConnectedToInternet))
        XCTAssertEqual(c.offline, .full)
        c.navigationCommitted(nil)
        XCTAssertNil(c.offline)
    }

    func testFullIsNotDowngradedToCapsule() {
        let c = WebController()
        c.navigationFailed(nil, error: err(NSURLErrorTimedOut))
        XCTAssertEqual(c.offline, .full)
        c.navigationFailed(nil, error: err(NSURLErrorTimedOut))
        XCTAssertEqual(c.offline, .full)
        c.clearOffline()
        XCTAssertNil(c.offline)
    }
}
