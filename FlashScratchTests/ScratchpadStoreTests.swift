import PencilKit
import UIKit
import XCTest
@testable import FlashScratch

@MainActor
final class ScratchpadStoreTests: XCTestCase {
    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func sampleImage(width: Int = 400, height: Int = 300) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height))
        return renderer.image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    private func sampleStroke(at origin: CGPoint = CGPoint(x: 10, y: 10)) -> PKDrawing {
        let ink = PKInk(.pen, color: .black)
        let pts = [
            PKStrokePoint(location: origin, timeOffset: 0, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2),
            PKStrokePoint(location: CGPoint(x: origin.x + 30, y: origin.y + 30), timeOffset: 0.1, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        ]
        return PKDrawing(strokes: [PKStroke(ink: ink, path: PKStrokePath(controlPoints: pts, creationDate: Date()))])
    }

    private func worldPoint(of stroke: PKStroke?) -> CGPoint? {
        guard let stroke, !stroke.path.isEmpty else {
            return nil
        }
        return stroke.path[0].location.applying(stroke.transform)
    }

    func testInsertStickerPreservesExistingInkAndSelectsNewSticker() {
        let store = ScratchpadStore()
        store.commitDrawingChange(sampleStroke())
        let visible = CGRect(x: 1500, y: 1600, width: 1000, height: 800)

        store.insertSticker(sampleImage(), visibleWorldRect: visible)

        XCTAssertEqual(store.drawing.strokes.count, 1)
        XCTAssertEqual(store.stickers.count, 1)
        XCTAssertEqual(store.selectedStickerID, store.stickers.first?.id)
        XCTAssertEqual(store.stickers.first?.isLocked, false)
        XCTAssertEqual(store.stickers.first?.worldFrame.midX ?? 0, visible.midX, accuracy: 0.5)
    }

    func testIncomingCaptureOverwritesCanvasAndResetsUndoStack() {
        let store = ScratchpadStore()
        store.commitDrawingChange(sampleStroke())
        store.insertSticker(sampleImage(), visibleWorldRect: CGRect(x: 0, y: 0, width: 1000, height: 800))

        store.loadIncomingCapture(sampleImage(width: 1200, height: 900), viewportSize: CGSize(width: 1000, height: 800))

        XCTAssertTrue(store.drawing.strokes.isEmpty)
        XCTAssertEqual(store.stickers.count, 1)
        XCTAssertEqual(store.stickers.first?.isLocked, true)
        XCTAssertNil(store.selectedStickerID)
        XCTAssertFalse(store.canUndo)
    }

    func testClearAllMidStickerEditLeavesZeroStickersZeroInkZeroUndo() {
        let store = ScratchpadStore()
        store.commitDrawingChange(sampleStroke())
        store.insertSticker(sampleImage(), visibleWorldRect: CGRect(x: 1500, y: 1500, width: 800, height: 600))
        XCTAssertNotNil(store.selectedStickerID)

        store.clearAll()

        XCTAssertTrue(store.stickers.isEmpty)
        XCTAssertTrue(store.drawing.strokes.isEmpty)
        XCTAssertNil(store.selectedStickerID)
        XCTAssertFalse(store.canClear)
        XCTAssertFalse(store.canUndo)
        XCTAssertFalse(store.canRedo)
        XCTAssertNotNil(store.toastMessage)
    }

    func testUpdateStickerFrameClampsMinimumSize() {
        let store = ScratchpadStore()
        store.insertSticker(sampleImage(width: 400, height: 200), visibleWorldRect: CGRect(x: 1500, y: 1500, width: 800, height: 600))
        let id = store.stickers[0].id
        store.updateStickerFrame(id: id, worldFrame: CGRect(x: 1500, y: 1500, width: 10, height: 5), commitToUndo: true)

        XCTAssertGreaterThanOrEqual(store.stickers[0].worldFrame.width, 60)
        XCTAssertGreaterThanOrEqual(store.stickers[0].worldFrame.height, 60)
    }

    func testPencilOnlyModeDefaultsOnAndRespectsManualToggle() {
        let store = ScratchpadStore()
        XCTAssertTrue(store.pencilOnlyMode)
        store.registerPencilStrokeIfNeeded()
        XCTAssertTrue(store.pencilOnlyMode)
        store.togglePencilOnlyMode()
        XCTAssertFalse(store.pencilOnlyMode)
        // Must not force back on if user intentionally toggled back to finger drawing
        store.registerPencilStrokeIfNeeded()
        XCTAssertFalse(store.pencilOnlyMode)
    }

    func testConsumePendingCaptureIfAvailableConsumesOnceWithoutRewiping() throws {
        let tempDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 400))
        let data = renderer.pngData { ctx in
            UIColor.systemIndigo.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 600, height: 400))
        }
        try CaptureStorage.writePendingCapture(data: data, in: tempDir)

        let store = ScratchpadStore(captureDirectory: tempDir)
        let initialGeneration = store.resetGeneration
        store.consumePendingCaptureIfAvailable(viewportSize: CGSize(width: 1000, height: 800))

        XCTAssertEqual(store.stickers.count, 1)
        XCTAssertEqual(store.stickers.first?.isLocked, true)
        XCTAssertEqual(store.stickers.first?.worldFrame.midX ?? 0, InfiniteCanvasMath.initialCanvasSize.width / 2, accuracy: 0.5)
        XCTAssertEqual(store.stickers.first?.worldFrame.midY ?? 0, InfiniteCanvasMath.initialCanvasSize.height / 2, accuracy: 0.5)
        XCTAssertNotEqual(store.resetGeneration, initialGeneration)
        XCTAssertFalse(FileManager.default.fileExists(atPath: CaptureStorage.tempFileURL(in: tempDir).path))

        // User writes strokes and adds a manual sticker
        store.commitDrawingChange(sampleStroke())
        store.insertSticker(sampleImage(), visibleWorldRect: CGRect(x: 1500, y: 1600, width: 1000, height: 800))
        let generationAfterCapture = store.resetGeneration

        // Foreground re-entry must NOT wipe or reload anything
        store.consumePendingCaptureIfAvailable(viewportSize: CGSize(width: 1000, height: 800))

        XCTAssertEqual(store.drawing.strokes.count, 1)
        XCTAssertEqual(store.stickers.count, 2)
        XCTAssertEqual(store.resetGeneration, generationAfterCapture)
        XCTAssertTrue(store.canUndo)
    }

    func testApplyOriginExpansionShiftsCoordinatesWithoutBogusUndoStepAndPreservesUndoRedo() {
        let store = ScratchpadStore()
        store.insertSticker(sampleImage(width: 200, height: 200), visibleWorldRect: CGRect(x: 400, y: 400, width: 400, height: 400))
        store.commitStickerSelection()
        let initialFrame = store.stickers[0].worldFrame

        let stroke1 = sampleStroke(at: CGPoint(x: 300, y: 400))
        store.commitDrawingChange(stroke1)

        // Expand top+left by (1200, 1200) -> must shift originOffset, stickers, and drawing without adding an undo step
        store.applyOriginExpansion(delta: CGPoint(x: 1200, y: 1200))

        XCTAssertEqual(store.originOffset, CGPoint(x: 1200, y: 1200))
        XCTAssertEqual(store.stickers[0].worldFrame, initialFrame.offsetBy(dx: 1200, dy: 1200))
        XCTAssertEqual(worldPoint(of: store.drawing.strokes.first)?.x ?? -1, 1500, accuracy: 0.5)
        XCTAssertEqual(worldPoint(of: store.drawing.strokes.first)?.y ?? -1, 1600, accuracy: 0.5)
        XCTAssertTrue(store.canUndo)
        XCTAssertFalse(store.canRedo)

        // Add a second stroke at the expanded coordinates
        let stroke2Drawing = sampleStroke(at: CGPoint(x: 2000, y: 2100))
        let combined = PKDrawing(strokes: store.drawing.strokes + stroke2Drawing.strokes)
        store.commitDrawingChange(combined)
        XCTAssertEqual(store.drawing.strokes.count, 2)

        // Undo must step back to stroke1 (not a bogus origin-expansion step), aligned to (1200, 1200)
        store.undo()
        XCTAssertEqual(store.originOffset, CGPoint(x: 1200, y: 1200))
        XCTAssertEqual(store.drawing.strokes.count, 1)
        XCTAssertEqual(worldPoint(of: store.drawing.strokes.first)?.x ?? -1, 1500, accuracy: 0.5)
        XCTAssertEqual(worldPoint(of: store.drawing.strokes.first)?.y ?? -1, 1600, accuracy: 0.5)
        XCTAssertEqual(store.stickers[0].worldFrame, initialFrame.offsetBy(dx: 1200, dy: 1200))

        // Undo again removes stroke1, leaving the sticker aligned at (1200, 1200)
        store.undo()
        XCTAssertTrue(store.drawing.strokes.isEmpty)
        XCTAssertEqual(store.stickers[0].worldFrame, initialFrame.offsetBy(dx: 1200, dy: 1200))

        // Redo restores stroke1 and combined strokes at the shifted origin
        store.redo()
        XCTAssertEqual(store.drawing.strokes.count, 1)
        XCTAssertEqual(worldPoint(of: store.drawing.strokes.first)?.x ?? -1, 1500, accuracy: 0.5)
        store.redo()
        XCTAssertEqual(store.drawing.strokes.count, 2)
        XCTAssertEqual(worldPoint(of: store.drawing.strokes.last)?.x ?? -1, 2000, accuracy: 0.5)
    }

    func testSelectCommitAndDeleteStickerManageSelectionAndUndoHistory() {
        let store = ScratchpadStore()
        store.insertSticker(sampleImage(), visibleWorldRect: CGRect(x: 1400, y: 1400, width: 800, height: 600))
        let firstID = store.stickers[0].id
        XCTAssertEqual(store.selectedStickerID, firstID)
        XCTAssertFalse(store.stickers[0].isLocked)

        // Inserting a second sticker auto-locks the first
        store.insertSticker(sampleImage(), visibleWorldRect: CGRect(x: 1600, y: 1600, width: 800, height: 600))
        let secondID = store.stickers[1].id
        XCTAssertTrue(store.stickers[0].isLocked)
        XCTAssertFalse(store.stickers[1].isLocked)
        XCTAssertEqual(store.selectedStickerID, secondID)

        // Selecting the first sticker unlocks it and locks the second
        store.selectSticker(id: firstID)
        XCTAssertEqual(store.selectedStickerID, firstID)
        XCTAssertFalse(store.stickers[0].isLocked)
        XCTAssertTrue(store.stickers[1].isLocked)

        // Committing selection locks all stickers and clears selectedStickerID
        store.commitStickerSelection()
        XCTAssertNil(store.selectedStickerID)
        XCTAssertTrue(store.stickers.allSatisfy(\.isLocked))

        // Deleting a sticker removes it and can be undone
        store.deleteSticker(id: secondID)
        XCTAssertEqual(store.stickers.count, 1)
        store.undo()
        XCTAssertEqual(store.stickers.count, 2)
        XCTAssertTrue(store.stickers.allSatisfy(\.isLocked))
    }

    func testClearAllPurgesPendingCaptureFileInCaptureDirectory() throws {
        let tempDir = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 200))
        let data = renderer.pngData { ctx in
            UIColor.orange.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
        }
        try CaptureStorage.writePendingCapture(data: data, in: tempDir)

        let store = ScratchpadStore(captureDirectory: tempDir)
        store.commitDrawingChange(sampleStroke())
        store.clearAll()

        XCTAssertFalse(FileManager.default.fileExists(atPath: CaptureStorage.tempFileURL(in: tempDir).path))
        XCTAssertEqual(store.originOffset, .zero)
    }

    func testInvalidZeroSizeImagesDoNotWipeCanvas() {
        let store = ScratchpadStore()
        store.commitDrawingChange(sampleStroke())
        store.insertSticker(sampleImage(), visibleWorldRect: CGRect(x: 1500, y: 1500, width: 800, height: 600))
        let previousGeneration = store.resetGeneration

        store.loadIncomingCapture(UIImage())
        XCTAssertEqual(store.drawing.strokes.count, 1)
        XCTAssertEqual(store.stickers.count, 1)
        XCTAssertEqual(store.resetGeneration, previousGeneration)
        XCTAssertNotNil(store.toastMessage)

        store.toastMessage = nil
        store.insertSticker(UIImage(), visibleWorldRect: CGRect(x: 1500, y: 1500, width: 800, height: 600))
        XCTAssertEqual(store.stickers.count, 1)
        XCTAssertNotNil(store.toastMessage)
    }

    func testToastRevisionIncrementsOnRepeatedNonNilToastsAndIgnoresNil() {
        let store = ScratchpadStore()
        XCTAssertEqual(store.toastRevision, 0)

        store.toastMessage = "已销毁"
        let firstRevision = store.toastRevision
        XCTAssertEqual(firstRevision, 1)

        // Assigning the exact same non-nil message again must bump toastRevision to reset auto-dismiss timer.
        store.toastMessage = "已销毁"
        XCTAssertEqual(store.toastRevision, 2)

        // Clearing toastMessage to nil must not bump toastRevision.
        store.toastMessage = nil
        XCTAssertEqual(store.toastRevision, 2)
    }

    func testReturnTargetAppsExposeValidURLSchemes() {
        XCTAssertEqual(ReturnTargetApp.allCases.count, 2)
        XCTAssertEqual(ReturnTargetApp.bilibili.candidateURLs.first?.scheme, "bilibili")
        XCTAssertEqual(ReturnTargetApp.chatgpt.candidateURLs.first?.scheme, "chatgpt")
    }

    func testPaperStylePersistsAcrossClearAllAndCaptureLoad() {
        let store = ScratchpadStore()
        XCTAssertEqual(store.paperStyle, .blank)
        store.paperStyle = .dotGrid
        store.commitDrawingChange(sampleStroke())
        store.clearAll()
        XCTAssertEqual(store.paperStyle, .dotGrid)

        store.paperStyle = .squareGrid
        store.loadIncomingCapture(sampleImage(), viewportSize: CGSize(width: 1000, height: 800))
        XCTAssertEqual(store.paperStyle, .squareGrid)
    }
}
