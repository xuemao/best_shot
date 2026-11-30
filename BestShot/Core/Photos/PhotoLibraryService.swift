import Foundation
import Photos
import PhotosUI
import CoreLocation
import UIKit
import BestShotCore

/// PhotoKit access: permissions and the ordered fetch (§4.1, §7.4).
enum PhotoLibraryService {
    static var authorizationStatus: PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    static func requestAuthorization() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    /// Photos only, no screenshots, all burst frames, oldest first.
    static func fetchAssets(since start: Date?) -> PHFetchResult<PHAsset> {
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        var preds = [
            NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue),
            NSPredicate(format: "NOT ((mediaSubtypes & %d) != 0)", PHAssetMediaSubtype.photoScreenshot.rawValue),
        ]
        if let start {
            preds.append(NSPredicate(format: "creationDate >= %@", start as NSDate))
        }
        opts.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: preds)
        opts.includeAllBurstAssets = true
        return PHAsset.fetchAssets(with: opts)
    }

    static func photoItem(for asset: PHAsset) -> PhotoItem {
        PhotoItem(
            id: asset.localIdentifier,
            creationDate: asset.creationDate ?? .distantPast,
            location: asset.location.map { GeoPoint(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude) },
            burstIdentifier: asset.burstIdentifier,
            isFavorite: asset.isFavorite,
            hasAdjustments: asset.hasAdjustments,
            pixelWidth: asset.pixelWidth,
            pixelHeight: asset.pixelHeight,
            canDelete: asset.canPerform(.delete)
        )
    }

    /// Options for looking assets up by ID. Without `includeAllBurstAssets`, PhotoKit silently drops every
    /// burst frame except the representative one, so hidden burst frames found by the scan would
    /// "not exist": no thumbnail, no delete prompt, and wrongly purged from skip/kept memory.
    static var lookupOptions: PHFetchOptions {
        let opts = PHFetchOptions()
        opts.includeAllBurstAssets = true
        opts.includeHiddenAssets = true
        return opts
    }

    /// Every asset lookup by ID must go through here (or use `lookupOptions`).
    static func fetchResult(for ids: [String]) -> PHFetchResult<PHAsset> {
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: lookupOptions)
    }

    static func assets(for ids: [String]) -> [PHAsset] {
        let result = fetchResult(for: ids)
        var out: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in out.append(asset) }
        return out
    }

    /// IDs among `ids` that no longer exist in the library.
    static func missingIDs(_ ids: Set<String>) -> Set<String> {
        guard !ids.isEmpty else { return [] }
        let found = Set(assets(for: Array(ids)).map(\.localIdentifier))
        return ids.subtracting(found)
    }

    /// Sum of original resource sizes. Uses the undocumented `fileSize` key (fine for personal use, §7.11).
    static func estimatedBytes(for ids: [String]) -> Int64 {
        var total: Int64 = 0
        for asset in assets(for: ids) {
            for resource in PHAssetResource.assetResources(for: asset) {
                if let size = resource.value(forKey: "fileSize") as? Int64 {
                    total += size
                } else if let size = resource.value(forKey: "fileSize") as? Int {
                    total += Int64(size)
                }
            }
        }
        return total
    }

    @MainActor
    static func presentLimitedLibraryPicker() {
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let root = scene.keyWindow?.rootViewController else { return }
        var top = root
        while let presented = top.presentedViewController { top = presented }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: top)
    }

    @MainActor
    static func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}
