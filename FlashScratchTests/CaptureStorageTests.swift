import AppIntents
import XCTest
import UIKit
@testable import FlashScratch

final class CaptureStorageTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func testWriteAndConsumeDeletesFileImmediatelyAfterFirstRead() throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 100))
        let imgData = renderer.pngData { ctx in
            UIColor.blue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        }
        try CaptureStorage.writePendingCapture(data: imgData, in: tempDir)
        let firstRead = CaptureStorage.consumePendingCapture(in: tempDir)
        XCTAssertNotNil(firstRead)
        XCTAssertFalse(FileManager.default.fileExists(atPath: CaptureStorage.tempFileURL(in: tempDir).path))

        // Second consume (simulating foreground re-entry) must return nil
        XCTAssertNil(CaptureStorage.consumePendingCapture(in: tempDir))
    }

    func testWriteRejectsEmptyAndCorruptedData() {
        XCTAssertThrowsError(try CaptureStorage.writePendingCapture(data: Data(), in: tempDir)) { error in
            XCTAssertEqual(error as? CaptureStorageError, .emptyData)
        }
        XCTAssertThrowsError(try CaptureStorage.writePendingCapture(data: Data([0x00, 0xFF, 0x13]), in: tempDir)) { error in
            XCTAssertEqual(error as? CaptureStorageError, .invalidImageData)
        }
        XCTAssertFalse(CaptureStorageError.emptyData.errorDescription?.isEmpty ?? true)
        XCTAssertFalse(CaptureStorageError.invalidImageData.errorDescription?.isEmpty ?? true)
        XCTAssertFalse(CaptureStorageError.writeFailed.errorDescription?.isEmpty ?? true)
    }

    func testDecodeAndDownsampleCapsLargeImagesAtMaxDimension() {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 5000, height: 2500))
        let data = renderer.pngData { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 5000, height: 2500))
        }
        let decoded = CaptureStorage.decodeAndDownsample(data: data, maxDimension: 1000)
        XCTAssertNotNil(decoded)
        let pixelWidth = (decoded?.size.width ?? 0) * (decoded?.scale ?? 1)
        let pixelHeight = (decoded?.size.height ?? 0) * (decoded?.scale ?? 1)
        XCTAssertLessThanOrEqual(max(pixelWidth, pixelHeight), 1000)
    }

    func testConsumePendingCaptureReturnsNilWhenFileDoesNotExist() {
        XCTAssertFalse(FileManager.default.fileExists(atPath: CaptureStorage.tempFileURL(in: tempDir).path))
        XCTAssertNil(CaptureStorage.consumePendingCapture(in: tempDir))
    }

    func testPurgeTemporaryCapturesDeletesPendingFileAndIsIdempotent() throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 120, height: 80))
        let imgData = renderer.pngData { ctx in
            UIColor.green.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 120, height: 80))
        }
        try CaptureStorage.writePendingCapture(data: imgData, in: tempDir)
        let tempURL = CaptureStorage.tempFileURL(in: tempDir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempURL.path))

        CaptureStorage.purgeTemporaryCaptures(in: tempDir)
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempURL.path))
        XCTAssertNil(CaptureStorage.consumePendingCapture(in: tempDir))

        // Calling purge when no capture file exists must remain safe
        CaptureStorage.purgeTemporaryCaptures(in: tempDir)
        XCTAssertFalse(FileManager.default.fileExists(atPath: tempURL.path))
    }

    func testIntentStaticConfigurationMatchesZeroTraceLaunchContract() {
        XCTAssertTrue(OpenScreenshotScratchpadIntent.openAppWhenRun)
        XCTAssertTrue(OpenBlankScratchpadIntent.openAppWhenRun)
        XCTAssertFalse(String(localized: OpenScreenshotScratchpadIntent.title).isEmpty)
        XCTAssertFalse(String(localized: OpenBlankScratchpadIntent.title).isEmpty)
        XCTAssertEqual(FlashScratchShortcuts.appShortcuts.count, 1)
        XCTAssertFalse(Notification.Name.flashScratchPendingCaptureDidArrive.rawValue.isEmpty)
    }
}
