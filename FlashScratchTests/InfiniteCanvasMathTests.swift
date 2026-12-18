import XCTest
import UIKit
@testable import FlashScratch

final class InfiniteCanvasMathTests: XCTestCase {
    func testExpandRightAndDownLeavesOriginDeltaZero() {
        let size = CGSize(width: 4000, height: 4000)
        let viewport = CGSize(width: 1000, height: 800)
        // Right edge: unscaled maxX = (3000 + 1000) / 1.0 = 4000 -> within 600pt of 4000
        let result = InfiniteCanvasMath.expandIfNeeded(
            contentOffset: CGPoint(x: 2600, y: 2800),
            contentSize: size,
            viewportSize: viewport,
            zoomScale: 1.0
        )
        XCTAssertEqual(result?.originDelta, .zero)
        XCTAssertEqual(result?.newContentSize, CGSize(width: 5200, height: 5200))
        XCTAssertEqual(result?.newContentOffset, CGPoint(x: 2600, y: 2800))
    }

    func testExpandLeftAndUpShiftsOriginAndContentOffsetByScaledChunk() {
        let size = CGSize(width: 4000, height: 4000)
        let viewport = CGSize(width: 1000, height: 800)
        let result = InfiniteCanvasMath.expandIfNeeded(
            contentOffset: CGPoint(x: 200, y: 150),
            contentSize: size,
            viewportSize: viewport,
            zoomScale: 2.0
        )
        // Unscaled x = 100 < 600, unscaled y = 75 < 600 -> expand left & top by 1200pt
        XCTAssertEqual(result?.originDelta, CGPoint(x: 1200, y: 1200))
        XCTAssertEqual(result?.newContentSize, CGSize(width: 5200, height: 5200))
        // contentOffset shifts by originDelta * zoomScale so viewport stays visually stationary
        XCTAssertEqual(result?.newContentOffset, CGPoint(x: 2600, y: 2550))
    }

    func testCenteredStickerFrameRespectsVisibleRectAndAspectRatio() {
        let visible = CGRect(x: 1500, y: 1800, width: 1000, height: 800)
        let frame = InfiniteCanvasMath.centeredStickerFrame(
            imageSize: CGSize(width: 2000, height: 1000),
            visibleWorldRect: visible,
            fillRatio: 0.6
        )
        XCTAssertEqual(frame.width, 600, accuracy: 0.01)
        XCTAssertEqual(frame.height, 300, accuracy: 0.01)
        XCTAssertEqual(frame.midX, visible.midX, accuracy: 0.01)
        XCTAssertEqual(frame.midY, visible.midY, accuracy: 0.01)
    }

    func testClampedStickerFramePreventsDegenerateSub60PtSize() {
        let clamped = InfiniteCanvasMath.clampedStickerFrame(
            CGRect(x: 100, y: 100, width: 12, height: 8),
            aspectRatio: 2.0
        )
        XCTAssertGreaterThanOrEqual(clamped.width, 60)
        XCTAssertGreaterThanOrEqual(clamped.height, 60)
        XCTAssertEqual(clamped.width / clamped.height, 2.0, accuracy: 0.01)
    }

    func testExpandIfNeededReturnsNilAwayFromEdgesAndGuardsZeroZoom() {
        let size = InfiniteCanvasMath.initialCanvasSize
        let viewport = CGSize(width: 1000, height: 800)

        XCTAssertNil(
            InfiniteCanvasMath.expandIfNeeded(
                contentOffset: CGPoint(x: 1500, y: 1600),
                contentSize: size,
                viewportSize: viewport,
                zoomScale: 1.0
            )
        )
        XCTAssertNil(
            InfiniteCanvasMath.expandIfNeeded(
                contentOffset: CGPoint(x: 100, y: 100),
                contentSize: size,
                viewportSize: viewport,
                zoomScale: 0
            )
        )
        XCTAssertNil(
            InfiniteCanvasMath.expandIfNeeded(
                contentOffset: CGPoint(x: 100, y: 100),
                contentSize: size,
                viewportSize: viewport,
                zoomScale: -1.0
            )
        )
    }

    func testInitialCenteredContentOffsetCentersAndGuardsZeroZoom() {
        let offset = InfiniteCanvasMath.initialCenteredContentOffset(
            canvasSize: CGSize(width: 4000, height: 4000),
            viewportSize: CGSize(width: 1000, height: 800),
            zoomScale: 1.0
        )
        XCTAssertEqual(offset, CGPoint(x: 1500, y: 1600))

        let zoomedOffset = InfiniteCanvasMath.initialCenteredContentOffset(
            canvasSize: CGSize(width: 4000, height: 4000),
            viewportSize: CGSize(width: 1000, height: 800),
            zoomScale: 2.0
        )
        XCTAssertEqual(zoomedOffset, CGPoint(x: 3500, y: 3600))

        let clampedSmallCanvas = InfiniteCanvasMath.initialCenteredContentOffset(
            canvasSize: CGSize(width: 4000, height: 4000),
            viewportSize: CGSize(width: 1000, height: 800),
            zoomScale: 0.2
        )
        XCTAssertEqual(clampedSmallCanvas, .zero)

        let zeroZoom = InfiniteCanvasMath.initialCenteredContentOffset(
            canvasSize: CGSize(width: 4000, height: 4000),
            viewportSize: CGSize(width: 1000, height: 800),
            zoomScale: 0
        )
        XCTAssertEqual(zeroZoom, .zero)
    }

    func testVisibleWorldRectAndWorldToScreenRoundTripAndZeroZoomGuard() {
        let offset = CGPoint(x: 3000, y: 3600)
        let viewport = CGSize(width: 1000, height: 800)
        let visible = InfiniteCanvasMath.visibleWorldRect(
            contentOffset: offset,
            viewportSize: viewport,
            zoomScale: 2.0
        )
        XCTAssertEqual(visible, CGRect(x: 1500, y: 1800, width: 500, height: 400))

        let screen = InfiniteCanvasMath.worldToScreen(
            visible,
            contentOffset: offset,
            zoomScale: 2.0
        )
        XCTAssertEqual(screen, CGRect(x: 0, y: 0, width: 1000, height: 800))

        XCTAssertEqual(
            InfiniteCanvasMath.visibleWorldRect(
                contentOffset: offset,
                viewportSize: viewport,
                zoomScale: 0
            ),
            .zero
        )
        XCTAssertEqual(
            InfiniteCanvasMath.worldToScreen(
                visible,
                contentOffset: offset,
                zoomScale: 0
            ),
            .zero
        )
    }

    func testCenteredStickerFrameGuardsZeroImageSizeAndClampedStickerVariants() {
        let visible = CGRect(x: 1500, y: 1800, width: 1000, height: 800)
        XCTAssertEqual(
            InfiniteCanvasMath.centeredStickerFrame(
                imageSize: .zero,
                visibleWorldRect: visible,
                fillRatio: 0.6
            ),
            .zero
        )

        let portraitClamped = InfiniteCanvasMath.clampedStickerFrame(
            CGRect(x: 10, y: 20, width: 20, height: 30),
            aspectRatio: 0.5
        )
        XCTAssertEqual(portraitClamped.width, 60, accuracy: 0.01)
        XCTAssertEqual(portraitClamped.height, 120, accuracy: 0.01)

        let freeAspectClamped = InfiniteCanvasMath.clampedStickerFrame(
            CGRect(x: 10, y: 20, width: 15, height: 25),
            aspectRatio: nil
        )
        XCTAssertEqual(freeAspectClamped, CGRect(x: 10, y: 20, width: 60, height: 60))
    }

    func testStickerImageItemEquatableUsesIdentityAndProperties() {
        let imageA = UIImage()
        let imageB = UIImage()
        let id = UUID()
        let frame = CGRect(x: 100, y: 200, width: 300, height: 150)

        let item1 = StickerImageItem(id: id, image: imageA, worldFrame: frame, isLocked: false)
        let item2 = StickerImageItem(id: id, image: imageA, worldFrame: frame, isLocked: false)
        let itemLocked = StickerImageItem(id: id, image: imageA, worldFrame: frame, isLocked: true)
        let itemDifferentImage = StickerImageItem(id: id, image: imageB, worldFrame: frame, isLocked: false)

        XCTAssertEqual(item1, item2)
        XCTAssertNotEqual(item1, itemLocked)
        XCTAssertNotEqual(item1, itemDifferentImage)
    }

    func testAllMathFunctionsGuardNonFiniteInputs() {
        let validPoint = CGPoint(x: 1500, y: 1500)
        let validSize = CGSize(width: 1000, height: 800)
        let validRect = CGRect(x: 1500, y: 1600, width: 1000, height: 800)

        XCTAssertEqual(
            InfiniteCanvasMath.initialCenteredContentOffset(
                canvasSize: CGSize(width: CGFloat.nan, height: 4000),
                viewportSize: validSize,
                zoomScale: 1.0
            ),
            .zero
        )
        XCTAssertEqual(
            InfiniteCanvasMath.initialCenteredContentOffset(
                canvasSize: CGSize(width: 4000, height: 4000),
                viewportSize: CGSize(width: 1000, height: CGFloat.infinity),
                zoomScale: 1.0
            ),
            .zero
        )

        XCTAssertNil(
            InfiniteCanvasMath.expandIfNeeded(
                contentOffset: CGPoint(x: CGFloat.nan, y: 100),
                contentSize: InfiniteCanvasMath.initialCanvasSize,
                viewportSize: validSize,
                zoomScale: 1.0
            )
        )
        XCTAssertNil(
            InfiniteCanvasMath.expandIfNeeded(
                contentOffset: validPoint,
                contentSize: CGSize(width: CGFloat.infinity, height: 4000),
                viewportSize: validSize,
                zoomScale: 1.0
            )
        )
        XCTAssertNil(
            InfiniteCanvasMath.expandIfNeeded(
                contentOffset: validPoint,
                contentSize: InfiniteCanvasMath.initialCanvasSize,
                viewportSize: CGSize(width: 1000, height: CGFloat.nan),
                zoomScale: 1.0
            )
        )

        XCTAssertEqual(
            InfiniteCanvasMath.centeredStickerFrame(
                imageSize: CGSize(width: CGFloat.infinity, height: 100),
                visibleWorldRect: validRect,
                fillRatio: 0.6
            ),
            .zero
        )
        XCTAssertEqual(
            InfiniteCanvasMath.centeredStickerFrame(
                imageSize: CGSize(width: 400, height: 300),
                visibleWorldRect: CGRect(x: CGFloat.nan, y: 0, width: 1000, height: 800),
                fillRatio: 0.6
            ),
            .zero
        )

        XCTAssertEqual(
            InfiniteCanvasMath.clampedStickerFrame(
                CGRect(x: CGFloat.nan, y: 20, width: 100, height: 100),
                aspectRatio: 1.0
            ),
            .zero
        )
        XCTAssertEqual(
            InfiniteCanvasMath.clampedStickerFrame(
                CGRect(x: 10, y: 20, width: 15, height: 25),
                aspectRatio: CGFloat.nan
            ),
            CGRect(x: 10, y: 20, width: 60, height: 60)
        )

        XCTAssertEqual(
            InfiniteCanvasMath.visibleWorldRect(
                contentOffset: CGPoint(x: CGFloat.nan, y: 0),
                viewportSize: validSize,
                zoomScale: 1.0
            ),
            .zero
        )
        XCTAssertEqual(
            InfiniteCanvasMath.visibleWorldRect(
                contentOffset: validPoint,
                viewportSize: CGSize(width: 1000, height: CGFloat.nan),
                zoomScale: 1.0
            ),
            .zero
        )

        XCTAssertEqual(
            InfiniteCanvasMath.worldToScreen(
                CGRect(x: CGFloat.nan, y: 0, width: 100, height: 100),
                contentOffset: validPoint,
                zoomScale: 1.0
            ),
            .zero
        )
        XCTAssertEqual(
            InfiniteCanvasMath.worldToScreen(
                validRect,
                contentOffset: CGPoint(x: 0, y: CGFloat.infinity),
                zoomScale: 1.0
            ),
            .zero
        )
    }

    func testVisibleWorldGridIndicesStayAlignedAcrossOriginExpansion() {
        let spacing = CanvasPaperStyle.squareGrid.worldSpacing
        XCTAssertEqual(spacing, 30)
        XCTAssertEqual(Int(InfiniteCanvasMath.expansionChunk) % Int(spacing), 0)

        let before = InfiniteCanvasMath.visibleWorldGridIndices(
            visibleMin: 1500,
            visibleMax: 1620,
            originOffset: 0,
            spacing: spacing
        )
        let afterExpansion = InfiniteCanvasMath.visibleWorldGridIndices(
            visibleMin: 2700,
            visibleMax: 2820,
            originOffset: 1200,
            spacing: spacing
        )
        XCTAssertEqual(before, 50...54)
        XCTAssertEqual(afterExpansion, before)
        XCTAssertNil(InfiniteCanvasMath.visibleWorldGridIndices(visibleMin: 100, visibleMax: 200, originOffset: 0, spacing: 0))
    }

    func testGridDisplayStepCoarsensWhenZoomedFarOut() {
        XCTAssertEqual(InfiniteCanvasMath.gridDisplayStep(worldSpacing: 30, zoomScale: 1.0), 1)
        XCTAssertEqual(InfiniteCanvasMath.gridDisplayStep(worldSpacing: 30, zoomScale: 0.3), 2)
        XCTAssertEqual(InfiniteCanvasMath.gridDisplayStep(worldSpacing: 30, zoomScale: 0.2), 5)
        XCTAssertEqual(CanvasPaperStyle.allCases.count, 4)
    }
}
