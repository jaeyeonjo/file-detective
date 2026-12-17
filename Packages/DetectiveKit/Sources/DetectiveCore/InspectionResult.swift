import Foundation

/// Outcome of inspecting one file. Value type, safe to send across tasks and to persist.
public struct InspectionResult: Codable, Sendable, Hashable {
    /// Absolute file path.
    public var path: String
    /// Last path component.
    public var fileName: String
    /// Lowercased extension without the dot; nil when the file has none.
    public var declaredExtension: String?
    /// Guaranteed format implied by the extension, if any.
    public var claimedFormat: FormatID?
    /// Content classification; nil when the file could not be inspected (see `failure`).
    public var actualFormat: FormatID?
    /// Set when rule V0 applied (unreadable, empty, not downloaded, inspection incomplete).
    public var failure: InspectionFailure?
    public var verdict: Verdict
    public var rule: VerdictRule
    /// User-facing explanation (Korean).
    public var reason: String
    /// Always starts with `.bytes` of the first 16 bytes (empty data when unreadable).
    public var evidence: [Evidence]
    /// File size in bytes, when known.
    public var fileSize: Int64?
    /// MIME reported by `/usr/bin/file` when a second opinion was requested.
    public var systemMIME: String?

    public init(
        path: String,
        fileName: String,
        declaredExtension: String?,
        claimedFormat: FormatID?,
        actualFormat: FormatID?,
        failure: InspectionFailure?,
        verdict: Verdict,
        rule: VerdictRule,
        reason: String,
        evidence: [Evidence],
        fileSize: Int64?,
        systemMIME: String?
    ) {
        self.path = path
        self.fileName = fileName
        self.declaredExtension = declaredExtension
        self.claimedFormat = claimedFormat
        self.actualFormat = actualFormat
        self.failure = failure
        self.verdict = verdict
        self.rule = rule
        self.reason = reason
        self.evidence = evidence
        self.fileSize = fileSize
        self.systemMIME = systemMIME
    }

    public var url: URL { URL(fileURLWithPath: path) }

    /// Display name of the actual format ("미상" when not inspected).
    public var actualDisplayName: String { actualFormat?.displayName ?? "미상" }

    /// First 16 bytes captured as evidence.
    public var leadingBytes: [UInt8] {
        for item in evidence {
            if case let .bytes(offset: 0, data: data, highlight: _) = item { return data }
        }
        return []
    }
}
