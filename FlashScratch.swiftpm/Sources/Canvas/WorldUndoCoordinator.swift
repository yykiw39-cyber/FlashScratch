import CoreGraphics
import Foundation
import PencilKit

/// Value snapshot capturing strokes, sticker frames, and the active world origin offset.
struct CanvasSnapshot: Equatable {
    let drawing: PKDrawing
    let originOffset: CGPoint
    let stickers: [StickerImageItem]
}

/// Manages a bounded world-coordinate undo/redo stack that compensates for 4-way origin shifts.
@MainActor
final class WorldUndoCoordinator {
    static let maxHistoryDepth = 40

    private var undoStack: [CanvasSnapshot]
    private var redoStack: [CanvasSnapshot] = []

    var canUndo: Bool {
        undoStack.count > 1
    }

    var canRedo: Bool {
        !redoStack.isEmpty
    }

    init(initialSnapshot: CanvasSnapshot) {
        self.undoStack = [initialSnapshot]
    }

    /// Records a new committed state, ignoring exact duplicates and trimming beyond `maxHistoryDepth`.
    func recordCommit(_ snapshot: CanvasSnapshot) {
        guard undoStack.last != snapshot else {
            return
        }
        undoStack.append(snapshot)
        let maxCount = Self.maxHistoryDepth + 1
        if undoStack.count > maxCount {
            undoStack.removeFirst(undoStack.count - maxCount)
        }
        redoStack.removeAll()
    }

    /// Steps backward one state and translates strokes and stickers into `currentOriginOffset` space.
    func undo(currentOriginOffset: CGPoint) -> CanvasSnapshot? {
        guard undoStack.count > 1 else {
            return nil
        }
        let current = undoStack.removeLast()
        redoStack.append(current)
        guard let target = undoStack.last else {
            return nil
        }
        return translatedSnapshot(target, to: currentOriginOffset)
    }

    /// Steps forward one state and translates strokes and stickers into `currentOriginOffset` space.
    func redo(currentOriginOffset: CGPoint) -> CanvasSnapshot? {
        guard let target = redoStack.popLast() else {
            return nil
        }
        undoStack.append(target)
        return translatedSnapshot(target, to: currentOriginOffset)
    }

    /// Clears all undo and redo history and establishes `snapshot` as the new root state.
    func reset(with snapshot: CanvasSnapshot) {
        undoStack = [snapshot]
        redoStack.removeAll()
    }

    private func translatedSnapshot(
        _ target: CanvasSnapshot,
        to currentOriginOffset: CGPoint
    ) -> CanvasSnapshot {
        let deltaX = currentOriginOffset.x - target.originOffset.x
        let deltaY = currentOriginOffset.y - target.originOffset.y
        guard deltaX != 0 || deltaY != 0 else {
            return CanvasSnapshot(
                drawing: target.drawing,
                originOffset: currentOriginOffset,
                stickers: target.stickers
            )
        }

        let transform = CGAffineTransform(translationX: deltaX, y: deltaY)
        let shiftedDrawing = target.drawing.transformed(using: transform)
        let shiftedStickers = target.stickers.map { item in
            var shiftedItem = item
            shiftedItem.worldFrame = item.worldFrame.offsetBy(dx: deltaX, dy: deltaY)
            return shiftedItem
        }

        return CanvasSnapshot(
            drawing: shiftedDrawing,
            originOffset: currentOriginOffset,
            stickers: shiftedStickers
        )
    }
}
