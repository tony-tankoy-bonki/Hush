import XCTest
import Combine
@testable import Hush

final class TabsModelTests: XCTestCase {
    private let settings = HushSettings()

    override func setUp() {
        UserDefaults.standard.removeObject(forKey: "profilePath")
    }

    private func settle() {
        let e = expectation(description: "main queue")
        DispatchQueue.main.async { e.fulfill() }
        wait(for: [e], timeout: 1)
    }

    func testStartsOnHomeWithOnlyHomeOpen() {
        let t = TabsModel()
        XCTAssertEqual(t.selected, .home)
        XCTAssertEqual(t.opened, [.home])
        XCTAssertEqual(t.root(.home, settings: settings), settings.homeURL)
        XCTAssertEqual(t.root(.messages, settings: settings).path, "/direct/inbox")
    }

    func testProfileDisabledUntilKnownThenOpensProfile() {
        let t = TabsModel()
        XCTAssertFalse(t.isEnabled(.profile))
        t.tap(.profile, settings: settings)
        XCTAssertEqual(t.selected, .home, "disabled tab does nothing")
        t.update(PageState(loggedIn: true, profilePath: "/someone/"))
        settle()
        XCTAssertTrue(t.isEnabled(.profile))
        XCTAssertEqual(t.root(.profile, settings: settings).absoluteString, "https://www.instagram.com/someone/")
        XCTAssertEqual(UserDefaults.standard.string(forKey: "profilePath"), "/someone/")
    }

    func testTabsOpenOnFirstVisitAndStayOpen() {
        let t = TabsModel()
        t.tap(.messages, settings: settings)
        XCTAssertEqual(t.selected, .messages)
        t.tap(.home, settings: settings)
        XCTAssertEqual(t.opened, [.home, .messages], "Messages page kept alive")
    }

    func testChatPageWithoutTabBarKeepsYouLoggedIn() {
        let t = TabsModel()
        t.update(PageState(loggedIn: true, profilePath: "/someone/"))
        settle()
        // A chat has no Instagram tab bar: not logged in by that page's count.
        t.update(PageState(loggedIn: false, profilePath: "", loggedOut: false))
        settle()
        XCTAssertTrue(t.state.loggedIn)
        XCTAssertEqual(t.state.profilePath, "/someone/", "profile remembered")
        t.update(PageState(loggedIn: false, profilePath: "", loggedOut: true))
        settle()
        XCTAssertFalse(t.state.loggedIn, "a login form means logged out")
        XCTAssertFalse(t.isEnabled(.profile))
        XCTAssertNil(UserDefaults.standard.string(forKey: "profilePath"))
    }

    func testSignedOutReportHidesTheBarsAtOnceAndStaysSignedOut() {
        let t = TabsModel()
        t.update(PageState(loggedIn: true, profilePath: "/someone/"))
        settle()
        XCTAssertTrue(t.showBar)
        // The "Log In or Sign Up" page: signed out wins over any stale signed in.
        t.update(PageState(loggedIn: true, profilePath: "/someone/", loggedOut: true))
        settle()
        XCTAssertFalse(t.state.loggedIn)
        XCTAssertFalse(t.showBar, "no tab bar, no +, heart or settings")
        // A page that says neither (still loading) doesn't bring the bars back.
        t.update(PageState(loggedIn: false, profilePath: "", loggedOut: false))
        settle()
        XCTAssertFalse(t.showBar)
        t.update(PageState(loggedIn: true, profilePath: "/someone/"))
        settle()
        XCTAssertTrue(t.showBar, "signed in again")
    }

    func testNothingShowsBeforeThePageSaysYouAreSignedIn() {
        XCTAssertFalse(TabsModel().showBar)
    }

    func testVisibleRouteDrivesSelectionWithoutLosingHistory() {
        let t = TabsModel()
        t.update(PageState(loggedIn: true, profilePath: "/someone/"))
        settle()
        t.recordRoute(TabsModel.inbox, in: .home)
        XCTAssertEqual(t.highlighted, .messages)
        XCTAssertEqual(t.selected, .home)
        t.recordRoute(settings.homeURL, in: .messages)
        XCTAssertEqual(t.highlighted, .messages)
        t.recordRoute(URL(string: "https://www.instagram.com/Someone/")!, in: .home)
        XCTAssertEqual(t.highlighted, .profile)
        t.recordRoute(settings.homeURL, in: .home)
        XCTAssertEqual(t.highlighted, .home)
    }

    /// In-page navigation only redraws the tab bar (TabRoutes), never the
    /// whole screen that watches TabsModel.
    func testRouteChangesDoNotRedrawTheWholeScreen() {
        let t = TabsModel()
        var screenChanges = 0, barChanges = 0
        let a = t.objectWillChange.sink { _ in screenChanges += 1 }
        let b = t.routeState.objectWillChange.sink { _ in barChanges += 1 }
        t.recordRoute(TabsModel.inbox, in: .home)
        t.recordRoute(TabsModel.inbox, in: .home) // same section: nothing changes
        XCTAssertEqual(screenChanges, 0)
        XCTAssertEqual(barChanges, 1)
        XCTAssertEqual(t.highlighted, .messages)
        a.cancel(); b.cancel()
    }

    func testOpenStoryHidesTheTabBarOnlyInItsOwnTab() {
        let t = TabsModel()
        t.update(PageState(loggedIn: true, profilePath: "/someone/"))
        settle()
        XCTAssertFalse(t.viewingStory)
        t.recordRoute(URL(string: "https://www.instagram.com/stories/pal/3141592653/")!, in: .home)
        XCTAssertTrue(t.viewingStory)
        XCTAssertEqual(t.highlighted, .home)
        t.selected = .messages
        XCTAssertFalse(t.viewingStory, "another tab keeps its bar")
        t.selected = .home
        t.recordRoute(settings.homeURL, in: .home)
        XCTAssertFalse(t.viewingStory, "closing the story brings the tabs back")
    }

    func testInvalidProfileCannotChangeHost() {
        let t = TabsModel()
        t.update(PageState(loggedIn: true, profilePath: "@example.org/"))
        settle()
        XCTAssertFalse(t.isEnabled(.profile))
    }

    func testSwipeBackTargetsFollowEachTab() {
        let t = TabsModel()
        t.tap(.messages, settings: settings)
        t.syncRoots(settings: settings)
        XCTAssertEqual(t.controller(.messages).rootURL?.path, "/direct/inbox")
        XCTAssertEqual(t.controller(.home).rootURL, settings.homeURL)
    }
    // tony's phone (18 Dec): signed out on a profile under Instagram's "See
    // full profile in the app" sheet, nowhere to sign in. Signing out now
    // starts over: Home only, on the login form.
    func testSignOutResetsToHomeOnTheLoginForm() {
        let t = TabsModel()
        t.update(PageState(loggedIn: true, profilePath: "/someone/"))
        settle()
        t.tap(.messages, settings: settings)
        t.tap(.profile, settings: settings)
        XCTAssertEqual(t.opened, [.home, .messages, .profile])
        let oldMessages = t.controller(.messages)
        t.update(PageState(loggedIn: false, profilePath: "", loggedOut: true))
        settle()
        XCTAssertEqual(t.selected, .home)
        XCTAssertEqual(t.opened, [.home], "Messages and Profile dropped")
        XCTAssertTrue(t.awaitingSignIn)
        XCTAssertEqual(t.startURL(.home, settings: settings), TabsModel.login, "Home opens the login form")
        // Signed in again: Messages is a fresh page, not the old session's.
        t.update(PageState(loggedIn: true, profilePath: "/someone/"))
        settle()
        XCTAssertFalse(t.awaitingSignIn)
        XCTAssertEqual(t.startURL(.home, settings: settings), settings.homeURL, "then Home's own feed")
        t.tap(.messages, settings: settings)
        XCTAssertFalse(t.controller(.messages) === oldMessages, "Messages starts over")
        XCTAssertEqual(t.opened, [.home, .messages])
    }

    func testFirstSignedOutReportAlsoGoesToTheLoginForm() {
        let t = TabsModel()
        t.update(PageState(loggedOut: true))
        settle()
        XCTAssertEqual(t.startURL(.home, settings: settings), TabsModel.login)
    }

    func testRepeatedSignedOutReportsResetOnlyOnce() {
        let t = TabsModel()
        t.update(PageState(loggedOut: true))
        settle()
        _ = t.startURL(.home, settings: settings) // Home made its page
        t.update(PageState(loggedOut: true))
        settle()
        XCTAssertEqual(t.startURL(.home, settings: settings), settings.homeURL, "no second trip queued")
    }

    func testSignInPagesAreLeftAlone() {
        XCTAssertEqual(TabsModel.login.absoluteString, "https://www.instagram.com/accounts/login/?next=%2F")
        XCTAssertTrue(TabsModel.isSignInPage(TabsModel.login))
        XCTAssertTrue(TabsModel.isSignInPage(URL(string: "https://www.instagram.com/accounts/emailsignup/")))
        XCTAssertTrue(TabsModel.isSignInPage(URL(string: "https://www.instagram.com/challenge/abc/")))
        XCTAssertFalse(TabsModel.isSignInPage(URL(string: "https://www.instagram.com/tonybxy/")))
        XCTAssertFalse(TabsModel.isSignInPage(URL(string: "https://www.instagram.com/")))
        XCTAssertFalse(TabsModel.isSignInPage(nil))
    }
}
