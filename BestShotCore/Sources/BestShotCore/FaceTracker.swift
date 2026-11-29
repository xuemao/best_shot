import Foundation

/// Matches faces across photos of a batch so each person gets a track (§7.5 step 2).
///
/// Greedy matching on IoU + center distance against each track's most recent box.
/// Works because photos in a batch are seconds apart and framed similarly.
public enum FaceTracker {
    public struct Track: Sendable, Equatable {
        /// For each photo index in the batch, the face index in that photo (nil = person not found).
        public var faceIndexByPhoto: [Int?]
    }

    /// - Parameter facesPerPhoto: bounding boxes of significant faces, one array per photo (capture order).
    /// - Returns: tracks for people. A track is kept only if it appears in at least one photo.
    public static func track(_ facesPerPhoto: [[NormRect]], maxCenterDistance: Double = 0.15) -> [Track] {
        let n = facesPerPhoto.count
        var tracks: [Track] = []
        var lastBox: [NormRect] = []

        for (p, faces) in facesPerPhoto.enumerated() {
            // Candidate pairs (track, face) with a match score.
            var pairs: [(t: Int, f: Int, score: Double)] = []
            for (t, box) in lastBox.enumerated() {
                for (f, face) in faces.enumerated() {
                    let iou = box.iou(face)
                    let dist = box.centerDistance(face)
                    let scale = max(0.05, (box.width + face.width) / 2)
                    guard iou > 0.1 || dist < max(maxCenterDistance, scale) else { continue }
                    pairs.append((t, f, iou - dist))
                }
            }
            pairs.sort { $0.score > $1.score }
            var usedT = Set<Int>(), usedF = Set<Int>()
            for pair in pairs where !usedT.contains(pair.t) && !usedF.contains(pair.f) {
                usedT.insert(pair.t)
                usedF.insert(pair.f)
                tracks[pair.t].faceIndexByPhoto[p] = pair.f
                lastBox[pair.t] = faces[pair.f]
            }
            for f in faces.indices where !usedF.contains(f) {
                var slots = [Int?](repeating: nil, count: n)
                slots[p] = f
                tracks.append(Track(faceIndexByPhoto: slots))
                lastBox.append(faces[f])
            }
        }
        return tracks
    }
}
