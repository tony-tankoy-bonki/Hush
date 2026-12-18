import XCTest
@testable import Hush

final class SupporterTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suite = "hush.supporter.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testNotOfferedInTheFirstWeek() {
        XCTAssertFalse(SupporterOffer.shouldOffer(daysUsed: 0, isSupporter: false, defaults: defaults))
        XCTAssertFalse(SupporterOffer.shouldOffer(daysUsed: 6, isSupporter: false, defaults: defaults))
    }

    func testOfferedOnceAfterAWeek() {
        XCTAssertTrue(SupporterOffer.shouldOffer(daysUsed: 7, isSupporter: false, defaults: defaults))
        SupporterOffer.markOffered(defaults: defaults)
        XCTAssertFalse(SupporterOffer.shouldOffer(daysUsed: 30, isSupporter: false, defaults: defaults))
    }

    func testNeverOfferedToSupporters() {
        XCTAssertFalse(SupporterOffer.shouldOffer(daysUsed: 30, isSupporter: true, defaults: defaults))
    }

    @MainActor
    func testRemembersSupporterAtLaunch() {
        defaults.set(true, forKey: SupporterStore.cacheKey)
        XCTAssertTrue(SupporterStore(defaults: defaults).isSupporter)
        defaults.set(false, forKey: SupporterStore.cacheKey)
        XCTAssertFalse(SupporterStore(defaults: defaults).isSupporter)
    }

    func testStoreKitFileMatchesProductID() throws {
        // Keeps the simulator test store in step with the real product ID.
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Config/Hush.storekit")
        let data = try Data(contentsOf: url)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let products = try XCTUnwrap(json["products"] as? [[String: Any]])
        XCTAssertEqual(products.first?["productID"] as? String, SupporterStore.productID)
        XCTAssertEqual(products.first?["type"] as? String, "NonConsumable")
        XCTAssertEqual(products.first?["familyShareable"] as? Bool, true)
    }
}
