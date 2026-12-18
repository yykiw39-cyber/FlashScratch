import XCTest
import PencilKit
import UIKit
@testable import FlashScratch

@MainActor
final class WorldUndoCoordinatorTests: XCTestCase {
    private func makeStrokeDrawing(at point: CGPoint) -> PKDrawing {
        let ink = PKInk(.pen, color: .black)
        let points = [
            PKStrokePoint(location: point, timeOffset: 0, size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2),
            PKStrokePoint(location: CGPoint(x: point.x + 20, y: point.y + 20), timeOffset: 0.1, size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        ]
        let path = PKStrokePath(controlPoints: points, creationDate: Date())
        return PKDrawing(strokes: [PKStroke(ink: ink, path: path)])
    }

    private func firstWorldPoint(in drawing: PKDrawing?) -> CGPoint? {
        guard let stroke = drawing?.strokes.first, !stroke.path.isEmpty else {
            return nil
        }
        return stroke.path[0].location.applying(stroke.transform)
    }

    func testUndoAndRedoTranslateCoordinatesAfterOriginShift() {
        let image = UIImage(systemName: "star")!
        let sticker0 = StickerImageItem(id: UUID(), image: image, worldFrame: CGRect(x: 500, y: 500, width: 100, height: 100), isLocked: true)
        let s0 = CanvasSnapshot(drawing: PKDrawing(), originOffset: .zero, stickers: [sticker0])
        let s1 = CanvasSnapshot(drawing: makeStrokeDrawing(at: CGPoint(x: 300, y: 400)), originOffset: .zero, stickers: [sticker0])

        let coordinator = WorldUndoCoordinator(initialSnapshot: s0)
        coordinator.recordCommit(s1)

        // Canvas expanded left+up by (1200, 1200); user then adds another state at new origin
        let currentOffset = CGPoint(x: 1200, y: 1200)
        let s2 = CanvasSnapshot(drawing: makeStrokeDrawing(at: CGPoint(x: 1500, y: 1600)), originOffset: currentOffset, stickers: [
            StickerImageItem(id: sticker0.id, image: image, worldFrame: CGRect(x: 1700, y: 1700, width: 100, height: 100), isLocked: true)
        ])
        coordinator.recordCommit(s2)

        let undone = coordinator.undo(currentOriginOffset: currentOffset)
        XCTAssertEqual(undone?.stickers.first?.worldFrame.origin, CGPoint(x: 1700, y: 1700))
        XCTAssertEqual(firstWorldPoint(in: undone?.drawing)?.x ?? -1, 1500, accuracy: 0.5)
        XCTAssertEqual(firstWorldPoint(in: undone?.drawing)?.y ?? -1, 1600, accuracy: 0.5)

        let redone = coordinator.redo(currentOriginOffset: currentOffset)
        XCTAssertEqual(redone?.stickers.first?.worldFrame.origin, CGPoint(x: 1700, y: 1700))
    }

    func testResetClearsAllUndoAndRedoHistory() {
        let empty = CanvasSnapshot(drawing: PKDrawing(), originOffset: .zero, stickers: [])
        let coordinator = WorldUndoCoordinator(initialSnapshot: empty)
        coordinator.recordCommit(CanvasSnapshot(drawing: makeStrokeDrawing(at: CGPoint(x: 10, y: 10)), originOffset: .zero, stickers: []))
        _ = coordinator.undo(currentOriginOffset: .zero)
        XCTAssertTrue(coordinator.canRedo)

        coordinator.reset(with: empty)
        XCTAssertFalse(coordinator.canUndo)
        XCTAssertFalse(coordinator.canRedo)
    }

    func testRepeatedUndoAndRedoAcrossMultipleOriginShifts() {
        let image = UIImage()
        let stickerID = UUID()
        let s0 = CanvasSnapshot(
            drawing: PKDrawing(),
            originOffset: .zero,
            stickers: [StickerImageItem(id: stickerID, image: image, worldFrame: CGRect(x: 100, y: 200, width: 80, height: 80))]
        )
        let s1Offset = CGPoint(x: 1200, y: 1200)
        let s1 = CanvasSnapshot(
            drawing: makeStrokeDrawing(at: CGPoint(x: 1300, y: 1400)),
            originOffset: s1Offset,
            stickers: [StickerImageItem(id: stickerID, image: image, worldFrame: CGRect(x: 1350, y: 1450, width: 80, height: 80))]
        )
        let s2Offset = CGPoint(x: 2400, y: 2400)
        let s2 = CanvasSnapshot(
            drawing: makeStrokeDrawing(at: CGPoint(x: 2600, y: 2700)),
            originOffset: s2Offset,
            stickers: [StickerImageItem(id: stickerID, image: image, worldFrame: CGRect(x: 2550, y: 2650, width: 80, height: 80))]
        )

        let coordinator = WorldUndoCoordinator(initialSnapshot: s0)
        coordinator.recordCommit(s1)
        coordinator.recordCommit(s2)

        // Undo to s1 while origin is at (2400, 2400) -> delta from s1 is (1200, 1200)
        let undone1 = coordinator.undo(currentOriginOffset: s2Offset)
        XCTAssertEqual(undone1?.originOffset, s2Offset)
        XCTAssertEqual(undone1?.stickers.first?.worldFrame.origin, CGPoint(x: 2550, y: 2650))
        XCTAssertEqual(firstWorldPoint(in: undone1?.drawing)?.x ?? -1, 2500, accuracy: 0.5)
        XCTAssertEqual(firstWorldPoint(in: undone1?.drawing)?.y ?? -1, 2600, accuracy: 0.5)

        // Origin shifts again before undoing back to s0
        let s3Offset = CGPoint(x: 3600, y: 3600)
        let undone0 = coordinator.undo(currentOriginOffset: s3Offset)
        XCTAssertEqual(undone0?.originOffset, s3Offset)
        XCTAssertEqual(undone0?.stickers.first?.worldFrame.origin, CGPoint(x: 3700, y: 3800))
        XCTAssertTrue(undone0?.drawing.strokes.isEmpty ?? false)

        // Redo s1 and s2 at the (3600, 3600) origin
        let redone1 = coordinator.redo(currentOriginOffset: s3Offset)
        XCTAssertEqual(redone1?.originOffset, s3Offset)
        XCTAssertEqual(redone1?.stickers.first?.worldFrame.origin, CGPoint(x: 3750, y: 3850))
        XCTAssertEqual(firstWorldPoint(in: redone1?.drawing)?.x ?? -1, 3700, accuracy: 0.5)
        XCTAssertEqual(firstWorldPoint(in: redone1?.drawing)?.y ?? -1, 3800, accuracy: 0.5)

        let redone2 = coordinator.redo(currentOriginOffset: s3Offset)
        XCTAssertEqual(redone2?.originOffset, s3Offset)
        XCTAssertEqual(redone2?.stickers.first?.worldFrame.origin, CGPoint(x: 3750, y: 3850))
        XCTAssertEqual(firstWorldPoint(in: redone2?.drawing)?.x ?? -1, 3800, accuracy: 0.5)
        XCTAssertEqual(firstWorldPoint(in: redone2?.drawing)?.y ?? -1, 3900, accuracy: 0.5)
    }

    func testDuplicateRecordCommitIsIgnoredAndDoesNotClearRedoStack() {
        let image = UIImage()
        let sticker = StickerImageItem(id: UUID(), image: image, worldFrame: CGRect(x: 10, y: 20, width: 100, height: 100))
        let root = CanvasSnapshot(drawing: PKDrawing(), originOffset: .zero, stickers: [sticker])
        let next = CanvasSnapshot(drawing: makeStrokeDrawing(at: CGPoint(x: 50, y: 50)), originOffset: .zero, stickers: [sticker])

        let coordinator = WorldUndoCoordinator(initialSnapshot: root)
        coordinator.recordCommit(root)
        XCTAssertFalse(coordinator.canUndo)

        coordinator.recordCommit(next)
        XCTAssertTrue(coordinator.canUndo)

        // Undo back to root, then re-commit root (no-op duplicate) -> redo stack must survive
        _ = coordinator.undo(currentOriginOffset: .zero)
        XCTAssertFalse(coordinator.canUndo)
        XCTAssertTrue(coordinator.canRedo)

        coordinator.recordCommit(root)
        XCTAssertFalse(coordinator.canUndo)
        XCTAssertTrue(coordinator.canRedo)

        // Committing a genuinely different snapshot clears redo stack
        let branch = CanvasSnapshot(drawing: makeStrokeDrawing(at: CGPoint(x: 90, y: 90)), originOffset: .zero, stickers: [sticker])
        coordinator.recordCommit(branch)
        XCTAssertTrue(coordinator.canUndo)
        XCTAssertFalse(coordinator.canRedo)
    }

    func testHistoryPrunesOldestEntriesBeyondMaxHistoryDepth() {
        XCTAssertEqual(WorldUndoCoordinator.maxHistoryDepth, 40)

        let image = UIImage()
        let stickerID = UUID()
        let root = CanvasSnapshot(
            drawing: PKDrawing(),
            originOffset: .zero,
            stickers: [StickerImageItem(id: stickerID, image: image, worldFrame: CGRect(x: 0, y: 0, width: 80, height: 80))]
        )
        let coordinator = WorldUndoCoordinator(initialSnapshot: root)

        let totalCommits = WorldUndoCoordinator.maxHistoryDepth + 5
        for step in 1...totalCommits {
            let snapshot = CanvasSnapshot(
                drawing: PKDrawing(),
                originOffset: .zero,
                stickers: [StickerImageItem(id: stickerID, image: image, worldFrame: CGRect(x: CGFloat(step * 10), y: 0, width: 80, height: 80))]
            )
            coordinator.recordCommit(snapshot)
        }

        var undoCount = 0
        var lastRestored: CanvasSnapshot?
        while let restored = coordinator.undo(currentOriginOffset: .zero) {
            undoCount += 1
            lastRestored = restored
        }

        XCTAssertEqual(undoCount, WorldUndoCoordinator.maxHistoryDepth)
        XCTAssertEqual(lastRestored?.stickers.first?.worldFrame.origin.x, 50)
        XCTAssertFalse(coordinator.canUndo)
    }

    func testEmptyBoundaryUndoAndRedoReturnNil() {
        let root = CanvasSnapshot(drawing: PKDrawing(), originOffset: .zero, stickers: [])
        let coordinator = WorldUndoCoordinator(initialSnapshot: root)

        XCTAssertFalse(coordinator.canUndo)
        XCTAssertFalse(coordinator.canRedo)
        XCTAssertNil(coordinator.undo(currentOriginOffset: .zero))
        XCTAssertNil(coordinator.redo(currentOriginOffset: .zero))

        let next = CanvasSnapshot(drawing: makeStrokeDrawing(at: CGPoint(x: 20, y: 30)), originOffset: .zero, stickers: [])
        coordinator.recordCommit(next)
        XCTAssertNotNil(coordinator.undo(currentOriginOffset: .zero))
        XCTAssertNil(coordinator.undo(currentOriginOffset: .zero))
        XCTAssertNotNil(coordinator.redo(currentOriginOffset: .zero))
        XCTAssertNil(coordinator.redo(currentOriginOffset: .zero))
    }
}
