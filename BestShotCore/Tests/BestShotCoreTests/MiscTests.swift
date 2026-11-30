import XCTest
@testable import BestShotCore

final class SkipFilterTests: XCTestCase {
    func testSameBatchHidden() {
        let f = SkipFilter(skippedIDs: ["a", "b", "c"])
        XCTAssertTrue(f.shouldHide(["a", "b", "c"]))
    }

    func testSubsetAfterDeletionsHidden() {
        XCTAssertTrue(SkipFilter(skippedIDs: ["a", "b", "c"]).shouldHide(["a", "c"]))
    }

    func testMergedSkippedBatchesHidden() {
        XCTAssertTrue(SkipFilter(skippedIDs: ["a", "b", "x", "y"]).shouldHide(["a", "b", "x", "y"]))
    }

    func testBatchWithNewPhotoShown() {
        XCTAssertFalse(SkipFilter(skippedIDs: ["a", "b"]).shouldHide(["a", "b", "new"]))
    }

    func testEmptySnapshotShowsEverything() {
        XCTAssertFalse(SkipFilter().shouldHide(["a", "b"]))
        XCTAssertFalse(SkipFilter(skippedIDs: ["a"]).shouldHide([]))
    }

    func testSessionSkipsAddedToSnapshotButClearingStoreDoesNotAffectIt() {
        var running = SkipFilter(skippedIDs: ["a", "b"])
        running.insert(["c", "d"])
        XCTAssertTrue(running.shouldHide(["c", "d"]))
        // "Clearing" means the next scan starts from an empty snapshot; the running one is a value copy.
        let nextScan = SkipFilter(skippedIDs: [])
        XCTAssertTrue(running.shouldHide(["a", "b"]))
        XCTAssertFalse(nextScan.shouldHide(["a", "b"]))
    }
}

final class FaceTrackerTests: XCTestCase {
    func box(_ x: Double) -> NormRect { NormRect(x: x, y: 0.4, width: 0.1, height: 0.15) }

    func testTracksPeopleAcrossPhotos() {
        let tracks = FaceTracker.track([[box(0.2), box(0.6)], [box(0.61), box(0.21)], [box(0.22)]])
        XCTAssertEqual(tracks.count, 2)
        XCTAssertEqual(tracks[0].faceIndexByPhoto, [0, 1, 0])
        XCTAssertEqual(tracks[1].faceIndexByPhoto, [1, 0, nil])
    }

    func testNewPersonStartsNewTrack() {
        let tracks = FaceTracker.track([[box(0.1)], [box(0.1), box(0.8)]])
        XCTAssertEqual(tracks.count, 2)
        XCTAssertEqual(tracks[1].faceIndexByPhoto, [nil, 1])
    }

    func testIoU() {
        let a = NormRect(x: 0, y: 0, width: 1, height: 1)
        let b = NormRect(x: 0.5, y: 0, width: 1, height: 1)
        XCTAssertEqual(a.iou(b), 1.0 / 3.0, accuracy: 1e-9)
    }
}

final class TemplateReasonerTests: XCTestCase {
    func testPhotoListFormatting() {
        XCTAssertEqual(TemplateReasoner.photos([3]), "photo 3")
        XCTAssertEqual(TemplateReasoner.photos([1, 4]), "photos 1 and 4")
        XCTAssertEqual(TemplateReasoner.photos([1, 2, 4]), "photos 1, 2 and 4")
    }

    func testFallback() {
        XCTAssertEqual(TemplateReasoner.reason(facts: [], photoCount: 3, scene: .general), "Best overall quality.")
        XCTAssertEqual(TemplateReasoner.reason(facts: [.closeCall(with: 2)], photoCount: 3, scene: .general),
                       "Best overall quality.")
    }

    func testJoinsTopTwo() {
        let r = TemplateReasoner.reason(facts: [.eyesOpenAll(blinkPhotos: [1, 4]), .sharpest(blurryPhotos: [3]),
                                                .bestAesthetics], photoCount: 5, scene: .group)
        XCTAssertEqual(r, "Everyone's eyes are open (blinks in photos 1 and 4). Sharpest of the 5 shots; photo 3 is blurry.")
        XCTAssertLessThanOrEqual(r.count, TemplateReasoner.maxLength)
    }

    func testExposureAndHorizon() {
        XCTAssertEqual(TemplateReasoner.reason(facts: [.bestExposure(overexposed: [2], underexposed: [])],
                                               photoCount: 3, scene: .general),
                       "Best exposure; photo 2 is overexposed.")
        XCTAssertEqual(TemplateReasoner.reason(facts: [.levelHorizon, .bestAesthetics], photoCount: 3, scene: .landscape),
                       "Level horizon. Best composition.")
    }

    func testDescribeFacts() {
        let d = TemplateReasoner.describeFacts([.sharpest(blurryPhotos: [1])], best: 2, photoCount: 3)
        XCTAssertEqual(d, "- Photo 2 is the sharpest; photo 1 blurry.")
    }
}

final class ImageStatsTests: XCTestCase {
    func testFlatImageHasZeroSharpness() {
        XCTAssertEqual(ImageStats.laplacianVariance([UInt8](repeating: 128, count: 100), width: 10, height: 10), 0)
    }

    func testCheckerboardIsSharperThanGradient() {
        let w = 16, h = 16
        let checker = (0..<(w * h)).map { i -> UInt8 in ((i % w) + (i / w)) % 2 == 0 ? 0 : 255 }
        let gradient = (0..<(w * h)).map { i -> UInt8 in UInt8((i % w) * 16) }
        XCTAssertGreaterThan(ImageStats.laplacianVariance(checker, width: w, height: h),
                             ImageStats.laplacianVariance(gradient, width: w, height: h))
    }

    func testExposure() {
        let ideal = ImageStats.exposure([UInt8](repeating: 128, count: 100))
        XCTAssertEqual(ideal.score, 1, accuracy: 1e-9)
        let blown = ImageStats.exposure([UInt8](repeating: 255, count: 100))
        XCTAssertEqual(blown.highlightClip, 1)
        XCTAssertLessThan(blown.score, 0.1)
        let dark = ImageStats.exposure([UInt8](repeating: 2, count: 100))
        XCTAssertEqual(dark.shadowClip, 1)
        XCTAssertLessThan(dark.score, 0.1)
    }

    func testEyeAspectRatio() {
        let open = [(x: 0.0, y: 0.0), (x: 1.0, y: 0.0), (x: 0.5, y: 0.2), (x: 0.5, y: -0.2)]
        let closed = [(x: 0.0, y: 0.0), (x: 1.0, y: 0.0), (x: 0.5, y: 0.02), (x: 0.5, y: -0.02)]
        XCTAssertEqual(ImageStats.eyeAspectRatio(open)!, 0.4, accuracy: 1e-9)
        XCTAssertLessThan(ImageStats.eyeAspectRatio(closed)!, 0.1)
        XCTAssertNil(ImageStats.eyeAspectRatio([(x: 0, y: 0)]))
    }

    func testSmileScore() {
        // Corners raised above center (y up).
        let smile = [(x: 0.0, y: 0.15), (x: 0.25, y: 0.0), (x: 0.5, y: -0.05), (x: 0.75, y: 0.0), (x: 1.0, y: 0.15),
                     (x: 0.5, y: 0.05)]
        let flat = [(x: 0.0, y: 0.0), (x: 0.25, y: 0.02), (x: 0.5, y: 0.03), (x: 0.75, y: 0.02), (x: 1.0, y: 0.0),
                    (x: 0.5, y: -0.03)]
        XCTAssertGreaterThan(ImageStats.smileScore(outerLips: smile)!, ImageStats.smileScore(outerLips: flat)!)
    }
}

final class CalibrationTests: XCTestCase {
    func testBestThreshold() throws {
        let samples = [0.1, 0.2, 0.3].map { Calibration.Sample(distance: $0, gapSeconds: 2, same: true) }
            + [0.6, 0.8].map { Calibration.Sample(distance: $0, gapSeconds: 20, same: false) }
        let r = try XCTUnwrap(Calibration.bestThreshold(samples))
        XCTAssertEqual(r.threshold, 0.3)
        XCTAssertEqual(r.f1, 1)
    }

    func testNoPositives() {
        XCTAssertNil(Calibration.bestThreshold([Calibration.Sample(distance: 1, gapSeconds: 1, same: false)]))
    }

    func testCSV() {
        XCTAssertEqual(Calibration.csv([Calibration.Sample(distance: 0.25, gapSeconds: 3, same: true)]),
                       "distance,gap_seconds,same\n0.2500,3.0,1\n")
    }
}

final class AheadLimiterTests: XCTestCase {
    func testBlocksUntilRelease() async {
        let limiter = AheadLimiter(limit: 2)
        let a = await limiter.acquire()
        let b = await limiter.acquire()
        XCTAssertTrue(a && b)
        let waiter = Task { await limiter.acquire() }
        try? await Task.sleep(nanoseconds: 50_000_000)
        await limiter.release()
        let c = await waiter.value
        XCTAssertTrue(c)
        let inFlight = await limiter.currentInFlight
        XCTAssertEqual(inFlight, 2)
    }

    func testCancelWakesWaiters() async {
        let limiter = AheadLimiter(limit: 1)
        _ = await limiter.acquire()
        let waiter = Task { await limiter.acquire() }
        try? await Task.sleep(nanoseconds: 50_000_000)
        await limiter.cancel()
        let ok = await waiter.value
        XCTAssertFalse(ok)
        let after = await limiter.acquire()
        XCTAssertFalse(after)
    }
}

final class TuningConfigTests: XCTestCase {
    func testWeightsSumToOne() {
        for scene in SceneType.allCases {
            let sum = SignalKind.allCases.map { TuningConfig().weight($0, for: scene) }.reduce(0, +)
            XCTAssertEqual(sum, 1, accuracy: 1e-9, "\(scene)")
        }
    }

    func testCodableRoundTrip() throws {
        var c = TuningConfig()
        c.simThreshold = 0.33
        c.weights[.group]?[.eyesOpen] = 0.5
        let data = try JSONEncoder().encode(c)
        XCTAssertEqual(try JSONDecoder().decode(TuningConfig.self, from: data), c)
    }
}

final class ReviewedFilterTests: XCTestCase {
    func testKeptPhotosFromConfirmedBatchHidden() {
        // Batch of 5 confirmed keeping 3 → the 3 survivors re-form a batch on the next scan.
        let reviewed = SkipFilter(skippedIDs: ["k1", "k2", "k3"])
        XCTAssertTrue(reviewed.shouldHide(["k1", "k2", "k3"]))
        XCTAssertTrue(reviewed.shouldHide(["k1", "k3"]))
    }

    func testKeptPlusNewPhotoShown() {
        let reviewed = SkipFilter(skippedIDs: ["k1", "k2"])
        XCTAssertFalse(reviewed.shouldHide(["k1", "k2", "new"]))
    }

    func testMixOfKeptAndSkippedHidden() {
        let reviewed = SkipFilter(skippedIDs: ["k1", "k2", "s1", "s2"])
        XCTAssertTrue(reviewed.shouldHide(["k1", "s1", "s2"]))
    }
}

final class BurstBatchTests: XCTestCase {
    func testBurstFrameCount() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let photos = [
            PhotoItem(id: "a", creationDate: t0, burstIdentifier: "B"),
            PhotoItem(id: "b", creationDate: t0.addingTimeInterval(0.1), burstIdentifier: "B"),
            PhotoItem(id: "c", creationDate: t0.addingTimeInterval(3)),
        ]
        let batch = AnalyzedBatch(photos: photos, signals: [:], scores: [:], bestID: "a", runnerUpID: nil,
                                  confidence: 1, reason: "", reasonFacts: [], sceneType: .general)
        XCTAssertEqual(batch.burstFrameCount, 2)
    }
}
