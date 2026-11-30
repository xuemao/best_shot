import Foundation

/// Latitude/longitude in degrees. Used instead of CLLocation so the core stays platform-independent.
public struct GeoPoint: Hashable, Sendable, Codable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// Normalized rectangle (0…1). Origin convention is whatever the producer uses (Vision: bottom-left).
public struct NormRect: Hashable, Sendable, Codable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var area: Double { max(0, width) * max(0, height) }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }

    public func iou(_ other: NormRect) -> Double {
        let ix = max(0, min(x + width, other.x + other.width) - max(x, other.x))
        let iy = max(0, min(y + height, other.y + other.height) - max(y, other.y))
        let inter = ix * iy
        let union = area + other.area - inter
        return union > 0 ? inter / union : 0
    }

    public func centerDistance(_ other: NormRect) -> Double {
        let dx = midX - other.midX
        let dy = midY - other.midY
        return (dx * dx + dy * dy).squareRoot()
    }
}

public struct PhotoItem: Identifiable, Hashable, Sendable {
    public let id: String                 // PHAsset.localIdentifier
    public let creationDate: Date
    public let location: GeoPoint?
    public let burstIdentifier: String?
    public let isFavorite: Bool
    public let hasAdjustments: Bool
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let canDelete: Bool

    public init(id: String, creationDate: Date, location: GeoPoint? = nil, burstIdentifier: String? = nil,
                isFavorite: Bool = false, hasAdjustments: Bool = false,
                pixelWidth: Int = 4032, pixelHeight: Int = 3024, canDelete: Bool = true) {
        self.id = id
        self.creationDate = creationDate
        self.location = location
        self.burstIdentifier = burstIdentifier
        self.isFavorite = isFavorite
        self.hasAdjustments = hasAdjustments
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.canDelete = canDelete
    }
}

/// Raw per-face measurements for one photo. Eye ratios are raw eye aspect ratios (height / width);
/// the ranker normalizes them per person across the batch (§7.5).
public struct FaceSignals: Hashable, Sendable, Codable {
    public var bbox: NormRect
    public var captureQuality: Double     // 0…1
    public var leftEyeRatio: Double?      // raw EAR, nil if landmarks missing
    public var rightEyeRatio: Double?
    public var leftEyeClosedFlag: Bool    // CIDetector says closed
    public var rightEyeClosedFlag: Bool
    public var smile: Double              // 0…1
    public var yaw: Double?               // radians
    public var pitch: Double?
    public var faceSharpness: Double

    public init(bbox: NormRect, captureQuality: Double = 0.5, leftEyeRatio: Double? = nil,
                rightEyeRatio: Double? = nil, leftEyeClosedFlag: Bool = false, rightEyeClosedFlag: Bool = false,
                smile: Double = 0, yaw: Double? = nil, pitch: Double? = nil, faceSharpness: Double = 0) {
        self.bbox = bbox
        self.captureQuality = captureQuality
        self.leftEyeRatio = leftEyeRatio
        self.rightEyeRatio = rightEyeRatio
        self.leftEyeClosedFlag = leftEyeClosedFlag
        self.rightEyeClosedFlag = rightEyeClosedFlag
        self.smile = smile
        self.yaw = yaw
        self.pitch = pitch
        self.faceSharpness = faceSharpness
    }
}

public struct QualitySignals: Hashable, Sendable, Codable {
    public var faces: [FaceSignals]
    public var aesthetics: Double         // −1…1
    public var isUtility: Bool
    public var globalSharpness: Double    // Laplacian variance (raw)
    public var exposure: Double           // 0…1 (1 = ideal)
    public var brightness: Double         // mean luminance 0…1
    public var highlightClip: Double      // fraction of pixels clipped
    public var shadowClip: Double
    public var horizonTiltDeg: Double?
    public var animalConfidence: Double?
    public var sceneLabels: [String]      // top classification identifiers

    public init(faces: [FaceSignals] = [], aesthetics: Double = 0, isUtility: Bool = false,
                globalSharpness: Double = 0, exposure: Double = 1, brightness: Double = 0.5,
                highlightClip: Double = 0, shadowClip: Double = 0, horizonTiltDeg: Double? = nil,
                animalConfidence: Double? = nil, sceneLabels: [String] = []) {
        self.faces = faces
        self.aesthetics = aesthetics
        self.isUtility = isUtility
        self.globalSharpness = globalSharpness
        self.exposure = exposure
        self.brightness = brightness
        self.highlightClip = highlightClip
        self.shadowClip = shadowClip
        self.horizonTiltDeg = horizonTiltDeg
        self.animalConfidence = animalConfidence
        self.sceneLabels = sceneLabels
    }
}

public enum SceneType: String, Sendable, Codable, CaseIterable {
    case group, portrait, pet, landscape, food, document, general

    public var displayName: String {
        switch self {
        case .group: "Group"
        case .portrait: "Portrait"
        case .pet: "Pet"
        case .landscape: "Landscape"
        case .food: "Food"
        case .document: "Document"
        case .general: "General"
        }
    }
}

/// Structured facts behind a reason. Photo numbers are 1-based display indexes.
public enum ReasonFact: Hashable, Codable, Sendable {
    case eyesOpenAll(blinkPhotos: [Int])
    case bestSmiles
    case sharpest(blurryPhotos: [Int])
    case bestExposure(overexposed: [Int], underexposed: [Int])
    case levelHorizon
    case everyonePresent(missingIn: [Int])
    case bestAesthetics
    case closeCall(with: Int)
}

public struct AnalyzedBatch: Identifiable, Sendable {
    public let id: UUID
    public let photos: [PhotoItem]        // capture order; display index = position + 1
    public let signals: [String: QualitySignals]
    public let scores: [String: Double]
    public let bestID: String
    public let runnerUpID: String?
    public let confidence: Double         // (s1 − s2) / s1
    public var reason: String
    public let reasonFacts: [ReasonFact]
    public let sceneType: SceneType
    public let breakdowns: [String: ScoreBreakdown]

    public init(id: UUID = UUID(), photos: [PhotoItem], signals: [String: QualitySignals], scores: [String: Double],
                bestID: String, runnerUpID: String?, confidence: Double, reason: String,
                reasonFacts: [ReasonFact], sceneType: SceneType, breakdowns: [String: ScoreBreakdown] = [:]) {
        self.id = id
        self.photos = photos
        self.signals = signals
        self.scores = scores
        self.bestID = bestID
        self.runnerUpID = runnerUpID
        self.confidence = confidence
        self.reason = reason
        self.reasonFacts = reasonFacts
        self.sceneType = sceneType
        self.breakdowns = breakdowns
    }

    /// 1-based display index of a photo in this batch.
    public func displayIndex(of id: String) -> Int? {
        photos.firstIndex { $0.id == id }.map { $0 + 1 }
    }

    /// Number of photos that are frames of a burst (held shutter). Most burst frames are hidden in the
    /// Photos grid — you only see them via the burst's "Select…" — but they still use storage.
    public var burstFrameCount: Int {
        photos.filter { $0.burstIdentifier != nil }.count
    }

    public var closeCallWith: Int? {
        for fact in reasonFacts { if case .closeCall(let other) = fact { return other } }
        return nil
    }
}

public struct ScanProgress: Sendable, Equatable {
    public var scanned: Int
    public var total: Int
    public var hiddenSkipped: Int

    public init(scanned: Int = 0, total: Int = 0, hiddenSkipped: Int = 0) {
        self.scanned = scanned
        self.total = total
        self.hiddenSkipped = hiddenSkipped
    }

    public static let zero = ScanProgress()
}

extension ReasonFact {
    public var isCloseCall: Bool {
        if case .closeCall = self { return true }
        return false
    }
}
