import CoreGraphics
import Foundation
import PencilKit
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Bridges PencilKit, the world-synced sticker stage, and GoodNotes-style pencil ergonomics into SwiftUI.
@MainActor
struct InfiniteScratchpadRepresentable: UIViewRepresentable {
    @Bindable var store: ScratchpadStore
    @Binding var visibleWorldRect: CGRect
    @Binding var isToolPickerVisible: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> ScratchpadContainerView {
        let containerView = ScratchpadContainerView()
        context.coordinator.configure(
            containerView: containerView,
            store: store,
            isToolPickerVisible: isToolPickerVisible,
            visibleWorldRectBinding: $visibleWorldRect,
            isToolPickerVisibleBinding: $isToolPickerVisible
        )
        return containerView
    }

    func updateUIView(_ uiView: ScratchpadContainerView, context: Context) {
        context.coordinator.update(
            containerView: uiView,
            store: store,
            isToolPickerVisible: isToolPickerVisible,
            visibleWorldRectBinding: $visibleWorldRect,
            isToolPickerVisibleBinding: $isToolPickerVisible
        )
    }

    static func dismantleUIView(_ uiView: ScratchpadContainerView, coordinator: Coordinator) {
        coordinator.teardown(containerView: uiView)
    }
}

/// Custom `PKCanvasView` subclass disabling UIKit's responder-chain `UndoManager` so `WorldUndoCoordinator` stays sole undo source.
@MainActor
private final class ScratchpadCanvasView: PKCanvasView {
    override var undoManager: UndoManager? { nil }
}

/// Root UIKit container stacking the sticker stage, transparent PencilKit canvas, and active selection overlay.
final class ScratchpadContainerView: UIView {
    fileprivate let paperBackgroundView = PaperBackgroundView()
    fileprivate let stickerStageView = StickerStageView()
    let canvasView: PKCanvasView = ScratchpadCanvasView()
    fileprivate let selectionOverlayView = StickerSelectionOverlayView()

    var onAttachedToWindow: (() -> Void)?
    var onLayoutDidChange: (() -> Void)?

    private(set) var isLayingOutSubviews = false
    private var lastLaidOutSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupHierarchy()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            onAttachedToWindow?()
        }
    }

    override func layoutSubviews() {
        isLayingOutSubviews = true
        defer { isLayingOutSubviews = false }
        super.layoutSubviews()
        let currentSize = bounds.size
        guard currentSize.width > 0, currentSize.height > 0 else {
            return
        }

        if paperBackgroundView.frame != bounds {
            paperBackgroundView.frame = bounds
        }
        if canvasView.frame != bounds {
            canvasView.frame = bounds
        }
        if selectionOverlayView.frame != bounds {
            selectionOverlayView.frame = bounds
        }

        if lastLaidOutSize != currentSize {
            lastLaidOutSize = currentSize
            onLayoutDidChange?()
        }
    }

    private func setupHierarchy() {
        backgroundColor = .white
        clipsToBounds = true

        stickerStageView.layer.anchorPoint = .zero
        stickerStageView.layer.position = .zero
        stickerStageView.clipsToBounds = false
        stickerStageView.isUserInteractionEnabled = false

        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        // Keep ink rendering consistent with the pure-white paper and lecture screenshots even in iPadOS Dark Mode.
        canvasView.overrideUserInterfaceStyle = .light
        canvasView.minimumZoomScale = InfiniteCanvasMath.minZoomScale
        canvasView.maximumZoomScale = InfiniteCanvasMath.maxZoomScale
        canvasView.contentSize = InfiniteCanvasMath.initialCanvasSize
        canvasView.alwaysBounceHorizontal = true
        canvasView.alwaysBounceVertical = true
        canvasView.bouncesZoom = true
        canvasView.showsHorizontalScrollIndicator = false
        canvasView.showsVerticalScrollIndicator = false
        canvasView.contentInsetAdjustmentBehavior = .never
        canvasView.drawingPolicy = .pencilOnly
        canvasView.tool = PKInkingTool(.pen, color: .black, width: 3.5)

        selectionOverlayView.isHidden = true

        addSubview(paperBackgroundView)
        addSubview(stickerStageView)
        addSubview(canvasView)
        addSubview(selectionOverlayView)
    }
}

/// Coordinates PencilKit delegates, 4-directional infinite expansion, tool picker, Pencil double-tap, and sticker editing.
@MainActor
final class Coordinator: NSObject,
    PKCanvasViewDelegate,
    PKToolPickerObserver,
    UIPencilInteractionDelegate,
    UIGestureRecognizerDelegate {
    private let toolPicker = PKToolPicker()

    private weak var containerView: ScratchpadContainerView?
    private weak var store: ScratchpadStore?
    private var visibleWorldRectBinding: Binding<CGRect>?
    private var isToolPickerVisibleBinding: Binding<Bool>?

    private var worldCanvasSize: CGSize = InfiniteCanvasMath.initialCanvasSize
    private var lastResetGeneration: UUID?
    private var lastAppliedToolPickerVisible: Bool?
    private var desiredToolPickerVisible: Bool = true

    private var isAdjustingBounds = false
    private var isProgrammaticDrawingUpdate = false
    private var isUpdatingFromSwiftUI = false
    private var isInLayoutPass = false
    private var isSyncingToolPicker = false
    private var hasCompletedInitialLayout = false
    private var hasConfiguredInteractions = false
    private var sawPencilTouch = false
    private var pencilToolStrokeInProgress = false

    private var isObservingToolPicker = false
    private var hasScheduledDeferredBindingSync = false
    private var hasScheduledLayoutExpansion = false
    private var pendingToolPickerVisible: Bool?
    private var currentObservedTool: PKTool = PKInkingTool(.pen, color: .black, width: 3.5)
    private var previousTool: PKTool?
    private var lastNonEraserTool: PKTool = PKInkingTool(.pen, color: .black, width: 3.5)
    private var pendingVisibleWorldRect: CGRect?
    private var lastPublishedVisibleWorldRect: CGRect?

    private var visibleRectThrottleTask: Task<Void, Never>?
    private var toolPickerRetryTask: Task<Void, Never>?

    private weak var longPressGesture: UILongPressGestureRecognizer?
    private weak var tapToCommitGesture: UITapGestureRecognizer?
    private weak var pencilDetectorGesture: PencilTouchObserverGestureRecognizer?
    private var pencilInteraction: UIPencilInteraction?

    private var isInUnsafeStateMutationContext: Bool {
        isUpdatingFromSwiftUI || isInLayoutPass || (containerView?.isLayingOutSubviews ?? false)
    }

    func configure(
        containerView: ScratchpadContainerView,
        store: ScratchpadStore,
        isToolPickerVisible: Bool,
        visibleWorldRectBinding: Binding<CGRect>,
        isToolPickerVisibleBinding: Binding<Bool>
    ) {
        self.containerView = containerView
        self.store = store
        self.visibleWorldRectBinding = visibleWorldRectBinding
        self.isToolPickerVisibleBinding = isToolPickerVisibleBinding
        self.desiredToolPickerVisible = isToolPickerVisible
        self.lastResetGeneration = store.resetGeneration

        let canvasView = containerView.canvasView
        canvasView.delegate = self
        syncObservedToolsFromCanvas(canvasView)

        if !hasConfiguredInteractions {
            hasConfiguredInteractions = true
            setupGesturesAndInteractions(in: containerView)
        }

        containerView.onAttachedToWindow = { [weak self] in
            guard let self else {
                return
            }
            self.attachToWindowIfNeeded()
        }

        containerView.onLayoutDidChange = { [weak self] in
            guard let self else {
                return
            }
            self.handleLayoutDidChange()
        }

        containerView.selectionOverlayView.onInteractionBegan = { [weak self] in
            guard let canvasView = self?.containerView?.canvasView else {
                return
            }
            // Stop scroll inertia before dragging/resizing so origin expansion cannot shift dragStartWorldFrame mid-gesture.
            canvasView.setContentOffset(canvasView.contentOffset, animated: false)
        }

        containerView.selectionOverlayView.onUpdateFrame = { [weak self] stickerID, worldFrame, commitToUndo in
            guard let self, let store = self.store, let containerView = self.containerView else {
                return
            }
            store.updateStickerFrame(id: stickerID, worldFrame: worldFrame, commitToUndo: commitToUndo)
            self.syncStickersAndOverlay(in: containerView, store: store)
        }

        containerView.selectionOverlayView.onCommit = { [weak self] in
            guard let self, let store = self.store, let containerView = self.containerView else {
                return
            }
            store.commitStickerSelection()
            self.syncStickersAndOverlay(in: containerView, store: store)
        }

        containerView.selectionOverlayView.onDelete = { [weak self] stickerID in
            guard let self, let store = self.store, let containerView = self.containerView else {
                return
            }
            store.deleteSticker(id: stickerID)
            self.syncStickersAndOverlay(in: containerView, store: store)
        }

        update(
            containerView: containerView,
            store: store,
            isToolPickerVisible: isToolPickerVisible,
            visibleWorldRectBinding: visibleWorldRectBinding,
            isToolPickerVisibleBinding: isToolPickerVisibleBinding
        )
    }

    func update(
        containerView: ScratchpadContainerView,
        store: ScratchpadStore,
        isToolPickerVisible: Bool,
        visibleWorldRectBinding: Binding<CGRect>,
        isToolPickerVisibleBinding: Binding<Bool>
    ) {
        // Read all observed store properties unconditionally so SwiftUI Observation tracks every state change.
        let resetGeneration = store.resetGeneration
        let targetDrawing = store.drawing
        let targetStickers = store.stickers
        let targetSelectedID = store.selectedStickerID
        let targetPencilOnlyMode = store.pencilOnlyMode
        let targetPaperStyle = store.paperStyle

        self.containerView = containerView
        self.store = store
        self.visibleWorldRectBinding = visibleWorldRectBinding
        self.isToolPickerVisibleBinding = isToolPickerVisibleBinding
        self.desiredToolPickerVisible = isToolPickerVisible

        isUpdatingFromSwiftUI = true
        defer { isUpdatingFromSwiftUI = false }

        let canvasView = containerView.canvasView
        let desiredPolicy: PKCanvasViewDrawingPolicy = targetPencilOnlyMode ? .pencilOnly : .anyInput
        if canvasView.drawingPolicy != desiredPolicy {
            canvasView.drawingPolicy = desiredPolicy
        }

        if lastResetGeneration != resetGeneration {
            lastResetGeneration = resetGeneration
            resetCanvas(in: containerView, targetDrawing: targetDrawing)
        } else if canvasView.drawing != targetDrawing {
            isProgrammaticDrawingUpdate = true
            canvasView.drawing = targetDrawing
            isProgrammaticDrawingUpdate = false
        }

        syncStickersAndOverlay(
            in: containerView,
            stickers: targetStickers,
            selectedStickerID: targetSelectedID
        )
        containerView.paperBackgroundView.update(
            style: targetPaperStyle,
            contentOffset: canvasView.contentOffset,
            zoomScale: canvasView.zoomScale,
            originOffset: store.originOffset
        )
        syncToolPickerVisibility(in: canvasView, isVisible: isToolPickerVisible)
    }

    func teardown(containerView: ScratchpadContainerView) {
        visibleRectThrottleTask?.cancel()
        visibleRectThrottleTask = nil
        toolPickerRetryTask?.cancel()
        toolPickerRetryTask = nil
        sawPencilTouch = false
        pencilToolStrokeInProgress = false
        let canvasView = containerView.canvasView
        if isObservingToolPicker {
            toolPicker.setVisible(false, forFirstResponder: canvasView)
            toolPicker.removeObserver(canvasView)
            toolPicker.removeObserver(self)
            isObservingToolPicker = false
        }
        if let pencilInteraction {
            canvasView.removeInteraction(pencilInteraction)
        }
        pencilInteraction?.delegate = nil
        pencilInteraction = nil
        pencilDetectorGesture?.onPencilTouchBegan = nil
        pencilDetectorGesture?.onPencilTouchEnded = nil
        pencilDetectorGesture?.delegate = nil
        pencilDetectorGesture = nil
        longPressGesture?.delegate = nil
        longPressGesture = nil
        tapToCommitGesture?.delegate = nil
        tapToCommitGesture = nil
        canvasView.delegate = nil
        containerView.onAttachedToWindow = nil
        containerView.onLayoutDidChange = nil
        containerView.selectionOverlayView.onInteractionBegan = nil
        containerView.selectionOverlayView.onUpdateFrame = nil
        containerView.selectionOverlayView.onCommit = nil
        containerView.selectionOverlayView.onDelete = nil
        containerView.selectionOverlayView.updateObscuredFrame(.zero)
    }

    // MARK: - PKCanvasViewDelegate & UIScrollViewDelegate

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isProgrammaticDrawingUpdate, !isAdjustingBounds, let store else {
            return
        }
        let updatedDrawing = canvasView.drawing
        guard updatedDrawing != store.drawing else {
            return
        }
        store.commitDrawingChange(updatedDrawing)
    }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        if sawPencilTouch {
            pencilToolStrokeInProgress = true
            if let store, store.selectedStickerID != nil {
                store.commitStickerSelection()
                if let containerView {
                    syncStickersAndOverlay(in: containerView, store: store)
                }
            }
        } else {
            pencilToolStrokeInProgress = false
        }
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        guard sawPencilTouch || pencilToolStrokeInProgress else {
            return
        }
        sawPencilTouch = false
        pencilToolStrokeInProgress = false
        store?.registerPencilStrokeIfNeeded()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isAdjustingBounds, let containerView, let store else {
            return
        }
        if hasCompletedInitialLayout,
           !containerView.canvasView.isZooming,
           !containerView.canvasView.isZoomBouncing {
            if isInUnsafeStateMutationContext {
                scheduleDeferredLayoutExpansion()
            } else {
                expandCanvasIfNeeded(in: containerView, store: store)
            }
        }
        syncViewportDependents(in: containerView, store: store, forceImmediateBindingSync: false)
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        guard !isAdjustingBounds, let containerView, let store else {
            return
        }
        syncViewportDependents(in: containerView, store: store, forceImmediateBindingSync: false)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard !decelerate, !isAdjustingBounds, let containerView, let store else {
            return
        }
        syncViewportDependents(in: containerView, store: store, forceImmediateBindingSync: true)
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard !isAdjustingBounds, let containerView, let store else {
            return
        }
        syncViewportDependents(in: containerView, store: store, forceImmediateBindingSync: true)
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        guard !isAdjustingBounds, let containerView, let store else {
            return
        }
        if hasCompletedInitialLayout {
            if isInUnsafeStateMutationContext {
                scheduleDeferredLayoutExpansion()
            } else {
                expandCanvasRepeatedly(in: containerView, store: store)
            }
        }
        syncViewportDependents(in: containerView, store: store, forceImmediateBindingSync: true)
    }

    // MARK: - PKToolPickerObserver

    func toolPickerSelectedToolItemDidChange(_ toolPicker: PKToolPicker) {
        let fallbackTool = containerView?.canvasView.tool ?? currentObservedTool
        let newTool = resolvedTool(from: toolPicker.selectedToolItem, fallback: fallbackTool)
        recordObservedTool(newTool)
    }

    func toolPickerFramesObscuredDidChange(_ toolPicker: PKToolPicker) {
        guard let containerView, containerView.window != nil else {
            return
        }
        syncToolPickerObscuredFrame(in: containerView)
    }

    func toolPickerVisibilityDidChange(_ toolPicker: PKToolPicker) {
        if let containerView, containerView.window != nil {
            syncToolPickerObscuredFrame(in: containerView)
        }
        guard !isSyncingToolPicker,
              let containerView,
              containerView.window != nil,
              containerView.canvasView.isFirstResponder else {
            return
        }
        let nextVisible = toolPicker.isVisible
        if !nextVisible {
            syncObservedToolsFromCanvas(containerView.canvasView)
        }
        lastAppliedToolPickerVisible = nextVisible
        desiredToolPickerVisible = nextVisible
        updateToolPickerVisibleBinding(nextVisible)
    }

    // MARK: - UIPencilInteractionDelegate

    func pencilInteraction(
        _ interaction: UIPencilInteraction,
        didReceiveTap tap: UIPencilInteraction.Tap
    ) {
        guard let canvasView = containerView?.canvasView else {
            return
        }
        switch UIPencilInteraction.preferredTapAction {
        case .ignore, .runSystemShortcut:
            return
        case .switchEraser:
            // PKToolPicker natively handles double-tap tool switching while visible; only run fallback when hidden.
            guard !toolPicker.isVisible else {
                return
            }
            syncObservedToolsFromCanvas(canvasView)
            applyTool(toggledEraserTool(for: canvasView), to: canvasView)
        case .switchPrevious:
            guard !toolPicker.isVisible else {
                return
            }
            syncObservedToolsFromCanvas(canvasView)
            applyTool(previousTool ?? toggledEraserTool(for: canvasView), to: canvasView)
        case .showColorPalette, .showInkAttributes, .showContextualPalette:
            ensureToolPickerVisible(for: canvasView)
        @unknown default:
            return
        }
    }

    // MARK: - UIGestureRecognizerDelegate & Gesture Actions

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let containerView, let store else {
            return false
        }
        if gestureRecognizer === longPressGesture {
            if sawPencilTouch && !pencilToolStrokeInProgress {
                sawPencilTouch = false
            }
            let point = gestureRecognizer.location(in: containerView)
            return hitTestSticker(atViewportPoint: point, in: containerView.canvasView, store: store) != nil
        }
        if gestureRecognizer === tapToCommitGesture {
            if sawPencilTouch && !pencilToolStrokeInProgress {
                sawPencilTouch = false
            }
            return store.selectedStickerID != nil
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        guard gestureRecognizer === tapToCommitGesture,
              let containerView,
              let store,
              otherGestureRecognizer === containerView.canvasView.drawingGestureRecognizer else {
            return false
        }
        return store.selectedStickerID != nil && containerView.canvasView.drawingPolicy == .anyInput
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        if gestureRecognizer === pencilDetectorGesture || otherGestureRecognizer === pencilDetectorGesture {
            return true
        }
        if let drawingGesture = containerView?.canvasView.drawingGestureRecognizer {
            let isLongPressPair =
                (gestureRecognizer === longPressGesture && otherGestureRecognizer === drawingGesture) ||
                (otherGestureRecognizer === longPressGesture && gestureRecognizer === drawingGesture)
            if isLongPressPair {
                return true
            }
        }
        return false
    }

    @objc private func handleCanvasLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let containerView, let store else {
            return
        }
        let canvasView = containerView.canvasView
        if canvasView.drawingPolicy == .anyInput {
            let drawingGesture = canvasView.drawingGestureRecognizer
            if drawingGesture.state == .began || drawingGesture.state == .changed {
                drawingGesture.isEnabled = false
                drawingGesture.isEnabled = true
            }
        }
        let viewportPoint = gesture.location(in: containerView)
        if let hitSticker = hitTestSticker(
            atViewportPoint: viewportPoint,
            in: canvasView,
            store: store
        ) {
            store.selectSticker(id: hitSticker.id)
            syncStickersAndOverlay(in: containerView, store: store)
        }
    }

    @objc private func handleTapToCommit(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended, let containerView, let store else {
            return
        }
        guard store.selectedStickerID != nil else {
            return
        }
        store.commitStickerSelection()
        syncStickersAndOverlay(in: containerView, store: store)
    }

    // MARK: - Setup & Sync Helpers

    private func setupGesturesAndInteractions(in containerView: ScratchpadContainerView) {
        let canvasView = containerView.canvasView

        let pencilDetector = PencilTouchObserverGestureRecognizer(target: nil, action: nil)
        pencilDetector.onPencilTouchBegan = { [weak self] in
            self?.handlePencilTouchBegan()
        }
        pencilDetector.onPencilTouchEnded = { [weak self] in
            self?.handlePencilTouchEnded()
        }
        pencilDetector.delegate = self
        canvasView.addGestureRecognizer(pencilDetector)
        self.pencilDetectorGesture = pencilDetector

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleCanvasLongPress(_:)))
        longPress.minimumPressDuration = 0.35
        longPress.allowedTouchTypes = [
            NSNumber(value: UITouch.TouchType.direct.rawValue),
            NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)
        ]
        longPress.delegate = self
        canvasView.addGestureRecognizer(longPress)
        self.longPressGesture = longPress

        let tapToCommit = UITapGestureRecognizer(target: self, action: #selector(handleTapToCommit(_:)))
        tapToCommit.allowedTouchTypes = [
            NSNumber(value: UITouch.TouchType.direct.rawValue),
            NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)
        ]
        tapToCommit.cancelsTouchesInView = true
        tapToCommit.delaysTouchesBegan = false
        tapToCommit.delaysTouchesEnded = false
        tapToCommit.delegate = self
        canvasView.addGestureRecognizer(tapToCommit)
        self.tapToCommitGesture = tapToCommit

        let interaction = UIPencilInteraction()
        interaction.delegate = self
        canvasView.addInteraction(interaction)
        self.pencilInteraction = interaction
    }

    private func handlePencilTouchBegan() {
        sawPencilTouch = true
        pencilToolStrokeInProgress = false

        if let store, store.selectedStickerID != nil {
            store.commitStickerSelection()
            if let containerView {
                syncStickersAndOverlay(in: containerView, store: store)
            }
        }
    }

    private func handlePencilTouchEnded() {
        if !pencilToolStrokeInProgress {
            sawPencilTouch = false
        }
    }

    private func attachToWindowIfNeeded() {
        guard let containerView, containerView.window != nil else {
            return
        }
        let canvasView = containerView.canvasView
        syncObservedToolsFromCanvas(canvasView)
        if !isObservingToolPicker {
            isObservingToolPicker = true
            toolPicker.addObserver(canvasView)
            toolPicker.addObserver(self)
        }
        lastAppliedToolPickerVisible = nil
        syncToolPickerVisibility(in: canvasView, isVisible: desiredToolPickerVisible)
    }

    private func handleLayoutDidChange() {
        guard let containerView, let store else {
            return
        }
        isInLayoutPass = true
        defer { isInLayoutPass = false }

        let canvasView = containerView.canvasView
        let viewportSize = canvasView.bounds.size
        guard viewportSize.width > 0, viewportSize.height > 0 else {
            return
        }

        if !hasCompletedInitialLayout {
            applyInitialCenteredViewport(in: canvasView)
            hasCompletedInitialLayout = true
            syncToolPickerObscuredFrame(in: containerView)
            syncViewportDependents(in: containerView, store: store, forceImmediateBindingSync: true)
        } else {
            if !canvasView.isZooming, !canvasView.isZoomBouncing {
                scheduleDeferredLayoutExpansion()
            }
            syncToolPickerObscuredFrame(in: containerView)
            syncViewportDependents(in: containerView, store: store, forceImmediateBindingSync: false)
        }
    }

    private func scheduleDeferredLayoutExpansion() {
        guard !hasScheduledLayoutExpansion else {
            return
        }
        hasScheduledLayoutExpansion = true
        Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            self.hasScheduledLayoutExpansion = false
            guard let containerView = self.containerView,
                  containerView.window != nil,
                  let store = self.store,
                  !self.isAdjustingBounds,
                  !containerView.canvasView.isZooming,
                  !containerView.canvasView.isZoomBouncing else {
                return
            }
            if self.expandCanvasRepeatedly(in: containerView, store: store) {
                self.syncViewportDependents(in: containerView, store: store, forceImmediateBindingSync: true)
            }
        }
    }

    @discardableResult
    private func expandCanvasRepeatedly(
        in containerView: ScratchpadContainerView,
        store: ScratchpadStore,
        maxPasses: Int = 10
    ) -> Bool {
        var didExpand = false
        for _ in 0..<maxPasses {
            if expandCanvasIfNeeded(in: containerView, store: store) {
                didExpand = true
            } else {
                break
            }
        }
        return didExpand
    }

    private func applyInitialCenteredViewport(in canvasView: PKCanvasView) {
        isAdjustingBounds = true
        defer { isAdjustingBounds = false }

        worldCanvasSize = InfiniteCanvasMath.initialCanvasSize
        canvasView.zoomScale = 1.0
        canvasView.contentSize = worldCanvasSize
        let centeredOffset = InfiniteCanvasMath.initialCenteredContentOffset(
            canvasSize: worldCanvasSize,
            viewportSize: canvasView.bounds.size,
            zoomScale: 1.0
        )
        canvasView.setContentOffset(centeredOffset, animated: false)
    }

    private func resetCanvas(in containerView: ScratchpadContainerView, targetDrawing: PKDrawing) {
        let canvasView = containerView.canvasView

        isAdjustingBounds = true
        isProgrammaticDrawingUpdate = true
        defer {
            isProgrammaticDrawingUpdate = false
            isAdjustingBounds = false
        }

        worldCanvasSize = InfiniteCanvasMath.initialCanvasSize
        canvasView.zoomScale = 1.0
        canvasView.contentSize = worldCanvasSize

        if canvasView.bounds.width > 0, canvasView.bounds.height > 0 {
            let centeredOffset = InfiniteCanvasMath.initialCenteredContentOffset(
                canvasSize: worldCanvasSize,
                viewportSize: canvasView.bounds.size,
                zoomScale: 1.0
            )
            canvasView.setContentOffset(centeredOffset, animated: false)
            hasCompletedInitialLayout = true
        } else {
            hasCompletedInitialLayout = false
        }

        canvasView.drawing = targetDrawing
        syncViewportDependents(in: containerView, store: store, forceImmediateBindingSync: true)
    }

    @discardableResult
    private func expandCanvasIfNeeded(
        in containerView: ScratchpadContainerView,
        store: ScratchpadStore
    ) -> Bool {
        let canvasView = containerView.canvasView
        let viewportSize = canvasView.bounds.size
        let zoomScale = canvasView.zoomScale
        guard viewportSize.width > 0,
              viewportSize.height > 0,
              zoomScale > 0,
              zoomScale.isFinite else {
            return false
        }

        guard let expansion = InfiniteCanvasMath.expandIfNeeded(
            contentOffset: canvasView.contentOffset,
            contentSize: worldCanvasSize,
            viewportSize: viewportSize,
            zoomScale: zoomScale
        ) else {
            return false
        }

        isAdjustingBounds = true
        isProgrammaticDrawingUpdate = true
        defer {
            isProgrammaticDrawingUpdate = false
            isAdjustingBounds = false
        }

        worldCanvasSize = expansion.newContentSize
        if expansion.originDelta != .zero {
            // ScratchpadStore.applyOriginExpansion already translates store.stickers and store.drawing.
            store.applyOriginExpansion(delta: expansion.originDelta)
            containerView.selectionOverlayView.applyOriginShift(expansion.originDelta)
            if canvasView.drawing != store.drawing {
                canvasView.drawing = store.drawing
            }
        }

        canvasView.contentSize = CGSize(
            width: worldCanvasSize.width * zoomScale,
            height: worldCanvasSize.height * zoomScale
        )
        canvasView.contentOffset = expansion.newContentOffset
        return true
    }

    private func syncViewportDependents(
        in containerView: ScratchpadContainerView,
        store: ScratchpadStore?,
        forceImmediateBindingSync: Bool
    ) {
        let canvasView = containerView.canvasView
        let contentOffset = canvasView.contentOffset
        let zoomScale = canvasView.zoomScale

        if let store {
            syncStickersAndOverlay(in: containerView, store: store)
            containerView.paperBackgroundView.update(
                style: store.paperStyle,
                contentOffset: contentOffset,
                zoomScale: zoomScale,
                originOffset: store.originOffset
            )
        } else {
            containerView.stickerStageView.syncTransform(
                contentOffset: contentOffset,
                zoomScale: zoomScale,
                worldCanvasSize: worldCanvasSize
            )
        }

        let newVisibleRect = InfiniteCanvasMath.visibleWorldRect(
            contentOffset: contentOffset,
            viewportSize: canvasView.bounds.size,
            zoomScale: zoomScale
        )
        updateVisibleWorldRect(newVisibleRect, forceImmediate: forceImmediateBindingSync)
    }

    private func syncStickersAndOverlay(in containerView: ScratchpadContainerView, store: ScratchpadStore) {
        syncStickersAndOverlay(
            in: containerView,
            stickers: store.stickers,
            selectedStickerID: store.selectedStickerID
        )
    }

    private func syncStickersAndOverlay(
        in containerView: ScratchpadContainerView,
        stickers: [StickerImageItem],
        selectedStickerID: UUID?
    ) {
        let canvasView = containerView.canvasView
        containerView.stickerStageView.syncStickers(stickers)
        containerView.stickerStageView.syncTransform(
            contentOffset: canvasView.contentOffset,
            zoomScale: canvasView.zoomScale,
            worldCanvasSize: worldCanvasSize
        )

        let selectedItem = selectedStickerID.flatMap { id in
            stickers.first(where: { $0.id == id })
        }
        containerView.selectionOverlayView.sync(
            selectedItem: selectedItem,
            contentOffset: canvasView.contentOffset,
            zoomScale: canvasView.zoomScale
        )
    }

    private func syncToolPickerVisibility(in canvasView: PKCanvasView, isVisible: Bool) {
        guard canvasView.window != nil else {
            return
        }
        guard lastAppliedToolPickerVisible != isVisible ||
                toolPicker.isVisible != isVisible ||
                (isVisible && !canvasView.isFirstResponder) else {
            return
        }

        isSyncingToolPicker = true
        defer { isSyncingToolPicker = false }

        if isVisible {
            if hasActiveModalPresentation(from: canvasView) {
                if toolPickerRetryTask == nil {
                    scheduleToolPickerActivationRetry()
                }
                return
            }
            toolPickerRetryTask?.cancel()
            toolPickerRetryTask = nil
            if !canvasView.isFirstResponder {
                canvasView.becomeFirstResponder()
            }
            toolPicker.setVisible(true, forFirstResponder: canvasView)
            if canvasView.isFirstResponder && toolPicker.isVisible {
                lastAppliedToolPickerVisible = true
            } else {
                scheduleToolPickerActivationRetry()
            }
            if let containerView {
                syncToolPickerObscuredFrame(in: containerView)
            }
        } else {
            toolPickerRetryTask?.cancel()
            toolPickerRetryTask = nil
            toolPicker.setVisible(false, forFirstResponder: canvasView)
            lastAppliedToolPickerVisible = false
            if let containerView {
                syncToolPickerObscuredFrame(in: containerView)
            }
        }
    }

    private func scheduleToolPickerActivationRetry() {
        toolPickerRetryTask?.cancel()
        toolPickerRetryTask = Task { @MainActor [weak self] in
            for _ in 0..<12 {
                try? await Task.sleep(for: .milliseconds(80))
                guard let self, !Task.isCancelled else {
                    return
                }
                guard let containerView = self.containerView,
                      containerView.window != nil,
                      self.desiredToolPickerVisible else {
                    self.toolPickerRetryTask = nil
                    return
                }
                let canvas = containerView.canvasView
                if self.hasActiveModalPresentation(from: canvas) {
                    continue
                }
                self.activateToolPicker(in: canvas)

                if canvas.isFirstResponder && self.toolPicker.isVisible {
                    self.lastAppliedToolPickerVisible = true
                    self.toolPickerRetryTask = nil
                    return
                }
            }
            self?.toolPickerRetryTask = nil
        }
    }

    private func activateToolPicker(in canvasView: PKCanvasView) {
        isSyncingToolPicker = true
        defer { isSyncingToolPicker = false }
        if !canvasView.isFirstResponder {
            canvasView.becomeFirstResponder()
        }
        toolPicker.setVisible(true, forFirstResponder: canvasView)
        if let containerView {
            syncToolPickerObscuredFrame(in: containerView)
        }
    }

    private func syncToolPickerObscuredFrame(in containerView: ScratchpadContainerView) {
        let obscured = toolPicker.frameObscured(in: containerView)
        let validObscured: CGRect
        if toolPicker.isVisible,
           !obscured.isNull,
           !obscured.isEmpty,
           obscured.origin.x.isFinite,
           obscured.origin.y.isFinite,
           obscured.size.width.isFinite,
           obscured.size.height.isFinite {
            validObscured = obscured
        } else {
            validObscured = .zero
        }
        containerView.selectionOverlayView.updateObscuredFrame(validObscured)
    }

    private func ensureToolPickerVisible(for canvasView: PKCanvasView) {
        desiredToolPickerVisible = true
        syncToolPickerVisibility(in: canvasView, isVisible: true)
        updateToolPickerVisibleBinding(true)
    }

    private func updateToolPickerVisibleBinding(_ nextVisible: Bool) {
        guard let binding = isToolPickerVisibleBinding,
              binding.wrappedValue != nextVisible else {
            return
        }
        if isInUnsafeStateMutationContext {
            pendingToolPickerVisible = nextVisible
            scheduleDeferredBindingSync()
        } else {
            pendingToolPickerVisible = nil
            binding.wrappedValue = nextVisible
        }
    }

    private func toggledEraserTool(for canvasView: PKCanvasView) -> PKTool {
        if canvasView.tool is PKEraserTool {
            return lastNonEraserTool
        }
        if let eraserItem = toolPicker.toolItems.first(where: { $0 is PKToolPickerEraserItem }) as? PKToolPickerEraserItem {
            return eraserItem.eraserTool
        }
        return PKEraserTool(.vector)
    }

    private func syncObservedToolsFromCanvas(_ canvasView: PKCanvasView) {
        let liveTool = canvasView.tool
        if !areToolsEqual(liveTool, currentObservedTool) {
            currentObservedTool = liveTool
        }
        if !(liveTool is PKEraserTool) {
            lastNonEraserTool = liveTool
        }
    }

    private func hasActiveModalPresentation(from view: UIView) -> Bool {
        if view.window?.rootViewController?.presentedViewController != nil {
            return true
        }
        var responder: UIResponder? = view
        while let next = responder?.next {
            if let viewController = next as? UIViewController,
               viewController.presentedViewController != nil {
                return true
            }
            responder = next
        }
        return false
    }

    private func applyTool(_ nextTool: PKTool, to canvasView: PKCanvasView) {
        recordObservedTool(nextTool)
        canvasView.tool = nextTool
        if let matchingItem = toolPicker.toolItems.first(where: { itemMatchesTool($0, tool: nextTool) }) {
            toolPicker.selectedToolItem = matchingItem
        }
    }

    private func recordObservedTool(_ nextTool: PKTool) {
        if !areToolsEqual(nextTool, currentObservedTool) {
            previousTool = currentObservedTool
            currentObservedTool = nextTool
        }
        if !(nextTool is PKEraserTool) {
            lastNonEraserTool = nextTool
        }
    }

    private func resolvedTool(from item: PKToolPickerItem, fallback: PKTool) -> PKTool {
        if let inkingItem = item as? PKToolPickerInkingItem {
            return inkingItem.inkingTool
        }
        if let eraserItem = item as? PKToolPickerEraserItem {
            return eraserItem.eraserTool
        }
        if item is PKToolPickerLassoItem {
            return PKLassoTool()
        }
        return fallback
    }

    private func itemMatchesTool(_ item: PKToolPickerItem, tool: PKTool) -> Bool {
        if let inkingItem = item as? PKToolPickerInkingItem,
           let inkingTool = tool as? PKInkingTool {
            return inkingItem.inkingTool == inkingTool
        }
        if let eraserItem = item as? PKToolPickerEraserItem,
           let eraserTool = tool as? PKEraserTool {
            return eraserItem.eraserTool == eraserTool
        }
        if item is PKToolPickerLassoItem, tool is PKLassoTool {
            return true
        }
        return false
    }

    private func areToolsEqual(_ lhs: PKTool, _ rhs: PKTool) -> Bool {
        switch (lhs, rhs) {
        case let (left as PKInkingTool, right as PKInkingTool):
            return left == right
        case let (left as PKEraserTool, right as PKEraserTool):
            return left == right
        case let (left as PKLassoTool, right as PKLassoTool):
            return left == right
        default:
            return false
        }
    }

    private func updateVisibleWorldRect(_ newRect: CGRect, forceImmediate: Bool) {
        guard let binding = visibleWorldRectBinding else {
            return
        }
        if forceImmediate {
            visibleRectThrottleTask?.cancel()
            visibleRectThrottleTask = nil
        }

        let baseline = pendingVisibleWorldRect ?? lastPublishedVisibleWorldRect ?? binding.wrappedValue
        if !forceImmediate && rectsApproximatelyEqual(baseline, newRect, tolerance: 1.0) {
            return
        }
        if forceImmediate && rectsApproximatelyEqual(binding.wrappedValue, newRect, tolerance: 0.1) {
            pendingVisibleWorldRect = nil
            lastPublishedVisibleWorldRect = newRect
            return
        }

        if isInUnsafeStateMutationContext {
            pendingVisibleWorldRect = newRect
            scheduleDeferredBindingSync()
            return
        }

        if forceImmediate {
            pendingVisibleWorldRect = nil
            lastPublishedVisibleWorldRect = newRect
            binding.wrappedValue = newRect
            return
        }

        pendingVisibleWorldRect = newRect
        guard visibleRectThrottleTask == nil else {
            return
        }
        visibleRectThrottleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            guard let self, !Task.isCancelled else {
                return
            }
            self.visibleRectThrottleTask = nil
            guard let pending = self.pendingVisibleWorldRect else {
                return
            }
            self.pendingVisibleWorldRect = nil
            if let currentBinding = self.visibleWorldRectBinding,
               !self.rectsApproximatelyEqual(currentBinding.wrappedValue, pending, tolerance: 0.5) {
                self.lastPublishedVisibleWorldRect = pending
                currentBinding.wrappedValue = pending
            }
        }
    }

    private func rectsApproximatelyEqual(_ lhs: CGRect, _ rhs: CGRect, tolerance: CGFloat) -> Bool {
        abs(lhs.origin.x - rhs.origin.x) < tolerance &&
            abs(lhs.origin.y - rhs.origin.y) < tolerance &&
            abs(lhs.size.width - rhs.size.width) < tolerance &&
            abs(lhs.size.height - rhs.size.height) < tolerance
    }

    private func scheduleDeferredBindingSync() {
        guard !hasScheduledDeferredBindingSync else {
            return
        }
        hasScheduledDeferredBindingSync = true
        Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            self.hasScheduledDeferredBindingSync = false
            if let pendingRect = self.pendingVisibleWorldRect {
                self.pendingVisibleWorldRect = nil
                self.visibleRectThrottleTask?.cancel()
                self.visibleRectThrottleTask = nil
                if let binding = self.visibleWorldRectBinding,
                   !self.rectsApproximatelyEqual(binding.wrappedValue, pendingRect, tolerance: 0.1) {
                    self.lastPublishedVisibleWorldRect = pendingRect
                    binding.wrappedValue = pendingRect
                }
            }
            if let pendingToolVisible = self.pendingToolPickerVisible {
                self.pendingToolPickerVisible = nil
                if self.isToolPickerVisibleBinding?.wrappedValue != pendingToolVisible {
                    self.isToolPickerVisibleBinding?.wrappedValue = pendingToolVisible
                }
            }
        }
    }

    private func worldPoint(fromViewportPoint point: CGPoint, in canvasView: PKCanvasView) -> CGPoint {
        let zoomScale = max(canvasView.zoomScale, 0.0001)
        return CGPoint(
            x: (point.x + canvasView.contentOffset.x) / zoomScale,
            y: (point.y + canvasView.contentOffset.y) / zoomScale
        )
    }

    private func hitTestSticker(
        atViewportPoint point: CGPoint,
        in canvasView: PKCanvasView,
        store: ScratchpadStore
    ) -> StickerImageItem? {
        let worldPt = worldPoint(fromViewportPoint: point, in: canvasView)
        return store.stickers.last(where: { $0.worldFrame.contains(worldPt) })
    }
}

/// Unscaled world-coordinate sticker layer synced to `PKCanvasView` via `CGAffineTransform`.
private final class StickerStageView: UIView {
    private var imageViewsByID: [UUID: UIImageView] = [:]

    func syncStickers(_ stickers: [StickerImageItem]) {
        let activeIDs = Set(stickers.map(\.id))
        for (id, imageView) in imageViewsByID where !activeIDs.contains(id) {
            imageView.removeFromSuperview()
            imageViewsByID.removeValue(forKey: id)
        }

        for (index, item) in stickers.enumerated() {
            let imageView: UIImageView
            if let existing = imageViewsByID[item.id] {
                imageView = existing
            } else {
                let created = UIImageView()
                created.contentMode = .scaleAspectFit
                created.clipsToBounds = true
                imageViewsByID[item.id] = created
                addSubview(created)
                imageView = created
            }

            if imageView.image !== item.image {
                imageView.image = item.image
            }
            if imageView.frame != item.worldFrame {
                imageView.frame = item.worldFrame
            }
            if index < subviews.count, subviews[index] !== imageView {
                insertSubview(imageView, at: index)
            }
        }
    }

    func syncTransform(contentOffset: CGPoint, zoomScale: CGFloat, worldCanvasSize: CGSize) {
        guard zoomScale > 0, zoomScale.isFinite else {
            return
        }
        let targetBounds = CGRect(origin: .zero, size: worldCanvasSize)
        if bounds != targetBounds {
            bounds = targetBounds
        }
        if layer.position != .zero {
            layer.position = .zero
        }
        let nextTransform = CGAffineTransform(translationX: -contentOffset.x, y: -contentOffset.y)
            .scaledBy(x: zoomScale, y: zoomScale)
        if transform != nextTransform {
            transform = nextTransform
        }
    }
}

/// Transparent overlay rendering corner resize handles and quick actions around the selected sticker.
private final class StickerSelectionOverlayView: UIView, UIGestureRecognizerDelegate {
    private enum Corner: CaseIterable {
        case topLeft
        case topRight
        case bottomLeft
        case bottomRight
    }

    private enum DragMode {
        case move
        case resize(Corner)
    }

    private static let handleVisualDiameter: CGFloat = 14
    private static let maxHandleHitRadius: CGFloat = 22
    private static let actionBarSpacing: CGFloat = 10

    var onInteractionBegan: (() -> Void)?
    var onUpdateFrame: ((UUID, CGRect, Bool) -> Void)?
    var onCommit: (() -> Void)?
    var onDelete: ((UUID) -> Void)?

    private let borderLayer = CAShapeLayer()
    private let cornerHandles: [Corner: UIView]
    private let actionBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let doneButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)

    private var selectedItem: StickerImageItem?
    private var activeScreenFrame: CGRect = .zero
    private var currentZoomScale: CGFloat = 1.0
    private var obscuredFrame: CGRect = .zero

    private var activeDragMode: DragMode?
    private var dragStartWorldFrame: CGRect = .zero
    private var dragStartStickerID: UUID?
    private var dragStartZoomScale: CGFloat = 1.0
    private var dragAspectRatio: CGFloat?

    override init(frame: CGRect) {
        var handles: [Corner: UIView] = [:]
        for corner in Corner.allCases {
            handles[corner] = Self.makeHandleView()
        }
        self.cornerHandles = handles
        super.init(frame: frame)
        setupOverlay()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func sync(
        selectedItem: StickerImageItem?,
        contentOffset: CGPoint,
        zoomScale: CGFloat
    ) {
        self.selectedItem = selectedItem
        self.currentZoomScale = zoomScale

        guard let selectedItem else {
            isHidden = true
            activeScreenFrame = .zero
            return
        }

        isHidden = false
        activeScreenFrame = InfiniteCanvasMath.worldToScreen(
            selectedItem.worldFrame,
            contentOffset: contentOffset,
            zoomScale: zoomScale
        )
        layoutOverlayChrome()
    }

    func applyOriginShift(_ delta: CGPoint) {
        guard delta != .zero, activeDragMode != nil else {
            return
        }
        dragStartWorldFrame = dragStartWorldFrame.offsetBy(dx: delta.x, dy: delta.y)
    }

    func updateObscuredFrame(_ frame: CGRect) {
        let sanitized: CGRect
        if !frame.isNull,
           !frame.isEmpty,
           frame.origin.x.isFinite,
           frame.origin.y.isFinite,
           frame.size.width.isFinite,
           frame.size.height.isFinite {
            sanitized = frame
        } else {
            sanitized = .zero
        }
        guard obscuredFrame != sanitized else {
            return
        }
        obscuredFrame = sanitized
        if selectedItem != nil {
            layoutOverlayChrome()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if selectedItem != nil {
            layoutOverlayChrome()
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard !isHidden, selectedItem != nil else {
            return false
        }

        // Let Apple Pencil taps on the action pill trigger buttons, while pencil strokes elsewhere pass through to canvasView.
        if let touches = event?.allTouches, touches.contains(where: { $0.type == .pencil }) {
            let pointInBar = convert(point, to: actionBar)
            return !actionBar.isHidden && actionBar.bounds.contains(pointInBar)
        }

        if !actionBar.isHidden && actionBar.frame.insetBy(dx: -4, dy: -4).contains(point) {
            return true
        }

        let interactiveBox = activeScreenFrame.insetBy(
            dx: -Self.maxHandleHitRadius,
            dy: -Self.maxHandleHitRadius
        )
        return interactiveBox.contains(point)
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard !isHidden, selectedItem != nil else {
            return false
        }
        let point = gestureRecognizer.location(in: self)
        if !actionBar.isHidden && actionBar.frame.insetBy(dx: -4, dy: -4).contains(point) {
            return false
        }
        return true
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            guard let initialItem = selectedItem else {
                return
            }
            onInteractionBegan?()
            let item = selectedItem ?? initialItem
            let location = gesture.location(in: self)
            activeDragMode = resolvedDragMode(at: location)
            dragStartWorldFrame = item.worldFrame
            dragStartStickerID = item.id
            dragStartZoomScale = max(currentZoomScale, 0.0001)
            let imageSize = item.image.size
            if imageSize.width.isFinite, imageSize.height.isFinite, imageSize.width > 0, imageSize.height > 0 {
                dragAspectRatio = imageSize.width / imageSize.height
            } else if item.worldFrame.height > 0 {
                dragAspectRatio = item.worldFrame.width / item.worldFrame.height
            } else {
                dragAspectRatio = nil
            }
        case .changed:
            guard let stickerID = dragStartStickerID, let mode = activeDragMode else {
                return
            }
            let translation = gesture.translation(in: self)
            let proposed = proposedWorldFrame(for: mode, screenTranslation: translation)
            onUpdateFrame?(stickerID, proposed, false)
        case .ended, .cancelled:
            guard let stickerID = dragStartStickerID, let mode = activeDragMode else {
                resetDragState()
                return
            }
            let translation = gesture.translation(in: self)
            let proposed = proposedWorldFrame(for: mode, screenTranslation: translation)
            resetDragState()
            onUpdateFrame?(stickerID, proposed, true)
        default:
            break
        }
    }

    @objc private func handleDoneTapped() {
        onCommit?()
    }

    @objc private func handleDeleteTapped() {
        guard let id = selectedItem?.id else {
            return
        }
        onDelete?(id)
    }

    private func setupOverlay() {
        backgroundColor = .clear
        isOpaque = false

        borderLayer.fillColor = UIColor.clear.cgColor
        borderLayer.strokeColor = UIColor.systemBlue.cgColor
        borderLayer.lineWidth = 2
        borderLayer.lineDashPattern = [6, 4]
        layer.addSublayer(borderLayer)

        for handleView in cornerHandles.values {
            addSubview(handleView)
        }

        actionBar.overrideUserInterfaceStyle = .light
        actionBar.layer.cornerRadius = 16
        actionBar.clipsToBounds = true
        actionBar.layer.borderWidth = 0.5
        actionBar.layer.borderColor = UIColor.separator
            .resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
            .cgColor

        doneButton.configuration = Self.makeActionButtonConfiguration(
            title: "✓ 完成",
            backgroundColor: .systemBlue,
            foregroundColor: .white,
            isFilled: true
        )
        doneButton.addTarget(self, action: #selector(handleDoneTapped), for: .touchUpInside)

        deleteButton.configuration = Self.makeActionButtonConfiguration(
            title: "🗑️ 删此图",
            backgroundColor: .systemRed,
            foregroundColor: .systemRed,
            isFilled: false
        )
        deleteButton.addTarget(self, action: #selector(handleDeleteTapped), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [doneButton, deleteButton])
        stack.axis = .horizontal
        stack.spacing = 8
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false

        actionBar.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: actionBar.contentView.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: actionBar.contentView.bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: actionBar.contentView.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: actionBar.contentView.trailingAnchor, constant: -8)
        ])
        addSubview(actionBar)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.allowedTouchTypes = [
            NSNumber(value: UITouch.TouchType.direct.rawValue),
            NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)
        ]
        pan.delegate = self
        addGestureRecognizer(pan)
    }

    private func layoutOverlayChrome() {
        borderLayer.frame = bounds
        borderLayer.path = UIBezierPath(rect: activeScreenFrame).cgPath

        for (corner, handleView) in cornerHandles {
            handleView.center = point(for: corner, in: activeScreenFrame)
        }

        let barSize = actionBar.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let isStickerVisible = bounds.intersects(activeScreenFrame.insetBy(dx: -44, dy: -44))
        actionBar.isHidden = !isStickerVisible
        guard isStickerVisible, bounds.width > 0, bounds.height > 0 else {
            return
        }

        let margin: CGFloat = 12
        let topLimit = max(margin, safeAreaInsets.top + 64)
        var effectiveBottomEdge = bounds.height - safeAreaInsets.bottom - margin
        if obscuredFrame.height > 0, obscuredFrame.origin.y > bounds.height * 0.5 {
            effectiveBottomEdge = min(effectiveBottomEdge, obscuredFrame.origin.y - margin)
        }
        let bottomLimit = max(topLimit, effectiveBottomEdge - barSize.height)

        let preferredAboveY = activeScreenFrame.minY - barSize.height - Self.actionBarSpacing
        let preferredBelowY = activeScreenFrame.maxY + Self.actionBarSpacing
        let rawY = preferredAboveY >= topLimit ? preferredAboveY : preferredBelowY
        let clampedY = min(max(rawY, topLimit), bottomLimit)

        let rawX = activeScreenFrame.midX - barSize.width / 2
        let maxX = max(margin, bounds.width - barSize.width - margin)
        let clampedX = min(max(rawX, margin), maxX)

        actionBar.frame = CGRect(origin: CGPoint(x: clampedX, y: clampedY), size: barSize)
    }

    private func resolvedDragMode(at point: CGPoint) -> DragMode {
        let minSide = min(activeScreenFrame.width, activeScreenFrame.height)
        let interiorRadius = min(Self.maxHandleHitRadius, max(10, minSide * 0.28))
        let isOutsideFrame = !activeScreenFrame.contains(point)
        let threshold = isOutsideFrame ? Self.maxHandleHitRadius : interiorRadius

        var bestCorner: Corner?
        var bestDistance = CGFloat.greatestFiniteMagnitude
        for corner in Corner.allCases {
            let cornerPoint = self.point(for: corner, in: activeScreenFrame)
            let distance = hypot(point.x - cornerPoint.x, point.y - cornerPoint.y)
            if distance <= threshold, distance < bestDistance {
                bestDistance = distance
                bestCorner = corner
            }
        }
        return bestCorner.map { .resize($0) } ?? .move
    }

    private func proposedWorldFrame(for mode: DragMode, screenTranslation: CGPoint) -> CGRect {
        let dxWorld = screenTranslation.x / dragStartZoomScale
        let dyWorld = screenTranslation.y / dragStartZoomScale

        switch mode {
        case .move:
            return dragStartWorldFrame.offsetBy(dx: dxWorld, dy: dyWorld)
        case .resize(let corner):
            let rawWidth: CGFloat
            let rawHeight: CGFloat
            switch corner {
            case .bottomRight:
                rawWidth = dragStartWorldFrame.width + dxWorld
                rawHeight = dragStartWorldFrame.height + dyWorld
            case .bottomLeft:
                rawWidth = dragStartWorldFrame.width - dxWorld
                rawHeight = dragStartWorldFrame.height + dyWorld
            case .topRight:
                rawWidth = dragStartWorldFrame.width + dxWorld
                rawHeight = dragStartWorldFrame.height - dyWorld
            case .topLeft:
                rawWidth = dragStartWorldFrame.width - dxWorld
                rawHeight = dragStartWorldFrame.height - dyWorld
            }

            let safeRawWidth = max(1, rawWidth)
            let safeRawHeight = max(1, rawHeight)
            let proposedSize: CGSize
            if let ratio = dragAspectRatio, ratio > 0, ratio.isFinite {
                let widthDelta = abs(safeRawWidth / max(dragStartWorldFrame.width, 1) - 1)
                let heightDelta = abs(safeRawHeight / max(dragStartWorldFrame.height, 1) - 1)
                if widthDelta >= heightDelta {
                    proposedSize = CGSize(width: safeRawWidth, height: safeRawWidth / ratio)
                } else {
                    proposedSize = CGSize(width: safeRawHeight * ratio, height: safeRawHeight)
                }
            } else {
                proposedSize = CGSize(width: safeRawWidth, height: safeRawHeight)
            }

            let clamped = InfiniteCanvasMath.clampedStickerFrame(
                CGRect(origin: .zero, size: proposedSize),
                aspectRatio: dragAspectRatio
            )
            let finalSize = clamped.size
            let origin: CGPoint
            switch corner {
            case .bottomRight:
                origin = CGPoint(x: dragStartWorldFrame.minX, y: dragStartWorldFrame.minY)
            case .bottomLeft:
                origin = CGPoint(x: dragStartWorldFrame.maxX - finalSize.width, y: dragStartWorldFrame.minY)
            case .topRight:
                origin = CGPoint(x: dragStartWorldFrame.minX, y: dragStartWorldFrame.maxY - finalSize.height)
            case .topLeft:
                origin = CGPoint(
                    x: dragStartWorldFrame.maxX - finalSize.width,
                    y: dragStartWorldFrame.maxY - finalSize.height
                )
            }
            return CGRect(origin: origin, size: finalSize)
        }
    }

    private func resetDragState() {
        activeDragMode = nil
        dragStartWorldFrame = .zero
        dragStartStickerID = nil
        dragAspectRatio = nil
    }

    private func point(for corner: Corner, in rect: CGRect) -> CGPoint {
        switch corner {
        case .topLeft:
            return CGPoint(x: rect.minX, y: rect.minY)
        case .topRight:
            return CGPoint(x: rect.maxX, y: rect.minY)
        case .bottomLeft:
            return CGPoint(x: rect.minX, y: rect.maxY)
        case .bottomRight:
            return CGPoint(x: rect.maxX, y: rect.maxY)
        }
    }

    private static func makeHandleView() -> UIView {
        let diameter = handleVisualDiameter
        let view = UIView(frame: CGRect(x: 0, y: 0, width: diameter, height: diameter))
        view.backgroundColor = .white
        view.layer.cornerRadius = diameter / 2
        view.layer.borderWidth = 2
        view.layer.borderColor = UIColor.systemBlue.cgColor
        view.layer.shadowColor = UIColor.black.cgColor
        view.layer.shadowOpacity = 0.18
        view.layer.shadowRadius = 2
        view.layer.shadowOffset = CGSize(width: 0, height: 1)
        view.isUserInteractionEnabled = false
        return view
    }

    private static func makeActionButtonConfiguration(
        title: String,
        backgroundColor: UIColor,
        foregroundColor: UIColor,
        isFilled: Bool
    ) -> UIButton.Configuration {
        var config = isFilled ? UIButton.Configuration.filled() : UIButton.Configuration.tinted()
        config.title = title
        config.baseBackgroundColor = backgroundColor
        config.baseForegroundColor = foregroundColor
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { container in
            var copy = container
            copy.font = .systemFont(ofSize: 13, weight: .semibold)
            return copy
        }
        return config
    }
}

/// Passive gesture recognizer that detects Apple Pencil touchdowns without delaying or cancelling PencilKit strokes.
private final class PencilTouchObserverGestureRecognizer: UIGestureRecognizer {
    var onPencilTouchBegan: (() -> Void)?
    var onPencilTouchEnded: (() -> Void)?

    private var trackedPencilTouches: Set<UITouch> = []

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        requiresExclusiveTouchType = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        let pencilTouches = touches.filter { $0.type == .pencil }
        guard !pencilTouches.isEmpty else {
            return
        }
        let wasEmpty = trackedPencilTouches.isEmpty
        trackedPencilTouches.formUnion(pencilTouches)
        if wasEmpty {
            onPencilTouchBegan?()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        finishTouches(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        finishTouches(touches)
    }

    override func reset() {
        trackedPencilTouches.removeAll()
        super.reset()
    }

    private func finishTouches(_ touches: Set<UITouch>) {
        guard !trackedPencilTouches.isEmpty else {
            return
        }
        trackedPencilTouches.subtract(touches)
        if trackedPencilTouches.isEmpty {
            onPencilTouchEnded?()
            state = .failed
        }
    }
}

/// Renders world-anchored dot grids, square grids, or ruled lines aligned with zoom and 4-way origin shifts.
private final class PaperBackgroundView: UIView {
    private var paperStyle: CanvasPaperStyle = .blank
    private var contentOffset: CGPoint = .zero
    private var zoomScale: CGFloat = 1.0
    private var originOffset: CGPoint = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        isOpaque = true
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(
        style: CanvasPaperStyle,
        contentOffset: CGPoint,
        zoomScale: CGFloat,
        originOffset: CGPoint
    ) {
        guard style != self.paperStyle ||
                self.contentOffset != contentOffset ||
                self.zoomScale != zoomScale ||
                self.originOffset != originOffset else {
            return
        }
        self.paperStyle = style
        self.contentOffset = contentOffset
        self.zoomScale = zoomScale
        self.originOffset = originOffset
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else {
            return
        }
        context.setFillColor(UIColor.white.cgColor)
        context.fill(rect)

        let spacing = paperStyle.worldSpacing
        guard paperStyle != .blank,
              spacing > 0,
              zoomScale > 0,
              zoomScale.isFinite,
              contentOffset.x.isFinite,
              contentOffset.y.isFinite,
              originOffset.x.isFinite,
              originOffset.y.isFinite else {
            return
        }

        let visibleMinX = (rect.minX + contentOffset.x) / zoomScale
        let visibleMaxX = (rect.maxX + contentOffset.x) / zoomScale
        let visibleMinY = (rect.minY + contentOffset.y) / zoomScale
        let visibleMaxY = (rect.maxY + contentOffset.y) / zoomScale

        guard let rowRange = InfiniteCanvasMath.visibleWorldGridIndices(
            visibleMin: visibleMinY,
            visibleMax: visibleMaxY,
            originOffset: originOffset.y,
            spacing: spacing
        ) else {
            return
        }

        let displayStep = InfiniteCanvasMath.gridDisplayStep(worldSpacing: spacing, zoomScale: zoomScale)
        let pixelWidth = 1.0 / max(traitCollection.displayScale, 1.0)

        switch paperStyle {
        case .blank:
            return
        case .dotGrid:
            guard let colRange = InfiniteCanvasMath.visibleWorldGridIndices(
                visibleMin: visibleMinX,
                visibleMax: visibleMaxX,
                originOffset: originOffset.x,
                spacing: spacing
            ) else {
                return
            }
            let radius = max(1.0, min(2.4, 1.35 * zoomScale))
            context.setFillColor(UIColor(red: 0.72, green: 0.75, blue: 0.80, alpha: 1.0).cgColor)
            let startRow = alignedStart(rowRange.lowerBound, step: displayStep)
            let startCol = alignedStart(colRange.lowerBound, step: displayStep)
            for row in stride(from: startRow, through: rowRange.upperBound, by: displayStep) {
                let sy = (CGFloat(row) * spacing + originOffset.y) * zoomScale - contentOffset.y
                for col in stride(from: startCol, through: colRange.upperBound, by: displayStep) {
                    let sx = (CGFloat(col) * spacing + originOffset.x) * zoomScale - contentOffset.x
                    let dotRect = CGRect(x: sx - radius, y: sy - radius, width: radius * 2, height: radius * 2)
                    context.fillEllipse(in: dotRect)
                }
            }
        case .squareGrid:
            guard let colRange = InfiniteCanvasMath.visibleWorldGridIndices(
                visibleMin: visibleMinX,
                visibleMax: visibleMaxX,
                originOffset: originOffset.x,
                spacing: spacing
            ) else {
                return
            }
            let majorInterval = paperStyle.majorLineInterval
            let minorColor = UIColor(red: 0.87, green: 0.89, blue: 0.92, alpha: 1.0).cgColor
            let majorColor = UIColor(red: 0.77, green: 0.80, blue: 0.85, alpha: 1.0).cgColor

            if displayStep == 1 {
                drawGridLines(
                    context: context,
                    rect: rect,
                    range: colRange,
                    step: 1,
                    spacing: spacing,
                    origin: originOffset.x,
                    offset: contentOffset.x,
                    vertical: true,
                    onlyMultipleOf: nil,
                    excludingMultipleOf: majorInterval,
                    color: minorColor,
                    lineWidth: max(0.5, pixelWidth)
                )
                drawGridLines(
                    context: context,
                    rect: rect,
                    range: rowRange,
                    step: 1,
                    spacing: spacing,
                    origin: originOffset.y,
                    offset: contentOffset.y,
                    vertical: false,
                    onlyMultipleOf: nil,
                    excludingMultipleOf: majorInterval,
                    color: minorColor,
                    lineWidth: max(0.5, pixelWidth)
                )
            }

            let majorStep = max(displayStep, majorInterval)
            drawGridLines(
                context: context,
                rect: rect,
                range: colRange,
                step: majorStep,
                spacing: spacing,
                origin: originOffset.x,
                offset: contentOffset.x,
                vertical: true,
                onlyMultipleOf: majorInterval,
                excludingMultipleOf: nil,
                color: majorColor,
                lineWidth: max(0.75, pixelWidth * 1.5)
            )
            drawGridLines(
                context: context,
                rect: rect,
                range: rowRange,
                step: majorStep,
                spacing: spacing,
                origin: originOffset.y,
                offset: contentOffset.y,
                vertical: false,
                onlyMultipleOf: majorInterval,
                excludingMultipleOf: nil,
                color: majorColor,
                lineWidth: max(0.75, pixelWidth * 1.5)
            )
        case .ruled:
            let lineColor = UIColor(red: 0.82, green: 0.86, blue: 0.91, alpha: 1.0).cgColor
            drawGridLines(
                context: context,
                rect: rect,
                range: rowRange,
                step: displayStep,
                spacing: spacing,
                origin: originOffset.y,
                offset: contentOffset.y,
                vertical: false,
                onlyMultipleOf: nil,
                excludingMultipleOf: nil,
                color: lineColor,
                lineWidth: max(0.6, pixelWidth * 1.2)
            )
        }
    }

    private func alignedStart(_ value: Int, step: Int) -> Int {
        guard step > 1 else {
            return value
        }
        let remainder = ((value % step) + step) % step
        return remainder == 0 ? value : value + (step - remainder)
    }

    private func drawGridLines(
        context: CGContext,
        rect: CGRect,
        range: ClosedRange<Int>,
        step: Int,
        spacing: CGFloat,
        origin: CGFloat,
        offset: CGFloat,
        vertical: Bool,
        onlyMultipleOf: Int?,
        excludingMultipleOf: Int?,
        color: CGColor,
        lineWidth: CGFloat
    ) {
        context.saveGState()
        context.setStrokeColor(color)
        context.setLineWidth(lineWidth)
        context.beginPath()

        let effectiveStep = onlyMultipleOf ?? step
        let start = alignedStart(range.lowerBound, step: effectiveStep)
        for idx in stride(from: start, through: range.upperBound, by: effectiveStep) {
            if let excluded = excludingMultipleOf, ((idx % excluded) + excluded) % excluded == 0 {
                continue
            }
            let pos = (CGFloat(idx) * spacing + origin) * zoomScale - offset
            if vertical {
                context.move(to: CGPoint(x: pos, y: rect.minY))
                context.addLine(to: CGPoint(x: pos, y: rect.maxY))
            } else {
                context.move(to: CGPoint(x: rect.minX, y: pos))
                context.addLine(to: CGPoint(x: rect.maxX, y: pos))
            }
        }
        context.strokePath()
        context.restoreGState()
    }
}
