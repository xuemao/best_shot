import Foundation
import Photos

/// Deletes the photos the user didn't keep (§7.11). iOS shows its own confirmation dialog.
enum DeletionService {
    enum Outcome {
        case deleted(count: Int, bytes: Int64)
        case cancelled
    }

    struct NotFoundError: LocalizedError {
        let requested: Int
        var errorDescription: String? {
            "None of the \(requested) photos could be found in your library, so nothing was deleted."
        }
    }

    static func delete(_ toDelete: [String], dryRun: Bool) async throws -> Outcome {
        guard !toDelete.isEmpty else { return .deleted(count: 0, bytes: 0) }
        let bytes = PhotoLibraryService.estimatedBytes(for: toDelete)
        let assets = PhotoLibraryService.fetchResult(for: toDelete)
        if assets.count < toDelete.count {
            print("DeletionService: found \(assets.count) of \(toDelete.count) photos to delete")
        }
        // Never report success for a delete that can't happen (iOS shows no prompt for an empty request).
        guard assets.count > 0 else { throw NotFoundError(requested: toDelete.count) }
        if dryRun {
            print("[DRY RUN] Would delete \(assets.count) photos: \(toDelete)")
            return .deleted(count: assets.count, bytes: bytes)
        }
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
