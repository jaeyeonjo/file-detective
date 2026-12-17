/// Every classification the engine can produce from file content.
///
/// The first 34 cases are the guaranteed formats (plan §3). The remaining cases are
/// special classes that are never guaranteed; the verdict rules (§3.1) handle them.
public enum FormatID: String, Codable, Sendable, CaseIterable, Hashable {
    // Images (7)
    case png, jpeg, gif, webp, bmp, tiff, ico
    // Images, ISO BMFF (2)
    case heic, avif
    // Documents (1)
    case pdf
    // Documents, ZIP based (4)
    case docx, xlsx, pptx, hwpx
    // Documents, CFB based (4)
    case doc, xls, ppt, hwp
    // Video/audio, ISO BMFF (3)
    case mp4, mov, m4a
    // Video/audio, EBML (2)
    case webm, mkv
    // RIFF (2)
    case avi, wav
    // Audio (4)
    case mp3, ogg, flac, aac
    // Archives (5)
    case zip
    case sevenZip = "7z"
    case rar, gz, tar

    // Special classes (not guaranteed)
    case encryptedOOXML = "encrypted-ooxml"
    case drmWrapped = "drm-wrapped"
    case zipOther = "zip-other"
    case cfbOther = "cfb-other"
    case bmffOther = "bmff-other"
    case text
    case mpegTS = "mpeg-ts"
    case unidentified

    /// The 34 guaranteed formats, in registry order.
    public static let guaranteed: [FormatID] = [
        .png, .jpeg, .gif, .webp, .bmp, .tiff, .ico,
        .heic, .avif,
        .pdf,
        .docx, .xlsx, .pptx, .hwpx,
        .doc, .xls, .ppt, .hwp,
        .mp4, .mov, .m4a,
        .webm, .mkv,
        .avi, .wav,
        .mp3, .ogg, .flac, .aac,
        .zip, .sevenZip, .rar, .gz, .tar,
    ]

    /// Special classes that are not guaranteed formats.
    public static let special: [FormatID] = [
        .encryptedOOXML, .drmWrapped, .zipOther, .cfbOther, .bmffOther, .text, .mpegTS, .unidentified,
    ]

    public var isGuaranteed: Bool { Self.guaranteedSet.contains(self) }

    /// Extensions that only promise plain text (rule VT). Content must decode as UTF-8/UTF-16/ASCII.
    public static let textExtensions: Set<String> = [
        "txt", "text", "md", "markdown", "csv", "tsv", "json", "xml", "html", "htm",
        "yaml", "yml", "log", "ini", "cfg", "conf", "toml", "rtf", "svg", "srt", "vtt",
    ]

    /// True when `/usr/bin/file` reporting `mime` agrees with this format being the content.
    /// Text accepts any `text/*` type plus the structured text types `file` reports.
    public func acceptsSystemMIME(_ mime: String) -> Bool {
        if self == .text {
            return mime.hasPrefix("text/") || Self.structuredTextMIMEs.contains(mime)
        }
        return mimeTypes.contains(mime)
    }

    private static let structuredTextMIMEs: Set<String> = [
        "application/json", "application/xml", "image/svg+xml", "application/x-wine-extension-ini",
    ]

    private static let guaranteedSet = Set(guaranteed)

    /// Canonical extension aliases (lowercased). Empty for special classes.
    public var aliases: [String] {
        switch self {
        case .png: ["png"]
        case .jpeg: ["jpg", "jpeg", "jpe", "jfif"]
        case .gif: ["gif"]
        case .webp: ["webp"]
        case .bmp: ["bmp", "dib"]
        case .tiff: ["tif", "tiff"]
        case .ico: ["ico"]
        case .heic: ["heic", "heif"]
        case .avif: ["avif"]
        case .pdf: ["pdf"]
        case .docx: ["docx"]
        case .xlsx: ["xlsx"]
        case .pptx: ["pptx"]
        case .hwpx: ["hwpx"]
        case .doc: ["doc"]
        case .xls: ["xls"]
        case .ppt: ["ppt"]
        case .hwp: ["hwp"]
        case .mp4: ["mp4", "m4v"]
        case .mov: ["mov", "qt"]
        case .m4a: ["m4a"]
        case .webm: ["webm"]
        case .mkv: ["mkv"]
        case .avi: ["avi"]
        case .wav: ["wav"]
        case .mp3: ["mp3"]
        case .ogg: ["ogg", "oga"]
        case .flac: ["flac"]
        case .aac: ["aac"]
        case .zip: ["zip"]
        case .sevenZip: ["7z"]
        case .rar: ["rar"]
        case .gz: ["gz", "tgz"]
        case .tar: ["tar"]
        default: []
        }
    }

    /// Short user-facing name.
    public var displayName: String {
        switch self {
        case .sevenZip: "7Z"
        case .encryptedOOXML: "암호화된 Office 문서"
        case .drmWrapped: "DRM 보호 문서"
        case .zipOther: "ZIP (하위 형식 미식별)"
        case .cfbOther: "CFB (하위 형식 미식별)"
        case .bmffOther: "ISO BMFF (하위 형식 미식별)"
        case .text: "텍스트"
        case .mpegTS: "MPEG-TS"
        case .unidentified: "미상"
        default: rawValue.uppercased()
        }
    }

    /// MIME types `/usr/bin/file -b --mime-type` may report for this format.
    /// Used by the second-opinion check (plan §3.1).
    public var mimeTypes: Set<String> {
        switch self {
        case .png: ["image/png"]
        case .jpeg: ["image/jpeg"]
        case .gif: ["image/gif"]
        case .webp: ["image/webp"]
        case .bmp: ["image/bmp", "image/x-ms-bmp"]
        case .tiff: ["image/tiff"]
        case .ico: ["image/vnd.microsoft.icon", "image/x-icon"]
        case .heic: ["image/heic", "image/heif", "image/heic-sequence", "image/heif-sequence"]
        case .avif: ["image/avif"]
        case .pdf: ["application/pdf"]
        case .docx: ["application/vnd.openxmlformats-officedocument.wordprocessingml.document"]
        case .xlsx: ["application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"]
        case .pptx: ["application/vnd.openxmlformats-officedocument.presentationml.presentation"]
        case .hwpx: ["application/hwp+zip", "application/x-hwp+zip", "application/vnd.hancom.hwpx"]
        case .doc: ["application/msword"]
        case .xls: ["application/vnd.ms-excel"]
        case .ppt: ["application/vnd.ms-powerpoint"]
        case .hwp: ["application/x-hwp", "application/haansofthwp", "application/vnd.hancom.hwp"]
        case .mp4: ["video/mp4", "video/x-m4v", "video/3gpp", "video/3gpp2", "audio/mp4", "audio/x-m4a"]
        case .mov: ["video/quicktime"]
        case .m4a: ["audio/x-m4a", "audio/mp4", "audio/m4a"]
        case .webm: ["video/webm", "audio/webm"]
        case .mkv: ["video/x-matroska", "audio/x-matroska"]
        case .avi: ["video/x-msvideo", "video/avi"]
        case .wav: ["audio/x-wav", "audio/wav", "audio/vnd.wave"]
        case .mp3: ["audio/mpeg"]
        case .ogg: ["audio/ogg", "application/ogg", "video/ogg"]
        case .flac: ["audio/flac", "audio/x-flac"]
        case .aac: ["audio/x-hx-aac-adts", "audio/aac", "audio/x-aac"]
        case .zip: ["application/zip"]
        case .sevenZip: ["application/x-7z-compressed"]
        case .rar: ["application/x-rar", "application/vnd.rar", "application/x-rar-compressed"]
        case .gz: ["application/gzip", "application/x-gzip"]
        case .tar: ["application/x-tar"]
        default: []
        }
    }

    /// Guaranteed format whose canonical alias list contains `ext` (lowercased, no dot).
    public static func guaranteedFormat(forExtension ext: String) -> FormatID? {
        aliasIndex[ext.lowercased()]
    }

    private static let aliasIndex: [String: FormatID] = {
        var index: [String: FormatID] = [:]
        for format in guaranteed {
            for alias in format.aliases { index[alias] = format }
        }
        return index
    }()
}

/// A derived-format extension group (plan §3, last column). Files whose extension is
/// in a family and whose content belongs to the family's base formats get "unknown".
public struct FormatFamily: Sendable, Hashable {
    public let name: String
    public let extensions: Set<String>
    /// Classifications that count as "this family's group" for rule V4.
    public let members: Set<FormatID>

    public static let all: [FormatFamily] = [
        FormatFamily(name: "TIFF", extensions: ["dng", "cr2", "nef", "arw"], members: [.tiff]),
        FormatFamily(name: "ICO", extensions: ["cur"], members: [.ico, .unidentified]),
        FormatFamily(name: "HEIF/AVIF", extensions: ["heics", "avifs"], members: [.heic, .avif, .bmffOther]),
        FormatFamily(name: "PDF", extensions: ["ai"], members: [.pdf]),
        FormatFamily(
            name: "Office Open XML",
            extensions: ["docm", "dotx", "xlsm", "xltx", "pptm", "ppsx", "potx"],
            members: [.docx, .xlsx, .pptx, .zipOther, .zip]
        ),
        FormatFamily(
            name: "CFB",
            extensions: ["dot", "xlt", "pot", "msg", "msi"],
            members: [.doc, .xls, .ppt, .hwp, .cfbOther]
        ),
        FormatFamily(
            name: "MPEG-4",
            extensions: ["m4b", "m4r", "3gp", "3g2"],
            members: [.mp4, .mov, .m4a, .bmffOther]
        ),
        FormatFamily(name: "Matroska", extensions: ["mka", "mk3d"], members: [.mkv, .webm]),
        FormatFamily(name: "Ogg", extensions: ["opus", "ogv", "spx"], members: [.ogg]),
        FormatFamily(
            name: "ZIP",
            extensions: [
                "jar", "apk", "ipa", "epub", "odt", "ods", "odp", "pages", "numbers", "key", "cbz", "xpi", "whl",
            ],
            members: [.zip, .zipOther, .docx, .xlsx, .pptx, .hwpx]
        ),
        FormatFamily(name: "GZIP", extensions: ["svgz"], members: [.gz]),
    ]

    public static func family(forExtension ext: String) -> FormatFamily? {
        let lower = ext.lowercased()
        return all.first { $0.extensions.contains(lower) }
    }

    /// Every family extension across all groups.
    public static let allExtensions: Set<String> = all.reduce(into: []) { $0.formUnion($1.extensions) }
}
