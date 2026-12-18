import CoreGraphics
import Foundation
import UIKit

/// Value model representing an image sticker placed in unscaled world coordinates.
struct StickerImageItem: Identifiable, Equatable, @unchecked Sendable {
    let id: UUID
    var image: UIImage
    var worldFrame: CGRect
    var isLocked: Bool

    init(
        id: UUID = UUID(),
        image: UIImage,
        worldFrame: CGRect,
        isLocked: Bool = false
    ) {
        self.id = id
        self.image = image
        self.worldFrame = worldFrame
        self.isLocked = isLocked
    }

    static func == (lhs: StickerImageItem, rhs: StickerImageItem) -> Bool {
        lhs.id == rhs.id &&
            lhs.worldFrame == rhs.worldFrame &&
            lhs.isLocked == rhs.isLocked &&
            lhs.image === rhs.image
    }
}
