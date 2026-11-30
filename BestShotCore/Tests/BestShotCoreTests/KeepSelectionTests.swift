import XCTest
@testable import BestShotCore

final class KeepSelectionTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func photos(_ n: Int, undeletable: Set<Int> = []) -> [PhotoItem] {
        (0..<n).map { PhotoItem(id: "p\($0)", creationDate: t0.addingTimeInterval(Double($0)),
                                canDelete: !undeletable.contains($0)) }
    }

    func testDefaultKeepsOnlyAIPick() {
        let ps = photos(5)
        let s = KeepSelection(aiBestID: "p1")
        XCTAssertEqual(s.keptIDs, ["p1"])
        XCTAssertFalse(s.userOverrodeBest)
        XCTAssertEqual(s.toDelete(in: ps).map(\.id), ["p0", "p2", "p3", "p4"])
        XCTAssertEqual(s.confirmLabel(in: ps), "Keep #2, delete 4")
    }

    func testExtraKeepsAreNotDeleted() {
        let ps = photos(5)
        var s = KeepSelection(aiBestID: "p1")
        s.toggleKeep("p4")
        XCTAssertEqual(s.keptIDs, ["p1", "p4"])
        XCTAssertEqual(s.toDelete(in: ps).map(\.id), ["p0", "p2", "p3"])
        XCTAssertEqual(s.confirmLabel(in: ps), "Keep #2 & #5, delete 3")
        s.toggleKeep("p4")
        XCTAssertEqual(s.keptIDs, ["p1"])
    }

    func testToggleOnBestIsNoOp() {
        var s = KeepSelection(aiBestID: "p1")
        s.toggleKeep("p1")
        XCTAssertEqual(s.keptIDs, ["p1"])
        XCTAssertTrue(s.extraKeepIDs.isEmpty)
    }

    func testSetBestOnExtraKeepMovesIt() {
        var s = KeepSelection(aiBestID: "p1")
        s.toggleKeep("p3")
        s.setBest("p3")
        XCTAssertEqual(s.bestID, "p3")
        XCTAssertTrue(s.extraKeepIDs.isEmpty)
        XCTAssertEqual(s.keptIDs, ["p3"])
        XCTAssertTrue(s.userOverrodeBest)
    }

    func testPreviousBestNotKeptAutomatically() {
        var s = KeepSelection(aiBestID: "p1")
        s.setBest("p2")
        XCTAssertFalse(s.isKept("p1"))
    }

    func testLabels() {
        let ps = photos(6)
        var s = KeepSelection(aiBestID: "p0")
        s.toggleKeep("p2")
        s.toggleKeep("p4")
        XCTAssertEqual(s.confirmLabel(in: ps), "Keep #1, #3 & #5, delete 3")
        s.toggleKeep("p5")
        XCTAssertEqual(s.confirmLabel(in: ps), "Keep 4 photos, delete 2")
        s.toggleKeep("p1")
        s.toggleKeep("p3")
        XCTAssertEqual(s.confirmLabel(in: ps), "Keep all")
    }

    func testUndeletablePhotosAreNotCounted() {
        let ps = photos(3, undeletable: [2])
        let s = KeepSelection(aiBestID: "p0")
        XCTAssertEqual(s.toDelete(in: ps).map(\.id), ["p1"])
        XCTAssertEqual(s.confirmLabel(in: ps), "Keep #1, delete 1")
        var s2 = s
        s2.toggleKeep("p1")
        XCTAssertEqual(s2.confirmLabel(in: ps), "Keep #1 & #2")
    }
}
