@testable import DetectiveCore
import Foundation
import XCTest

/// Regression tests for the team-verify code review (.omc/logs/team-review.md): C1, H1–H3, M1, M2, L4.
final class ReviewFixTests: XCTestCase {
    // MARK: C1 — EBML header shorter than its first element must not trap

    func testEBMLElementOverrunningHeaderDoesNotTrap() {
        // Header size 1, but the first element (DocType, 4 bytes) extends past it: dataStart > end.
        let bytes: [UInt8] = [0x1A, 0x45, 0xDF, 0xA3, 0x81, 0x42, 0x82, 0x84] + ascii("webm")
        XCTAssertEqual(bytes.count, 12)
        let r = detect(bytes + [0x00], "bad.mkv")
        XCTAssertEqual(r.actualFormat, .unidentified)
        XCTAssertEqual(r.verdict, .mismatch)
        XCTAssertEqual(r.rule, .v7)
    }

    func testEBMLMagicWithRandomTailsNeverTraps() {
        var rng = SeededGenerator(state: 0xEB31)
        var outcomes = Set<FormatID>()
        for length in 0 ... 64 {
            for _ in 0 ..< 40 {
                let tail = (0 ..< length).map { _ in UInt8.random(in: 0 ... 255, using: &rng) }
                let c = classify([0x1A, 0x45, 0xDF, 0xA3] + tail)
                XCTAssertNotNil(c.format)
                if let f = c.format { outcomes.insert(f) }
            }
        }
        XCTAssertTrue(outcomes.isSubset(of: [.webm, .mkv, .unidentified]), "\(outcomes)")
    }

    /// Every prefix length 0…64 of every corpus file (real + near-miss) goes through the full
    /// pipeline without trapping and yields a classification or a failure.
    func testEveryCorpusPrefixUpTo64Bytes() throws {
        let files = Fixtures.files(in: Fixtures.real) + Fixtures.files(in: Fixtures.nearmiss)
        XCTAssertGreaterThan(files.count, 30, "corpus missing")
        var runs = 0
        for url in files {
            let bytes = try [UInt8](Data(contentsOf: url))
            for length in 0 ... 64 {
                let r = detect(Array(bytes.prefix(length)), url.lastPathComponent)
                XCTAssertTrue(r.actualFormat != nil || r.failure != nil, "\(url.lastPathComponent) @\(length)")
                if length == 0 { XCTAssertEqual(r.failure, .empty) }
                runs += 1
            }
        }
        print("ReviewFixTests: \(runs) prefixes")
    }

    // MARK: H1 — a ZIP without an identifiable subformat named .zip is a ZIP

    func testZipOtherNamedZipIsMatch() {
        let d = decideVerdict(actual: .zipOther, failure: nil, ext: "zip")
        XCTAssertEqual(d.verdict, .match)
        XCTAssertEqual(d.rule, .v2)
        XCTAssertEqual(d.claimed, .zip)

        // Truncated download: local header only, no central directory.
        let truncated = Array(makeZip([("a.txt", ascii("hello"))]).prefix(30))
        let r1 = detect(truncated, "download.zip")
        XCTAssertEqual(r1.actualFormat, .zipOther)
        XCTAssertEqual(r1.verdict, .match)

        // Non-Office OPC package (XPS/NuGet style) saved as .zip.
        let opc = makeZip([("[Content_Types].xml", ascii("<Types/>")), ("Documents/1/FixedDoc.fdoc", ascii("x"))])
        let r2 = detect(opc, "package.zip")
        XCTAssertEqual(r2.actualFormat, .zipOther)
        XCTAssertEqual(r2.verdict, .match)

        // Subformat extensions keep V5, and other containers have no plain alias (unchanged).
        XCTAssertEqual(detect(opc, "package.docx").rule, .v5)
        XCTAssertEqual(decideVerdict(actual: .cfbOther, failure: nil, ext: "doc").verdict, .mismatch)
        XCTAssertEqual(decideVerdict(actual: .bmffOther, failure: nil, ext: "mp4").verdict, .mismatch)
        XCTAssertEqual(decideVerdict(actual: .zipOther, failure: nil, ext: "png").verdict, .mismatch)
    }

    // MARK: H2 — only root-storage children identify a CFB document

    func testXLSWithEmbeddedWordObjectIsXLS() {
        let bytes = makeCFB(
            ["Workbook", "\u{5}SummaryInformation"],
            embedded: [("MBD0001A2B3", ["WordDocument", "1Table", "\u{1}CompObj"])]
        )
        let c = classify(bytes)
        XCTAssertEqual(c.format, .xls)
        // Evidence still lists every directory name, including the embedded ones.
        guard case let .cfbStreams(names)? = c.evidence.first(where: { if case .cfbStreams = $0 { true } else { false } }) else {
            return XCTFail("no CFB evidence")
        }
        XCTAssertTrue(names.contains("WordDocument"))
        XCTAssertTrue(names.contains("Workbook"))
        XCTAssertFalse(names.contains("Root Entry"))
        XCTAssertEqual(detect(bytes, "report.xls").verdict, .match)
    }

    func testDOCWithEmbeddedWorkbookIsDOC() {
        let bytes = makeCFB(["WordDocument", "1Table"], embedded: [("ObjectPool", ["Workbook"])])
        XCTAssertEqual(classify(bytes).format, .doc)
    }

    func testOnlyEmbeddedDocumentStreamsIsCFBOther() {
        let bytes = makeCFB(["\u{5}SummaryInformation"], embedded: [("MBD0001", ["WordDocument"])])
        XCTAssertEqual(classify(bytes).format, .cfbOther)
    }

    // MARK: H3 — checksum-validated TAR wins over MPEG audio sync scanning

    func testTarContainingMP3IsTar() {
        let header = Array(tarHeader(name: "song.mp3").prefix(512))
        let tar = header + mp3Frames(8) + [UInt8](repeating: 0, count: 1024)
        let r = detect(tar, "music.tar")
        XCTAssertEqual(r.actualFormat, .tar)
        XCTAssertEqual(r.verdict, .match)
        // The same frames without the TAR header are still MP3.
        XCTAssertEqual(classify(mp3Frames(8)).format, .mp3)
    }

    // MARK: M1 — 3GPP major brand with ISO/MP4 compatibles

    func test3GPMajorWithISOMCompatibleIsMP4() {
        let video = ftyp("3gp4", ["3gp4", "isom"]) + moov(handlers: ["vide", "soun"]) + box("mdat", [])
        let r = detect(video, "android.mp4")
        XCTAssertEqual(r.actualFormat, .mp4)
        XCTAssertEqual(r.verdict, .match)
        XCTAssertEqual(detect(video, "android.3gp").verdict, .unknown) // V4 family

        let audio = ftyp("3gp5", ["3gp5", "mp42"]) + moov(handlers: ["soun"]) + box("mdat", [])
        let a = detect(audio, "voice.mp4")
        XCTAssertEqual(a.actualFormat, .m4a)
        XCTAssertEqual(a.verdict, .match) // V6a

        // No MP4 compatible brand: still not trusted as MP4.
        XCTAssertEqual(classify(ftyp("3gp4", ["3gp4", "3gp5"]) + moov(handlers: ["vide"])).format, .bmffOther)
    }

    func testMP4MIMESetIncludes3GPPAndM4V() {
        for mime in ["video/3gpp", "video/3gpp2", "video/x-m4v", "audio/mp4", "audio/x-m4a"] {
            XCTAssertTrue(FormatID.mp4.mimeTypes.contains(mime), mime)
        }
        XCTAssertTrue(FormatID.m4a.mimeTypes.isSuperset(of: ["audio/x-m4a", "audio/mp4"]))
    }

    func testSecondOpinion3GPPDowngradesBMFFOtherNamedMP4() async throws {
        struct Oracle: FileOracle { func mimeType(for url: URL) async -> String? { "video/3gpp" } }
        let dir = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("clip.mp4")
        try Data(ftyp("3gp4", ["3gp4"]) + box("mdat", [0, 0, 0, 0])).write(to: url)
        let r = await Detector(oracle: Oracle()).detect(url: url)
        XCTAssertEqual(r.actualFormat, .bmffOther)
        XCTAssertEqual(r.verdict, .unknown)
        XCTAssertEqual(r.rule, .secondOpinion)
    }

    // MARK: M2 — SystemFileOracle timeout / cancellation never reads a running process's status

    func makeSlowExecutable(in dir: URL) throws -> String {
        let script = dir.appendingPathComponent("slow-file.sh")
        try "#!/bin/sh\nsleep 3\necho image/gif\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return script.path
    }

    func testOracleTimeoutReturnsNil() async throws {
        let dir = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let oracle = SystemFileOracle(executable: try makeSlowExecutable(in: dir), timeout: .milliseconds(100))
        let start = ContinuousClock.now
        let mime = await oracle.mimeType(for: dir)
        XCTAssertNil(mime)
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(2))
    }

    func testOracleCancellationReturnsNilWithoutCrash() async throws {
        let dir = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let oracle = SystemFileOracle(executable: try makeSlowExecutable(in: dir), timeout: .seconds(30))
        for _ in 0 ..< 5 {
            let start = ContinuousClock.now
            let task = Task { await oracle.mimeType(for: dir) }
            try await Task.sleep(for: .milliseconds(50))
            task.cancel()
            let mime = await task.value
            XCTAssertNil(mime)
            XCTAssertLessThan(ContinuousClock.now - start, .seconds(2))
        }
        // Cancelled before it starts: also nil.
        let task = Task { await oracle.mimeType(for: dir) }
        task.cancel()
        let mime = await task.value
        XCTAssertNil(mime)
    }

    // MARK: L4 — whitespace around the extension

    func testTrailingWhitespaceInExtensionIsTrimmed() {
        XCTAssertEqual(Detector.declaredExtension(of: URL(fileURLWithPath: "invoice.pdf ")), "pdf")
        XCTAssertEqual(Detector.declaredExtension(of: URL(fileURLWithPath: "invoice.PDF\t")), "pdf")
        XCTAssertNil(Detector.declaredExtension(of: URL(fileURLWithPath: "README")))
        let png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + [UInt8](repeating: 0, count: 32)
        let disguised = detect(png, "invoice.pdf ")
        XCTAssertEqual(disguised.declaredExtension, "pdf")
        XCTAssertEqual(disguised.verdict, .mismatch)
        XCTAssertEqual(disguised.rule, .v6)
        XCTAssertEqual(detect(ascii("%PDF-1.7\n") + [UInt8](repeating: 0x20, count: 32), "real.pdf ").verdict, .match)
    }
}
