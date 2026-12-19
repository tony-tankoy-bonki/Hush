import XCTest
import UIKit
@testable import Hush

/// The moon pull to refresh ("F · Drop and land", tony's pick on 19 Dec).
final class MoonRefreshTests: XCTestCase {
    func testMoonGrowsWithThePullAndIsFullAtTheLine() {
        let start = MoonPull.scale(pull: 0, velocity: 0, reduceMotion: false)
        let full = MoonPull.scale(pull: MoonRefreshControl.fullPull, velocity: 0, reduceMotion: false)
        XCTAssertEqual(start.width, 0.55, accuracy: 0.001)
        XCTAssertEqual(full.width, 1, accuracy: 0.001)
        XCTAssertEqual(full.height, 1, accuracy: 0.001)
        XCTAssertEqual(MoonPull.opacity(pull: 0), 0)
        XCTAssertEqual(MoonPull.opacity(pull: MoonRefreshControl.fullPull), 1)
    }

    func testFastPullStretchesTallerAndNarrowerButCapped() {
        let slow = MoonPull.scale(pull: 60, velocity: 0, reduceMotion: false)
        let fast = MoonPull.scale(pull: 60, velocity: 1200, reduceMotion: false)
        XCTAssertGreaterThan(fast.height, slow.height)
        XCTAssertLessThan(fast.width, slow.width)
        let wild = MoonPull.scale(pull: 400, velocity: 50_000, reduceMotion: false)
        XCTAssertLessThanOrEqual(wild.height, 1.42 + 0.001)
        XCTAssertGreaterThan(wild.width, 0.7)
    }

    func testReduceMotionNeverStretches() {
        let s = MoonPull.scale(pull: 200, velocity: 3000, reduceMotion: true)
        XCTAssertEqual(s, CGSize(width: 1, height: 1))
    }

    func testTapsGetFirmerWithPullAndSpeedButStayInRange() {
        let light = MoonPull.tickStrength(pull: 10, velocity: 0)
        let further = MoonPull.tickStrength(pull: 80, velocity: 0)
        let faster = MoonPull.tickStrength(pull: 80, velocity: 1000)
        XCTAssertLessThan(light, further)
        XCTAssertLessThan(further, faster)
        XCTAssertGreaterThan(light, 0)
        XCTAssertLessThanOrEqual(MoonPull.tickStrength(pull: 999, velocity: 99_999), 1)
    }

    func testMoonStaysInsideTheGap() {
        XCTAssertEqual(MoonPull.moonTop(pull: 0), 6)
        XCTAssertEqual(MoonPull.moonTop(pull: 120), 42)
    }

    func testDropLandsBackAtRestAfterTheSquash() {
        let a = MoonPull.dropAndLand() as? CAKeyframeAnimation
        XCTAssertEqual(a?.duration, MoonPull.dropDuration)
        let last = (a?.values?.last as? NSValue)?.caTransform3DValue
        XCTAssertTrue(last.map(CATransform3DIsIdentity) ?? false)
        // The squash (wider than tall) comes at the landing keyframe.
        let landing = (a?.values?[1] as? NSValue)?.caTransform3DValue
        XCTAssertGreaterThan(landing?.m11 ?? 0, landing?.m22 ?? 1)
    }

    func testWebViewUsesTheMoonControlWithItsSpinnerHidden() {
        let control = MoonRefreshControl()
        XCTAssertEqual(control.tintColor.cgColor.alpha, 0)
    }
}
