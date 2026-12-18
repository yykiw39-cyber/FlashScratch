import XCTest

final class SmokeTests: XCTestCase {
    func testMainBundleOmitsPhotoWriteAndBackgroundScreenCapture() throws {
        let info = Bundle.main.infoDictionary ?? [:]
        XCTAssertNil(info["NSPhotoLibraryAddUsageDescription"])
        let bgModes = info["UIBackgroundModes"] as? [String] ?? []
        XCTAssertFalse(bgModes.contains("screen-capture"))
        XCTAssertFalse(bgModes.contains("audio"))
        XCTAssertFalse(bgModes.contains("voip"))
    }

    func testMainBundleSupportsMultitasking() throws {
        let info = Bundle.main.infoDictionary ?? [:]
        let requiresFullScreen = info["UIRequiresFullScreen"] as? Bool
        XCTAssertEqual(requiresFullScreen, false)
    }
}
