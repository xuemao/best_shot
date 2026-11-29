import Foundation

/// Per-photo breakdown of how a score was computed. Shown in the Debug info panel.
public struct ScoreBreakdown: Sendable, Equatable {
    public var raw: [SignalKind: Double]
    public var normalized: [SignalKind: Double]
    public var penaltyMultiplier: Double
    public var bonus: Double
    public var closedEyePeople: Int
    public var peoplePresent: Int
    public var severeBlur: Bool
    public var score: Double
}

public struct RankingResult: Sendable {
    public let sceneType: SceneType
    public let scores: [String: Double]
    public let breakdowns: [String: ScoreBreakdown]
    public let bestID: String
    public let runnerUpID: String?
    public let confidence: Double
    public let facts: [ReasonFact]
    public let typicalPeople: Int
}

/// Deterministic, explainable best-photo ranking (§7.5) plus fact extraction (§7.6).
public enum BestPhotoRanker {
    public static func rank(photos: [PhotoItem], signals: [String: QualitySignals],
                            config: TuningConfig = TuningConfig()) -> RankingResult? {
        let items = photos.filter { signals[$0.id] != nil }
        guard !items.isEmpty else { return nil }
        let sigs = items.map { signals[$0.id]! }
        let n = items.count

        let scene = SceneClassifier.classify(sigs, config: config)
        let faceScene = scene == .group || scene == .portrait
        let typical = SceneClassifier.typicalFaceCount(sigs, config: config)
        let facesPerPhoto = sigs.map { SceneClassifier.significantFaces($0, config: config) }
        let tracks = FaceTracker.track(facesPerPhoto.map { $0.map(\.bbox) })

        // Per-person, per-eye maximum EAR across the batch (for normalization).
        var maxLeft = [Double](repeating: 0, count: tracks.count)
        var maxRight = [Double](repeating: 0, count: tracks.count)
        for (t, track) in tracks.enumerated() {
            for p in 0..<n {
                guard let f = track.faceIndexByPhoto[p] else { continue }
                let face = facesPerPhoto[p][f]
                maxLeft[t] = max(maxLeft[t], face.leftEyeRatio ?? 0)
                maxRight[t] = max(maxRight[t], face.rightEyeRatio ?? 0)
            }
        }

        func eyeOpenness(_ ratio: Double?, max m: Double, flagged: Bool) -> (open: Double, closed: Bool) {
            let open: Double
            if let r = ratio, m > 0 { open = min(1, r / m) } else { open = flagged ? 0 : 1 }
            return (open, flagged || open < config.eyeClosedFraction)
        }

        var raws: [[SignalKind: Double]] = []
        var closedCounts: [Int] = []
        var presentCounts: [Int] = []
        for p in 0..<n {
            let s = sigs[p]
            var raw: [SignalKind: Double] = [:]
            var opens: [Double] = []
            var closedPeople = 0
            for (t, track) in tracks.enumerated() {
                guard let f = track.faceIndexByPhoto[p] else { continue }
                let face = facesPerPhoto[p][f]
                let l = eyeOpenness(face.leftEyeRatio, max: maxLeft[t], flagged: face.leftEyeClosedFlag)
                let r = eyeOpenness(face.rightEyeRatio, max: maxRight[t], flagged: face.rightEyeClosedFlag)
                opens.append((l.open + r.open) / 2)
                if l.closed && r.closed { closedPeople += 1 }
            }
            let faces = facesPerPhoto[p]
            raw[.eyesOpen] = opens.min() ?? 0
            raw[.smile] = faces.isEmpty ? 0 : faces.map(\.smile).reduce(0, +) / Double(faces.count)
            raw[.faceQuality] = faces.map(\.captureQuality).min() ?? 0
            let facing = faces.filter { abs(($0.yaw ?? 0) * 180 / .pi) <= config.maxYawDegrees }.count
            let presentFrac = typical > 0 ? min(1, Double(faces.count) / Double(typical)) : 1
            raw[.presence] = faces.isEmpty ? 0 : presentFrac * Double(facing) / Double(faces.count)
            raw[.sharpness] = s.globalSharpness
            raw[.exposure] = s.exposure
            raw[.aesthetics] = s.aesthetics
            raw[.horizon] = s.horizonTiltDeg.map { max(0, 1 - abs($0) / 10) } ?? 1
            raw[.animal] = s.animalConfidence ?? 0
            raws.append(raw)
            closedCounts.append(closedPeople)
            presentCounts.append(faces.count)
        }

        // Min–max normalize each signal within the batch. A constant signal contributes equally (1).
        var norms = [[SignalKind: Double]](repeating: [:], count: n)
        for kind in SignalKind.allCases {
            let values = raws.map { $0[kind] ?? 0 }
            let lo = values.min() ?? 0, hi = values.max() ?? 0
            for p in 0..<n { norms[p][kind] = hi > lo ? (values[p] - lo) / (hi - lo) : 1 }
        }

        let maxSharp = sigs.map(\.globalSharpness).max() ?? 0
        var breakdowns: [String: ScoreBreakdown] = [:]
        var scoreList: [Double] = []
        for p in 0..<n {
            var score = 0.0
            for kind in SignalKind.allCases { score += config.weight(kind, for: scene) * (norms[p][kind] ?? 0) }
            var mult = 1.0
            if faceScene && closedCounts[p] > 0 {
                mult *= max(config.closedEyesPenaltyFloor, pow(config.closedEyesPenalty, Double(closedCounts[p])))
            }
            let severeBlur = maxSharp > 0 && sigs[p].globalSharpness < config.severeBlurFraction * maxSharp
            if severeBlur { mult *= config.severeBlurPenalty }
            if faceScene && presentCounts[p] < typical { mult *= config.missingPersonPenalty }
            let bonus = (items[p].isFavorite ? config.favoriteBonus : 0) + (items[p].hasAdjustments ? config.editedBonus : 0)
            score = score * mult + bonus
            scoreList.append(score)
            breakdowns[items[p].id] = ScoreBreakdown(raw: raws[p], normalized: norms[p], penaltyMultiplier: mult,
                                                     bonus: bonus, closedEyePeople: closedCounts[p],
                                                     peoplePresent: presentCounts[p], severeBlur: severeBlur,
                                                     score: score)
        }

        // Highest score wins; exact tie → later photo.
        let order = (0..<n).sorted { a, b in scoreList[a] == scoreList[b] ? a > b : scoreList[a] > scoreList[b] }
        let best = order[0]
        let runner = order.count > 1 ? order[1] : nil
        let s1 = scoreList[best]
        let confidence = runner.map { s1 > 0 ? (s1 - scoreList[$0]) / s1 : 0 } ?? 1

        let facts = extractFacts(best: best, runner: runner, confidence: confidence, scene: scene,
                                 typical: typical, sigs: sigs, norms: norms, closedCounts: closedCounts,
                                 presentCounts: presentCounts, breakdowns: items.map { breakdowns[$0.id]! },
                                 config: config)

        var scores: [String: Double] = [:]
        for p in 0..<n { scores[items[p].id] = scoreList[p] }
        return RankingResult(sceneType: scene, scores: scores, breakdowns: breakdowns, bestID: items[best].id,
                             runnerUpID: runner.map { items[$0].id }, confidence: confidence, facts: facts,
                             typicalPeople: typical)
    }

    // MARK: - Facts (§7.6)

    static func extractFacts(best: Int, runner: Int?, confidence: Double, scene: SceneType, typical: Int,
                             sigs: [QualitySignals], norms: [[SignalKind: Double]], closedCounts: [Int],
                             presentCounts: [Int], breakdowns: [ScoreBreakdown], config: TuningConfig) -> [ReasonFact] {
        let n = sigs.count
        let others = (0..<n).filter { $0 != best }
        let faceScene = scene == .group || scene == .portrait
        var penaltyFacts: [ReasonFact] = []
        var ranked: [(fact: ReasonFact, margin: Double)] = []

        func idx(_ list: [Int]) -> [Int] { list.map { $0 + 1 } }
        func margin(_ kind: SignalKind) -> Double {
            guard !others.isEmpty else { return 0 }
            let mean = others.map { norms[$0][kind] ?? 0 }.reduce(0, +) / Double(others.count)
            return config.weight(kind, for: scene) * ((norms[best][kind] ?? 0) - mean)
        }
        func isTop(_ kind: SignalKind) -> Bool {
            (norms[best][kind] ?? 0) >= (others.map { norms[$0][kind] ?? 0 }.max() ?? 0)
        }

        if faceScene {
            let blinks = others.filter { closedCounts[$0] > 0 }
            if closedCounts[best] == 0 && !blinks.isEmpty {
                penaltyFacts.append(.eyesOpenAll(blinkPhotos: idx(blinks)))
            } else if closedCounts[best] == 0 && margin(.eyesOpen) > 0.02 {
                ranked.append((.eyesOpenAll(blinkPhotos: []), margin(.eyesOpen)))
            }
            let missing = others.filter { presentCounts[$0] < typical }
            if presentCounts[best] >= typical && !missing.isEmpty && typical >= 2 {
                penaltyFacts.append(.everyonePresent(missingIn: idx(missing)))
            }
            if isTop(.smile) && margin(.smile) > 0.02 { ranked.append((.bestSmiles, margin(.smile))) }
        }

        let blurry = others.filter { breakdowns[$0].severeBlur }
        if !breakdowns[best].severeBlur && !blurry.isEmpty && isTop(.sharpness) {
            penaltyFacts.append(.sharpest(blurryPhotos: idx(blurry)))
        } else if isTop(.sharpness) && margin(.sharpness) > 0.02 {
            ranked.append((.sharpest(blurryPhotos: []), margin(.sharpness)))
        }

        if isTop(.exposure) && margin(.exposure) > 0.01 {
            let over = others.filter { sigs[$0].highlightClip > 0.05 || sigs[$0].brightness > 0.75 }
            let under = others.filter { sigs[$0].shadowClip > 0.10 || sigs[$0].brightness < 0.2 }
            ranked.append((.bestExposure(overexposed: idx(over), underexposed: idx(under)),
                           margin(.exposure) + (over.isEmpty && under.isEmpty ? 0 : 0.05)))
        }
        if let tilt = sigs[best].horizonTiltDeg, abs(tilt) < 1.5,
           others.contains(where: { abs(sigs[$0].horizonTiltDeg ?? 0) > 2 }) {
            ranked.append((.levelHorizon, max(0.03, margin(.horizon))))
        }
        if isTop(.aesthetics) && margin(.aesthetics) > 0.02 { ranked.append((.bestAesthetics, margin(.aesthetics))) }

        ranked.sort { $0.margin > $1.margin }
        var facts = Array((penaltyFacts + ranked.map(\.fact)).prefix(3))
        if let runner, confidence < config.closeCallMargin {
            facts.append(.closeCall(with: runner + 1))
        }
        return facts
    }
}
