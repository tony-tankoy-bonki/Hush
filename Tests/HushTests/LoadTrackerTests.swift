import XCTest
import UIKit
import PhotosUI
@testable import Hush

final class LoadTrackerTests: XCTestCase {
    func testFirstLoadShowsAtOnceUntilFinished() {
        var t = LoadTracker()
        XCTAssertFalse(t.showing)
        XCTAssertFalse(t.start(), "no delay on a first load")
        XCTAssertTrue(t.showing)
        XCTAssertTrue(t.commit(), "keep a fallback timer while it's showing")
        XCTAssertTrue(t.showing, "committed is not yet drawn")
        t.finish()
        XCTAssertFalse(t.showing)
        XCTAssertTrue(t.hasContent)
    }

    func testPageReportHidesItAfterCommit() {
        var t = LoadTracker()
        _ = t.start()
        _ = t.commit()
        t.pageReady()
        XCTAssertFalse(t.showing)
        XCTAssertTrue(t.hasContent)
    }

    func testReportFromTheOldPageDoesNotHideIt() {
        var t = LoadTracker()
        _ = t.start()
        t.pageReady() // the previous document, before the new one commits
        XCTAssertTrue(t.showing)
    }

    func testQuickLoadNeverShowsTheMoon() {
        var t = LoadTracker()
        _ = t.start(); t.finish()
        XCTAssertTrue(t.start(), "later loads wait a moment first")
        XCTAssertFalse(t.showing)
        XCTAssertFalse(t.commit())
        t.delayElapsed() // committed in time: the page is already drawing
        XCTAssertFalse(t.showing)
        t.finish()
        XCTAssertFalse(t.showing)
    }

    func testQuickFinishBeforeDelayNeverShows() {
        var t = LoadTracker()
        _ = t.start(); t.finish()
        _ = t.start()
        t.finish()
        t.delayElapsed()
        XCTAssertFalse(t.showing)
    }

    func testSlowLoadShowsAfterTheDelay() {
        var t = LoadTracker()
        _ = t.start(); t.finish()
        _ = t.start()
        t.delayElapsed()
        XCTAssertTrue(t.showing)
        XCTAssertTrue(t.commit())
        t.graceElapsed()
        XCTAssertFalse(t.showing, "a committed page is not covered for long")
    }

    func testGraceDoesNothingBeforeCommit() {
        var t = LoadTracker()
        _ = t.start()
        t.graceElapsed()
        XCTAssertTrue(t.showing)
    }

    func testFailureHidesIt() {
        var t = LoadTracker()
        _ = t.start()
        t.fail()
        XCTAssertFalse(t.showing)
        XCTAssertFalse(t.hasContent)
        XCTAssertFalse(t.start(), "still nothing on screen: next try shows at once")
        XCTAssertTrue(t.showing)
    }

    func testCrashOrReloadShowsAtOnce() {
        var t = LoadTracker()
        _ = t.start(); t.finish()
        t.contentLost()
        XCTAssertFalse(t.start())
        XCTAssertTrue(t.showing)
        t.finish()
        XCTAssertFalse(t.showing)
    }

    func testInPageReportsWithoutALoadChangeNothing() {
        var t = LoadTracker()
        _ = t.start(); t.finish()
        t.pageReady()
        t.delayElapsed()
        t.graceElapsed()
        XCTAssertFalse(t.showing)
    }

    func testControllerStartsNotLoading() {
        let c = WebController()
        XCTAssertFalse(c.isLoading)
        c.navigationStarted(nil)
        XCTAssertTrue(c.isLoading, "first load of a tab")
        c.pageReported() // not committed yet: still loading
        XCTAssertTrue(c.isLoading)
        c.navigationCommitted(nil)
        c.navigationFinished(nil)
        XCTAssertFalse(c.isLoading)
        c.contentProcessTerminated()
        c.navigationStarted(nil)
        XCTAssertTrue(c.isLoading, "after a crash")
        c.navigationFailed(nil)
        XCTAssertFalse(c.isLoading)
    }

    func testControllerSlowLoadShowsAfterDelay() {
        let c = WebController()
        c.navigationStarted(nil); c.navigationFinished(nil)
        c.navigationStarted(nil)
        XCTAssertFalse(c.isLoading)
        let e = expectation(description: "delay")
        DispatchQueue.main.asyncAfter(deadline: .now() + LoadTracker.delay + 0.15) { e.fulfill() }
        wait(for: [e], timeout: 2)
        XCTAssertTrue(c.isLoading)
        c.navigationFinished(nil)
        XCTAssertFalse(c.isLoading)
    }

    func testMoonBreathesSlowlyWithoutTurningAndRespectsReduceMotion() throws {
        let full = try XCTUnwrap(MoonLoaderView.animation(reduceMotion: false) as? CAAnimationGroup)
        XCTAssertEqual(full.duration, 2.4, accuracy: 0.001)
        XCTAssertEqual(full.repeatCount, .infinity)
        let parts = (full.animations ?? []).compactMap { $0 as? CAKeyframeAnimation }
        XCTAssertEqual(parts.map { $0.keyPath ?? "" }.sorted(), ["opacity", "transform.scale"], "no rotation")
        for a in parts {
            let values = (a.values ?? []).compactMap { ($0 as? NSNumber)?.doubleValue }
            XCTAssertEqual(values.first, values.last, "a seamless loop")
            XCTAssertEqual(values.max(), 1.0)
        }
        let scale = try XCTUnwrap(parts.first { $0.keyPath == "transform.scale" })
        let smallest = (scale.values ?? []).compactMap { ($0 as? NSNumber)?.doubleValue }.min() ?? 0
        XCTAssertGreaterThanOrEqual(smallest, 0.9, "a gentle breath, not a shrink")
        let opacity = try XCTUnwrap(parts.first { $0.keyPath == "opacity" })
        XCTAssertEqual((opacity.values ?? []).compactMap { ($0 as? NSNumber)?.doubleValue }.min() ?? 0, 0.55, accuracy: 0.001)

        let calm = try XCTUnwrap(MoonLoaderView.animation(reduceMotion: true) as? CAAnimationGroup)
        let calmParts = (calm.animations ?? []).compactMap { $0 as? CAKeyframeAnimation }
        XCTAssertEqual(calmParts.map { $0.keyPath ?? "" }, ["opacity"], "Reduce Motion: no change in size")
        let calmMin = (calmParts.first?.values ?? []).compactMap { ($0 as? NSNumber)?.doubleValue }.min() ?? 0
        XCTAssertGreaterThan(calmMin, 0.55, "gentler than the full pulse")
        XCTAssertNotNil(MoonLoaderView.moonImage(pointSize: MoonLoader().size))
    }

    func testQuietRefreshKeepsTheOldPageWithoutTheMoon() {
        var t = LoadTracker()
        _ = t.start(); t.finish()
        t.startQuietly()
        XCTAssertFalse(t.showing, "the old page stays on screen")
        t.delayElapsed()
        XCTAssertFalse(t.showing, "and the moon never comes")
        XCTAssertFalse(t.commit())
        t.finish()
        XCTAssertFalse(t.showing)
        XCTAssertTrue(t.hasContent)
    }

    func testQuietRefreshWithNothingOnScreenShowsTheMoon() {
        var t = LoadTracker()
        t.startQuietly()
        XCTAssertTrue(t.showing)
        t.finish()
        XCTAssertFalse(t.showing)
    }

    func testInstagramStartUpLogoKeepsTheMoonPastDidFinish() {
        var t = LoadTracker()
        _ = t.start()
        _ = t.commit()
        t.splashShowing()
        XCTAssertTrue(t.finish(), "waits for the start-up logo to go")
        XCTAssertTrue(t.showing)
        t.pageReady()
        XCTAssertFalse(t.showing, "the real page is there")
        XCTAssertTrue(t.hasContent)
    }

    func testStartUpLogoWaitIsCapped() {
        var t = LoadTracker()
        _ = t.start()
        _ = t.commit()
        t.splashShowing()
        XCTAssertTrue(t.finish())
        t.splashGraceElapsed()
        XCTAssertFalse(t.showing)
    }

    func testNoLogoFinishesAsBefore() {
        var t = LoadTracker()
        _ = t.start()
        XCTAssertFalse(t.finish())
        XCTAssertFalse(t.showing)
    }

    func testPickerFilterFollowsAccept() {
        XCTAssertEqual(NativePhotoPicker.filter(accept: "image/jpeg,image/png"), .images)
        XCTAssertEqual(NativePhotoPicker.filter(accept: "video/mp4,video/quicktime"), .videos)
    }

    func testOfflineErrorsShowTheOfflineScreen() {
        XCTAssertTrue(WebController.isOffline(NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)))
        XCTAssertTrue(WebController.isOffline(NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)))
        XCTAssertFalse(WebController.isOffline(NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)))
        XCTAssertFalse(WebController.isOffline(NSError(domain: "WebKitErrorDomain", code: 102)))
    }
}
