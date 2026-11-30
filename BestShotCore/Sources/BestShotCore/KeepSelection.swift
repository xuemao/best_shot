import Foundation

/// Which photos of the current batch the user wants to keep (§4.2, D11).
///
/// Starts with only the AI pick selected. Each photo has one keep/don't-keep toggle; there is no
/// separate "best" choice anymore. Everything not kept (and deletable) is deleted on Confirm.
public struct KeepSelection: Equatable, Sendable {
    public let aiBestID: String
    public private(set) var keptIDs: Set<String>

    public init(aiBestID: String) {
        self.aiBestID = aiBestID
        self.keptIDs = [aiBestID]
    }

    public func isKept(_ id: String) -> Bool { keptIDs.contains(id) }

    public mutating func toggle(_ id: String) {
        if keptIDs.contains(id) { keptIDs.remove(id) } else { keptIDs.insert(id) }
    }

    /// True when the selection is no longer "AI pick only".
    public var userChangedSelection: Bool { keptIDs != [aiBestID] }

    /// The photo recorded as the user's choice for tuning: the AI pick if kept, else the first kept photo.
    public func chosenID(in photos: [PhotoItem]) -> String? {
        if isKept(aiBestID) { return aiBestID }
        return photos.first { isKept($0.id) }?.id
    }

    public func toDelete(in photos: [PhotoItem]) -> [PhotoItem] {
        photos.filter { !isKept($0.id) && $0.canDelete }
    }

    /// 1-based display indexes of kept photos, in capture order.
    public func keptIndexes(in photos: [PhotoItem]) -> [Int] {
        photos.enumerated().filter { isKept($0.element.id) }.map { $0.offset + 1 }
    }

    /// Confirm is only meaningful when at least one photo is kept; "Delete all" covers the rest.
    public func canConfirm(in photos: [PhotoItem]) -> Bool {
        photos.contains { isKept($0.id) }
    }

    /// "Keep #2, delete 4", "Keep #2 & #5, delete 3", "Keep 4 photos, delete 2", "Keep all",
    /// or "Select photos to keep" when nothing is selected.
    public func confirmLabel(in photos: [PhotoItem]) -> String {
        let kept = keptIndexes(in: photos)
        if kept.isEmpty { return "Select photos to keep" }
        if kept.count == photos.count { return "Keep all" }
        let deleteCount = toDelete(in: photos).count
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
