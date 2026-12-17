import DetectiveCore
import Foundation

/// One scan (a single drop). The unit of history (plan §1.1).
public struct ScanSession: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var startedAt: Date
    public var results: [InspectionResult]
    /// True when the walk stopped at the file cap (10,000).
    public var truncated: Bool

    public init(id: UUID = UUID(), startedAt: Date = Date(), results: [InspectionResult], truncated: Bool) {
        self.id = id
        self.startedAt = startedAt
        self.results = results
        self.truncated = truncated
    }

    public var totalCount: Int { results.count }
    public var mismatchCount: Int { results.count(where: { $0.verdict == .mismatch }) }
    public var matchCount: Int { results.count(where: { $0.verdict == .match }) }
    public var unknownCount: Int { results.count(where: { $0.verdict == .unknown }) }

    public var summary: SessionSummary {
        SessionSummary(
            id: id, startedAt: startedAt, totalCount: totalCount, mismatchCount: mismatchCount,
            matchCount: matchCount, unknownCount: unknownCount, truncated: truncated
        )
    }
}

/// Lightweight per-session record kept in the history index.
public struct SessionSummary: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var startedAt: Date
    public var totalCount: Int
    public var mismatchCount: Int
    public var matchCount: Int
    public var unknownCount: Int
    public var truncated: Bool

    public init(
        id: UUID, startedAt: Date, totalCount: Int, mismatchCount: Int,
        matchCount: Int, unknownCount: Int, truncated: Bool
    ) {
        self.id = id
        self.startedAt = startedAt
        self.totalCount = totalCount
        self.mismatchCount = mismatchCount
        self.matchCount = matchCount
        self.unknownCount = unknownCount
        self.truncated = truncated
    }
}
