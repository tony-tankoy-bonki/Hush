import XCTest
@testable import Hush

/// tony (19 Dec): Followers, Following and Likes open in a sheet like Activity.
final class ListPageTests: XCTestCase {
    private func url(_ s: String) -> URL { URL(string: "https://www.instagram.com" + s)! }

    func testListPages() {
        XCTAssertEqual(ListPage.from(url("/tonybxy/followers/"))?.kind, .followers)
        XCTAssertEqual(ListPage.from(url("/tonybxy/following/"))?.kind, .following)
        XCTAssertEqual(ListPage.from(url("/maya/followers/mutualOnly"))?.kind, .followers)
        XCTAssertEqual(ListPage.from(url("/p/ABC123/liked_by/"))?.kind, .likes)
        XCTAssertEqual(ListPage.from(url("/maya/p/ABC123/liked_by/"))?.kind, .likes)
    }

    func testOtherPagesAreNotLists() {
        for p in ["/", "/maya/", "/p/ABC123/", "/explore/following/", "/direct/inbox/", "/notifications/",
                  "/maya/followers/extra/", "/accounts/following/"] {
            XCTAssertNil(ListPage.from(url(p)), p)
        }
        XCTAssertNil(ListPage.from(URL(string: "https://example.com/maya/followers/")!))
    }

    func testTappingSomeoneLeavesTheSheet() {
        XCTAssertTrue(ListPage.leavesList(url("/maya/")))
        XCTAssertTrue(ListPage.leavesList(url("/p/ABC123/")))
        XCTAssertFalse(ListPage.leavesList(url("/tonybxy/following/")), "switching tab stays in the sheet")
        XCTAssertFalse(ListPage.leavesList(url("/accounts/login/")))
        XCTAssertFalse(ListPage.leavesList(url("/")))
    }
}
