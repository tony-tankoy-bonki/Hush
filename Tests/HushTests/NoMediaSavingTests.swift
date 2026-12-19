import XCTest
@testable import Hush

/// App Review 5.2.3: Hush must offer no way to save or download anyone's
/// photos or videos. Keep these guards if the web view setup changes.
final class NoMediaSavingTests: XCTestCase {
    func testNoPhotoLibraryWritePermission() {
        XCTAssertNil(Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryAddUsageDescription"),
                     "Hush must not ask to save to Photos (App Review 5.2.3).")
    }

    func testNoSaveScriptBlocksLongPressMenu() {
        XCTAssertTrue(InstagramWebView.noSaveScript.contains("-webkit-touch-callout: none"))
    }
}
