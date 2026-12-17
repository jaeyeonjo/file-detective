import DetectiveCore

/// Plain-language reading of the highlighted leading bytes (Korean sentences), e.g.
/// "강조한 바이트(47 49 46 38 39 61)는 GIF 시그니처입니다. PNG라면 89 50 4E 47로 시작해야 합니다."
///
/// Formats that share a container (ZIP, CFB, ISO BMFF, RIFF, EBML) start with the same magic,
/// so for them the highlight is described as the container's signature and a same-container
/// mismatch points to the inner evidence that told them apart. Group checks use membership in
/// `ContainerGroup`, never equality of expected heads.
public enum EvidenceExplanation {
    public enum ContainerGroup: String, Sendable, CaseIterable {
        case zip = "ZIP"
        case cfb = "CFB"
        case bmff = "ISO BMFF"
        case riff = "RIFF"
        case ebml = "EBML"

        public static func of(_ format: FormatID) -> ContainerGroup? {
            switch format {
            case .zip, .docx, .xlsx, .pptx, .hwpx, .zipOther: .zip
            case .doc, .xls, .ppt, .hwp, .cfbOther, .encryptedOOXML: .cfb
            case .mp4, .mov, .m4a, .heic, .avif, .bmffOther: .bmff
            case .avi, .wav, .webp: .riff
            case .webm, .mkv: .ebml
            default: nil
            }
        }
    }

    /// ZIP entry prefixes and names that separate DOCX/XLSX/PPTX/HWPX from a plain ZIP.
    public static let zipMarkerPrefixes = ["word/", "xl/", "ppt/", "Contents/"]
    public static let zipMarkerNames = ["[Content_Types].xml", "mimetype", "META-INF/manifest.xml"]
    /// CFB root stream names that separate DOC/XLS/PPT/HWP and encrypted OOXML.
    public static let cfbMarkerStreams: Set<String> = [
        "WordDocument", "Workbook", "Book", "PowerPoint Document",
        "FileHeader", "DocInfo", "BodyText", "EncryptionInfo", "EncryptedPackage",
    ]

    /// Leading magic of formats whose signature sits at offset 0 (used when the content is
    /// something else entirely).
    private static let expectedHead: [FormatID: String] = [
        .png: "89 50 4E 47", .gif: "47 49 46 38", .jpeg: "FF D8 FF", .pdf: "25 50 44 46 2D",
        .bmp: "42 4D", .ico: "00 00 01 00", .tiff: "49 49 2A 00 또는 4D 4D 00 2A",
        .webp: "52 49 46 46 … 57 45 42 50", .avi: "52 49 46 46 … 41 56 49 20", .wav: "52 49 46 46 … 57 41 56 45",
        .zip: "50 4B 03 04", .docx: "50 4B 03 04", .xlsx: "50 4B 03 04", .pptx: "50 4B 03 04", .hwpx: "50 4B 03 04",
        .doc: "D0 CF 11 E0", .xls: "D0 CF 11 E0", .ppt: "D0 CF 11 E0", .hwp: "D0 CF 11 E0",
        .sevenZip: "37 7A BC AF 27 1C", .rar: "52 61 72 21 1A 07", .gz: "1F 8B",
        .flac: "66 4C 61 43", .ogg: "4F 67 67 53", .webm: "1A 45 DF A3", .mkv: "1A 45 DF A3",
    ]

    /// Highlighted bytes of the offset-0 evidence as "AA BB CC", or nil when nothing is highlighted.
    public static func highlightedHex(of result: InspectionResult) -> String? {
        for item in result.evidence {
            guard case let .bytes(0, data, highlight) = item else { continue }
            let clamped = highlight.clamped(to: 0 ..< data.count)
            guard !clamped.isEmpty else { return nil }
            return hex(data[clamped])
        }
        return nil
    }

    /// Korean sentences explaining the highlighted bytes and, for a mismatch, what the claimed
    /// format would have to look like. Empty when there is nothing to say.
    public static func sentences(for result: InspectionResult) -> [String] {
        var out: [String] = []
        let actual = result.actualFormat
        if let actual, actual != .unidentified, let hex = highlightedHex(of: result) {
            if hex.hasPrefix("49 44 33") {
                out.append("강조한 바이트(\(hex))는 ID3 태그입니다.")
            } else if let group = ContainerGroup.of(actual) {
                out.append("강조한 바이트(\(hex))는 \(group.rawValue) 컨테이너 공통 시그니처입니다.")
            } else {
                out.append("강조한 바이트(\(hex))는 \(actual.displayName) 시그니처입니다.")
            }
        }

        guard result.verdict == .mismatch, let claimed = result.claimedFormat else { return out }
        if claimed == .text {
            out.append("텍스트 파일이라면 UTF-8·UTF-16 문자로만 이루어져야 하고 NUL(00) 바이트가 없어야 합니다.")
            return out
        }
        if let actual, let group = ContainerGroup.of(claimed), ContainerGroup.of(actual) == group {
            out.append("\(claimed.displayName)와 \(actual.displayName)는 같은 \(group.rawValue) 컨테이너라 앞 바이트로는 구분되지 않습니다.")
            out.append("아래 근거(\(distinguishingEvidence(group, in: result)))로 판정했습니다.")
        } else if ContainerGroup.of(claimed) == .bmff {
            out.append("\(claimed.displayName)라면 오프셋 4에 66 74 79 70 (ftyp) 박스가 있어야 합니다.")
        } else if let expected = expectedHead[claimed] {
            out.append("\(claimed.displayName)라면 \(expected)로 시작해야 합니다.")
        }
        return out
    }

    /// Names the inner evidence that separates formats of one container, from what the result carries.
    static func distinguishingEvidence(_ group: ContainerGroup, in result: InspectionResult) -> String {
        switch group {
        case .zip:
            let names = result.evidence.flatMap { item -> [String] in
                if case let .zipEntries(names) = item { return names }
                return []
            }
            let prefixes = zipMarkerPrefixes.filter { p in names.contains { $0.hasPrefix(p) } }
            // Without a document folder the archive is a plain or unidentified ZIP: say what is missing.
            guard !prefixes.isEmpty else { return "ZIP 엔트리에 word/, xl/, ppt/, Contents/ 폴더 없음" }
            return "ZIP 엔트리 " + (prefixes + zipMarkerNames.filter { names.contains($0) }).joined(separator: ", ")
        case .cfb:
            let names = result.evidence.flatMap { item -> [String] in
                if case let .cfbStreams(names) = item { return names }
                return []
            }
            let found = names.filter { cfbMarkerStreams.contains($0) }
            return found.isEmpty ? "CFB 스트림 이름" : "CFB 스트림 " + found.joined(separator: ", ")
        case .bmff:
            for item in result.evidence {
                if case let .bmffBrands(major, _, handler) = item {
                    return "ftyp brand \(major)" + (handler.map { ", hdlr \($0)" } ?? "")
                }
            }
            return "ftyp brand와 hdlr"
        case .riff:
            let head = result.leadingBytes
            if head.count >= 12 {
                let code = String(decoding: head[8 ..< 12], as: UTF8.self)
                return "RIFF 형식 코드 \(code)"
            }
            return "RIFF 형식 코드"
        case .ebml:
            for item in result.evidence {
                if case let .ebmlDocType(docType) = item { return "EBML DocType \(docType)" }
            }
            return "EBML DocType"
        }
    }

    private static func hex<C: Collection>(_ bytes: C) -> String where C.Element == UInt8 {
        bytes.map { byte in
            let s = String(byte, radix: 16, uppercase: true)
            return s.count == 1 ? "0" + s : s
        }.joined(separator: " ")
    }
}
