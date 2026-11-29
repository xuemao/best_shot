import Foundation
import Photos
import Vision
import CoreImage
import BestShotCore

/// Measures quality signals for one photo (§7.5 step 1): faces, eyes, smile, aesthetics, sharpness,
/// exposure, horizon, scene labels and animals.
enum QualityAnalyzer {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private static let grayLongEdge: CGFloat = 1024

    static func analyze(_ asset: PHAsset) async throws -> QualitySignals {
        let (cg, orientation) = try await ImageLoader.shared.cgImage(for: asset, targetSize: ImageLoader.Size.analysis)
        var signals = QualitySignals()

        let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation, options: [:])

        // Upright image in Core Image coordinates (bottom-left origin) — the same convention as
        // Vision's normalized rects, so face boxes map directly onto it.
        var upright = CIImage(cgImage: cg).oriented(orientation)
        upright = upright.transformed(by: CGAffineTransform(translationX: -upright.extent.minX, y: -upright.extent.minY))
        let size = upright.extent.size

        // Global sharpness + exposure on a downscaled grayscale copy.
        let scale = min(1, grayLongEdge / max(size.width, size.height))
        let small = upright.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        if let gray = grayPixels(small, rect: small.extent) {
            signals.globalSharpness = ImageStats.laplacianVariance(gray.pixels, width: gray.width, height: gray.height)
            let exp = ImageStats.exposure(gray.pixels)
            signals.exposure = exp.score
            signals.brightness = exp.brightness
            signals.highlightClip = exp.highlightClip
            signals.shadowClip = exp.shadowClip
        }

        signals.faces = faceSignals(handler: handler, upright: upright, size: size)

        if let aesthetics = try? await CalculateImageAestheticsScoresRequest().perform(on: cg, orientation: orientation) {
            signals.aesthetics = Double(aesthetics.overallScore)
            signals.isUtility = aesthetics.isUtility
        }

        let horizon = VNDetectHorizonRequest()
        let classify = VNClassifyImageRequest()
        let animals = VNRecognizeAnimalsRequest()
        for request in [horizon, classify, animals] as [VNRequest] {
            do { try handler.perform([request]) } catch { print("Vision \(type(of: request)) failed: \(error)") }
        }
        if let h = horizon.results?.first {
            signals.horizonTiltDeg = Double(h.angle) * 180 / .pi
        }
        signals.sceneLabels = (classify.results ?? [])
            .filter { $0.confidence > 0.3 }
            .prefix(8)
            .map(\.identifier)
        signals.animalConfidence = animals.results?
            .flatMap { $0.labels.map { Double($0.confidence) } }
            .max()

        return signals
    }

    // MARK: - Faces

    private static func faceSignals(handler: VNImageRequestHandler, upright: CIImage, size: CGSize) -> [FaceSignals] {
        let landmarks = VNDetectFaceLandmarksRequest()
        do { try handler.perform([landmarks]) } catch {
            print("Face landmarks failed: \(error)")
            return []
        }
        let faces = landmarks.results ?? []
        guard !faces.isEmpty else { return [] }

        let qualityRequest = VNDetectFaceCaptureQualityRequest()
        qualityRequest.inputFaceObservations = faces
        var qualityResults: [VNFaceObservation] = []
        if (try? handler.perform([qualityRequest])) != nil {
            qualityResults = qualityRequest.results ?? []
        }
        func captureQuality(for face: VNFaceObservation) -> Double {
            let match = qualityResults.min {
                hypot($0.boundingBox.midX - face.boundingBox.midX, $0.boundingBox.midY - face.boundingBox.midY)
                    < hypot($1.boundingBox.midX - face.boundingBox.midX, $1.boundingBox.midY - face.boundingBox.midY)
            }
            return match?.faceCaptureQuality.map { Double($0) } ?? 0.5
        }

        let ciFaces = ciDetectorFaces(upright)

        return faces.map { face in
            let box = face.boundingBox
            let bbox = NormRect(x: box.minX, y: box.minY, width: box.width, height: box.height)
            let imageSize = size
            let leftEAR = face.landmarks?.leftEye.flatMap { ear($0, imageSize) }
            let rightEAR = face.landmarks?.rightEye.flatMap { ear($0, imageSize) }
            let lipSmile = face.landmarks?.outerLips.flatMap { lips -> Double? in
                let pts = lips.pointsInImage(imageSize: imageSize).map { (x: Double($0.x), y: Double($0.y)) }
                return ImageStats.smileScore(outerLips: pts, yUp: true)
            }
            let ci = matchCIFace(bbox, in: ciFaces)
            let smile: Double
            switch (lipSmile, ci) {
            case let (s?, c?): smile = 0.6 * s + 0.4 * (c.hasSmile ? 1 : 0)
            case let (s?, nil): smile = s
            case let (nil, c?): smile = c.hasSmile ? 0.8 : 0.2
            case (nil, nil): smile = 0
            }
            let cq = captureQuality(for: face)
            let faceRect = CGRect(x: box.minX * size.width, y: box.minY * size.height,
                                  width: box.width * size.width, height: box.height * size.height)
            var faceSharpness = 0.0
            if let gray = grayPixels(upright, rect: faceRect, maxEdge: 256) {
                faceSharpness = ImageStats.laplacianVariance(gray.pixels, width: gray.width, height: gray.height)
            }
            // CIDetector eye flags are only trusted when the face is reasonably large.
            let trustCI = bbox.area > 0.004
            return FaceSignals(
                bbox: bbox,
                captureQuality: cq,
                leftEyeRatio: leftEAR,
                rightEyeRatio: rightEAR,
                leftEyeClosedFlag: trustCI && (ci?.leftEyeClosed ?? false),
                rightEyeClosedFlag: trustCI && (ci?.rightEyeClosed ?? false),
                smile: smile,
                yaw: face.yaw.map { Double(truncating: $0) },
                pitch: face.pitch.map { Double(truncating: $0) },
                faceSharpness: faceSharpness
            )
        }
    }

    private static func ear(_ region: VNFaceLandmarkRegion2D, _ size: CGSize) -> Double? {
        let pts = region.pointsInImage(imageSize: size).map { (x: Double($0.x), y: Double($0.y)) }
        return ImageStats.eyeAspectRatio(pts)
    }

    private struct CIFace {
        let center: CGPoint   // normalized, bottom-left origin
        let leftEyeClosed: Bool
        let rightEyeClosed: Bool
        let hasSmile: Bool
    }

    private static func ciDetectorFaces(_ upright: CIImage) -> [CIFace] {
        guard let detector = CIDetector(ofType: CIDetectorTypeFace, context: ciContext,
                                        options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]) else { return [] }
        let extent = upright.extent
        let features = detector.features(in: upright, options: [CIDetectorEyeBlink: true, CIDetectorSmile: true])
        return features.compactMap { $0 as? CIFaceFeature }.map { f in
            CIFace(center: CGPoint(x: (f.bounds.midX - extent.minX) / extent.width,
                                   y: (f.bounds.midY - extent.minY) / extent.height),
                   leftEyeClosed: f.leftEyeClosed, rightEyeClosed: f.rightEyeClosed, hasSmile: f.hasSmile)
        }
    }

    private static func matchCIFace(_ box: NormRect, in faces: [CIFace]) -> CIFace? {
        let maxDist = max(box.width, box.height) * 0.6
        return faces
            .map { ($0, hypot(Double($0.center.x) - box.midX, Double($0.center.y) - box.midY)) }
            .filter { $0.1 < maxDist }
            .min { $0.1 < $1.1 }?.0
    }

    // MARK: - Pixels

    private struct Gray {
        let pixels: [UInt8]
        let width: Int
        let height: Int
    }

    /// Renders `rect` of `image` to an 8-bit grayscale buffer, optionally downscaled to `maxEdge`.
    private static func grayPixels(_ image: CIImage, rect: CGRect, maxEdge: CGFloat? = nil) -> Gray? {
        var source = image.cropped(to: rect)
        var bounds = rect.integral
        if let maxEdge, max(bounds.width, bounds.height) > maxEdge {
            let s = maxEdge / max(bounds.width, bounds.height)
            source = source.transformed(by: CGAffineTransform(scaleX: s, y: s))
            bounds = source.extent.integral
        }
        let w = Int(bounds.width), h = Int(bounds.height)
        guard w >= 3, h >= 3 else { return nil }
        var pixels = [UInt8](repeating: 0, count: w * h)
        pixels.withUnsafeMutableBytes { buf in
            ciContext.render(source, toBitmap: buf.baseAddress!, rowBytes: w, bounds: bounds, format: .L8,
                             colorSpace: nil)
        }
        return Gray(pixels: pixels, width: w, height: h)
    }
}
