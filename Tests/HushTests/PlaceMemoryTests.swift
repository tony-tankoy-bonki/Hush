import XCTest
@testable import Hush

final class PlaceMemoryTests: XCTestCase {
    private let settings = HushSettings()
    private var defaults: UserDefaults!
    private var suite: String!
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private let inbox = URL(string: "https://www.instagram.com/direct/inbox/")!
    private let me = URL(string: "https://www.instagram.com/me/")!
    private let chat = URL(string: "https://www.instagram.com/direct/t/1234567890/")!
    private let post = URL(string: "https://www.instagram.com/p/C0ffee123/")!

    private var roots: [HushTab: URL] { [.home: settings.homeURL, .messages: inbox, .profile: me] }

    override func setUp() {
        suite = "PlaceMemoryTests." + UUID().uuidString
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    private func u(_ s: String) -> URL { URL(string: s)! }

    private func save(_ urls: [HushTab: URL], selected: HushTab? = nil, at date: Date? = nil) {
        PlaceMemory.save(urls, selected: selected, now: date ?? now, settings: settings,
                         roots: roots, defaults: defaults)
    }

    private func take(after minutes: Double) -> PlaceMemory.Restore {
        PlaceMemory.takeRestore(now: now.addingTimeInterval(minutes * 60), settings: settings,
                                roots: roots, defaults: defaults)
    }

    func testRestoresChatWithinThirtyMinutes() {
        save([.messages: chat], selected: .messages)
        let r = take(after: 29)
        XCTAssertEqual(r.urls, [.messages: chat])
        XCTAssertEqual(r.selected, .messages)
    }

    func testNotRestoredAfterThirtyOneMinutes() {
        save([.messages: chat])
        XCTAssertEqual(take(after: 31).urls, [:])
    }

    func testNeverReelsOrExplore() {
        for s in ["https://www.instagram.com/reels/", "https://www.instagram.com/reels/abc/",
                  "https://www.instagram.com/explore/", "https://www.instagram.com/someone/reels/"] {
            XCTAssertFalse(PlaceMemory.isRestorable(u(s), tab: .messages, root: inbox, settings: settings), s)
            save([.messages: u(s)])
            XCTAssertEqual(take(after: 1).urls, [:], s)
        }
    }

    func testNeverSignInPages() {
        for s in ["https://www.instagram.com/accounts/login/", "https://www.instagram.com/accounts/login/?next=%2F",
                  "https://www.instagram.com/challenge/abc/", "https://www.instagram.com/login"] {
            XCTAssertFalse(PlaceMemory.isRestorable(u(s), tab: .profile, root: me, settings: settings), s)
        }
        save([.home: u("https://www.instagram.com/accounts/login/")])
        XCTAssertEqual(take(after: 1).urls, [:])
    }

    func testNeverATabsOwnRoot() {
        save([.messages: inbox, .profile: u("https://www.instagram.com/me")])
        XCTAssertEqual(take(after: 1).urls, [:])
    }

    func testHomeFeedNotRestoredButHomePostIs() {
        for s in ["https://www.instagram.com/", "https://www.instagram.com/?variant=following",
                  settings.homeURL.absoluteString, "https://instagram.com"] {
            XCTAssertFalse(PlaceMemory.isRestorable(u(s), tab: .home, root: settings.homeURL, settings: settings), s)
        }
        save([.home: settings.homeURL])
        XCTAssertEqual(take(after: 1).urls, [:])
        save([.home: post], selected: .home)
        let r = take(after: 1)
        XCTAssertEqual(r.urls, [.home: post])
        XCTAssertEqual(r.selected, .home)
    }

    func testClearedAfterOneRestore() {
        save([.messages: chat, .home: post])
        XCTAssertEqual(take(after: 1).urls, [.messages: chat, .home: post])
        XCTAssertEqual(take(after: 2).urls, [:])
        XCTAssertNil(defaults.object(forKey: PlaceMemory.key))
    }

    func testNonInstagramHostsIgnored() {
        for s in ["https://example.com/p/abc/", "https://evil.instagram.com.example.com/p/abc/",
                  "https://l.instagram.com/?u=https%3A%2F%2Fexample.com", "http://www.instagram.com/p/abc/"] {
            XCTAssertFalse(PlaceMemory.isRestorable(u(s), tab: .home, root: settings.homeURL, settings: settings), s)
        }
        save([.home: u("https://example.com/p/abc/")])
        XCTAssertEqual(take(after: 1).urls, [:])
    }

    func testTabWithoutRootIsNotRestored() {
        // Profile can't open until its path is known.
        save([.profile: post])
        let r = PlaceMemory.takeRestore(now: now, settings: settings,
                                        roots: [.home: settings.homeURL, .messages: inbox], defaults: defaults)
        XCTAssertEqual(r.urls, [:])
    }

    func testTabsModelStartsRestoredTabOnItsPage() {
        UserDefaults.standard.removeObject(forKey: "profilePath")
        save([.messages: chat], selected: .messages)
        let t = TabsModel()
        t.restoreSavedPlace(settings: settings, now: now.addingTimeInterval(60), defaults: defaults)
        XCTAssertEqual(t.selected, .messages)
        XCTAssertTrue(t.opened.contains(.messages))
        XCTAssertEqual(t.startURL(.messages, settings: settings), chat)
        XCTAssertEqual(t.startURL(.home, settings: settings), settings.homeURL)
    }

    func testSignedOutSavesNothing() {
        save([.messages: chat])
        let t = TabsModel()
        t.savePlace(settings: settings, now: now, defaults: defaults)
        XCTAssertNil(defaults.object(forKey: PlaceMemory.key))
    }
}
