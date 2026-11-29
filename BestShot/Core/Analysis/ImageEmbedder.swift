import Foundation
import Photos
import Vision

/// Produces a similarity embedding for a photo. Swappable (e.g. MobileCLIP later), §6.2.
protocol ImageEmbedder: Sendable {
    func embedding(for asset: PHAsset) async throws -> [Float]
}

enum EmbeddingMath {
    /// Euclidean distance, the same metric Vision feature prints use.
    static func distance(_ a: [Float], _ b: [Float]) -> Double? {
        guard a.count == b.count, !a.isEmpty else { return nil }
        var sum: Float = 0
        for i in 0..<a.count {
            let d = a[i] - b[i]
            sum += d * d
        }
        return Double(sum.squareRoot())
    }

    static func encode(_ v: [Float]) -> Data {
        v.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    static func decode(_ data: Data) -> [Float] {
        data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }
}

/// Vision `VNGenerateImageFeaturePrintRequest` on a 384px image (§7.4).
struct VisionFeaturePrintEmbedder: ImageEmbedder {
    struct NoResult: Error {}

    func embedding(for asset: PHAsset) async throws -> [Float] {
        let (cg, orientation) = try await ImageLoader.shared.cgImage(for: asset, targetSize: ImageLoader.Size.embedding)
        let request = VNGenerateImageFeaturePrintRequest()
        request.imageCropAndScaleOption = .scaleFill
        let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation, options: [:])
        try handler.perform([request])
        guard let obs = request.results?.first else { throw NoResult() }
        return Self.floats(from: obs)
    }

    static func floats(from obs: VNFeaturePrintObservation) -> [Float] {
        let data = obs.data
        switch obs.elementType {
        case .float:
            return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        case .double:
            return data.withUnsafeBytes { $0.bindMemory(to: Double.self).map { Float($0) } }
        default:
            return []
        }
    }
}
