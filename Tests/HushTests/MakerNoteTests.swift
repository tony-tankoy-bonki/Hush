import XCTest
@testable import Hush

final class MakerNoteTests: XCTestCase {
    /// Research (18 Dec): an in-app maker note reads best at 80 to 150 words.
    func testNoteIsShort() {
        let words = MakerNote.paragraphs.joined(separator: " ")
            .split(whereSeparator: { $0.isWhitespace }).count
        XCTAssertGreaterThanOrEqual(words, 80)
        XCTAssertLessThanOrEqual(words, 150)
    }

    /// App Review 3.1.1: tips go through In-App Purchase, so no outside payment links.
    func testNoOutsidePaymentLinks() {
        let text = (MakerNote.paragraphs + [MakerNote.supporterLine]).joined(separator: " ").lowercased()
        for banned in ["http", "paypal", "ko-fi", "patreon", "donat"] {
            XCTAssertFalse(text.contains(banned), banned)
        }
    }
}
