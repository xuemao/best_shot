import Foundation

/// Threshold calibration for similarity (§9.3): tag consecutive pairs, pick T by best F1.
public enum Calibration {
    public struct Sample: Sendable, Equatable, Codable {
        public let distance: Double
        public let gapSeconds: Double
        public let same: Bool

        public init(distance: Double, gapSeconds: Double, same: Bool) {
            self.distance = distance
            self.gapSeconds = gapSeconds
            self.same = same
        }
    }

    public struct Result: Sendable, Equatable {
        public let threshold: Double
        public let f1: Double
        public let precision: Double
        public let recall: Double
    }

    /// Evaluates "same if distance <= T" at every observed distance; returns the T with the best F1
    /// (ties → larger T, which merges more conservatively-tagged pairs).
    public static func bestThreshold(_ samples: [Sample]) -> Result? {
        guard samples.contains(where: \.same) else { return nil }
        let candidates = Set(samples.map(\.distance)).sorted()
        var best: Result?
        for t in candidates {
            var tp = 0, fp = 0, fn = 0
            for s in samples {
                let predicted = s.distance <= t
                if predicted && s.same { tp += 1 } else if predicted && !s.same { fp += 1 } else if !predicted && s.same { fn += 1 }
            }
            let precision = tp + fp > 0 ? Double(tp) / Double(tp + fp) : 0
            let recall = tp + fn > 0 ? Double(tp) / Double(tp + fn) : 0
            let f1 = precision + recall > 0 ? 2 * precision * recall / (precision + recall) : 0
            if best == nil || f1 >= best!.f1 {
                best = Result(threshold: t, f1: f1, precision: precision, recall: recall)
            }
        }
        return best
    }

    public static func csv(_ samples: [Sample]) -> String {
        var out = "distance,gap_seconds,same\n"
        for s in samples {
            out += String(format: "%.4f,%.1f,%d\n", s.distance, s.gapSeconds, s.same ? 1 : 0)
        }
        return out
    }
}
