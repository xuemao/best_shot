import XCTest
@testable import BestShotCore

final class SegmenterTests: XCTestCase {
    typealias Seg = BatchSegmenter<[Double]>
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func dist(_ a: [Double], _ b: [Double]) -> Double? {
        zip(a, b).map { ($0 - $1) * ($0 - $1) }.reduce(0, +).squareRoot()
    }

    func entry(_ id: String, _ seconds: Double, _ emb: [Double] = [0], burst: String? = nil,
               geo: GeoPoint? = nil) -> Seg.Entry {
        Seg.Entry(photo: PhotoItem(id: id, creationDate: t0.addingTimeInterval(seconds), location: geo,
                                   burstIdentifier: burst), embedding: emb)
    }

    func ids(_ batches: [[Seg.Entry]]) -> [[String]] { batches.map { $0.map(\.photo.id) } }

    func segment(_ entries: [Seg.Entry], config: TuningConfig = TuningConfig()) -> [[String]] {
        ids(Seg.segment(entries, config: config, distance: dist))
    }

    func testGapOf60SecondsMerges() {
        XCTAssertEqual(segment([entry("a", 0), entry("b", 60.0)]), [["a", "b"]])
    }

    func testGapOver60SecondsSplits() {
        XCTAssertEqual(segment([entry("a", 0), entry("b", 60.1)]), [])
    }

    func testSameScene70SecondsApartSplits() {
        XCTAssertEqual(segment([entry("a", 0), entry("b", 1), entry("c", 71), entry("d", 72)]),
                       [["a", "b"], ["c", "d"]])
    }

    func testTwoScenes30SecondsApartSplitByDistance() {
        let r = segment([entry("a", 0, [0]), entry("b", 2, [0.1]), entry("c", 32, [5]), entry("d", 33, [5.1])])
        XCTAssertEqual(r, [["a", "b"], ["c", "d"]])
    }

    func testSinglePhotoNeverEmitted() {
        XCTAssertEqual(segment([entry("a", 0, [0]), entry("b", 5, [9]), entry("c", 10, [0])]), [])
    }

    func testBurstAlwaysGroupedEvenIfDissimilar() {
        let r = segment([entry("a", 0, [0], burst: "B"), entry("b", 0.1, [9], burst: "B"),
                         entry("c", 0.2, [20], burst: "B")])
        XCTAssertEqual(r, [["a", "b", "c"]])
    }

    func testAnchorPreventsDriftChaining() {
        var config = TuningConfig()
        config.simThreshold = 0.45
        // Each step is 0.4 (< T) but drift from anchor grows past 1.3 * T = 0.585.
        let r = segment([entry("a", 0, [0]), entry("b", 1, [0.4]), entry("c", 2, [0.8]), entry("d", 3, [1.2])],
                        config: config)
        XCTAssertEqual(r, [["a", "b"], ["c", "d"]])
    }

    func testMaxBatchSplits() {
        var config = TuningConfig()
        config.maxBatch = 3
        let entries = (0..<7).map { entry("p\($0)", Double($0)) }
        XCTAssertEqual(segment(entries, config: config), [["p0", "p1", "p2"], ["p3", "p4", "p5"]])
    }

    func testMaxBatchSplitsBursts() {
        var config = TuningConfig()
        config.maxBatch = 2
        let entries = (0..<4).map { entry("p\($0)", Double($0) * 0.1, burst: "B") }
        XCTAssertEqual(segment(entries, config: config), [["p0", "p1"], ["p2", "p3"]])
    }

    func testGeoDistanceSplits() {
        let home = GeoPoint(latitude: 37.0, longitude: -122.0)
        let far = GeoPoint(latitude: 37.001, longitude: -122.0) // ~111 m
        XCTAssertEqual(segment([entry("a", 0, geo: home), entry("b", 5, geo: far)]), [])
        XCTAssertEqual(segment([entry("a", 0, geo: home), entry("b", 5, geo: nil)]), [["a", "b"]])
    }

    func testMissingEmbeddingSplits() {
        let a = entry("a", 0)
        let b = Seg.Entry(photo: PhotoItem(id: "b", creationDate: t0.addingTimeInterval(1)), embedding: nil)
        XCTAssertEqual(ids(Seg.segment([a, b], config: TuningConfig(), distance: dist)), [])
    }

    func testDateFilterIncludesMidnight() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let selected = cal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 15))!
        let start = DateFilter.startDate(for: selected, calendar: cal)
        let midnight = cal.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 0))!
        XCTAssertEqual(start, midnight)
        XCTAssertTrue(midnight >= start)
        XCTAssertFalse(midnight.addingTimeInterval(-1) >= start)
    }

    func testHaversine() {
        let a = GeoPoint(latitude: 0, longitude: 0)
        let b = GeoPoint(latitude: 0, longitude: 1)
        XCTAssertEqual(Geo.meters(a, b), 111_195, accuracy: 100)
    }
}
