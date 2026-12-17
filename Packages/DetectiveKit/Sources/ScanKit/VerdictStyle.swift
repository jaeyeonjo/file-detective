import DetectiveCore

/// UI-agnostic color token; the app maps it to a system color.
public enum VerdictColorToken: String, Sendable, Hashable, CaseIterable {
    case red
    case green
    case gray
}

/// Color, symbol and Korean label for a verdict (AC-R2).
public struct VerdictStyle: Sendable, Hashable {
    public let color: VerdictColorToken
    public let symbol: String
    public let label: String

    public init(_ verdict: Verdict) {
        switch verdict {
        case .mismatch:
            color = .red; symbol = "✕"; label = "불일치"
        case .match:
            color = .green; symbol = "✓"; label = "일치"
        case .unknown:
            color = .gray; symbol = "?"; label = "판단 불가"
        }
    }
}

extension Verdict {
    public var style: VerdictStyle { VerdictStyle(self) }
}
