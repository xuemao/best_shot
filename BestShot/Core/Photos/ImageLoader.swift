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
    ///
    /// Fails after `timeout` seconds instead of waiting forever on a stalled iCloud download,
    /// and cancels the PhotoKit request when the calling task is cancelled.
    func cgImage(for asset: PHAsset, targetSize: CGSize,
                 timeout: TimeInterval = 45) async throws -> (CGImage, CGImagePropertyOrientation) {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isSynchronous = false
        let once = ResumeOnce<UIImage>()
        let manager = self.manager
        let image: UIImage = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                once.set(cont)
                let id = manager.requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFit,
                                              options: options) { image, info in
                    if let image {
                        once.resume(.success(image))
                    } else {
                        once.resume(.failure(info?[PHImageErrorKey] as? Error ?? LoadError()))
                    }
                }
                once.setCancel { manager.cancelImageRequest(id) }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                    once.cancelRequest()
                    once.resume(.failure(TimeoutError(seconds: timeout)))
                }
            }
        } onCancel: {
            once.cancelRequest()
            once.resume(.failure(CancellationError()))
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

/// Resumes a continuation exactly once, whichever of result / timeout / cancellation comes first.
private final class ResumeOnce<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?
    private var early: Result<T, Error>?
    private var done = false
    private var cancel: (() -> Void)?

    func set(_ c: CheckedContinuation<T, Error>) {
        let result: Result<T, Error>? = lock.withLock {
            if let early { return early }
            continuation = c
            return nil
        }
        if let result { c.resume(with: result) }
    }

    func setCancel(_ cancel: @escaping () -> Void) {
        let alreadyDone = lock.withLock {
            self.cancel = cancel
            return done
        }
        if alreadyDone { cancel() }
    }

    func cancelRequest() {
        let c = lock.withLock { cancel }
        c?()
    }

    func resume(_ result: Result<T, Error>) {
        let c: CheckedContinuation<T, Error>? = lock.withLock {
            guard !done else { return nil }
            done = true
            if continuation == nil { early = result }
            defer { continuation = nil }
            return continuation
        }
        c?.resume(with: result)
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
