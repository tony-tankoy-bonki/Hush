import XCTest
@testable import Hush

/// The "Posted" moment (tony's phone, 18 Dec: after sharing a story the page
/// stayed on Instagram's editor). See checkPosted in hush.js.
final class PostedTests: XCTestCase {
    // MARK: Message parsing

    func testParsesStoryAndPost() {
        XCTAssertEqual(PostedKind(message: ["posted": "story"]), .story)
        XCTAssertEqual(PostedKind(message: ["posted": "post"]), .post)
    }

    func testIgnoresAnythingElse() {
        XCTAssertNil(PostedKind(message: [:]))
        XCTAssertNil(PostedKind(message: ["posted": "reel"]))
        XCTAssertNil(PostedKind(message: ["posted": "STORY"]))
        XCTAssertNil(PostedKind(message: ["posted": true]))
        XCTAssertNil(PostedKind(message: ["posted": 1]))
        XCTAssertNil(PostedKind(message: ["ready": true]))
    }

    func testWording() {
        XCTAssertEqual(PostedKind.story.title, "Shared to your story")
        XCTAssertEqual(PostedKind.post.title, "Posted")
        XCTAssertEqual(PostedKind.subtitle, "Back to your feed…")
    }

    func testTimings() {
        XCTAssertEqual(PostedFlow.hold, 1.3, accuracy: 0.001)
        XCTAssertEqual(PostedFlow.maxWait, 2.5, accuracy: 0.001)
    }

    // MARK: State machine

    func testShowNavigateThenHideWhenFeedIsReady() {
        var f = PostedFlow()
        XCTAssertFalse(f.isVisible)
        XCTAssertTrue(f.show(.story))
        XCTAssertEqual(f.phase, .showing)
        XCTAssertEqual(f.kind, .story)
        XCTAssertTrue(f.isVisible)
        XCTAssertTrue(f.holdElapsed(generation: f.generation), "caller loads the feed now")
        XCTAssertEqual(f.phase, .navigating)
        XCTAssertTrue(f.isVisible, "stays over the feed while it loads")
        f.feedReady()
        XCTAssertEqual(f.phase, .hidden)
    }

    func testReadyBeforeTheFeedWasAskedForDoesNotCount() {
        var f = PostedFlow()
        _ = f.show(.post)
        f.feedReady()
        XCTAssertEqual(f.phase, .showing, "the old page's ready never ends the moment")
    }

    func testHidesAfterMaxWaitWithoutReady() {
        var f = PostedFlow()
        _ = f.show(.post)
        let gen = f.generation
        _ = f.holdElapsed(generation: gen)
        f.timedOut(generation: gen)
        XCTAssertEqual(f.phase, .hidden)
    }

    func testSecondMessageWhileShowingIsIgnored() {
        var f = PostedFlow()
        XCTAssertTrue(f.show(.story))
        let gen = f.generation
        XCTAssertFalse(f.show(.post))
        XCTAssertEqual(f.kind, .story)
        XCTAssertEqual(f.generation, gen)
        XCTAssertFalse(f.holdElapsed(generation: gen) && f.holdElapsed(generation: gen), "the feed is loaded once")
    }

    func testOldTimersNeverEndANewerMoment() {
        var f = PostedFlow()
        _ = f.show(.post)
        let first = f.generation
        _ = f.holdElapsed(generation: first)
        f.feedReady()
        XCTAssertTrue(f.show(.story))
        f.timedOut(generation: first)
        XCTAssertEqual(f.phase, .showing, "the first moment's timeout is stale")
        XCTAssertFalse(f.holdElapsed(generation: first))
        XCTAssertTrue(f.holdElapsed(generation: f.generation))
    }

    func testAgainAfterItHid() {
        var f = PostedFlow()
        _ = f.show(.post)
        f.timedOut(generation: f.generation)
        XCTAssertTrue(f.show(.post))
    }

    // MARK: Tabs

    func testPostedFromAnotherTabSwitchesToHome() {
        let t = TabsModel()
        t.tap(.messages, settings: HushSettings())
        XCTAssertEqual(t.selected, .messages)
        t.handlePosted(.story, from: t.controller(.messages))
        XCTAssertEqual(t.selected, .home)
        XCTAssertEqual(t.posted.phase, .showing)
        XCTAssertEqual(t.posted.kind, .story)
    }

    func testNotificationStartsTheMoment() {
        let t = TabsModel()
        NotificationCenter.default.post(name: .hushPosted, object: t.controller(.home), userInfo: ["kind": "post"])
        let e = expectation(description: "main queue")
        DispatchQueue.main.async { e.fulfill() }
        wait(for: [e], timeout: 1)
        XCTAssertEqual(t.posted.phase, .showing)
        XCTAssertEqual(t.posted.kind, .post)
    }

    func testMomentRunsToTheEnd() {
        let t = TabsModel()
        t.handlePosted(.post, from: nil)
        let navigating = expectation(description: "navigating after hold")
        DispatchQueue.main.asyncAfter(deadline: .now() + PostedFlow.hold + 0.2) {
            XCTAssertEqual(t.posted.phase, .navigating)
            // Home's feed reports ready.
            t.controller(.home).pageIsReady()
            XCTAssertEqual(t.posted.phase, .hidden)
            navigating.fulfill()
        }
        wait(for: [navigating], timeout: 3)
    }
}
