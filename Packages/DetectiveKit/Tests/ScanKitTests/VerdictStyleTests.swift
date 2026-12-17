import DetectiveCore
import ScanKit
import XCTest

final class VerdictStyleTests: XCTestCase {
    func testMapping() {
        XCTAssertEqual(VerdictStyle(.mismatch).color, .red)
        XCTAssertEqual(VerdictStyle(.mismatch).symbol, "✕")
        XCTAssertEqual(VerdictStyle(.mismatch).label, "불일치")

        XCTAssertEqual(VerdictStyle(.match).color, .green)
        XCTAssertEqual(VerdictStyle(.match).symbol, "✓")
        XCTAssertEqual(VerdictStyle(.match).label, "일치")

        XCTAssertEqual(VerdictStyle(.unknown).color, .gray)
        XCTAssertEqual(VerdictStyle(.unknown).symbol, "?")
        XCTAssertEqual(VerdictStyle(.unknown).label, "판단 불가")
    }

    func testStylesAreDistinctAcrossAllVerdicts() {
        let styles = Verdict.allCases.map(\.style)
        XCTAssertEqual(Set(styles.map(\.color)).count, Verdict.allCases.count)
        XCTAssertEqual(Set(styles.map(\.symbol)).count, Verdict.allCases.count)
        XCTAssertEqual(Set(styles.map(\.label)).count, Verdict.allCases.count)
    }
}
