import Foundation
import SwiftData

/// Skip memory + review log (§7.9, §7.10).
@ModelActor
actor ReviewHistoryStore {
    static let algoVersion = 1

    /// Records a skipped batch. Assets already indexed are moved to the new record.
    func recordSkip(assetIDs: [String], firstPhotoDate: Date) {
        let batch = SkippedBatch(assetIDs: assetIDs, firstPhotoDate: firstPhotoDate, algoVersion: Self.algoVersion)
        modelContext.insert(batch)
        let ids = assetIDs
        let existing = (try? modelContext.fetch(FetchDescriptor<SkippedAsset>(
            predicate: #Predicate { ids.contains($0.assetID) }))) ?? []
        var previousBatches: [UUID: SkippedBatch] = [:]
        var byID: [String: SkippedAsset] = [:]
        for row in existing {
            byID[row.assetID] = row
            if let old = row.batch { previousBatches[old.id] = old }
        }
        for id in Set(assetIDs) {
            if let row = byID[id] {
                row.batch = batch
            } else {
                modelContext.insert(SkippedAsset(assetID: id, batch: batch))
            }
        }
        save()
        // Drop older records that no longer own any asset (they were fully absorbed by this one).
        for old in previousBatches.values where old.assets.isEmpty {
            modelContext.delete(old)
        }
        save()
    }

    /// Remembers photos kept on Confirm so a batch of only kept/skipped photos isn't shown again (D8).
    func recordKept(assetIDs: [String]) {
        let ids = Array(Set(assetIDs))
        let existing = (try? modelContext.fetch(FetchDescriptor<KeptAsset>(
            predicate: #Predicate { ids.contains($0.assetID) }))) ?? []
        let known = Set(existing.map(\.assetID))
        for id in ids where !known.contains(id) { modelContext.insert(KeptAsset(assetID: id)) }
        save()
    }

    func keptAssetIDs() -> Set<String> {
        let rows = (try? modelContext.fetch(FetchDescriptor<KeptAsset>())) ?? []
        return Set(rows.map(\.assetID))
    }

    /// Every photo the user has already decided on (skipped or kept). Used by the scan's hide filter.
    func reviewedAssetIDs() -> Set<String> {
        skippedAssetIDs().union(keptAssetIDs())
    }

    func keptPhotoCount() -> Int {
        (try? modelContext.fetchCount(FetchDescriptor<KeptAsset>())) ?? 0
    }

    func clearKept() {
        for row in (try? modelContext.fetch(FetchDescriptor<KeptAsset>())) ?? [] { modelContext.delete(row) }
        save()
    }

    func skippedAssetIDs() -> Set<String> {
        let rows = (try? modelContext.fetch(FetchDescriptor<SkippedAsset>())) ?? []
        return Set(rows.map(\.assetID))
    }

    func isFullySkipped(_ assetIDs: [String]) -> Bool {
        let ids = assetIDs
        let count = (try? modelContext.fetchCount(FetchDescriptor<SkippedAsset>(
            predicate: #Predicate { ids.contains($0.assetID) }))) ?? 0
        return !ids.isEmpty && count == Set(ids).count
    }

    func skippedBatchCount() -> Int {
        (try? modelContext.fetchCount(FetchDescriptor<SkippedBatch>())) ?? 0
    }

    func clearSkipped() {
        for row in (try? modelContext.fetch(FetchDescriptor<SkippedAsset>())) ?? [] { modelContext.delete(row) }
        for row in (try? modelContext.fetch(FetchDescriptor<SkippedBatch>())) ?? [] { modelContext.delete(row) }
        save()
    }

    /// Housekeeping: remove skip-index and kept rows for assets that no longer exist in the library.
    func removeMissingAssets(_ assetIDs: Set<String>) {
        guard !assetIDs.isEmpty else { return }
        let ids = Array(assetIDs)
        let kept = (try? modelContext.fetch(FetchDescriptor<KeptAsset>(
            predicate: #Predicate { ids.contains($0.assetID) }))) ?? []
        for row in kept { modelContext.delete(row) }
        let rows = (try? modelContext.fetch(FetchDescriptor<SkippedAsset>(
            predicate: #Predicate { ids.contains($0.assetID) }))) ?? []
        for row in rows { modelContext.delete(row) }
        save()
        let batches = (try? modelContext.fetch(FetchDescriptor<SkippedBatch>())) ?? []
        for b in batches where b.assets.isEmpty { modelContext.delete(b) }
        save()
    }

    func recordReview(action: String, assetCount: Int, chosenID: String, aiChosenID: String, keptCount: Int,
                      sceneType: String, bytesFreed: Int64) {
        modelContext.insert(ReviewRecord(action: action, assetCount: assetCount, chosenID: chosenID,
                                         aiChosenID: aiChosenID, keptCount: keptCount, sceneType: sceneType,
                                         bytesFreedEstimate: bytesFreed))
        save()
    }

    /// Confirmations without an override ÷ all confirmations (§9.3). nil if no confirmations yet.
    func agreementRate() -> (rate: Double, total: Int)? {
        let confirmed = "confirmed"
        let rows = (try? modelContext.fetch(FetchDescriptor<ReviewRecord>(
            predicate: #Predicate { $0.action == confirmed }))) ?? []
        guard !rows.isEmpty else { return nil }
        let agreed = rows.filter { $0.chosenID == $0.aiChosenID }.count
        return (Double(agreed) / Double(rows.count), rows.count)
    }

    private func save() {
        do { try modelContext.save() } catch { print("ReviewHistoryStore save failed: \(error)") }
    }
}
