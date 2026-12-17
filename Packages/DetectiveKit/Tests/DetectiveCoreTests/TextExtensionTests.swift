import XCTest
@testable import DetectiveCore

/// Rule VT: text-family extensions (.md, .txt, .csv, ...) match text content and flag anything else.
final class TextExtensionTests: XCTestCase {
    func testTextContentMatchesEveryTextExtension() {
        for ext in FormatID.textExtensions {
            let d = decideVerdict(actual: .text, failure: nil, ext: ext)
            XCTAssertEqual(d.verdict, .match, ext)
            XCTAssertEqual(d.rule, .vt)
            XCTAssertEqual(d.claimed, .text)
            XCTAssertFalse(d.needsSecondOpinion)
        }
        XCTAssertEqual(decideVerdict(actual: .text, failure: nil, ext: "MD").verdict, .match)
    }

    func testBinaryContentWithTextExtensionIsMismatch() {
        let binary = FormatID.allCases.filter { ![.text, .encryptedOOXML, .drmWrapped].contains($0) }
        for a in binary {
            for ext in ["md", "txt", "csv", "json"] {
                let d = decideVerdict(actual: a, failure: nil, ext: ext)
                XCTAssertEqual(d.verdict, .mismatch, "\(a) .\(ext)")
                XCTAssertEqual(d.rule, .vt)
                XCTAssertTrue(d.needsSecondOpinion, "non-UTF text such as EUC-KR must get a second opinion")
            }
        }
        XCTAssertEqual(
            decideVerdict(actual: .png, failure: nil, ext: "md").reason, "표기 텍스트 (.md) → 실제 PNG"
        )
        XCTAssertEqual(
            decideVerdict(actual: .unidentified, failure: nil, ext: "txt").reason,
            "표기 텍스트 (.txt) → 실제 바이너리 (포맷 미상)"
        )
    }

    func testEncryptedAndFailuresStayUnknown() {
        XCTAssertEqual(decideVerdict(actual: .encryptedOOXML, failure: nil, ext: "md").rule, .v3)
        XCTAssertEqual(decideVerdict(actual: nil, failure: .empty, ext: "md").rule, .v0)
    }

    func testTextExtensionsDoNotOverlapOtherRegistries() {
        for ext in FormatID.textExtensions {
            XCTAssertNil(FormatID.guaranteedFormat(forExtension: ext), ext)
            XCTAssertNil(FormatFamily.family(forExtension: ext), ext)
        }
    }

    func testSystemMIMEForText() {
        XCTAssertTrue(FormatID.text.acceptsSystemMIME("text/plain"))
        XCTAssertTrue(FormatID.text.acceptsSystemMIME("text/csv"))
        XCTAssertTrue(FormatID.text.acceptsSystemMIME("application/json"))
        XCTAssertFalse(FormatID.text.acceptsSystemMIME("image/png"))
        XCTAssertFalse(FormatID.text.acceptsSystemMIME("application/octet-stream"))
        XCTAssertTrue(FormatID.png.acceptsSystemMIME("image/png"))
    }

    /// End to end: a PNG renamed to .md is caught; real Markdown and EUC-KR text are not flagged.
    func testDetectorOnRealFiles() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D, 0x49, 0x48, 0x44, 0x52]
        let fake = dir.appendingPathComponent("notes.md")
        try Data(png).write(to: fake)
        let md = dir.appendingPathComponent("README.md")
        try Data("# 제목\n\n본문입니다.\n".utf8).write(to: md)
        // "한글 문서입니다" in EUC-KR: not UTF-8, so the engine alone would call it binary.
        let eucKR: [UInt8] = [0xC7, 0xD1, 0xB1, 0xDB, 0x20, 0xB9, 0xAE, 0xBC, 0xAD, 0xC0, 0xD4, 0xB4, 0xCF, 0xB4, 0xD9, 0x0A]
        let legacy = dir.appendingPathComponent("legacy.txt")
        try Data(eucKR).write(to: legacy)

        let detector = Detector()
        let fakeResult = await detector.detect(url: fake)
        XCTAssertEqual(fakeResult.verdict, .mismatch)
        XCTAssertEqual(fakeResult.actualFormat, .png)

        let mdResult = await detector.detect(url: md)
        XCTAssertEqual(mdResult.verdict, .match)

        let legacyResult = await detector.detect(url: legacy)
        XCTAssertNotEqual(legacyResult.verdict, .mismatch, "system says \(legacyResult.systemMIME ?? "nil")")
    }
}
