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
        XCTAssertFalse(s.userChangedSelection)
        XCTAssertEqual(s.toDelete(in: ps).map(\.id), ["p0", "p2", "p3", "p4"])
        XCTAssertEqual(s.confirmLabel(in: ps), "Keep #2, delete 4")
        XCTAssertEqual(s.chosenID(in: ps), "p1")
    }

    func testToggleAddsAndRemoves() {
        let ps = photos(5)
        var s = KeepSelection(aiBestID: "p1")
        s.toggle("p4")
        XCTAssertEqual(s.keptIDs, ["p1", "p4"])
        XCTAssertTrue(s.userChangedSelection)
        XCTAssertEqual(s.toDelete(in: ps).map(\.id), ["p0", "p2", "p3"])
        XCTAssertEqual(s.confirmLabel(in: ps), "Keep #2 & #5, delete 3")
        s.toggle("p4")
        XCTAssertEqual(s.keptIDs, ["p1"])
        XCTAssertFalse(s.userChangedSelection)
    }

    func testAIPickCanBeUnselected() {
        let ps = photos(4)
        var s = KeepSelection(aiBestID: "p1")
        s.toggle("p3")
        s.toggle("p1")
        XCTAssertEqual(s.keptIDs, ["p3"])
        XCTAssertEqual(s.chosenID(in: ps), "p3")
        XCTAssertEqual(s.confirmLabel(in: ps), "Keep #4, delete 3")
    }

    func testNothingSelectedCannotConfirm() {
        let ps = photos(3)
        var s = KeepSelection(aiBestID: "p0")
        s.toggle("p0")
        XCTAssertFalse(s.canConfirm(in: ps))
        XCTAssertEqual(s.confirmLabel(in: ps), "Select photos to keep")
        XCTAssertNil(s.chosenID(in: ps))
    }

    func testLabels() {
        let ps = photos(6)
        var s = KeepSelection(aiBestID: "p0")
        s.toggle("p2")
        s.toggle("p4")
        XCTAssertEqual(s.confirmLabel(in: ps), "Keep #1, #3 & #5, delete 3")
        s.toggle("p5")
        XCTAssertEqual(s.confirmLabel(in: ps), "Keep 4 photos, delete 2")
        s.toggle("p1")
        s.toggle("p3")
        XCTAssertEqual(s.confirmLabel(in: ps), "Keep all")
    }

    func testUndeletablePhotosAreNotCounted() {
        let ps = photos(3, undeletable: [2])
        var s = KeepSelection(aiBestID: "p0")
        XCTAssertEqual(s.toDelete(in: ps).map(\.id), ["p1"])
        XCTAssertEqual(s.confirmLabel(in: ps), "Keep #1, delete 1")
        s.toggle("p1")
        XCTAssertEqual(s.confirmLabel(in: ps), "Keep #1 & #2")
    }
}
