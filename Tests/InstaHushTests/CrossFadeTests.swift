import XCTest
@testable import InstaHush

final class CrossFadeTests: XCTestCase {
    private func fade(_ a: String?, _ b: String) -> Bool {
        InstagramWebView.Coordinator.shouldCrossFade(from: a, to: b)
    }

    func testFadesOnEveryPageChange() {
        XCTAssertTrue(fade("/", "/direct/inbox/"), "tab change")
        XCTAssertTrue(fade("/direct/inbox/", "/direct/t/123/"), "opening a chat from Instagram's own list")
        XCTAssertTrue(fade("/direct/t/123/", "/direct/inbox/"), "back to the inbox")
        XCTAssertTrue(fade("/", "/p/abc/"), "opening a post")
        XCTAssertTrue(fade("/", "/someone/"), "opening a profile")
    }

    func testNoFadeWhenNothingMoved() {
        XCTAssertFalse(fade(nil, "/"), "first page")
        XCTAssertFalse(fade("/", "/"), "same page (e.g. ?variant changes)")
        XCTAssertFalse(fade("/stories/a/1/", "/stories/a/2/"), "stories advancing by themselves")
    }
}
