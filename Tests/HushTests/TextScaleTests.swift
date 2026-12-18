import XCTest
@testable import Hush

final class TextScaleTests: XCTestCase {
    func testDefaultAndSmallerSizesLeavePagesAlone() {
        for c: UIContentSizeCategory in [.extraSmall, .small, .medium, .large] {
            XCTAssertEqual(TextScale.pageZoom(for: c), 1.0, "\(c.rawValue)")
        }
    }

    func testLargerSizesGrowStepByStepAndStayCapped() {
        let order: [UIContentSizeCategory] = [
            .large, .extraLarge, .extraExtraLarge, .extraExtraExtraLarge,
            .accessibilityMedium, .accessibilityLarge, .accessibilityExtraLarge,
            .accessibilityExtraExtraLarge, .accessibilityExtraExtraExtraLarge,
        ]
        let zooms = order.map(TextScale.pageZoom(for:))
        for (a, b) in zip(zooms, zooms.dropFirst()) { XCTAssertLessThan(a, b) }
        XCTAssertEqual(zooms.last, 1.5)
    }
}
