import Foundation

/// What the user wants to keep in the current batch (§4.2): one best photo plus optional extra keeps.
/// Everything not kept (and deletable) is deleted on Confirm.
public struct KeepSelection: Equatable, Sendable {
    public let aiBestID: String
    public private(set) var bestID: String
    public private(set) var extraKeepIDs: Set<String>

    public init(aiBestID: String) {
        self.aiBestID = aiBestID
        self.bestID = aiBestID
        self.extraKeepIDs = []
    }

    public var userOverrodeBest: Bool { bestID != aiBestID }
    public var keptIDs: Set<String> { extraKeepIDs.union([bestID]) }

    public func isKept(_ id: String) -> Bool { keptIDs.contains(id) }
    public func isExtraKeep(_ id: String) -> Bool { extraKeepIDs.contains(id) }

    /// The previous best is not kept automatically; mark it "Keep too" if you want it.
    public mutating func setBest(_ id: String) {
        extraKeepIDs.remove(id)
        bestID = id
    }

    /// No-op for the best photo, which is always kept.
    public mutating func toggleKeep(_ id: String) {
        guard id != bestID else { return }
        if extraKeepIDs.contains(id) { extraKeepIDs.remove(id) } else { extraKeepIDs.insert(id) }
    }

    public func toDelete(in photos: [PhotoItem]) -> [PhotoItem] {
        photos.filter { !isKept($0.id) && $0.canDelete }
    }

    /// 1-based display indexes of kept photos, in capture order.
    public func keptIndexes(in photos: [PhotoItem]) -> [Int] {
        photos.enumerated().filter { isKept($0.element.id) }.map { $0.offset + 1 }
    }

    /// "Keep #2, delete 4", "Keep #2 & #5, delete 3", "Keep 4 photos, delete 2", "Keep all".
    public func confirmLabel(in photos: [PhotoItem]) -> String {
        let kept = keptIndexes(in: photos)
        let deleteCount = toDelete(in: photos).count
        if kept.count == photos.count { return "Keep all" }
        let keepText = Self.keepList(kept)
        return deleteCount == 0 ? "Keep \(keepText)" : "Keep \(keepText), delete \(deleteCount)"
    }

    static func keepList(_ indexes: [Int]) -> String {
        let tags = indexes.map { "#\($0)" }
        switch tags.count {
        case 0: return ""
        case 1: return tags[0]
        case 2, 3: return tags.dropLast().joined(separator: ", ") + " & " + tags.last!
        default: return "\(tags.count) photos"
        }
    }
}
