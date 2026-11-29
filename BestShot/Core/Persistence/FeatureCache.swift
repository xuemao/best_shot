import Foundation
import SwiftData
import BestShotCore

/// Cache of embeddings and quality signals so re-runs are fast (§7.10).
@ModelActor
actor FeatureCache {
    /// Bump when the embedding or quality analysis changes, to invalidate old rows.
    static let algoVersion = 1

    struct Entry: Sendable {
        let modificationDate: Date
        let embedding: Data
        let quality: QualitySignals?
    }

    func entries(for assetIDs: [String]) -> [String: Entry] {
        let ids = assetIDs
        let version = Self.algoVersion
        let rows = (try? modelContext.fetch(FetchDescriptor<CachedFeature>(
            predicate: #Predicate { ids.contains($0.assetID) && $0.algoVersion == version }))) ?? []
        let decoder = JSONDecoder()
        var out: [String: Entry] = [:]
        for row in rows {
            let quality = row.qualityJSON.flatMap { try? decoder.decode(QualitySignals.self, from: $0) }
            out[row.assetID] = Entry(modificationDate: row.modificationDate, embedding: row.embedding, quality: quality)
        }
        return out
    }

    func storeEmbeddings(_ items: [(assetID: String, modificationDate: Date, embedding: Data)]) {
        guard !items.isEmpty else { return }
        let ids = items.map(\.assetID)
        let existing = (try? modelContext.fetch(FetchDescriptor<CachedFeature>(
            predicate: #Predicate { ids.contains($0.assetID) }))) ?? []
        var byID: [String: CachedFeature] = [:]
        for row in existing { byID[row.assetID] = row }
        for item in items {
            if let row = byID[item.assetID] {
                row.modificationDate = item.modificationDate
                row.embedding = item.embedding
                row.qualityJSON = nil
                row.algoVersion = Self.algoVersion
            } else {
                modelContext.insert(CachedFeature(assetID: item.assetID, modificationDate: item.modificationDate,
                                                  embedding: item.embedding, algoVersion: Self.algoVersion))
            }
        }
        save()
    }

    func storeQuality(_ assetID: String, _ quality: QualitySignals) {
        let id = assetID
        guard let row = try? modelContext.fetch(FetchDescriptor<CachedFeature>(
            predicate: #Predicate { $0.assetID == id })).first,
              let data = try? JSONEncoder().encode(quality) else { return }
        row.qualityJSON = data
        save()
    }

    func remove(_ assetIDs: [String]) {
        let ids = assetIDs
        try? modelContext.delete(model: CachedFeature.self, where: #Predicate { ids.contains($0.assetID) })
        save()
    }

    func removeAll() {
        try? modelContext.delete(model: CachedFeature.self)
        save()
    }

    func count() -> Int {
        (try? modelContext.fetchCount(FetchDescriptor<CachedFeature>())) ?? 0
    }

    private func save() {
        do { try modelContext.save() } catch { print("FeatureCache save failed: \(error)") }
    }
}
