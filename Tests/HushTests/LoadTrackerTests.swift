import XCTest
import UIKit
import PhotosUI
@testable import Hush

final class LoadTrackerTests: XCTestCase {
    /// A tracker past its cold launch hold: later loads are the quick kind.
    private func warmTracker() -> LoadTracker {
        var t = LoadTracker()
        _ = t.start(); _ = t.commit()
        t.minimumShowElapsed(); t.contentReady()
        XCTAssertFalse(t.showing)
        XCTAssertFalse(t.cold)
        return t
    }

    func testColdFirstLoadIsHeldUntilReadyAndTheMinimumTime() {
        var t = LoadTracker()
        XCTAssertFalse(t.showing)
        XCTAssertFalse(t.start(), "no delay on a first load")
        XCTAssertTrue(t.showing)
        XCTAssertTrue(t.held)
        XCTAssertFalse(t.commit(), "no fallback grace for a held load")
        t.finish() // didFinish: Instagram's splash is probably still up
        XCTAssertTrue(t.showing)
        t.pageReady() // hush.js running is not the page being there
        XCTAssertTrue(t.showing)
        t.contentReady() // ready, but not for 1.1s yet
        XCTAssertTrue(t.showing)
        t.minimumShowElapsed()
        XCTAssertFalse(t.showing)
        XCTAssertTrue(t.hasContent)
        XCTAssertFalse(t.held)
    }

    func testColdLoadReadyAfterTheMinimumEndsAtReady() {
        var t = LoadTracker()
        _ = t.start(); _ = t.commit()
        t.minimumShowElapsed()
        XCTAssertTrue(t.showing, "the minimum alone is not enough")
        t.contentReady()
        XCTAssertFalse(t.showing)
    }

    func testColdLoadGivesUpWaitingAfterTheMaximum() {
        var t = LoadTracker()
        _ = t.start(); _ = t.commit()
        t.holdExpired()
        XCTAssertFalse(t.showing)
        XCTAssertTrue(t.hasContent)
    }

    func testColdLoadIgnoresReadyFromTheOldPage() {
        var t = LoadTracker()
        _ = t.start()
        t.contentReady() // before the new document commits
        t.minimumShowElapsed()
        XCTAssertTrue(t.showing)
        _ = t.commit()
        t.contentReady()
        XCTAssertFalse(t.showing)
    }

    func testRedirectDuringTheColdLoadKeepsTheMinimumClock() {
        var t = LoadTracker()
        _ = t.start(); _ = t.commit()
        t.minimumShowElapsed()
        _ = t.start() // a redirect starts another navigation
        XCTAssertTrue(t.held)
        _ = t.commit()
        t.contentReady()
        XCTAssertFalse(t.showing, "the minimum had already passed")
    }

    func testFailureEndsTheHoldAndTheNextTryIsHeldAgain() {
        var t = LoadTracker()
        _ = t.start(); t.fail()
        XCTAssertFalse(t.showing)
        XCTAssertFalse(t.held)
        _ = t.start()
        XCTAssertTrue(t.held, "still cold: nothing has been shown yet")
    }

    func testLaterFirstLoadsOfOtherPagesAreQuick() {
        var t = warmTracker()
        XCTAssertTrue(t.start(), "later loads wait a moment first")
        XCTAssertFalse(t.held)
        t.delayElapsed()
        XCTAssertTrue(t.showing)
        _ = t.commit()
        t.finish()
        XCTAssertFalse(t.showing, "no hold, no minimum")
    }

    func testReloadAfterTheColdLaunchShowsAtOnceButIsNotHeld() {
        var t = warmTracker()
        t.contentLost()
        XCTAssertFalse(t.start())
        XCTAssertTrue(t.showing)
        XCTAssertFalse(t.held)
        t.finish()
        XCTAssertFalse(t.showing)
    }

    func testPageReportHidesAQuickLoadAfterCommit() {
        var t = warmTracker()
        _ = t.start(); t.delayElapsed()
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
        var t = warmTracker()
        XCTAssertTrue(t.start(), "later loads wait a moment first")
        XCTAssertFalse(t.showing)
        XCTAssertFalse(t.commit())
        t.delayElapsed() // committed in time: the page is already drawing
        XCTAssertFalse(t.showing)
        t.finish()
        XCTAssertFalse(t.showing)
    }

    func testQuickFinishBeforeDelayNeverShows() {
        var t = warmTracker()
        _ = t.start()
        t.finish()
        t.delayElapsed()
        XCTAssertFalse(t.showing)
    }

    func testSlowLoadShowsAfterTheDelay() {
        var t = warmTracker()
        _ = t.start()
        t.delayElapsed()
        XCTAssertTrue(t.showing)
        XCTAssertTrue(t.commit())
        t.graceElapsed()
        XCTAssertFalse(t.showing, "a committed page is not covered for long")
    }

    func testGraceDoesNothingBeforeCommit() {
        var t = warmTracker()
        _ = t.start()
        t.delayElapsed()
        XCTAssertTrue(t.showing)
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
        var t = warmTracker()
        t.contentLost()
        XCTAssertFalse(t.start())
        XCTAssertTrue(t.showing)
        t.finish()
        XCTAssertFalse(t.showing)
    }

    // tony's phone (18 Dec): pulling to refresh flashed Instagram's splash
    // and "You're all caught up". A refresh is held like a cold launch.
    func testRefreshIsHeldUntilThePostsAreBack() {
        var t = warmTracker()
        t.refreshing()
        XCTAssertFalse(t.start(), "the moon at once")
        XCTAssertTrue(t.showing)
        XCTAssertTrue(t.held)
        _ = t.commit()
        t.finish()
        t.pageReady()
        XCTAssertTrue(t.showing, "splash and grey boxes stay covered")
        t.minimumShowElapsed()
        XCTAssertTrue(t.showing, "still no posts")
        t.contentReady()
        XCTAssertFalse(t.showing)
        XCTAssertFalse(t.cold)
    }

    func testInPageReportsWithoutALoadChangeNothing() {
        var t = warmTracker()
        t.pageReady()
        t.contentReady()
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
        c.pageReported()
        XCTAssertTrue(c.isLoading, "held at cold launch: didFinish and state reports are not enough")
        c.pageIsReady() // ready, but the 1.1s minimum has not passed
        XCTAssertTrue(c.isLoading)
        let e = expectation(description: "minimum")
        DispatchQueue.main.asyncAfter(deadline: .now() + LoadTracker.minimumShow + 0.15) { e.fulfill() }
        wait(for: [e], timeout: 3)
        XCTAssertFalse(c.isLoading)
        c.contentProcessTerminated()
        c.navigationStarted(nil)
        XCTAssertTrue(c.isLoading, "after a crash")
        c.navigationFailed(nil)
        XCTAssertFalse(c.isLoading)
    }

    func testControllerSlowLoadShowsAfterDelay() {
        let c = WebController()
        c.holdMax = 0.05 // the cold load gives up waiting at once
        c.navigationStarted(nil); c.navigationFinished(nil)
        let hold = expectation(description: "hold over")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { hold.fulfill() }
        wait(for: [hold], timeout: 2)
        XCTAssertFalse(c.isLoading)
        c.navigationStarted(nil)
        XCTAssertFalse(c.isLoading)
        let e = expectation(description: "delay")
        DispatchQueue.main.asyncAfter(deadline: .now() + LoadTracker.delay + 0.15) { e.fulfill() }
        wait(for: [e], timeout: 2)
        XCTAssertTrue(c.isLoading)
        c.navigationFinished(nil)
        XCTAssertFalse(c.isLoading)
    }

    func testMoonTurnsIntoADotAndBackAndRespectsReduceMotion() throws {
        // tony picked "moon turns to a dot" (19 Dec).
        let full = try XCTUnwrap(MoonLoaderView.animation(reduceMotion: false) as? CAAnimationGroup)
        XCTAssertEqual(full.duration, MoonLoaderView.cycle, accuracy: 0.001)
        XCTAssertEqual(full.repeatCount, .infinity)
        let parts = (full.animations ?? []).compactMap { $0 as? CAKeyframeAnimation }
        XCTAssertEqual(parts.map { $0.keyPath ?? "" }.sorted(), ["transform.rotation.z", "transform.scale"])
        let scale = try XCTUnwrap(parts.first { $0.keyPath == "transform.scale" })
        let sizes = (scale.values ?? []).compactMap { ($0 as? NSNumber)?.doubleValue }
        XCTAssertEqual(sizes.first, 1.0)
        XCTAssertEqual(sizes.last, 1.0, "a seamless loop")
        XCTAssertEqual(sizes.min() ?? 1, MoonLoaderView.dotScale, accuracy: 0.001, "shrinks to a dot")
        let turn = try XCTUnwrap(parts.first { $0.keyPath == "transform.rotation.z" })
        let angles = (turn.values ?? []).compactMap { ($0 as? NSNumber)?.doubleValue }
        XCTAssertEqual((angles.last ?? 0) - (angles.first ?? 0), 2 * Double.pi, accuracy: 0.001, "one whole turn, so the loop has no jump")

        let fill = try XCTUnwrap(MoonLoaderView.maskAnimation(diameter: 42, reduceMotion: false) as? CAKeyframeAnimation)
        XCTAssertEqual(fill.keyPath, "path")
        XCTAssertEqual(fill.duration, MoonLoaderView.cycle, accuracy: 0.001, "in step with the shrink")
        XCTAssertEqual(fill.values?.count, 3)

        let calm = try XCTUnwrap(MoonLoaderView.animation(reduceMotion: true) as? CAAnimationGroup)
        let calmParts = (calm.animations ?? []).compactMap { $0 as? CAKeyframeAnimation }
        XCTAssertEqual(calmParts.map { $0.keyPath ?? "" }, ["opacity"], "Reduce Motion: no turning, no change in size")
        XCTAssertNil(MoonLoaderView.maskAnimation(diameter: 42, reduceMotion: true), "Reduce Motion: the crescent keeps its shape")
        XCTAssertNotNil(MoonLoaderView.discImage(diameter: 42))
        XCTAssertNotNil(MoonLoaderView.discImage(diameter: 42, dark: true), "lighter moon for dark mode")
        XCTAssertNotNil(MoonLoaderView.moonImage(pointSize: 56))
    }

    func testQuietRefreshKeepsTheOldPageWithoutTheMoon() {
        var t = warmTracker()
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
        XCTAssertTrue(t.held, "first thing on screen at cold launch")
        t.holdExpired()
        XCTAssertFalse(t.showing)
    }


    func testPickerFilterFollowsAccept() {
        XCTAssertEqual(NativePhotoPicker.filter(accept: "image/jpeg,image/png"), .images)
        XCTAssertEqual(NativePhotoPicker.filter(accept: "video/mp4,video/quicktime"), .videos)
    }

}
