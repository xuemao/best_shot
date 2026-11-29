import XCTest
@testable import BestShotCore

final class RankerTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func photos(_ n: Int, favorite: Int? = nil) -> [PhotoItem] {
        (0..<n).map { PhotoItem(id: "p\($0)", creationDate: t0.addingTimeInterval(Double($0)), isFavorite: $0 == favorite) }
    }

    func face(x: Double, eyes: Double = 0.3, closed: Bool = false, smile: Double = 0.5, quality: Double = 0.6) -> FaceSignals {
        FaceSignals(bbox: NormRect(x: x, y: 0.4, width: 0.18, height: 0.24), captureQuality: quality,
                    leftEyeRatio: eyes, rightEyeRatio: eyes, leftEyeClosedFlag: closed, rightEyeClosedFlag: closed,
                    smile: smile, yaw: 0, faceSharpness: 100)
    }

    func testGroupWithBlinkPicksEyesOpen() throws {
        let ps = photos(3)
        let sigs: [String: QualitySignals] = [
            "p0": QualitySignals(faces: [face(x: 0.2), face(x: 0.6, eyes: 0.05)], aesthetics: 0.5, globalSharpness: 500),
            "p1": QualitySignals(faces: [face(x: 0.2), face(x: 0.6)], aesthetics: 0.3, globalSharpness: 480),
            "p2": QualitySignals(faces: [face(x: 0.2, eyes: 0.04), face(x: 0.6)], aesthetics: 0.4, globalSharpness: 490),
        ]
        let r = try XCTUnwrap(BestPhotoRanker.rank(photos: ps, signals: sigs))
        XCTAssertEqual(r.sceneType, .group)
        XCTAssertEqual(r.bestID, "p1")
        XCTAssertEqual(r.facts.first, .eyesOpenAll(blinkPhotos: [1, 3]))
        XCTAssertEqual(r.breakdowns["p0"]?.closedEyePeople, 1)
        XCTAssertEqual(TemplateReasoner.reason(facts: r.facts, photoCount: 3, scene: r.sceneType).hasPrefix(
            "Everyone's eyes are open (blinks in photos 1 and 3)."), true)
    }

    func testCIDetectorFlagMarksClosed() throws {
        let ps = photos(2)
        let sigs: [String: QualitySignals] = [
            "p0": QualitySignals(faces: [face(x: 0.3, closed: true)], globalSharpness: 500),
            "p1": QualitySignals(faces: [face(x: 0.3)], globalSharpness: 400),
        ]
        let r = try XCTUnwrap(BestPhotoRanker.rank(photos: ps, signals: sigs))
        XCTAssertEqual(r.sceneType, .portrait)
        XCTAssertEqual(r.bestID, "p1")
    }

    func testPortraitSmileWins() throws {
        let ps = photos(2)
        let sigs: [String: QualitySignals] = [
            "p0": QualitySignals(faces: [face(x: 0.3, smile: 0.1)], globalSharpness: 500),
            "p1": QualitySignals(faces: [face(x: 0.3, smile: 0.9)], globalSharpness: 500),
        ]
        let r = try XCTUnwrap(BestPhotoRanker.rank(photos: ps, signals: sigs))
        XCTAssertEqual(r.bestID, "p1")
        XCTAssertTrue(r.facts.contains(.bestSmiles))
    }

    func testBlurryVsSharp() throws {
        let ps = photos(3)
        let sigs: [String: QualitySignals] = [
            "p0": QualitySignals(aesthetics: 0.2, globalSharpness: 100),
            "p1": QualitySignals(aesthetics: 0.2, globalSharpness: 900),
            "p2": QualitySignals(aesthetics: 0.2, globalSharpness: 850),
        ]
        let r = try XCTUnwrap(BestPhotoRanker.rank(photos: ps, signals: sigs))
        XCTAssertEqual(r.sceneType, .general)
        XCTAssertEqual(r.bestID, "p1")
        XCTAssertEqual(r.breakdowns["p0"]?.severeBlur, true)
        XCTAssertEqual(r.facts.first, .sharpest(blurryPhotos: [1]))
        XCTAssertEqual(TemplateReasoner.reason(facts: [r.facts[0]], photoCount: 3, scene: .general),
                       "Sharpest of the 3 shots; photo 1 is blurry.")
    }

    func testOverexposedLoses() throws {
        let ps = photos(2)
        let sigs: [String: QualitySignals] = [
            "p0": QualitySignals(globalSharpness: 500, exposure: 0.4, brightness: 0.85, highlightClip: 0.2),
            "p1": QualitySignals(globalSharpness: 500, exposure: 0.95, brightness: 0.5),
        ]
        let r = try XCTUnwrap(BestPhotoRanker.rank(photos: ps, signals: sigs))
        XCTAssertEqual(r.bestID, "p1")
        XCTAssertTrue(r.facts.contains(.bestExposure(overexposed: [1], underexposed: [])))
    }

    func testTiltedLandscape() throws {
        let ps = photos(2)
        let sigs: [String: QualitySignals] = [
            "p0": QualitySignals(globalSharpness: 500, horizonTiltDeg: 6, sceneLabels: ["mountain"]),
            "p1": QualitySignals(globalSharpness: 500, horizonTiltDeg: 0.3, sceneLabels: ["mountain"]),
        ]
        let r = try XCTUnwrap(BestPhotoRanker.rank(photos: ps, signals: sigs))
        XCTAssertEqual(r.sceneType, .landscape)
        XCTAssertEqual(r.bestID, "p1")
        XCTAssertTrue(r.facts.contains(.levelHorizon))
    }

    func testPetScene() throws {
        let ps = photos(2)
        let sigs: [String: QualitySignals] = [
            "p0": QualitySignals(globalSharpness: 300, animalConfidence: 0.9),
            "p1": QualitySignals(globalSharpness: 700, animalConfidence: 0.95),
        ]
        let r = try XCTUnwrap(BestPhotoRanker.rank(photos: ps, signals: sigs))
        XCTAssertEqual(r.sceneType, .pet)
        XCTAssertEqual(r.bestID, "p1")
    }

    func testDocumentScene() throws {
        let ps = photos(2)
        let sigs: [String: QualitySignals] = [
            "p0": QualitySignals(isUtility: true, globalSharpness: 900),
            "p1": QualitySignals(isUtility: true, globalSharpness: 400),
        ]
        let r = try XCTUnwrap(BestPhotoRanker.rank(photos: ps, signals: sigs))
        XCTAssertEqual(r.sceneType, .document)
        XCTAssertEqual(r.bestID, "p0")
    }

    func testExactTiePrefersLaterAndIsCloseCall() throws {
        let ps = photos(3)
        let s = QualitySignals(aesthetics: 0.1, globalSharpness: 500)
        let r = try XCTUnwrap(BestPhotoRanker.rank(photos: ps, signals: ["p0": s, "p1": s, "p2": s]))
        XCTAssertEqual(r.bestID, "p2")
        XCTAssertEqual(r.runnerUpID, "p1")
        XCTAssertEqual(r.confidence, 0, accuracy: 1e-9)
        XCTAssertTrue(r.facts.contains(.closeCall(with: 2)))
    }

    func testFavoriteBonusBreaksTie() throws {
        let ps = photos(2, favorite: 0)
        let s = QualitySignals(aesthetics: 0.1, globalSharpness: 500)
        let r = try XCTUnwrap(BestPhotoRanker.rank(photos: ps, signals: ["p0": s, "p1": s]))
        XCTAssertEqual(r.bestID, "p0")
    }

    func testMissingPersonPenalty() throws {
        let ps = photos(3)
        let sigs: [String: QualitySignals] = [
            "p0": QualitySignals(faces: [face(x: 0.2), face(x: 0.6)], globalSharpness: 500),
            "p1": QualitySignals(faces: [face(x: 0.2)], aesthetics: 0.9, globalSharpness: 520),
            "p2": QualitySignals(faces: [face(x: 0.2), face(x: 0.6)], globalSharpness: 500),
        ]
        let r = try XCTUnwrap(BestPhotoRanker.rank(photos: ps, signals: sigs))
        XCTAssertNotEqual(r.bestID, "p1")
        XCTAssertEqual(r.breakdowns["p1"]?.penaltyMultiplier ?? 0, 0.7, accuracy: 1e-9)
        XCTAssertTrue(r.facts.contains(.everyonePresent(missingIn: [2])))
    }

    func testClosedEyesPenaltyFloor() throws {
        let ps = photos(2)
        let closed = (0..<4).map { face(x: Double($0) * 0.22, eyes: 0.02) }
        let open = (0..<4).map { face(x: Double($0) * 0.22) }
        let sigs: [String: QualitySignals] = [
            "p0": QualitySignals(faces: closed, globalSharpness: 500),
            "p1": QualitySignals(faces: open, globalSharpness: 500),
        ]
        let r = try XCTUnwrap(BestPhotoRanker.rank(photos: ps, signals: sigs))
        XCTAssertEqual(r.breakdowns["p0"]?.penaltyMultiplier ?? 0, 0.3, accuracy: 1e-9)
    }

    func testPhotosWithoutSignalsAreIgnored() throws {
        let ps = photos(3)
        let s = QualitySignals(globalSharpness: 500)
        let r = try XCTUnwrap(BestPhotoRanker.rank(photos: ps, signals: ["p0": s, "p2": s]))
        XCTAssertNil(r.scores["p1"])
        XCTAssertNil(BestPhotoRanker.rank(photos: ps, signals: [:]))
    }
}
