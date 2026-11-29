import Foundation

/// Deterministic reason text built from facts (§7.6 fallback). Also used to describe facts to the LLM.
public enum TemplateReasoner {
    public static let fallback = "Best overall quality."
    public static let maxLength = 120

    public static func reason(facts: [ReasonFact], photoCount: Int, scene: SceneType) -> String {
        let phrases = facts.compactMap { phrase(for: $0, photoCount: photoCount, scene: scene) }
        guard let first = phrases.first else { return fallback }
        var text = first
        if phrases.count > 1 {
            let joined = text + " " + phrases[1]
            if joined.count <= maxLength { text = joined }
        }
        return text
    }

    static func phrase(for fact: ReasonFact, photoCount: Int, scene: SceneType) -> String? {
        switch fact {
        case .eyesOpenAll(let blinks):
            let subject = scene == .portrait ? "Eyes are open" : "Everyone's eyes are open"
            return blinks.isEmpty ? "\(subject)." : "\(subject) (blinks in \(photos(blinks)))."
        case .bestSmiles:
            return scene == .portrait ? "Best smile." : "Best smiles."
        case .sharpest(let blurry):
            let base = "Sharpest of the \(photoCount) shots"
            guard !blurry.isEmpty else { return base + "." }
            return "\(base); \(photos(blurry)) \(blurry.count == 1 ? "is" : "are") blurry."
        case .bestExposure(let over, let under):
            var parts: [String] = []
            if !over.isEmpty { parts.append("\(photos(over)) \(over.count == 1 ? "is" : "are") overexposed") }
            if !under.isEmpty { parts.append("\(photos(under)) \(under.count == 1 ? "is" : "are") too dark") }
            return parts.isEmpty ? "Best exposure." : "Best exposure; " + parts.joined(separator: " and ") + "."
        case .levelHorizon:
            return "Level horizon."
        case .everyonePresent(let missing):
            return "Everyone is in the shot (someone is missing in \(photos(missing)))."
        case .bestAesthetics:
            return "Best composition."
        case .closeCall:
            return nil   // shown as a separate "Close call" label
        }
    }

    /// "photo 3", "photos 1 and 4", "photos 1, 2 and 4".
    public static func photos(_ list: [Int]) -> String {
        let s = list.map(String.init)
        switch s.count {
        case 0: return ""
        case 1: return "photo \(s[0])"
        default: return "photos " + s.dropLast().joined(separator: ", ") + " and " + s.last!
        }
    }

    /// Plain-language fact list for the Foundation Models prompt. Only measured facts, nothing invented.
    public static func describeFacts(_ facts: [ReasonFact], best: Int, photoCount: Int) -> String {
        var lines: [String] = []
        for fact in facts {
            switch fact {
            case .eyesOpenAll(let blinks):
                lines.append(blinks.isEmpty ? "In photo \(best), everyone's eyes are open."
                             : "In photo \(best), everyone's eyes are open; someone blinks in \(photos(blinks)).")
            case .bestSmiles: lines.append("Photo \(best) has the best smiles.")
            case .sharpest(let blurry):
                lines.append(blurry.isEmpty ? "Photo \(best) is the sharpest."
                             : "Photo \(best) is the sharpest; \(photos(blurry)) blurry.")
            case .bestExposure(let over, let under):
                var s = "Photo \(best) has the best exposure."
                if !over.isEmpty { s += " Overexposed: \(photos(over))." }
                if !under.isEmpty { s += " Too dark: \(photos(under))." }
                lines.append(s)
            case .levelHorizon: lines.append("Photo \(best) has the most level horizon.")
            case .everyonePresent(let missing):
                lines.append("Everyone is in photo \(best); someone is missing in \(photos(missing)).")
            case .bestAesthetics: lines.append("Photo \(best) has the best overall composition.")
            case .closeCall(let other): lines.append("Photo \(other) is almost as good.")
            }
        }
        if lines.isEmpty { lines.append("Photo \(best) has the best overall quality.") }
        return lines.map { "- " + $0 }.joined(separator: "\n")
    }
}
