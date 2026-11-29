import Foundation

/// Decides a batch's scene type from per-photo signals (§7.5 step 3).
public enum SceneClassifier {
    static let documentWords = ["document", "text", "receipt", "paper", "handwriting", "menu", "whiteboard",
                                "screenshot", "printed_page", "book", "poster", "sign"]
    static let landscapeWords = ["landscape", "mountain", "beach", "sea", "ocean", "lake", "sky", "sunset",
                                 "sunrise", "forest", "field", "desert", "waterfall", "cliff", "canyon",
                                 "river", "hill", "shore", "cityscape", "skyline", "outdoor", "snow", "valley"]
    static let foodWords = ["food", "meal", "dish", "dessert", "cake", "pizza", "sushi", "salad", "bread",
                            "drink", "coffee", "breakfast", "lunch", "dinner", "fruit", "burger", "noodle",
                            "soup", "cocktail", "wine", "baked_goods", "pasta"]

    /// Significant faces for one photo (area above threshold).
    public static func significantFaces(_ s: QualitySignals, config: TuningConfig) -> [FaceSignals] {
        s.faces.filter { $0.bbox.area > config.significantFaceArea }
    }

    /// Most common significant-face count across the batch (ties → larger count).
    public static func typicalFaceCount(_ signals: [QualitySignals], config: TuningConfig) -> Int {
        var counts: [Int: Int] = [:]
        for s in signals { counts[significantFaces(s, config: config).count, default: 0] += 1 }
        return counts.max { a, b in a.value == b.value ? a.key < b.key : a.value < b.value }?.key ?? 0
    }

    public static func classify(_ signals: [QualitySignals], config: TuningConfig) -> SceneType {
        guard !signals.isEmpty else { return .general }
        let typical = typicalFaceCount(signals, config: config)
        if typical >= 2 { return .group }
        if typical == 1 {
            let largest = signals.flatMap { significantFaces($0, config: config) }.map(\.bbox.area).max() ?? 0
            if largest > config.portraitFaceArea { return .portrait }
        }
        let half = Double(signals.count) / 2
        let hasAnimal = signals.contains { ($0.animalConfidence ?? 0) >= 0.5 }
        if hasAnimal && typical == 0 { return .pet }

        func majority(_ test: (QualitySignals) -> Bool) -> Bool {
            Double(signals.filter(test).count) >= half
        }
        func labelsMatch(_ s: QualitySignals, _ words: [String]) -> Bool {
            s.sceneLabels.contains { label in
                let l = label.lowercased()
                return words.contains { l.contains($0) }
            }
        }
        if majority({ $0.isUtility || labelsMatch($0, documentWords) }) { return .document }
        if majority({ labelsMatch($0, foodWords) }) { return .food }
        // Horizon detection alone isn't used: Vision reports a horizon angle for many indoor shots too.
        if majority({ labelsMatch($0, landscapeWords) }) { return .landscape }
        return .general
    }
}
