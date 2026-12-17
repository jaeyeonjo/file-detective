import DetectiveCore
import Foundation
import XCTest

/// Fresh temporary directory removed at test teardown.
func makeTempDir(_ test: XCTestCase) throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("ScanKitTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    test.addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
    return dir
}

@discardableResult
func writeFile(_ dir: URL, _ relative: String, _ bytes: [UInt8]) throws -> URL {
    let url = dir.appendingPathComponent(relative)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(bytes).write(to: url)
    return url
}

let pngHeader: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D, 0x49, 0x48, 0x44, 0x52]
let pdfHeader: [UInt8] = Array("%PDF-1.4\n%âãÏÓ\n1 0 obj\n<< >>\nendobj\n".utf8)

func makeResult(_ name: String, _ verdict: Verdict, dir: String = "/tmp") -> InspectionResult {
    InspectionResult(
        path: "\(dir)/\(name)", fileName: name, declaredExtension: nil, claimedFormat: nil, actualFormat: nil,
        failure: nil, verdict: verdict, rule: .v8, reason: "", evidence: [], fileSize: nil, systemMIME: nil
    )
}

/// Minimal stored ZIP (local headers + central directory + EOCD), enough for the ZIP inspector.
func makeZip(_ entries: [(name: String, data: [UInt8])]) -> [UInt8] {
    func le16(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }
    func le32(_ v: UInt32) -> [UInt8] { (0 ..< 4).map { UInt8((v >> (8 * $0)) & 0xFF) } }
    var out: [UInt8] = []
    var central: [UInt8] = []
    for entry in entries {
        let offset = UInt32(out.count)
        let name = Array(entry.name.utf8)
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
