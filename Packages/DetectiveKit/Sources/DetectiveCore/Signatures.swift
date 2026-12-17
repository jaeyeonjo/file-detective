/// Content classification before the verdict is applied.
struct Classification: Sendable {
    var format: FormatID?
    var failure: InspectionFailure?
    var evidence: [Evidence]
}

/// What a signature check or inspector found.
struct Hit {
    var format: FormatID
    /// Matched signature range, relative to the file start (clamped into the first 16 bytes for display).
    var highlight: Range<Int>
    var extra: [Evidence] = []
}

/// Raised by inspectors when a structure exceeds its entry/depth cap (→ inspection-incomplete).
struct InspectionIncomplete: Error {}

/// Detection pipeline (plan §3 "판별 순서"):
/// strong magic (incl. checksum-validated TAR) → container inspectors → MPEG-TS → ID3/audio frames → text → weak magic → unidentified.
enum Classifier {
    static let headSize = 64 * 1024

    static func classify(_ reader: BoundedReader) -> Classification {
        guard reader.size > 0 else {
            return Classification(format: nil, failure: .empty, evidence: [Detector.leadingEvidence([], highlight: 0 ..< 0)])
        }
        var head: [UInt8] = []
        do {
            head = try reader.loadHead(headSize)
            let hit = try identify(reader, head)
            return Classification(
                format: hit.format, failure: nil,
                evidence: [Detector.leadingEvidence(head, highlight: hit.highlight)] + hit.extra
            )
        } catch BoundedReader.ReadError.budgetExceeded {
            return Classification(format: nil, failure: .inspectionIncomplete, evidence: [Detector.leadingEvidence(head, highlight: 0 ..< 0)])
        } catch is InspectionIncomplete {
            return Classification(format: nil, failure: .inspectionIncomplete, evidence: [Detector.leadingEvidence(head, highlight: 0 ..< 0)])
        } catch {
            return Classification(format: nil, failure: .readError, evidence: [Detector.leadingEvidence(head, highlight: 0 ..< 0)])
        }
    }

    static func identify(_ reader: BoundedReader, _ head: [UInt8]) throws -> Hit {
        if let hit = drm(head) { return hit }
        if let hit = try strongMagic(reader, head) { return hit }
        if let hit = MPEGTSInspector.inspect(head) { return hit }
        if let hit = try MPEGAudioInspector.inspect(reader, head) { return hit }
        if let encoding = TextClassifier.classify(head, truncated: reader.size > head.count) {
            return Hit(format: .text, highlight: 0 ..< 0, extra: [.text(encoding: encoding)])
        }
        if let hit = weakMagic(reader, head) { return hit }
        return Hit(format: .unidentified, highlight: 0 ..< 0)
    }

    // MARK: - DRM wrappers (known Korean enterprise DRM headers)

    static let drmPrefixes: [[UInt8]] = [Array("<DRMONE>".utf8), Array("SCDSA".utf8)]

    static func drm(_ head: [UInt8]) -> Hit? {
        for prefix in drmPrefixes where head.has(prefix) {
            return Hit(format: .drmWrapped, highlight: 0 ..< prefix.count)
        }
        return nil
    }

    // MARK: - Strong magic

    static let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    static let cfb: [UInt8] = [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]
    static let sevenZip: [UInt8] = [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]
    static let rar4: [UInt8] = [0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00]
    static let rar5: [UInt8] = [0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x01, 0x00]
    static let ebml: [UInt8] = [0x1A, 0x45, 0xDF, 0xA3]

    static func strongMagic(_ reader: BoundedReader, _ head: [UInt8]) throws -> Hit? {
        if head.has(png) { return Hit(format: .png, highlight: 0 ..< 8) }
        if head.has("GIF87a") || head.has("GIF89a") { return Hit(format: .gif, highlight: 0 ..< 6) }
        if head.has([0xFF, 0xD8, 0xFF]) { return Hit(format: .jpeg, highlight: 0 ..< 3) }
        if let at = head.firstIndex(of: Array("%PDF-".utf8), in: 0 ..< 1024) {
            return Hit(format: .pdf, highlight: at ..< at + 5)
        }
        if head.has(sevenZip) { return Hit(format: .sevenZip, highlight: 0 ..< 6) }
        if head.has(rar5) { return Hit(format: .rar, highlight: 0 ..< 8) }
        if head.has(rar4) { return Hit(format: .rar, highlight: 0 ..< 7) }
        if head.has("OggS") { return Hit(format: .ogg, highlight: 0 ..< 4) }
        if head.has("fLaC") { return Hit(format: .flac, highlight: 0 ..< 4) }
        if head.has(ebml) { return EBMLInspector.inspect(head) }
        if head.has("RIFF") || head.has("RF64") { return RIFFInspector.inspect(head) }
        if head.has(cfb) { return try CFBInspector.inspect(reader, head) }
        if head.has([0x50, 0x4B, 0x03, 0x04]) || head.has([0x50, 0x4B, 0x05, 0x06]) || head.has([0x50, 0x4B, 0x07, 0x08]) {
            return try ZipInspector.inspect(reader, head)
        }
        if let hit = try BMFFInspector.inspect(reader, head) { return hit }
        if head.has([0x49, 0x49, 0x2A, 0x00]) || head.has([0x4D, 0x4D, 0x00, 0x2A])
            || head.has([0x49, 0x49, 0x2B, 0x00]) || head.has([0x4D, 0x4D, 0x00, 0x2B]) {
            return Hit(format: .tiff, highlight: 0 ..< 4)
        }
        if head.has([0x1F, 0x8B, 0x08]) { return Hit(format: .gz, highlight: 0 ..< 3) }
        // TAR's header checksum makes it as reliable as a magic number; it must run before the
        // MPEG audio sync scan, which would otherwise find the frames of an archived .mp3.
        if isTAR(head) { return Hit(format: .tar, highlight: 0 ..< 0) }
        return nil
    }

    // MARK: - Weak magic with structural validation (TAR moved to strong magic)

    static func weakMagic(_ reader: BoundedReader, _ head: [UInt8]) -> Hit? {
        if isBMP(head, fileSize: reader.size) { return Hit(format: .bmp, highlight: 0 ..< 2) }
        if isICO(head, fileSize: reader.size) { return Hit(format: .ico, highlight: 0 ..< 4) }
        return nil
    }

    static func isBMP(_ h: [UInt8], fileSize: Int) -> Bool {
        guard h.has("BM"), let dib = h.u32le(14), let pixelOffset = h.u32le(10) else { return false }
        guard [12, 16, 40, 52, 56, 64, 108, 124].contains(dib) else { return false }
        return Int(pixelOffset) >= 14 + Int(dib) && Int(pixelOffset) <= fileSize
    }

    static func isICO(_ h: [UInt8], fileSize: Int) -> Bool {
        guard h.has([0x00, 0x00, 0x01, 0x00]), let count = h.u16le(4), count >= 1 else { return false }
        let directoryEnd = 6 + 16 * Int(count)
        guard directoryEnd <= fileSize else { return false }
        for i in 0 ..< min(Int(count), 64) {
            let e = 6 + 16 * i
            guard let reserved = h.u8(e + 3), let planes = h.u16le(e + 4), let bpp = h.u16le(e + 6),
                  let length = h.u32le(e + 8), let offset = h.u32le(e + 12) else { return false }
            guard reserved == 0, planes <= 1, [0, 1, 4, 8, 16, 24, 32].contains(bpp), length > 0 else { return false }
            guard Int(offset) >= directoryEnd, Int(offset) + Int(length) <= fileSize else { return false }
        }
        return true
    }

    static func isTAR(_ h: [UInt8]) -> Bool {
        guard h.count >= 512, h.has("ustar", at: 257) else { return false }
        let field = h[148 ..< 156].filter { $0 >= 0x30 && $0 <= 0x37 }
        guard !field.isEmpty, let stored = Int(String(decoding: field, as: UTF8.self), radix: 8) else { return false }
        var sum = 0
        for i in 0 ..< 512 { sum += (148 ..< 156).contains(i) ? 0x20 : Int(h[i]) }
        return sum == stored
    }
}
