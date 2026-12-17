@testable import DetectiveCore
import XCTest

/// AC-R3 / AC-R4: every result carries declared extension, actual format and ≥16 leading bytes.
final class EvidenceTests: XCTestCase {
    func assertLeadingBytes(_ r: InspectionResult, size: Int, file: StaticString = #filePath, line: UInt = #line) {
        guard case let .bytes(offset, data, highlight)? = r.evidence.first else {
            return XCTFail("first evidence is not .bytes for \(r.fileName)", file: file, line: line)
        }
        XCTAssertEqual(offset, 0, file: file, line: line)
        XCTAssertEqual(data.count, min(16, size), r.fileName, file: file, line: line)
        XCTAssertTrue(highlight.lowerBound >= 0 && highlight.upperBound <= data.count, r.fileName, file: file, line: line)
        XCTAssertEqual(r.leadingBytes, data, file: file, line: line)
    }

    func testSyntheticEvidence() {
        let png = detect([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + [UInt8](repeating: 0, count: 40), "a.gif")
        assertLeadingBytes(png, size: 48)
        XCTAssertEqual(png.evidence.first, .bytes(offset: 0, data: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + [UInt8](repeating: 0, count: 8), highlight: 0 ..< 8))

        let xml = ascii("<x/>")
        let docx = detect(makeZip([("[Content_Types].xml", xml), ("word/document.xml", xml)]), "a.docx")
        XCTAssertTrue(docx.evidence.contains { if case .zipEntries = $0 { true } else { false } })

        let doc = detect(makeCFB(["WordDocument"]), "a.doc")
        XCTAssertTrue(doc.evidence.contains(.cfbStreams(["WordDocument"])))

        let mp4 = detect(ftyp("isom", ["isom"]) + moov(handlers: ["vide"]), "a.mp4")
        XCTAssertTrue(mp4.evidence.contains(.bmffBrands(major: "isom", compatible: ["isom"], handler: "vide")))

        let text = detect(ascii("hi"), "a.txt")
        assertLeadingBytes(text, size: 2)
        XCTAssertTrue(text.evidence.contains(.text(encoding: "ascii")))

        let empty = detect([], "a.png")
        assertLeadingBytes(empty, size: 0)
        XCTAssertEqual(empty.failure, .empty)
    }

    func testResultFields() {
        let r = detect(ascii("GIF89a") + [UInt8](repeating: 0, count: 20), "Photo.PNG")
        XCTAssertEqual(r.fileName, "Photo.PNG")
        XCTAssertEqual(r.declaredExtension, "png")
        XCTAssertEqual(r.claimedFormat, .png)
        XCTAssertEqual(r.actualFormat, .gif)
        XCTAssertEqual(r.verdict, .mismatch)
        XCTAssertFalse(r.reason.isEmpty)
    }

    func testCodableRoundTrip() throws {
        let r = detect(ftyp("isom", ["isom"]) + moov(handlers: ["vide"]), "clip.mp4")
        let decoded = try JSONDecoder().decode(InspectionResult.self, from: JSONEncoder().encode(r))
        XCTAssertEqual(decoded, r)
    }

    func testUnreadableAndDirectory() async throws {
        let dir = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let missing = await testDetector.detect(url: dir.appendingPathComponent("missing.png"))
        XCTAssertEqual(missing.verdict, .unknown)
        XCTAssertEqual(missing.rule, .v0)
        assertLeadingBytes(missing, size: 0)
        let folder = await testDetector.detect(url: dir)
        XCTAssertEqual(folder.failure, .notRegularFile)
    }

    func testEveryCorpusFileHasEvidence() async {
        let files = Fixtures.files(in: Fixtures.real) + Fixtures.files(in: Fixtures.nearmiss)
        XCTAssertFalse(files.isEmpty, "corpus missing")
        for url in files {
            let r = await testDetector.detect(url: url)
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            assertLeadingBytes(r, size: size)
            XCTAssertEqual(r.fileName, url.lastPathComponent)
            XCTAssertEqual(r.path, url.path)
            XCTAssertEqual(r.declaredExtension ?? "", url.pathExtension.lowercased())
            XCTAssertNotNil(r.actualFormat, url.lastPathComponent)
            switch r.actualFormat {
            case .docx?, .xlsx?, .pptx?, .hwpx?, .zip?:
                XCTAssertTrue(r.evidence.contains { if case .zipEntries = $0 { true } else { false } }, url.lastPathComponent)
            case .doc?, .xls?, .ppt?, .hwp?:
                XCTAssertTrue(r.evidence.contains { if case .cfbStreams = $0 { true } else { false } }, url.lastPathComponent)
            case .heic?, .avif?, .mp4?, .m4a?:
                XCTAssertTrue(r.evidence.contains { if case .bmffBrands = $0 { true } else { false } }, url.lastPathComponent)
            case .webm?, .mkv?:
                XCTAssertTrue(r.evidence.contains { if case .ebmlDocType = $0 { true } else { false } }, url.lastPathComponent)
            case .text?:
                XCTAssertTrue(r.evidence.contains { if case .text = $0 { true } else { false } }, url.lastPathComponent)
            default:
                break
            }
        }
    }
}
