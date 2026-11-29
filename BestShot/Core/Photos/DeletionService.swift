import Foundation
import Photos

/// Deletes all photos in a batch except the kept one (§7.11). iOS shows its own confirmation dialog.
enum DeletionService {
    enum Outcome {
        case deleted(count: Int, bytes: Int64)
        case cancelled
    }

    static func deleteAllExcept(keep: String, ids: [String], dryRun: Bool) async throws -> Outcome {
        let toDelete = ids.filter { $0 != keep }
        guard !toDelete.isEmpty else { return .deleted(count: 0, bytes: 0) }
        let bytes = PhotoLibraryService.estimatedBytes(for: toDelete)
        if dryRun {
            print("[DRY RUN] Would delete \(toDelete.count) photos: \(toDelete)")
            return .deleted(count: toDelete.count, bytes: bytes)
        }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: toDelete, options: nil)
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets)
            }
        } catch {
            // Tapping "Don't Allow" in the system prompt arrives as code 3072 (PHPhotosError.userCancelled,
            // historically also NSCocoaErrorDomain/NSUserCancelledError).
            if (error as NSError).code == 3072 { return .cancelled }
            throw error
        }
        return .deleted(count: assets.count, bytes: bytes)
    }
}
