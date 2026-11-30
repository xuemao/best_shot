import Foundation

/// Snapshot of reviewed asset IDs (skipped or kept, §7.9 / D8) used by the pipeline for O(1) checks.
///
/// Rule: hide(batch) ⇔ every asset in the batch is in the reviewed set.
/// Loaded once when a scan starts; skips made during the session are added with `insert`.
/// Clearing the persistent store doesn't touch a running snapshot, so it only affects the next scan.
public struct SkipFilter: Sendable {
    public private(set) var skippedIDs: Set<String>

    public init(skippedIDs: Set<String> = []) {
        self.skippedIDs = skippedIDs
    }

    public func shouldHide(_ assetIDs: [String]) -> Bool {
        !assetIDs.isEmpty && assetIDs.allSatisfy { skippedIDs.contains($0) }
    }

    public mutating func insert(_ assetIDs: [String]) {
        skippedIDs.formUnion(assetIDs)
    }
}
