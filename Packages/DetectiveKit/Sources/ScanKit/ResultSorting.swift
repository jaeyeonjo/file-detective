import DetectiveCore
import Foundation

/// Display order (AC-R1): mismatch → unknown → match, then Finder-like file name order.
public enum ResultSorting {
    public static func rank(_ verdict: Verdict) -> Int {
        switch verdict {
        case .mismatch: 0
        case .unknown: 1
        case .match: 2
        }
    }

    public static func areInIncreasingOrder(_ a: InspectionResult, _ b: InspectionResult) -> Bool {
        let ra = rank(a.verdict), rb = rank(b.verdict)
        if ra != rb { return ra < rb }
        switch a.fileName.localizedStandardCompare(b.fileName) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return a.path < b.path
        }
    }

    public static func sorted(_ results: [InspectionResult]) -> [InspectionResult] {
        results.sorted(by: areInIncreasingOrder)
    }
}
