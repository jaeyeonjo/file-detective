import DetectiveCore
import ScanKit
import XCTest

final class EvidenceExplanationTests: XCTestCase {
    private let zipHead: [UInt8] = [0x50, 0x4B, 0x03, 0x04, 0x14, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    private let cfbHead: [UInt8] = [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1, 0, 0, 0, 0, 0, 0, 0, 0]
    private let movHead: [UInt8] = [0, 0, 0, 0x14] + Array("ftypqt  ".utf8) + [0, 0, 0, 0]
    private let wavHead: [UInt8] = Array("RIFF".utf8) + [0x24, 0, 0, 0] + Array("WAVEfmt ".utf8)
    private let ebmlHead: [UInt8] = [0x1A, 0x45, 0xDF, 0xA3, 0x9F, 0x42, 0x86, 0x81, 1, 0x42, 0xF7, 0x81, 1, 0x42, 0xF2, 0x81]
    private let gifHead: [UInt8] = Array("GIF89a".utf8) + [1, 0, 1, 0, 0, 0, 0, 0, 0, 0]

    private func result(
        claimed: FormatID, actual: FormatID, verdict: Verdict = .mismatch,
        head: [UInt8], highlight: Range<Int>, extra: [Evidence] = []
    ) -> InspectionResult {
        InspectionResult(
            path: "/tmp/f", fileName: "f", declaredExtension: claimed.aliases.first, claimedFormat: claimed,
            actualFormat: actual, failure: nil, verdict: verdict, rule: .v6, reason: "",
            evidence: [.bytes(offset: 0, data: head, highlight: highlight)] + extra, fileSize: 100, systemMIME: nil
        )
    }

    private func text(_ r: InspectionResult) -> String { EvidenceExplanation.sentences(for: r).joined(separator: " ") }

    func testXLSXAsDOCX() {
        let r = result(claimed: .docx, actual: .xlsx, head: zipHead, highlight: 0 ..< 4,
                       extra: [.zipEntries(["[Content_Types].xml", "_rels/.rels", "xl/workbook.xml"])])
        let t = text(r)
        XCTAssertTrue(t.contains("강조한 바이트(50 4B 03 04)는 ZIP 컨테이너 공통 시그니처입니다."), t)
        XCTAssertTrue(t.contains("DOCX와 XLSX는 같은 ZIP 컨테이너라 앞 바이트로는 구분되지 않습니다."), t)
        XCTAssertTrue(t.contains("ZIP 엔트리 xl/"), t)
        XCTAssertFalse(t.contains("XLSX 시그니처"), t)
        XCTAssertFalse(t.contains("시작해야"), t)
    }

    func testZipOtherAsDOCX() {
        let r = result(claimed: .docx, actual: .zipOther, verdict: .mismatch, head: zipHead, highlight: 0 ..< 4,
                       extra: [.zipEntries(["[Content_Types].xml", "data/a.bin"])])
        let t = text(r)
        XCTAssertTrue(t.contains("ZIP 컨테이너 공통 시그니처"), t)
        XCTAssertTrue(t.contains("같은 ZIP 컨테이너라"), t)
        XCTAssertTrue(t.contains("word/, xl/, ppt/, Contents/ 폴더 없음"), t)
        XCTAssertFalse(t.contains("시작해야"), t)
    }

    func testWAVAsAVI() {
        let r = result(claimed: .avi, actual: .wav, head: wavHead, highlight: 0 ..< 12)
        let t = text(r)
        XCTAssertTrue(t.contains("RIFF 컨테이너 공통 시그니처"), t)
        XCTAssertTrue(t.contains("AVI와 WAV는 같은 RIFF 컨테이너라"), t)
        XCTAssertTrue(t.contains("RIFF 형식 코드 WAVE"), t)
        XCTAssertFalse(t.contains("시작해야"), t)
    }

    func testMOVAsMP4() {
        let r = result(claimed: .mp4, actual: .mov, head: movHead, highlight: 4 ..< 8,
                       extra: [.bmffBrands(major: "qt  ", compatible: ["qt  "], handler: "vide")])
        let t = text(r)
        XCTAssertTrue(t.contains("강조한 바이트(66 74 79 70)는 ISO BMFF 컨테이너 공통 시그니처입니다."), t)
        XCTAssertTrue(t.contains("MP4와 MOV는 같은 ISO BMFF 컨테이너라"), t)
        XCTAssertTrue(t.contains("ftyp brand qt  , hdlr vide"), t)
        XCTAssertFalse(t.contains("있어야"), t)
    }

    func testDOCAsXLS() {
        let r = result(claimed: .xls, actual: .doc, head: cfbHead, highlight: 0 ..< 8,
                       extra: [.cfbStreams(["Root Entry", "WordDocument", "1Table", "\u{5}SummaryInformation"])])
        let t = text(r)
        XCTAssertTrue(t.contains("CFB 컨테이너 공통 시그니처"), t)
        XCTAssertTrue(t.contains("XLS와 DOC는 같은 CFB 컨테이너라"), t)
        XCTAssertTrue(t.contains("CFB 스트림 WordDocument"), t)
        XCTAssertFalse(t.contains("시작해야"), t)
    }

    func testWebMAsMKVIsNotAMismatchText() {
        let r = result(claimed: .mkv, actual: .webm, verdict: .unknown, head: ebmlHead, highlight: 0 ..< 4,
                       extra: [.ebmlDocType("webm")])
        let t = text(r)
        XCTAssertTrue(t.contains("EBML 컨테이너 공통 시그니처"), t)
        XCTAssertFalse(t.contains("라면"), t)
        XCTAssertFalse(t.contains("시작해야"), t)
        XCTAssertFalse(t.contains("구분되지 않습니다"), t)
        XCTAssertFalse(t.contains("판정했습니다"), t)
    }

    func testGIFAsPNGKeepsClassicForm() {
        let r = result(claimed: .png, actual: .gif, head: gifHead, highlight: 0 ..< 6)
        XCTAssertEqual(EvidenceExplanation.sentences(for: r), [
            "강조한 바이트(47 49 46 38 39 61)는 GIF 시그니처입니다.",
            "PNG라면 89 50 4E 47로 시작해야 합니다.",
        ])
    }

    func testNonContainerClaimAgainstContainerContent() {
        // PNG content claimed as DOCX: different groups, so the classic form applies.
        let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0x0D, 0x49, 0x48, 0x44, 0x52]
        let t = text(result(claimed: .docx, actual: .png, head: png, highlight: 0 ..< 8))
        XCTAssertTrue(t.contains("PNG 시그니처"), t)
        XCTAssertTrue(t.contains("DOCX라면 50 4B 03 04로 시작해야 합니다."), t)
    }

    func testGroupsAreByMembership() {
        let groups: [EvidenceExplanation.ContainerGroup: Set<FormatID>] = [
            .zip: [.zip, .docx, .xlsx, .pptx, .hwpx, .zipOther],
            .cfb: [.doc, .xls, .ppt, .hwp, .cfbOther, .encryptedOOXML],
            .bmff: [.mp4, .mov, .m4a, .heic, .avif, .bmffOther],
            .riff: [.avi, .wav, .webp],
            .ebml: [.webm, .mkv],
        ]
        for format in FormatID.allCases {
            let expected = groups.first { $0.value.contains(format) }?.key
            XCTAssertEqual(EvidenceExplanation.ContainerGroup.of(format), expected, format.rawValue)
        }
    }
}
