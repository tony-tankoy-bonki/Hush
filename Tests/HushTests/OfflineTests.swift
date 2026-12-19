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
        XCTAssertNil(OfflinePolicy.style(for: err(NSURLErrorServerCertificateUntrusted), hasContent: true, committed: false))
    }

    func testWebKitInterruptionsAreCancellations() {
        XCTAssertTrue(OfflinePolicy.isCancellation(err(102, domain: "WebKitErrorDomain")))
        XCTAssertTrue(OfflinePolicy.isCancellation(err(204, domain: "WebKitErrorDomain")))
        XCTAssertFalse(OfflinePolicy.isCancellation(err(101, domain: "WebKitErrorDomain")))
        XCTAssertNil(OfflinePolicy.style(for: err(102, domain: "WebKitErrorDomain"), hasContent: false, committed: false))
    }

    func testOtherErrorsWithNothingOnScreenShowCouldNotLoad() {
        for e in [err(NSURLErrorSecureConnectionFailed), err(NSURLErrorServerCertificateUntrusted),
                  err(NSURLErrorDNSLookupFailed), err(NSURLErrorBadServerResponse),
                  err(101, domain: "WebKitErrorDomain"), err(1, domain: "WKErrorDomain")] {
            XCTAssertEqual(OfflinePolicy.style(for: e, hasContent: false, committed: false), .failed, "\(e)")
        }
    }

    func testFullScreenStyles() {
        XCTAssertTrue(OfflineStyle.full.isFullScreen)
        XCTAssertTrue(OfflineStyle.failed.isFullScreen)
        XCTAssertTrue(OfflineStyle.crashed.isFullScreen)
        XCTAssertFalse(OfflineStyle.capsule.isFullScreen)
    }

    func testCrashedShowsAndClearsOnCommit() {
        let c = WebController()
        c.showCrashed(url: URL(string: "https://www.instagram.com/"))
        XCTAssertEqual(c.offline, .crashed)
        // A later network error with nothing drawn doesn't turn it into the capsule.
        c.navigationFailed(nil, error: err(NSURLErrorTimedOut))
        XCTAssertNotEqual(c.offline, .capsule)
        c.navigationCommitted(nil)
        XCTAssertNil(c.offline)
    }

    func testUserAgentFollowsTheOSVersion() {
        XCTAssertEqual(HushUserAgent.make(major: 18, minor: 1, patch: 0),
                       "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1")
        XCTAssertTrue(HushUserAgent.make(major: 17, minor: 4, patch: 1).contains("iPhone OS 17_4_1 like Mac OS X"))
        XCTAssertTrue(HushUserAgent.make(major: 17, minor: 4, patch: 1).contains("Version/17.4.1 "))
        // Safari 26 keeps the OS part at 18_6.
        XCTAssertTrue(HushUserAgent.make(major: 26, minor: 2, patch: 0).contains("iPhone OS 18_6 like Mac OS X"))
        XCTAssertTrue(HushUserAgent.make(major: 26, minor: 2, patch: 0).contains("Version/26.2 "))
        XCTAssertEqual(InstagramWebView.userAgent, HushUserAgent.string)
    }

    func testControllerShowsAndClearsOffline() {
        let c = WebController()
        c.navigationFailed(nil, error: err(NSURLErrorCancelled))
        XCTAssertNil(c.offline)
        c.navigationFailed(nil, error: err(102, domain: "WebKitErrorDomain"))
        XCTAssertNil(c.offline)
        c.navigationFailed(nil, error: err(NSURLErrorBadURL))
        XCTAssertEqual(c.offline, .failed, "nothing on screen: never a blank area")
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
