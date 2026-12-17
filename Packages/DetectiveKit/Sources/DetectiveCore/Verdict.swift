/// Three-level outcome shown to the user.
public enum Verdict: String, Codable, Sendable, CaseIterable, Hashable {
    case mismatch
    case match
    case unknown
}

/// Which rule of plan §3.1 produced the verdict.
public enum VerdictRule: String, Codable, Sendable, CaseIterable, Hashable {
    case v0 = "V0"
    case v1 = "V1"
    case v2 = "V2"
    case v3 = "V3"
    case v4 = "V4"
    case v5 = "V5"
    case v6 = "V6"
    case v6a = "V6a"
    /// WebM content named .mkv or Matroska content named .webm (user policy): unknown.
    case v6b = "V6b"
    case v7 = "V7"
    /// Text-family extension (.md, .txt, .csv, ...): text content matches, anything else is a mismatch.
    case vt = "VT"
    case v8 = "V8"
    /// A V5/V6/V7 mismatch downgraded because `/usr/bin/file` agreed with the extension.
    case secondOpinion = "V-2nd"
}

/// Why a file could not be inspected (rule V0).
public enum InspectionFailure: String, Codable, Sendable, CaseIterable, Hashable {
    case readError = "read-error"
    case empty
    case notDownloaded = "not-downloaded"
    case notRegularFile = "not-regular-file"
    /// Read budget or entry cap exceeded; the inspector refused to guess a subtype.
    case inspectionIncomplete = "inspection-incomplete"

    public var reason: String {
        switch self {
        case .readError: "파일을 읽을 수 없습니다"
        case .empty: "빈 파일 (0바이트)"
        case .notDownloaded: "iCloud에서 아직 내려받지 않은 파일"
        case .notRegularFile: "일반 파일이 아닙니다"
        case .inspectionIncomplete: "구조가 너무 커서 끝까지 검사하지 못했습니다"
        }
    }
}

public struct VerdictDecision: Sendable, Hashable {
    public var verdict: Verdict
    public var rule: VerdictRule
    public var reason: String
    /// Guaranteed format implied by the extension, if any.
    public var claimed: FormatID?
    /// True for V5/V6/V7/VT mismatches: the caller should ask the `FileOracle` before reporting a mismatch.
    public var needsSecondOpinion: Bool
}

/// Pure verdict function (plan §3.1). Rules are applied in order; the first match wins.
///
/// - Parameters:
///   - actual: content classification, or nil when inspection failed.
///   - failure: set when the file could not be (fully) inspected.
///   - ext: declared extension without the dot; case-insensitive; nil or empty means none.
public func decideVerdict(actual: FormatID?, failure: InspectionFailure?, ext: String?) -> VerdictDecision {
    let e = ext?.lowercased() ?? ""
    let isTextExtension = !e.isEmpty && FormatID.textExtensions.contains(e)
    let claimed: FormatID? = e.isEmpty ? nil : (isTextExtension ? .text : FormatID.guaranteedFormat(forExtension: e))

    func decision(_ v: Verdict, _ r: VerdictRule, _ reason: String, second: Bool = false) -> VerdictDecision {
        VerdictDecision(verdict: v, rule: r, reason: reason, claimed: claimed, needsSecondOpinion: second)
    }

    // V0
    if let failure {
        return decision(.unknown, .v0, failure.reason)
    }
    guard let a = actual else {
        return decision(.unknown, .v0, InspectionFailure.readError.reason)
    }
    // V1
    if e.isEmpty {
        return decision(.unknown, .v1, "확장자 없음 · 실제: \(a.displayName)")
    }
    // V2
    if a.isGuaranteed, a.aliases.contains(e) {
        return decision(.match, .v2, "\(a.displayName) 확인")
    }
    // V2 (container itself): a valid ZIP without an identifiable subformat is still a ZIP.
    if a == .zipOther, claimed == .zip {
        return decision(.match, .v2, "ZIP 확인 (하위 형식 미식별)")
    }
    // V3
    if a == .encryptedOOXML || a == .drmWrapped {
        return decision(.unknown, .v3, "암호화/DRM 문서라 내용을 확인할 수 없습니다")
    }
    // VT: text-family extensions only say "this is text"; md, txt and csv cannot be told apart.
    if isTextExtension {
        if a == .text {
            return decision(.match, .vt, "텍스트 확인 (.\(e))")
        }
        let actualText = a == .unidentified ? "바이너리 (포맷 미상)" : a.displayName
        return decision(.mismatch, .vt, "표기 텍스트 (.\(e)) → 실제 \(actualText)", second: true)
    }
    // V4
    if let family = FormatFamily.family(forExtension: e), family.members.contains(a) {
        return decision(.unknown, .v4, "\(family.name) 계열 파생 포맷 (.\(e)) · 실제: \(a.displayName)")
    }
    // V5
    if let g = claimed, let base = containerBase[a], base.subformats.contains(g) {
        return decision(
            .mismatch, .v5,
            "표기 \(g.displayName) → 실제: \(base.name) (\(g.displayName) 구조 없음)", second: true
        )
    }
    if let g = claimed, a.isGuaranteed {
        // V6a: audio-only MPEG-4 named .mp4/.m4v is a legitimate MP4.
        if a == .m4a, g == .mp4 {
            return decision(.match, .v6a, "MP4 (오디오 전용)")
        }
        // V6b: WebM is a Matroska subset, so neither direction can be called a disguise (user policy).
        if (a == .webm && g == .mkv) || (a == .mkv && g == .webm) {
            return decision(.unknown, .v6b, "WebM은 Matroska(MKV) 하위 형식이라 판단 불가")
        }
        // V6
        return decision(.mismatch, .v6, "표기 \(g.displayName) → 실제 \(a.displayName)", second: true)
    }
    // V7
    if let g = claimed {
        let actualText = a == .unidentified ? "포맷 미상" : a.displayName
        return decision(.mismatch, .v7, "표기 \(g.displayName) → 실제 \(actualText)", second: true)
    }
    // V8
    return decision(.unknown, .v8, "보증 대상이 아닌 확장자 (.\(e)) · 실제: \(a.displayName)")
}

private let containerBase: [FormatID: (name: String, subformats: Set<FormatID>)] = [
    .zipOther: ("ZIP", [.docx, .xlsx, .pptx, .hwpx]),
    .cfbOther: ("CFB", [.doc, .xls, .ppt, .hwp]),
    .bmffOther: ("ISO BMFF", [.heic, .avif, .mp4, .mov, .m4a]),
]
