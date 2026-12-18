import Foundation
import ImageIO
import UIKit

extension Notification.Name {
    static let flashScratchPendingCaptureDidArrive = Notification.Name("com.flashscratch.pendingCaptureDidArrive")
}

/// Errors raised while validating or persisting temporary pending screenshot captures.
enum CaptureStorageError: LocalizedError, Equatable {
    case emptyData
    case invalidImageData
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .emptyData:
            return "No screenshot image data was received."
        case .invalidImageData:
            return "The incoming screenshot data is not a valid image."
        case .writeFailed:
            return "Unable to stage the temporary screenshot file."
        }
    }
}

/// Manages zero-trace temporary storage and bounded ImageIO decoding for incoming captures.
enum CaptureStorage {
    static let maxImagePixelDimension: CGFloat = 4096

    private static let pendingCaptureFileName = "pending_capture.tmp"
    private static let ioLock = NSLock()

    /// Returns the single-slot temporary file URL used for pending screenshot handoff.
    static func tempFileURL(in directory: URL = FileManager.default.temporaryDirectory) -> URL {
        directory.appendingPathComponent(pendingCaptureFileName, isDirectory: false)
    }

    /// Validates image bytes with ImageIO and atomically writes the single pending capture slot.
    static func writePendingCapture(
        data: Data,
        in directory: URL = FileManager.default.temporaryDirectory
    ) throws {
        guard !data.isEmpty else {
            throw CaptureStorageError.emptyData
        }
        guard decodeAndDownsample(data: data, maxDimension: 64) != nil else {
            throw CaptureStorageError.invalidImageData
        }

        ioLock.lock()
        defer { ioLock.unlock() }

        let url = tempFileURL(in: directory)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic])
        } catch {
            throw CaptureStorageError.writeFailed
        }
    }

    /// Reads and decodes the pending capture, deleting the temporary file immediately regardless of outcome.
    static func consumePendingCapture(
        in directory: URL = FileManager.default.temporaryDirectory
    ) -> UIImage? {
        let data: Data? = {
            ioLock.lock()
            defer { ioLock.unlock() }

            let url = tempFileURL(in: directory)
            guard FileManager.default.fileExists(atPath: url.path) else {
                return nil
            }
            defer {
                try? FileManager.default.removeItem(at: url)
            }
            return try? Data(contentsOf: url)
        }()
        guard let data else {
            return nil
        }
        return decodeAndDownsample(data: data)
    }

    /// Validates and decodes image data via ImageIO, downsampling only when pixel dimensions exceed `maxDimension`.
    static func decodeAndDownsample(
        data: Data,
        maxDimension: CGFloat = maxImagePixelDimension
    ) -> UIImage? {
        guard !data.isEmpty, maxDimension > 0 else {
            return nil
        }

        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard
            let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary),
            CGImageSourceGetCount(source) > 0
        else {
            return nil
        }

        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as NSDictionary?
        let pixelWidth = (properties?[kCGImagePropertyPixelWidth] as? NSNumber).map { CGFloat($0.doubleValue) }
        let pixelHeight = (properties?[kCGImagePropertyPixelHeight] as? NSNumber).map { CGFloat($0.doubleValue) }

        if let pixelWidth, let pixelHeight, pixelWidth > 0, pixelHeight > 0, max(pixelWidth, pixelHeight) <= maxDimension {
            let decodeOptions: [CFString: Any] = [
                kCGImageSourceShouldCacheImmediately: true
            ]
            guard let cgImage = CGImageSourceCreateImageAtIndex(source, 0, decodeOptions as CFDictionary) else {
                return nil
            }
            let rawOrientation = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value
            return UIImage(cgImage: cgImage, scale: 1.0, orientation: uiImageOrientation(from: rawOrientation))
        }

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    /// Removes any lingering temporary capture file from `directory`.
    static func purgeTemporaryCaptures(in directory: URL = FileManager.default.temporaryDirectory) {
        ioLock.lock()
        defer { ioLock.unlock() }

        let url = tempFileURL(in: directory)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return
        }
        try? FileManager.default.removeItem(at: url)
    }

    private static func uiImageOrientation(from rawOrientation: UInt32?) -> UIImage.Orientation {
        guard let rawOrientation, let cgOrientation = CGImagePropertyOrientation(rawValue: rawOrientation) else {
            return .up
        }
        switch cgOrientation {
        case .up:
            return .up
        case .upMirrored:
            return .upMirrored
        case .down:
            return .down
        case .downMirrored:
            return .downMirrored
        case .leftMirrored:
            return .leftMirrored
        case .right:
            return .right
        case .rightMirrored:
            return .rightMirrored
        case .left:
            return .left
        }
    }
}
