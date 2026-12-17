@testable import DetectiveCore
import XCTest

/// Text classification and AC-E4.
final class TextTests: XCTestCase {
    func testEncodings() {
        XCTAssertEqual(TextClassifier.classify(ascii("hello, world\n"), truncated: false), "ascii")
        XCTAssertEqual(TextClassifier.classify(Array("안녕하세요 파일 탐정\n".utf8), truncated: false), "utf-8")
        XCTAssertEqual(TextClassifier.classify([0xEF, 0xBB, 0xBF] + Array("한글".utf8), truncated: false), "utf-8-bom")
        let utf16le: [UInt8] = [0xFF, 0xFE] + "텍스트 abc".utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] }
        XCTAssertEqual(TextClassifier.classify(utf16le, truncated: false), "utf-16le")
        let utf16be: [UInt8] = [0xFE, 0xFF] + "text 🙂".utf16.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] }
        XCTAssertEqual(TextClassifier.classify(utf16be, truncated: false), "utf-16be")
    }

    func testRejectsBinary() {
        XCTAssertNil(TextClassifier.classify(ascii("abc") + [0x00] + ascii("def"), truncated: false))
        XCTAssertNil(TextClassifier.classify([0xC0, 0x80], truncated: false)) // overlong
        XCTAssertNil(TextClassifier.classify([0xED, 0xA0, 0x80], truncated: false)) // surrogate
        XCTAssertNil(TextClassifier.classify([0xFF, 0xFF, 0xFF], truncated: false))
        // Control characters at ≥ 1% are not text.
        let noisy = [UInt8](repeating: 0x61, count: 98) + [0x01, 0x02]
        XCTAssertNil(TextClassifier.classify(noisy, truncated: false))
        let quiet = [UInt8](repeating: 0x61, count: 999) + [0x01]
        XCTAssertEqual(TextClassifier.classify(quiet, truncated: false), "ascii")
    }

    func testTruncatedMultibyteAtSampleEnd() {
        let text = Array("가나다라".utf8)
        let cut = Array(text.dropLast(1))
        XCTAssertEqual(TextClassifier.classify(cut, truncated: true), "utf-8")
        XCTAssertNil(TextClassifier.classify(cut, truncated: false))
    }

    /// AC-E4 + VT: text files with a text extension → match; text named .png → mismatch "미상"-class.
    func testTextVerdicts() {
        for ext in ["txt", "csv", "json", "xml", "md", "svg"] {
            let r = detect(ascii("name,value\nfoo,1\n"), "sample.\(ext)")
            XCTAssertEqual(r.actualFormat, .text)
            XCTAssertEqual(r.verdict, .match, ext)
            XCTAssertEqual(r.rule, .vt, ext)
            XCTAssertTrue(r.evidence.contains(.text(encoding: "ascii")))
        }
        let disguised = detect(ascii("<html><body>hi</body></html>\n"), "photo.png")
        XCTAssertEqual(disguised.verdict, .mismatch)
        XCTAssertEqual(disguised.rule, .v7)
    }

    func testNearMissTextCorpus() async {
        let files = Fixtures.files(in: Fixtures.nearmiss.appendingPathComponent("text"))
        XCTAssertFalse(files.isEmpty, "nearmiss/text corpus missing")
        for url in files {
            let r = await testDetector.detect(url: url)
            if url.lastPathComponent == "png-as.md" {
                XCTAssertEqual(r.actualFormat, .png)
                XCTAssertEqual(r.verdict, .mismatch)
                XCTAssertEqual(r.rule, .vt)
                continue
            }
            XCTAssertEqual(r.actualFormat, .text, url.lastPathComponent)
            if FormatID.guaranteedFormat(forExtension: url.pathExtension) != nil {
                XCTAssertEqual(r.verdict, .mismatch, url.lastPathComponent)
            } else {
                XCTAssertEqual(r.verdict, .match, url.lastPathComponent)
            }
        }
    }
}
