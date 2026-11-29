import Foundation
import Photos
import UIKit
import ImageIO

/// Wrapper around PHCachingImageManager (§7.8). iCloud downloads are allowed everywhere.
final class ImageLoader: @unchecked Sendable {
    static let shared = ImageLoader()

    enum Size {
        static let embedding = CGSize(width: 384, height: 384)
        static let analysis = CGSize(width: 1536, height: 1536)
        static let thumbnail = CGSize(width: 240, height: 240)
    }

    struct LoadError: Error {}

    let manager = PHCachingImageManager()

    private init() {
        manager.allowsCachingHighQualityImages = false
    }

    /// Decoded CGImage (orientation NOT applied) plus its EXIF orientation, for Vision/CIDetector.
    func cgImage(for asset: PHAsset, targetSize: CGSize) async throws -> (CGImage, CGImagePropertyOrientation) {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isSynchronous = false
        let image: UIImage = try await withCheckedThrowingContinuation { cont in
            manager.requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFit, options: options) { image, info in
                if let image {
                    cont.resume(returning: image)
                } else {
                    let error = info?[PHImageErrorKey] as? Error ?? LoadError()
                    cont.resume(throwing: error)
                }
            }
        }
        guard let cg = image.cgImage else { throw LoadError() }
        return (cg, CGImagePropertyOrientation(image.imageOrientation))
    }

    /// UIImage for display. Delivers a fast degraded image first when available, then the final one.
    func image(for asset: PHAsset, targetSize: CGSize, contentMode: PHImageContentMode = .aspectFit,
               onUpdate: @escaping @MainActor (UIImage, _ isFinal: Bool) -> Void,
               onProgress: (@MainActor (Double) -> Void)? = nil) -> PHImageRequestID {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        if let onProgress {
            options.progressHandler = { progress, _, _, _ in
                Task { @MainActor in onProgress(progress) }
            }
        }
        return manager.requestImage(for: asset, targetSize: targetSize, contentMode: contentMode, options: options) { image, info in
            guard let image else { return }
            let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
            Task { @MainActor in onUpdate(image, !degraded) }
        }
    }

    func cancel(_ id: PHImageRequestID) {
        manager.cancelImageRequest(id)
    }

    func startCaching(_ assets: [PHAsset], targetSize: CGSize) {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        manager.startCachingImages(for: assets, targetSize: targetSize, contentMode: .aspectFill, options: options)
    }

    func stopCachingAll() {
        manager.stopCachingImagesForAllAssets()
    }
}

extension CGImagePropertyOrientation {
    init(_ ui: UIImage.Orientation) {
        switch ui {
        case .up: self = .up
        case .upMirrored: self = .upMirrored
        case .down: self = .down
        case .downMirrored: self = .downMirrored
        case .left: self = .left
        case .leftMirrored: self = .leftMirrored
        case .right: self = .right
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
