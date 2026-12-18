import CoreGraphics
import Foundation
import Observation
import PencilKit
import UIKit

/// Pure in-memory session store coordinating stickers, PencilKit strokes, origin shifts, and undo/redo.
@Observable
@MainActor
final class ScratchpadStore {
    var stickers: [StickerImageItem] = []
    var selectedStickerID: UUID?
    var drawing: PKDrawing = PKDrawing()
    var originOffset: CGPoint = .zero
    var pencilOnlyMode: Bool = true
    var paperStyle: CanvasPaperStyle = .blank
    var pencilDetectedToastShown: Bool = false
    var resetGeneration: UUID = UUID()
    var latestViewportSize: CGSize = CGSize(width: 1024, height: 768)
    var toastMessage: String? {
        didSet {
            if toastMessage != nil {
                toastRevision &+= 1
            }
        }
    }
    private(set) var toastRevision: Int = 0

    var canClear: Bool {
        !stickers.isEmpty || !drawing.strokes.isEmpty
    }

    private(set) var canUndo: Bool = false
    private(set) var canRedo: Bool = false

    private let captureDirectory: URL?
    private let undoCoordinator: WorldUndoCoordinator

    init(captureDirectory: URL? = nil) {
        self.captureDirectory = captureDirectory
        self.undoCoordinator = WorldUndoCoordinator(
            initialSnapshot: CanvasSnapshot(
                drawing: PKDrawing(),
                originOffset: .zero,
                stickers: []
            )
        )
    }

    /// Replaces the active canvas with a locked screenshot centered at initial world midpoint and resets undo history.
    func loadIncomingCapture(_ image: UIImage, viewportSize: CGSize? = nil) {
        guard isValidSize(image.size) else {
            toastMessage = "无法读取图片，当前草稿已保留"
            return
        }

        let targetViewport = resolvedViewportSize(viewportSize)
        let targetRect = centeredInitialWorldRect(for: targetViewport)
        let frame = fittedStickerFrame(imageSize: image.size, in: targetRect, fillRatio: 0.78)

        originOffset = .zero
        drawing = PKDrawing()
        selectedStickerID = nil
        stickers = [StickerImageItem(image: image, worldFrame: frame, isLocked: true)]
        toastMessage = nil
        resetHistoryToCurrentSnapshot()
        resetGeneration = UUID()
    }

    /// Consumes a pending temporary screenshot once and loads it without disturbing existing work if none exists.
    func consumePendingCaptureIfAvailable(viewportSize: CGSize? = nil) {
        let image: UIImage?
        if let captureDirectory {
            image = CaptureStorage.consumePendingCapture(in: captureDirectory)
        } else {
            image = CaptureStorage.consumePendingCapture()
        }
        guard let image else {
            return
        }
        loadIncomingCapture(image, viewportSize: viewportSize)
    }

    /// Inserts a movable sticker centered in `visibleWorldRect` while preserving all existing ink and stickers.
    func insertSticker(_ image: UIImage, visibleWorldRect: CGRect) {
        guard isValidSize(image.size) else {
            toastMessage = "无法插入无效图片，当前草稿已保留"
            return
        }

        commitStickerSelection()

        let targetRect: CGRect
        let standardizedVisible = visibleWorldRect.standardized
        if isFiniteRect(standardizedVisible),
           standardizedVisible.width > 0,
           standardizedVisible.height > 0 {
            targetRect = standardizedVisible
        } else {
            targetRect = centeredInitialWorldRect(for: resolvedViewportSize(nil))
        }

        let frame = fittedStickerFrame(imageSize: image.size, in: targetRect, fillRatio: 0.6)
        let item = StickerImageItem(image: image, worldFrame: frame, isLocked: false)
        stickers.append(item)
        selectedStickerID = item.id
        commitCurrentSnapshot()
    }

    /// Updates a sticker's world-space frame with minimum-dimension clamping and optional undo commit.
    func updateStickerFrame(id: UUID, worldFrame: CGRect, commitToUndo: Bool) {
        let standardized = worldFrame.standardized
        guard isFiniteRect(standardized),
              let index = stickers.firstIndex(where: { $0.id == id }) else {
            return
        }

        let imageSize = stickers[index].image.size
        let aspectRatio: CGFloat? = isValidSize(imageSize) ? imageSize.width / imageSize.height : nil
        stickers[index].worldFrame = InfiniteCanvasMath.clampedStickerFrame(standardized, aspectRatio: aspectRatio)

        if commitToUndo {
            commitCurrentSnapshot()
        }
    }

    /// Unlocks and selects a sticker by identifier, or locks all stickers when `id` is nil or absent.
    func selectSticker(id: UUID?) {
        guard let id,
              let targetIndex = stickers.firstIndex(where: { $0.id == id }) else {
            commitStickerSelection()
            return
        }

        for index in stickers.indices {
            stickers[index].isLocked = (index != targetIndex)
        }
        selectedStickerID = id
    }

    /// Locks the active sticker and exits sticker-adjustment mode without recording a selection-only undo step.
    func commitStickerSelection() {
        for index in stickers.indices where !stickers[index].isLocked {
            stickers[index].isLocked = true
        }
        selectedStickerID = nil
    }

    /// Removes a sticker by identifier and records an undoable snapshot.
    func deleteSticker(id: UUID) {
        guard let index = stickers.firstIndex(where: { $0.id == id }) else {
            return
        }
        stickers.remove(at: index)
        if selectedStickerID == id {
            selectedStickerID = nil
        }
        commitCurrentSnapshot()
    }

    /// Records a user drawing change onto the world-coordinate undo stack.
    func commitDrawingChange(_ newDrawing: PKDrawing) {
        guard newDrawing != drawing else {
            return
        }
        drawing = newDrawing
        commitCurrentSnapshot()
    }

    /// Shifts world origin, stickers, and strokes after top/left expansion without adding a bogus undo entry.
    func applyOriginExpansion(delta: CGPoint) {
        guard delta.x.isFinite, delta.y.isFinite, delta.x != 0 || delta.y != 0 else {
            return
        }

        originOffset = CGPoint(x: originOffset.x + delta.x, y: originOffset.y + delta.y)
        for index in stickers.indices {
            stickers[index].worldFrame = stickers[index].worldFrame.offsetBy(dx: delta.x, dy: delta.y)
        }
        if !drawing.strokes.isEmpty {
            drawing = drawing.transformed(using: CGAffineTransform(translationX: delta.x, y: delta.y))
        }
    }

    /// Marks first Pencil input without overriding an explicit user toggle back to finger drawing.
    func registerPencilStrokeIfNeeded() {
        guard !pencilDetectedToastShown else {
            return
        }
        pencilDetectedToastShown = true
        if !pencilOnlyMode {
            pencilOnlyMode = true
            toastMessage = "已开启仅 Apple Pencil 书写（单指拖动，双指缩放）"
        }
    }

    /// Toggles between pencil-only drawing and finger+pencil drawing.
    func togglePencilOnlyMode() {
        pencilOnlyMode.toggle()
    }

    /// Restores the previous snapshot translated into the current origin coordinate space.
    func undo() {
        guard let snapshot = undoCoordinator.undo(currentOriginOffset: originOffset) else {
            return
        }
        applyRestoredSnapshot(snapshot)
    }

    /// Restores the next snapshot translated into the current origin coordinate space.
    func redo() {
        guard let snapshot = undoCoordinator.redo(currentOriginOffset: originOffset) else {
            return
        }
        applyRestoredSnapshot(snapshot)
    }

    /// Immediately wipes all in-memory stickers, ink, selection, undo history, and temporary capture files.
    func clearAll() {
        stickers = []
        selectedStickerID = nil
        drawing = PKDrawing()
        originOffset = .zero
        resetHistoryToCurrentSnapshot()
        if let captureDirectory {
            CaptureStorage.purgeTemporaryCaptures(in: captureDirectory)
        } else {
            CaptureStorage.purgeTemporaryCaptures()
        }
        resetGeneration = UUID()
        toastMessage = "已销毁（点左上角返回课件，或划走侧拉窗）"
    }

    private func currentSnapshot() -> CanvasSnapshot {
        CanvasSnapshot(
            drawing: drawing,
            originOffset: originOffset,
            stickers: stickers
        )
    }

    private func applyRestoredSnapshot(_ snapshot: CanvasSnapshot) {
        drawing = snapshot.drawing
        originOffset = snapshot.originOffset

        var restoredStickers = snapshot.stickers
        if let selectedID = selectedStickerID,
           let selectedIndex = restoredStickers.firstIndex(where: { $0.id == selectedID }) {
            for index in restoredStickers.indices {
                restoredStickers[index].isLocked = (index != selectedIndex)
            }
        } else {
            selectedStickerID = nil
            for index in restoredStickers.indices {
                restoredStickers[index].isLocked = true
            }
        }
        stickers = restoredStickers
        syncUndoAvailability()
    }

    private func commitCurrentSnapshot() {
        undoCoordinator.recordCommit(currentSnapshot())
        syncUndoAvailability()
    }

    private func resetHistoryToCurrentSnapshot() {
        undoCoordinator.reset(with: currentSnapshot())
        syncUndoAvailability()
    }

    private func syncUndoAvailability() {
        let nextCanUndo = undoCoordinator.canUndo
        if canUndo != nextCanUndo {
            canUndo = nextCanUndo
        }
        let nextCanRedo = undoCoordinator.canRedo
        if canRedo != nextCanRedo {
            canRedo = nextCanRedo
        }
    }

    private func resolvedViewportSize(_ viewportSize: CGSize?) -> CGSize {
        if let viewportSize, isValidSize(viewportSize) {
            return viewportSize
        }
        if isValidSize(latestViewportSize) {
            return latestViewportSize
        }
        return CGSize(width: 1024, height: 768)
    }

    private func centeredInitialWorldRect(for viewportSize: CGSize) -> CGRect {
        let canvasSize = InfiniteCanvasMath.initialCanvasSize
        return CGRect(
            x: (canvasSize.width - viewportSize.width) / 2,
            y: (canvasSize.height - viewportSize.height) / 2,
            width: viewportSize.width,
            height: viewportSize.height
        )
    }

    private func fittedStickerFrame(
        imageSize: CGSize,
        in visibleWorldRect: CGRect,
        fillRatio: CGFloat
    ) -> CGRect {
        var frame = InfiniteCanvasMath.centeredStickerFrame(
            imageSize: imageSize,
            visibleWorldRect: visibleWorldRect,
            fillRatio: fillRatio
        )
        if frame.width < InfiniteCanvasMath.minimumStickerDimension ||
            frame.height < InfiniteCanvasMath.minimumStickerDimension {
            let aspectRatio = imageSize.width / imageSize.height
            let clamped = InfiniteCanvasMath.clampedStickerFrame(frame, aspectRatio: aspectRatio)
            frame = CGRect(
                x: visibleWorldRect.midX - clamped.width / 2,
                y: visibleWorldRect.midY - clamped.height / 2,
                width: clamped.width,
                height: clamped.height
            )
        }
        return frame
    }

    private func isValidSize(_ size: CGSize) -> Bool {
        size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0
    }

    private func isFiniteRect(_ rect: CGRect) -> Bool {
        rect.origin.x.isFinite &&
            rect.origin.y.isFinite &&
            rect.size.width.isFinite &&
            rect.size.height.isFinite
    }
}
