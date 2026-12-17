@testable import DetectiveCore
import Foundation
import XCTest

/// Differential test: engine classification vs `/usr/bin/file -b --mime-type` over the corpus.
/// Prints every difference; fails only on differences outside the documented list below.
final class OracleDiffTests: XCTestCase {
    /// Known, accepted differences ("<engine format>|<file MIME>") for file 5.41 on macOS.
    /// Observed on the current corpus; add entries only after seeing them.
    static let expectedDifferences: [String: String] = [
        "docx|application/octet-stream": "file 5.41 reports the LibreOffice-written DOCX as octet-stream",
        "mp3|application/octet-stream": "file gives up on ID3 tags larger than its read window (album art)",
        "m4a|video/mp4": "audio-only MP4 with isom brand: file reports by brand, engine by hdlr",
        "zip|application/epub+zip": "derived ZIP format (family extension)",
        "zip|application/vnd.oasis.opendocument.text": "derived ZIP format (family extension)",
        "zip|application/vnd.oasis.opendocument.spreadsheet": "derived ZIP format (family extension)",
        "zip|application/vnd.oasis.opendocument.presentation": "derived ZIP format (family extension)",
        "mpeg-ts|application/octet-stream": "file 5.41 does not report MPEG-TS for this stream",
    ]

    func agrees(_ format: FormatID, _ mime: String) -> Bool {
        if format.mimeTypes.contains(mime) { return true }
        if format == .text {
            return mime.hasPrefix("text/") || ["application/json", "image/svg+xml", "application/xml"].contains(mime)
        }
        return false
    }

    func testEngineVersusSystemFile() async throws {
        let oracle = SystemFileOracle(timeout: .seconds(5))
        let files = Fixtures.files(in: Fixtures.real) + Fixtures.files(in: Fixtures.nearmiss)
        XCTAssertFalse(files.isEmpty, "corpus missing")
        var differences: [String] = []
        var unexpected: [String] = []
        for url in files {
            let r = await testDetector.detect(url: url)
            guard let format = r.actualFormat else { continue }
            guard let mime = await oracle.mimeType(for: url) else {
                unexpected.append("\(url.lastPathComponent): /usr/bin/file gave no answer")
                continue
            }
            guard !agrees(format, mime) else { continue }
            let key = "\(format.rawValue)|\(mime)"
            let line = "\(url.path.replacingOccurrences(of: Fixtures.root.path + "/", with: "")): engine=\(format.rawValue) file=\(mime)"
            if let why = Self.expectedDifferences[key] {
                differences.append("\(line)  [expected: \(why)]")
            } else {
                unexpected.append(line)
            }
        }
        print("OracleDiffTests: \(differences.count) expected difference(s)")
        differences.forEach { print("  \($0)") }
        XCTAssertTrue(unexpected.isEmpty, "unexpected engine/file differences:\n" + unexpected.joined(separator: "\n"))
    }
}
