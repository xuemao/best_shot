import Foundation
import SwiftData

/// A batch the user skipped (§7.9). Kept so it never shows again until cleared in Me.
@Model
final class SkippedBatch {
    @Attribute(.unique) var id: UUID
    var assetIDs: [String]
    var firstPhotoDate: Date
    var skippedAt: Date
    var algoVersion: Int
    @Relationship(deleteRule: .cascade, inverse: \SkippedAsset.batch)
    var assets: [SkippedAsset] = []

    init(id: UUID = UUID(), assetIDs: [String], firstPhotoDate: Date, skippedAt: Date = .now, algoVersion: Int) {
        self.id = id
        self.assetIDs = assetIDs
        self.firstPhotoDate = firstPhotoDate
        self.skippedAt = skippedAt
        self.algoVersion = algoVersion
    }
}

/// Index row for fast "is this asset skipped?" lookups.
@Model
final class SkippedAsset {
    @Attribute(.unique) var assetID: String
    var batch: SkippedBatch?

    init(assetID: String, batch: SkippedBatch?) {
        self.assetID = assetID
        self.batch = batch
    }
}

/// A photo the user kept when confirming a batch (§7.9, D8). Kept photos count as reviewed:
/// a batch made only of reviewed photos (kept or skipped) isn't shown again.
@Model
final class KeptAsset {
    @Attribute(.unique) var assetID: String
    var keptAt: Date

    init(assetID: String, keptAt: Date = .now) {
        self.assetID = assetID
        self.keptAt = keptAt
    }
}

/// Cached embedding + quality signals per asset (§7.10).
@Model
final class CachedFeature {
    @Attribute(.unique) var assetID: String
    var modificationDate: Date
    var embedding: Data
    var qualityJSON: Data?
    var algoVersion: Int

    init(assetID: String, modificationDate: Date, embedding: Data, qualityJSON: Data? = nil, algoVersion: Int) {
        self.assetID = assetID
        self.modificationDate = modificationDate
        self.embedding = embedding
        self.qualityJSON = qualityJSON
        self.algoVersion = algoVersion
    }
}

/// Log of what the user did with each batch, for tuning later (§7.10).
@Model
final class ReviewRecord {
    var date: Date
    var action: String              // "skipped" | "confirmed" | "deletedAll"
    var assetCount: Int
    var chosenID: String
    var aiChosenID: String
    var keptCount: Int = 1          // best + extra keeps
    var sceneType: String
    var bytesFreedEstimate: Int64

    init(date: Date = .now, action: String, assetCount: Int, chosenID: String, aiChosenID: String,
         keptCount: Int, sceneType: String, bytesFreedEstimate: Int64) {
        self.date = date
        self.action = action
        self.assetCount = assetCount
        self.chosenID = chosenID
        self.aiChosenID = aiChosenID
        self.keptCount = keptCount
        self.sceneType = sceneType
        self.bytesFreedEstimate = bytesFreedEstimate
    }
}

enum AppSchema {
    static let models: [any PersistentModel.Type] = [SkippedBatch.self, SkippedAsset.self, KeptAsset.self,
                                                     CachedFeature.self, ReviewRecord.self]
}
