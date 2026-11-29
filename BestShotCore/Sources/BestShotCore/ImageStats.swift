import Foundation

/// Pixel statistics on an 8-bit grayscale buffer (row-major, `width * height` bytes).
public enum ImageStats {
    /// Variance of the 3×3 Laplacian [0,1,0, 1,-4,1, 0,1,0]. Higher = sharper.
    public static func laplacianVariance(_ pixels: [UInt8], width: Int, height: Int) -> Double {
        guard width >= 3, height >= 3, pixels.count >= width * height else { return 0 }
        var sum = 0.0, sumSq = 0.0
        let count = Double((width - 2) * (height - 2))
        pixels.withUnsafeBufferPointer { p in
            for y in 1..<(height - 1) {
                let row = y * width
                for x in 1..<(width - 1) {
                    let i = row + x
                    let v = Int(p[i - width]) + Int(p[i + width]) + Int(p[i - 1]) + Int(p[i + 1]) - 4 * Int(p[i])
                    let d = Double(v)
                    sum += d
                    sumSq += d * d
                }
            }
        }
        let mean = sum / count
        return max(0, sumSq / count - mean * mean)
    }

    public struct Exposure: Sendable, Equatable {
        public let brightness: Double      // mean 0…1
        public let highlightClip: Double   // fraction ≥ 250
        public let shadowClip: Double      // fraction ≤ 5
        public let score: Double           // 0…1, 1 = ideal
    }

    public static func exposure(_ pixels: [UInt8]) -> Exposure {
        guard !pixels.isEmpty else { return Exposure(brightness: 0, highlightClip: 0, shadowClip: 0, score: 0) }
        var total = 0, high = 0, low = 0
        for v in pixels {
            total += Int(v)
            if v >= 250 { high += 1 } else if v <= 5 { low += 1 }
        }
        let n = Double(pixels.count)
        let mean = Double(total) / n / 255
        let hc = Double(high) / n, sc = Double(low) / n
        let meanPenalty = max(0, abs(mean - 0.5) - 0.1) * 2
        let score = min(1, max(0, 1 - meanPenalty - hc * 3 - sc * 2))
        return Exposure(brightness: mean, highlightClip: hc, shadowClip: sc, score: score)
    }

    /// Eye aspect ratio from an eye contour (points in any consistent coordinate space): height / width.
    public static func eyeAspectRatio(_ points: [(x: Double, y: Double)]) -> Double? {
        guard points.count >= 4 else { return nil }
        let xs = points.map(\.x), ys = points.map(\.y)
        let w = (xs.max()! - xs.min()!)
        guard w > 0 else { return nil }
        return (ys.max()! - ys.min()!) / w
    }

    /// Smile estimate from an outer-lip contour: how much the mouth corners rise above the lip center,
    /// relative to mouth width, mapped to 0…1. `yUp` = true when y grows upward (Vision).
    public static func smileScore(outerLips points: [(x: Double, y: Double)], yUp: Bool = true) -> Double? {
        guard points.count >= 6 else { return nil }
        guard let left = points.min(by: { $0.x < $1.x }), let right = points.max(by: { $0.x < $1.x }) else { return nil }
        let width = right.x - left.x
        guard width > 0 else { return nil }
        let centerY = points.map(\.y).reduce(0, +) / Double(points.count)
        let cornerY = (left.y + right.y) / 2
        let lift = (yUp ? cornerY - centerY : centerY - cornerY) / width
        // lift ≈ −0.05 (frown/neutral) … +0.12 (big smile)
        return min(1, max(0, (lift + 0.03) / 0.15))
    }
}
