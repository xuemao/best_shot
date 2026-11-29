import Foundation

/// Streaming segmentation of photos (in capture order) into near-duplicate batches (§7.7).
///
/// Generic over the embedding type so the app can use Vision feature prints and tests can use vectors.
public struct BatchSegmenter<Embedding> {
    public typealias Distance = (Embedding, Embedding) -> Double?

    public struct Entry {
        public let photo: PhotoItem
        public let embedding: Embedding?

        public init(photo: PhotoItem, embedding: Embedding?) {
            self.photo = photo
            self.embedding = embedding
        }
    }

    public let config: TuningConfig
    private let distance: Distance
    private var current: [Entry] = []

    public init(config: TuningConfig, distance: @escaping Distance) {
        self.config = config
        self.distance = distance
    }

    /// Adds the next photo. Returns a closed batch (≥ minBatch photos) when the new photo starts a new one.
    public mutating func add(_ entry: Entry) -> [Entry]? {
        guard let prev = current.last, let anchor = current.first else {
            current = [entry]
            return nil
        }
        if belongs(entry, prev: prev, anchor: anchor) && current.count < config.maxBatch {
            current.append(entry)
            return nil
        }
        let closed = current
        current = [entry]
        return closed.count >= config.minBatch ? closed : nil
    }

    /// Closes the trailing batch at the end of the stream.
    public mutating func finish() -> [Entry]? {
        let closed = current
        current = []
        return closed.count >= config.minBatch ? closed : nil
    }

    func belongs(_ p: Entry, prev: Entry, anchor: Entry) -> Bool {
        if let burst = p.photo.burstIdentifier, burst == prev.photo.burstIdentifier {
            return true
        }
        let gap = p.photo.creationDate.timeIntervalSince(prev.photo.creationDate)
        guard gap <= config.maxGapSeconds else { return false }
        if let a = p.photo.location, let b = prev.photo.location,
           Geo.meters(a, b) >= config.maxGeoMeters {
            return false
        }
        guard let e = p.embedding, let ePrev = prev.embedding, let eAnchor = anchor.embedding,
              let dPrev = distance(e, ePrev), let dAnchor = distance(e, eAnchor) else {
            return false
        }
        return dPrev <= config.simThreshold && dAnchor <= config.anchorFactor * config.simThreshold
    }

    /// Convenience: segments a whole array at once.
    public static func segment(_ entries: [Entry], config: TuningConfig, distance: @escaping Distance) -> [[Entry]] {
        var seg = BatchSegmenter(config: config, distance: distance)
        var out: [[Entry]] = []
        for e in entries { if let b = seg.add(e) { out.append(b) } }
        if let b = seg.finish() { out.append(b) }
        return out
    }
}

public enum Geo {
    /// Haversine distance in meters.
    public static func meters(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let r = 6_371_000.0
        let dLat = (b.latitude - a.latitude) * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let lat1 = a.latitude * .pi / 180
        let lat2 = b.latitude * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, h.squareRoot()))
    }
}

public enum DateFilter {
    /// "Only photos since" → start of the selected day in the given calendar's time zone (§4.1).
    public static func startDate(for selected: Date, calendar: Calendar = .current) -> Date {
        calendar.startOfDay(for: selected)
    }
}
