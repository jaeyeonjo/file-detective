@testable import DetectiveCore
import Foundation
import XCTest

enum Fixtures {
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures")
    static let real = root.appendingPathComponent("real")
    static let nearmiss = root.appendingPathComponent("nearmiss")
    static let manifest = root.appendingPathComponent("manifest.json")
    static let expectedJSON = root.appendingPathComponent("expected.json")

    /// Formats whose real samples need manual collection (plan §5 step 8).
    static let pendingCollection: Set<FormatID> = [.hwp, .hwpx, .rar]

    /// Regular, non-hidden files under `dir` (recursive), sorted by path. README files excluded.
    static func files(in dir: URL) -> [URL] {
        guard let walker = FileManager.default.enumerator(
            at: dir, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]
        ) else { return [] }
        var out: [URL] = []
        for case let url as URL in walker {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            if url.lastPathComponent.lowercased().hasPrefix("readme") { continue }
            out.append(url)
        }
        return out.sorted { $0.path < $1.path }
    }

    /// Real corpus: `real/<FORMAT>/<file>` where FORMAT is the display name (e.g. PNG, 7Z).
    static func realCorpus() -> [(format: FormatID, url: URL)] {
        files(in: real).compactMap { url in
            let dir = url.deletingLastPathComponent().lastPathComponent.lowercased()
            guard let format = FormatID(rawValue: dir), format.isGuaranteed else { return nil }
            return (format, url)
        }
    }

    struct ManifestEntry: Decodable {
        var path: String
        var format: String
        var verdict: String
        var note: String?

        var formatID: FormatID? { FormatID(rawValue: format.lowercased()) }
        var verdictValue: Verdict? { Verdict(rawValue: verdict) }
    }

    static func manifestEntries() throws -> [ManifestEntry] {
        struct Manifest: Decodable { var fixtures: [ManifestEntry] }
        return try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: manifest)).fixtures
    }

    static func temporaryDirectory(_ name: String = #function) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fdetect-tests-\(name.filter(\.isLetter))-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

let testDetector = Detector(oracle: NoOpinionOracle())

func classify(_ bytes: [UInt8], budget: Int = BoundedReader.defaultBudget) -> Classification {
    Classifier.classify(BoundedReader(bytes: bytes, budget: budget))
}

func detect(_ bytes: [UInt8], _ name: String) -> InspectionResult {
    testDetector.detect(bytes: bytes, fileName: name)
}

// MARK: - Synthetic builders

func ascii(_ s: String) -> [UInt8] { Array(s.utf8) }

func le16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8 & 0xFF)] }
func le32(_ v: UInt32) -> [UInt8] { (0 ..< 4).map { UInt8(v >> (8 * UInt32($0)) & 0xFF) } }
func be32(_ v: UInt32) -> [UInt8] { (0 ..< 4).reversed().map { UInt8(v >> (8 * UInt32($0)) & 0xFF) } }

/// Stored ZIP with the given entries (CRCs are zero; the engine never checks them).
func makeZip(_ entries: [(name: String, data: [UInt8])]) -> [UInt8] {
    var out: [UInt8] = []
    var central: [UInt8] = []
    for entry in entries {
        let offset = UInt32(out.count)
        let name = ascii(entry.name)
        let size = UInt32(entry.data.count)
        out += [0x50, 0x4B, 0x03, 0x04] + le16(20) + le16(0) + le16(0) + le16(0) + le16(0)
            + le32(0) + le32(size) + le32(size) + le16(name.count) + le16(0) + name + entry.data
        central += [0x50, 0x4B, 0x01, 0x02] + le16(20) + le16(20) + le16(0) + le16(0) + le16(0) + le16(0)
            + le32(0) + le32(size) + le32(size) + le16(name.count) + le16(0) + le16(0) + le16(0) + le16(0)
            + le32(0) + le32(offset) + name
    }
    let cdOffset = UInt32(out.count)
    out += central
    out += [0x50, 0x4B, 0x05, 0x06] + le16(0) + le16(0) + le16(entries.count) + le16(entries.count)
        + le32(UInt32(central.count)) + le32(cdOffset) + le16(0)
    return out
}

/// Minimal CFB (v3, 512-byte sectors): sector 0 = FAT, sectors 1… = directory.
/// `names` are root-level streams; `embedded` adds root-level sub-storages with their own streams.
/// Siblings are linked as a right-only chain (a valid, degenerate red-black tree).
/// `cycle`: the last directory sector points back to the first (cycle guard test).
func makeCFB(_ names: [String], embedded: [(storage: String, names: [String])] = [], cycle: Bool = false) -> [UInt8] {
    let noStream: UInt32 = 0xFFFF_FFFF
    // (name, type, left, right, child)
    var entries: [(name: String, type: UInt8, left: UInt32, right: UInt32, child: UInt32)] = [
        ("Root Entry", 5, noStream, noStream, noStream),
    ]
    func chain(_ items: [(String, UInt8)]) -> UInt32 {
        guard !items.isEmpty else { return noStream }
        let first = entries.count
        for (k, item) in items.enumerated() {
            let right = k == items.count - 1 ? noStream : UInt32(first + k + 1)
            entries.append((item.0, item.1, noStream, right, noStream))
        }
        return UInt32(first)
    }
    let rootLevel = names.map { ($0, UInt8(2)) } + embedded.map { ($0.storage, UInt8(1)) }
    entries[0].child = chain(rootLevel)
    for (i, storage) in embedded.enumerated() {
        let did = 1 + names.count + i
        entries[did].child = chain(storage.names.map { ($0, UInt8(2)) })
    }
    let all = entries.map(\.name)
    let dirSectors = max(1, (all.count + 3) / 4)
    var header = [UInt8](repeating: 0, count: 512)
    func put(_ bytes: [UInt8], _ at: Int) { for (k, b) in bytes.enumerated() { header[at + k] = b } }
    put([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1], 0)
    put(le16(0x3E), 24); put(le16(3), 26); put(le16(0xFFFE), 28); put(le16(9), 30); put(le16(6), 32)
    put(le32(1), 44); put(le32(1), 48); put(le32(4096), 56); put(le32(0xFFFF_FFFE), 60)
    put(le32(0), 64); put(le32(0xFFFF_FFFE), 68); put(le32(0), 72)
    put(le32(0), 76)
    for i in 1 ..< 109 { put(le32(0xFFFF_FFFF), 76 + 4 * i) }

    var fat = [UInt8](repeating: 0xFF, count: 512)
    func fatSet(_ index: Int, _ value: UInt32) { for (k, b) in le32(value).enumerated() { fat[4 * index + k] = b } }
    fatSet(0, 0xFFFF_FFFD)
    for s in 1 ... dirSectors {
        fatSet(s, s == dirSectors ? (cycle ? 1 : 0xFFFF_FFFE) : UInt32(s + 1))
    }

    var dir: [UInt8] = []
    for (i, name) in all.enumerated() {
        var entry = [UInt8](repeating: 0, count: 128)
        let units = Array(name.utf16.prefix(31))
        for (k, u) in units.enumerated() { entry[2 * k] = UInt8(u & 0xFF); entry[2 * k + 1] = UInt8(u >> 8) }
        let nameLength = le16((units.count + 1) * 2)
        entry[64] = nameLength[0]; entry[65] = nameLength[1]
        entry[66] = entries[i].type
        for (k, b) in (le32(entries[i].left) + le32(entries[i].right) + le32(entries[i].child)).enumerated() {
            entry[68 + k] = b
        }
        dir += entry
    }
    dir += [UInt8](repeating: 0, count: dirSectors * 512 - dir.count)
    return header + fat + dir
}

func box(_ type: String, _ payload: [UInt8]) -> [UInt8] {
    be32(UInt32(8 + payload.count)) + ascii(type) + payload
}

func ftyp(_ major: String, _ compatible: [String]) -> [UInt8] {
    box("ftyp", ascii(major) + be32(0) + compatible.flatMap(ascii))
}

func moov(handlers: [String]) -> [UInt8] {
    box("moov", handlers.flatMap { h in
        box("trak", box("mdia", box("hdlr", [0, 0, 0, 0] + be32(0) + ascii(h) + [UInt8](repeating: 0, count: 12))))
    })
}

/// MPEG-1 Layer III, 128 kbps, 44.1 kHz frames (417 bytes each).
func mp3Frames(_ count: Int) -> [UInt8] {
    (0 ..< count).flatMap { _ in [0xFF, 0xFB, 0x90, 0x00] + [UInt8](repeating: 0x11, count: 413) }
}

/// ADTS AAC frames of `length` bytes each.
func adtsFrames(_ count: Int, length: Int = 200) -> [UInt8] {
    let header: [UInt8] = [
        0xFF, 0xF1, 0x50, 0x80 | UInt8(length >> 11 & 0x3), UInt8(length >> 3 & 0xFF), UInt8((length & 0x7) << 5 | 0x1F), 0xFC,
    ]
    return (0 ..< count).flatMap { _ in header + [UInt8](repeating: 0x22, count: length - 7) }
}

func id3Tag(payload: Int) -> [UInt8] {
    let size = [UInt8(payload >> 21 & 0x7F), UInt8(payload >> 14 & 0x7F), UInt8(payload >> 7 & 0x7F), UInt8(payload & 0x7F)]
    return ascii("ID3") + [3, 0, 0] + size + [UInt8](repeating: 0, count: payload)
}

func tarHeader(name: String, corruptChecksum: Bool = false) -> [UInt8] {
    var h = [UInt8](repeating: 0, count: 512)
    for (k, b) in ascii(name).enumerated() { h[k] = b }
    for (k, b) in ascii("0000644\0").enumerated() { h[100 + k] = b }
    for (k, b) in ascii("00000000000\0").enumerated() { h[124 + k] = b }
    h[156] = UInt8(ascii: "0")
    for (k, b) in ascii("ustar\0" + "00").enumerated() { h[257 + k] = b }
    for k in 148 ..< 156 { h[k] = 0x20 }
    var sum = h.reduce(0) { $0 + Int($1) }
    if corruptChecksum { sum += 1 }
    for (k, b) in ascii(String(format: "%06o\0 ", sum)).enumerated() { h[148 + k] = b }
    return h + [UInt8](repeating: 0, count: 1024)
}

/// Deterministic PRNG (SplitMix64) so fuzz runs are reproducible.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
