@testable import DetectiveCore
import XCTest

/// ZIP / CFB / BMFF inspectors on synthetic containers, including caps, cycles and the read budget.
final class ContainerTests: XCTestCase {
    let xml = ascii("<?xml version=\"1.0\"?><x/>")

    // MARK: ZIP

    func testPlainZip() {
        let r = classify(makeZip([("a.txt", ascii("hello")), ("dir/b.txt", ascii("world"))]))
        XCTAssertEqual(r.format, .zip)
        XCTAssertTrue(r.evidence.contains(.zipEntries(["a.txt", "dir/b.txt"])))
    }

    func testOOXMLByRootPrefix() {
        func ooxml(_ part: String) -> [UInt8] {
            makeZip([("[Content_Types].xml", xml), ("_rels/.rels", xml), (part, xml)])
        }
        XCTAssertEqual(classify(ooxml("word/document.xml")).format, .docx)
        XCTAssertEqual(classify(ooxml("xl/workbook.xml")).format, .xlsx)
        XCTAssertEqual(classify(ooxml("ppt/presentation.xml")).format, .pptx)
        // Embedded parts below another root do not count; only the root directory does.
        XCTAssertEqual(classify(ooxml("custom/word/document.xml")).format, .zipOther)
        // A docx with embedded workbook is still a docx.
        let docxWithEmbedding = makeZip([
            ("[Content_Types].xml", xml), ("word/document.xml", xml), ("word/embeddings/Microsoft_Excel.xlsx", xml),
        ])
        XCTAssertEqual(classify(docxWithEmbedding).format, .docx)
        // Content types without a known root → zip-other.
        XCTAssertEqual(classify(makeZip([("[Content_Types].xml", xml), ("visio/document.xml", xml)])).format, .zipOther)
        // word/ without [Content_Types].xml is just a ZIP.
        XCTAssertEqual(classify(makeZip([("word/document.xml", xml)])).format, .zip)
    }

    func testHWPXByStoredMimetype() {
        let hwpx = makeZip([("mimetype", ascii("application/hwp+zip")), ("Contents/section0.xml", xml)])
        XCTAssertEqual(classify(hwpx).format, .hwpx)
        let epub = makeZip([("mimetype", ascii("application/epub+zip")), ("META-INF/container.xml", xml)])
        XCTAssertEqual(classify(epub).format, .zip)
    }

    func testTruncatedZipIsZipOther() {
        let zip = makeZip([("a.txt", ascii("hello world"))])
        XCTAssertEqual(classify(Array(zip.prefix(30))).format, .zipOther)
    }

    func testEmptyZip() {
        XCTAssertEqual(classify(makeZip([])).format, .zip)
    }

    func test4096EntriesIsComplete() {
        let entries = (0 ..< 4096).map { (name: "f\($0)", data: [UInt8]()) }
        let r = classify(makeZip(entries))
        XCTAssertEqual(r.format, .zip)
        XCTAssertNil(r.failure)
    }

    func testEntryCapExceededIsIncomplete() {
        let entries = (0 ..< 4097).map { (name: "f\($0)", data: [UInt8]()) }
        let r = classify(makeZip(entries))
        XCTAssertNil(r.format)
        XCTAssertEqual(r.failure, .inspectionIncomplete)
        let result = detect(makeZip(entries), "big.docx")
        XCTAssertEqual(result.verdict, .unknown)
        XCTAssertEqual(result.rule, .v0)
    }

    /// Central directory larger than the remaining budget → inspection-incomplete, never a guess.
    func testBudgetExceeded() {
        let longName = String(repeating: "n", count: 200)
        let entries = (0 ..< 2000).map { (name: "\(longName)\($0)", data: [UInt8]()) } // ~0.5 MiB CD
        let zip = makeZip([("[Content_Types].xml", xml), ("word/document.xml", xml)] + entries)

        let small = BoundedReader(bytes: zip, budget: 200_000)
        let r = Classifier.classify(small)
        XCTAssertNil(r.format)
        XCTAssertEqual(r.failure, .inspectionIncomplete)
        XCTAssertLessThanOrEqual(small.bytesRead, 200_000)

        let full = BoundedReader(bytes: zip)
        XCTAssertEqual(Classifier.classify(full).format, .docx)
        XCTAssertLessThanOrEqual(full.bytesRead, BoundedReader.defaultBudget)

        let result = Detector(oracle: NoOpinionOracle(), readBudget: 200_000).detect(bytes: zip, fileName: "x.docx")
        XCTAssertEqual(result.verdict, .unknown)
        XCTAssertEqual(result.failure, .inspectionIncomplete)
    }

    func testBoundedReaderCountsOnlyReadBytes() throws {
        let reader = BoundedReader(bytes: [UInt8](repeating: 7, count: 10_000), budget: 1000)
        XCTAssertEqual(try reader.read(at: 9_000, count: 100).count, 100) // seek is free
        XCTAssertEqual(reader.bytesRead, 100)
        XCTAssertEqual(try reader.read(at: 9_990, count: 100).count, 10) // clamped at EOF
        XCTAssertEqual(reader.bytesRead, 110)
        XCTAssertEqual(try reader.read(at: 20_000, count: 10), [])
        XCTAssertThrowsError(try reader.read(at: 0, count: 2000)) { error in
            XCTAssertEqual(error as? BoundedReader.ReadError, .budgetExceeded)
        }
        XCTAssertEqual(reader.bytesRead, 110)
        // Head cache: repeated reads inside the head are not counted twice.
        let cached = BoundedReader(bytes: [UInt8](repeating: 1, count: 500), budget: 1000)
        _ = try cached.loadHead(400)
        _ = try cached.read(at: 10, count: 100)
        _ = try cached.read(at: 0, count: 400)
        XCTAssertEqual(cached.bytesRead, 400)
    }

    // MARK: CFB

    func testCFBStreams() {
        XCTAssertEqual(classify(makeCFB(["WordDocument", "1Table", "\u{5}SummaryInformation"])).format, .doc)
        XCTAssertEqual(classify(makeCFB(["Workbook"])).format, .xls)
        XCTAssertEqual(classify(makeCFB(["Book"])).format, .xls)
        XCTAssertEqual(classify(makeCFB(["PowerPoint Document", "Current User"])).format, .ppt)
        XCTAssertEqual(classify(makeCFB(["FileHeader", "DocInfo", "BodyText", "Section0"])).format, .hwp)
        XCTAssertEqual(classify(makeCFB(["FileHeader", "DocInfo"])).format, .cfbOther)
        XCTAssertEqual(classify(makeCFB(["EncryptionInfo", "EncryptedPackage", "\u{6}DataSpaces"])).format, .encryptedOOXML)
        XCTAssertEqual(classify(makeCFB(["__substg1.0_0037001F", "__properties_version1.0"])).format, .cfbOther)
        let r = classify(makeCFB(["WordDocument"]))
        XCTAssertTrue(r.evidence.contains(.cfbStreams(["WordDocument"])))
    }

    func testCFBManyDirectorySectors() {
        let names = (0 ..< 30).map { "Stream\($0)" } + ["Workbook"]
        XCTAssertEqual(classify(makeCFB(names)).format, .xls)
    }

    func testCFBDirectoryCycleTerminates() {
        let names = (0 ..< 10).map { "Stream\($0)" } + ["WordDocument"]
        XCTAssertEqual(classify(makeCFB(names, cycle: true)).format, .doc)
    }

    func testCFBOutOfRangeSectorsAreIgnored() {
        var cfb = makeCFB(["WordDocument"])
        // First directory sector far beyond EOF.
        cfb.replaceSubrange(48 ..< 52, with: le32(0x00FF_FFFF))
        XCTAssertEqual(classify(cfb).format, .cfbOther)
        // Invalid sector shift → header rejected.
        var badShift = makeCFB(["WordDocument"])
        badShift[30] = 7
        XCTAssertEqual(classify(badShift).format, .cfbOther)
        // Truncated right after the header.
        XCTAssertEqual(classify(Array(makeCFB(["WordDocument"]).prefix(600))).format, .cfbOther)
    }

    // MARK: ISO BMFF

    func testBMFFBrands() {
        XCTAssertEqual(classify(ftyp("heic", ["mif1", "heic"]) + box("meta", [])).format, .heic)
        XCTAssertEqual(classify(ftyp("mif1", ["mif1", "heic"]) + box("meta", [])).format, .heic)
        XCTAssertEqual(classify(ftyp("mif1", ["mif1", "miaf", "avif"]) + box("meta", [])).format, .avif)
        XCTAssertEqual(classify(ftyp("avif", ["mif1", "miaf"]) + box("meta", [])).format, .avif)
        XCTAssertEqual(classify(ftyp("mif1", ["mif1"]) + box("meta", [])).format, .bmffOther)
        XCTAssertEqual(classify(ftyp("qt  ", ["qt  "]) + box("mdat", [])).format, .mov)
        XCTAssertEqual(classify(ftyp("M4A ", ["M4A ", "isom"]) + box("mdat", [])).format, .m4a)
        XCTAssertEqual(classify(ftyp("3gp4", ["3gp4", "isom"]) + box("mdat", [])).format, .bmffOther)
        XCTAssertEqual(classify(ftyp("crx ", ["crx "]) + box("mdat", [])).format, .bmffOther)
    }

    /// Plan §4 near-miss "mif1 HEIC", covered synthetically on purpose: the corpus has no real
    /// encoder output with a `mif1` major brand, and byte-patching a real HEIC would present a
    /// synthetic file as real. Deviation from the corpus-only near-miss list (lead decision).
    func testMif1MajorHEIC() {
        let bytes = ftyp("mif1", ["mif1", "heic"]) + box("meta", [UInt8](repeating: 0, count: 32))
        XCTAssertEqual(classify(bytes).format, .heic)
        let r = detect(bytes, "photo.heic")
        XCTAssertEqual(r.actualFormat, .heic)
        XCTAssertEqual(r.verdict, .match)
        XCTAssertEqual(r.rule, .v2)
        XCTAssertTrue(r.evidence.contains(.bmffBrands(major: "mif1", compatible: ["mif1", "heic"], handler: nil)))
        XCTAssertEqual(detect(bytes, "photo.heif").verdict, .match)
    }

    func testMP4HandlerDistinguishesVideoAndAudioOnly() {
        let video = classify(ftyp("isom", ["isom", "mp41"]) + moov(handlers: ["vide", "soun"]) + box("mdat", [1, 2, 3]))
        XCTAssertEqual(video.format, .mp4)
        XCTAssertTrue(video.evidence.contains(.bmffBrands(major: "isom", compatible: ["isom", "mp41"], handler: "vide")))
        let audio = classify(ftyp("isom", ["isom"]) + box("mdat", [1, 2, 3]) + moov(handlers: ["soun"]))
        XCTAssertEqual(audio.format, .m4a)
        XCTAssertEqual(classify(ftyp("mp42", ["mp42"]) + moov(handlers: ["text"])).format, .mp4)
        // No moov (truncated): generic brand is not trusted, explicit video brand is.
        XCTAssertEqual(classify(ftyp("isom", ["isom"]) + box("mdat", [1, 2])).format, .bmffOther)
        XCTAssertEqual(classify(ftyp("M4V ", ["M4V "]) + box("mdat", [1, 2])).format, .mp4)
    }

    func testQuickTimeWithoutFtyp() {
        XCTAssertEqual(classify(box("wide", []) + box("mdat", [1, 2, 3]) + moov(handlers: ["vide"])).format, .mov)
        // Implausible size chain → not BMFF.
        XCTAssertNotEqual(classify(be32(0x7FFF_FFFF) + ascii("moov") + [UInt8](repeating: 0, count: 32)).format, .mov)
    }

    func testBMFFLargeSizeAndBadSizes() {
        let large = be32(1) + ascii("mdat") + [0, 0, 0, 0, 0, 0, 0, 24] + [UInt8](repeating: 0, count: 8)
        XCTAssertEqual(classify(ftyp("qt  ", []) + large).format, .mov)
        // Box size smaller than its header must not loop forever.
        let zeroSized = ftyp("isom", ["isom"]) + be32(4) + ascii("moov") + [UInt8](repeating: 0, count: 16)
        XCTAssertEqual(classify(zeroSized).format, .bmffOther)
    }
}
