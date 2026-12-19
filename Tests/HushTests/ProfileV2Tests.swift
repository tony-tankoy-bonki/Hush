import XCTest
@testable import Hush

/// tony (19 Dec, Profile v2 option A): labelled tabs with your username on the
/// profile tab, and an Instagram section in Hush Settings.
final class ProfileV2Tests: XCTestCase {
    private func url(_ s: String) -> URL { URL(string: "https://www.instagram.com" + s)! }

    func testTabLabels() {
        XCTAssertEqual(HushTab.home.label(profilePath: "/yourname/"), "Home")
        XCTAssertEqual(HushTab.messages.label(profilePath: "/yourname/"), "Messages")
        XCTAssertEqual(HushTab.profile.label(profilePath: "/yourname/"), "yourname")
        XCTAssertEqual(HushTab.profile.label(profilePath: "/your.name_1"), "your.name_1")
        XCTAssertEqual(HushTab.profile.label(profilePath: ""), "Profile", "unknown until a page shows it")
        XCTAssertEqual(HushTab.profile.label(profilePath: "/"), "Profile")
    }

    func testUsername() {
        XCTAssertEqual(HushTab.username(profilePath: "/yourname/"), "yourname")
        XCTAssertNil(HushTab.username(profilePath: ""))
        XCTAssertNil(HushTab.username(profilePath: "//"))
    }

    func testFooter() {
        XCTAssertEqual(SettingsView.instagramFooter(username: "yourname"),
                       "Signed in as yourname. Instagram settings opens Instagram’s own page for your account, privacy and password.")
        XCTAssertEqual(SettingsView.instagramFooter(username: ""),
                       "Instagram settings opens Instagram’s own page for your account, privacy and password.")
    }

    func testSettingsPagesStayInTheSheet() {
        for p in ["/accounts/edit/", "/accounts/password/change/", "/accounts/privacy_and_security/",
                  "/accounts/login/", "/accounts", "/challenge/", "/emails/settings/", "/session/login_activity/",
                  "/your_activity/"] {
            XCTAssertFalse(InstagramSettingsSheet.leavesSettings(url(p)), p)
        }
        XCTAssertFalse(InstagramSettingsSheet.leavesSettings(URL(string: "https://accountscenter.instagram.com/")!))
        XCTAssertFalse(InstagramSettingsSheet.leavesSettings(URL(string: "https://example.com/maya/")!))
    }

    func testOtherPagesLeaveTheSheet() {
        for p in ["/", "/maya/", "/p/ABC123/", "/reel/ABC123/", "/stories/maya/1/", "/direct/inbox/"] {
            XCTAssertTrue(InstagramSettingsSheet.leavesSettings(url(p)), p)
        }
    }

    func testSettingsSheetName() {
        // hush.js accepts any letters-only name (InstagramWebView.prelude).
        XCTAssertTrue(InstagramWebView.prelude(settingsJSON: "{}", rulesJSON: "{}", sheet: InstagramSettingsSheet.sheetName)
            .contains("window.__instahushSheet = \"settings\";"))
    }

    func testOnlyInstagramDataIsRemoved() {
        XCTAssertTrue(TabsModel.isInstagramRecord("instagram.com"))
        XCTAssertTrue(TabsModel.isInstagramRecord("cdninstagram.com"))
        XCTAssertTrue(TabsModel.isInstagramRecord("Instagram.com"))
        XCTAssertFalse(TabsModel.isInstagramRecord("facebook.com"))
        XCTAssertFalse(TabsModel.isInstagramRecord("apple.com"))
    }
}
