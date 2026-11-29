import Foundation

/// Scoring signals used by the weighted score (§7.5 step 4).
public enum SignalKind: String, Codable, Sendable, CaseIterable {
    case eyesOpen, smile, faceQuality, presence, sharpness, exposure, aesthetics, horizon, animal

    public var displayName: String {
        switch self {
        case .eyesOpen: "Eyes open"
        case .smile: "Expression / smile"
        case .faceQuality: "Face quality"
        case .presence: "Everyone present & facing"
        case .sharpness: "Global sharpness"
        case .exposure: "Exposure"
        case .aesthetics: "Aesthetics"
        case .horizon: "Horizon level"
        case .animal: "Animal visibility"
        }
    }
}

/// All weights and thresholds. Codable so the Debug screen can edit and persist it.
public struct TuningConfig: Codable, Sendable, Equatable {
    // Segmentation (§7.7)
    public var maxGapSeconds: Double = 60
    public var simThreshold: Double = 0.45
    public var anchorFactor: Double = 1.3
    public var maxGeoMeters: Double = 50
    public var maxBatch: Int = 30
    public var minBatch: Int = 2

    // Faces
    public var significantFaceArea: Double = 0.005   // 0.5% of image
    public var portraitFaceArea: Double = 0.03       // 3% of image
    public var eyeClosedFraction: Double = 0.4       // < 40% of person's max EAR
    public var maxYawDegrees: Double = 25

    // Penalties
    public var closedEyesPenalty: Double = 0.6
    public var closedEyesPenaltyFloor: Double = 0.3
    public var severeBlurFraction: Double = 0.35
    public var severeBlurPenalty: Double = 0.5
    public var missingPersonPenalty: Double = 0.7

    // Preferences
    public var favoriteBonus: Double = 0.05
    public var editedBonus: Double = 0.03

    // Confidence
    public var closeCallMargin: Double = 0.05

    // Weights per scene
    public var weights: [SceneType: [SignalKind: Double]] = TuningConfig.defaultWeights

    public init() {}

    public func weight(_ signal: SignalKind, for scene: SceneType) -> Double {
        weights[scene]?[signal] ?? 0
    }

    public static let defaultWeights: [SceneType: [SignalKind: Double]] = {
        let group: [SignalKind: Double] = [.eyesOpen: 0.30, .smile: 0.15, .faceQuality: 0.15, .presence: 0.10,
                                           .sharpness: 0.10, .exposure: 0.05, .aesthetics: 0.15]
        let portrait: [SignalKind: Double] = [.eyesOpen: 0.25, .smile: 0.20, .faceQuality: 0.20, .presence: 0.05,
                                              .sharpness: 0.10, .exposure: 0.05, .aesthetics: 0.15]
        let pet: [SignalKind: Double] = [.sharpness: 0.35, .exposure: 0.15, .aesthetics: 0.35, .animal: 0.15]
        let landscape: [SignalKind: Double] = [.sharpness: 0.25, .exposure: 0.20, .aesthetics: 0.40, .horizon: 0.15]
        let general: [SignalKind: Double] = [.sharpness: 0.30, .exposure: 0.20, .aesthetics: 0.45, .horizon: 0.05]
        let document: [SignalKind: Double] = [.sharpness: 0.60, .exposure: 0.20, .aesthetics: 0.10, .horizon: 0.10]
        return [.group: group, .portrait: portrait, .pet: pet, .landscape: landscape,
                .food: general, .general: general, .document: document]
    }()
}
