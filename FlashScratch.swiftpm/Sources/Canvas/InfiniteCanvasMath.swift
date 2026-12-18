import CoreGraphics
import Foundation

/// Result of a 4-directional canvas bounds expansion in unscaled world and scaled scroll coordinates.
struct CanvasExpansionResult: Equatable, Sendable {
    let newContentSize: CGSize
    let newContentOffset: CGPoint
    let originDelta: CGPoint
}

/// Pure coordinate math for 4-directional infinite canvas expansion, viewport conversions, and sticker framing.
enum InfiniteCanvasMath {
    static let initialCanvasSize = CGSize(width: 4000, height: 4000)
    static let edgeThreshold: CGFloat = 600
    static let expansionChunk: CGFloat = 1200
    static let minZoomScale: CGFloat = 0.2
    static let maxZoomScale: CGFloat = 5.0
    static let minimumStickerDimension: CGFloat = 60

    /// Returns the scroll content offset that centers `canvasSize` within `viewportSize` at `zoomScale`.
    static func initialCenteredContentOffset(
        canvasSize: CGSize,
        viewportSize: CGSize,
        zoomScale: CGFloat
    ) -> CGPoint {
        guard isFinite(canvasSize),
              isFinite(viewportSize),
              zoomScale.isFinite,
              zoomScale > 0 else {
            return .zero
        }
        let scaledWidth = max(0, canvasSize.width) * zoomScale
        let scaledHeight = max(0, canvasSize.height) * zoomScale
        let offsetX = max(0, (scaledWidth - max(0, viewportSize.width)) / 2)
        let offsetY = max(0, (scaledHeight - max(0, viewportSize.height)) / 2)
        let result = CGPoint(x: offsetX, y: offsetY)
        return isFinite(result) ? result : .zero
    }

    /// Expands the canvas by `expansionChunk` along any edge within `edgeThreshold` in unscaled world units.
    static func expandIfNeeded(
        contentOffset: CGPoint,
        contentSize: CGSize,
        viewportSize: CGSize,
        zoomScale: CGFloat
    ) -> CanvasExpansionResult? {
        guard isFinite(contentOffset),
              isFinite(contentSize),
              isFinite(viewportSize),
              zoomScale.isFinite,
              zoomScale > 0,
              contentSize.width > 0,
              contentSize.height > 0,
              viewportSize.width >= 0,
              viewportSize.height >= 0 else {
            return nil
        }

        let unscaledOrigin = CGPoint(
            x: contentOffset.x / zoomScale,
            y: contentOffset.y / zoomScale
        )
        let unscaledViewport = CGSize(
            width: viewportSize.width / zoomScale,
            height: viewportSize.height / zoomScale
        )
        guard isFinite(unscaledOrigin), isFinite(unscaledViewport) else {
            return nil
        }

        let expandLeft = unscaledOrigin.x < edgeThreshold
        let expandTop = unscaledOrigin.y < edgeThreshold
        let unscaledMaxX = unscaledOrigin.x + unscaledViewport.width
        let unscaledMaxY = unscaledOrigin.y + unscaledViewport.height
        let expandRight = (contentSize.width - unscaledMaxX) < edgeThreshold
        let expandBottom = (contentSize.height - unscaledMaxY) < edgeThreshold

        guard expandLeft || expandTop || expandRight || expandBottom else {
            return nil
        }

        let deltaX: CGFloat = expandLeft ? expansionChunk : 0
        let deltaY: CGFloat = expandTop ? expansionChunk : 0
        let addedWidth: CGFloat = (expandLeft ? expansionChunk : 0) + (expandRight ? expansionChunk : 0)
        let addedHeight: CGFloat = (expandTop ? expansionChunk : 0) + (expandBottom ? expansionChunk : 0)

        let originDelta = CGPoint(x: deltaX, y: deltaY)
        let newContentSize = CGSize(
            width: contentSize.width + addedWidth,
            height: contentSize.height + addedHeight
        )
        let newContentOffset = CGPoint(
            x: contentOffset.x + originDelta.x * zoomScale,
            y: contentOffset.y + originDelta.y * zoomScale
        )
        guard isFinite(newContentSize), isFinite(newContentOffset) else {
            return nil
        }

        return CanvasExpansionResult(
            newContentSize: newContentSize,
            newContentOffset: newContentOffset,
            originDelta: originDelta
        )
    }

    /// Computes an aspect-fitted sticker frame centered inside `visibleWorldRect` using `fillRatio`.
    static func centeredStickerFrame(
        imageSize: CGSize,
        visibleWorldRect: CGRect,
        fillRatio: CGFloat
    ) -> CGRect {
        guard isFinite(imageSize),
              isFinite(visibleWorldRect),
              fillRatio.isFinite,
              imageSize.width > 0,
              imageSize.height > 0,
              fillRatio > 0 else {
            return .zero
        }
        let visible = visibleWorldRect.standardized
        guard isFinite(visible),
              visible.width > 0,
              visible.height > 0 else {
            return .zero
        }

        let targetWidth = visible.width * fillRatio
        let targetHeight = visible.height * fillRatio
        let fitScale = min(targetWidth / imageSize.width, targetHeight / imageSize.height)
        let fittedWidth = imageSize.width * fitScale
        let fittedHeight = imageSize.height * fitScale
        let result = CGRect(
            x: visible.midX - fittedWidth / 2,
            y: visible.midY - fittedHeight / 2,
            width: fittedWidth,
            height: fittedHeight
        )
        return isFinite(result) ? result : .zero
    }

    /// Clamps a proposed sticker frame to `>= minimumStickerDimension` on both axes while preserving aspect ratio.
    static func clampedStickerFrame(_ proposed: CGRect, aspectRatio: CGFloat?) -> CGRect {
        guard isFinite(proposed) else {
            return .zero
        }
        let baseOrigin = proposed.origin
        guard let ratio = aspectRatio, ratio > 0, ratio.isFinite else {
            return CGRect(
                x: baseOrigin.x,
                y: baseOrigin.y,
                width: max(minimumStickerDimension, proposed.width),
                height: max(minimumStickerDimension, proposed.height)
            )
        }

        var width = max(minimumStickerDimension, proposed.width)
        var height = width / ratio
        if height < minimumStickerDimension {
            height = minimumStickerDimension
            width = height * ratio
        }
        let result = CGRect(
            x: baseOrigin.x,
            y: baseOrigin.y,
            width: width,
            height: height
        )
        return isFinite(result) ? result : .zero
    }

    /// Converts scroll `contentOffset` and `viewportSize` into the active unscaled world rectangle.
    static func visibleWorldRect(
        contentOffset: CGPoint,
        viewportSize: CGSize,
        zoomScale: CGFloat
    ) -> CGRect {
        guard isFinite(contentOffset),
              isFinite(viewportSize),
              zoomScale.isFinite,
              zoomScale > 0 else {
            return .zero
        }
        let result = CGRect(
            x: contentOffset.x / zoomScale,
            y: contentOffset.y / zoomScale,
            width: max(0, viewportSize.width) / zoomScale,
            height: max(0, viewportSize.height) / zoomScale
        )
        return isFinite(result) ? result : .zero
    }

    /// Projects an unscaled world rectangle into screen/viewport coordinates for overlay positioning.
    static func worldToScreen(
        _ rect: CGRect,
        contentOffset: CGPoint,
        zoomScale: CGFloat
    ) -> CGRect {
        guard isFinite(rect),
              isFinite(contentOffset),
              zoomScale.isFinite,
              zoomScale > 0 else {
            return .zero
        }
        let result = CGRect(
            x: rect.origin.x * zoomScale - contentOffset.x,
            y: rect.origin.y * zoomScale - contentOffset.y,
            width: rect.width * zoomScale,
            height: rect.height * zoomScale
        )
        return isFinite(result) ? result : .zero
    }

    private static func isFinite(_ point: CGPoint) -> Bool {
        point.x.isFinite && point.y.isFinite
    }

    private static func isFinite(_ size: CGSize) -> Bool {
        size.width.isFinite && size.height.isFinite
    }

    private static func isFinite(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite && isFinite(rect.origin) && isFinite(rect.size)
    }
}
