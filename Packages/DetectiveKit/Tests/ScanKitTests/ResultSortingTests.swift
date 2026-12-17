import DetectiveCore
import ScanKit
import XCTest

final class ResultSortingTests: XCTestCase {
    func testMismatchFirstThenUnknownThenMatch() {
        let input = [
            makeResult("a.png", .match),
            makeResult("b.jpg", .unknown),
            makeResult("z.pdf", .mismatch),
            makeResult("c.doc", .match),
            makeResult("m.zip", .mismatch),
            makeResult("y.txt", .unknown),
        ]
        let sorted = ResultSorting.sorted(input)
        XCTAssertEqual(sorted.map(\.verdict), [.mismatch, .mismatch, .unknown, .unknown, .match, .match])
        XCTAssertEqual(sorted.map(\.fileName), ["m.zip", "z.pdf", "b.jpg", "y.txt", "a.png", "c.doc"])
    }

    func testLocalizedNameOrderWithinVerdict() {
        let input = ["파일10.png", "파일2.png", "Banana.png", "apple.png", "가나.png"].map { makeResult($0, .match) }
        let names = ResultSorting.sorted(input).map(\.fileName)
        // Finder-style: case-insensitive, numeric-aware. Script order (Hangul vs Latin) follows the user locale.
        XCTAssertLessThan(names.firstIndex(of: "apple.png")!, names.firstIndex(of: "Banana.png")!)
        XCTAssertLessThan(names.firstIndex(of: "가나.png")!, names.firstIndex(of: "파일2.png")!)
        let i2 = names.firstIndex(of: "파일2.png")!, i10 = names.firstIndex(of: "파일10.png")!
        XCTAssertLessThan(i2, i10)
    }

    func testSameNameTieBreaksOnPathDeterministically() {
        let a = makeResult("same.png", .mismatch, dir: "/b")
        let b = makeResult("same.png", .mismatch, dir: "/a")
        XCTAssertEqual(ResultSorting.sorted([a, b]).map(\.path), ["/a/same.png", "/b/same.png"])
        XCTAssertEqual(ResultSorting.sorted([b, a]).map(\.path), ["/a/same.png", "/b/same.png"])
    }
}
