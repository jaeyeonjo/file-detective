import DetectiveCore
import Foundation
import ScanKit
import XCTest

final class HistoryStoreTests: XCTestCase {
    private func session(_ index: Int, names: [String] = ["a.png"], verdict: Verdict = .match) -> ScanSession {
        ScanSession(
            startedAt: Date(timeIntervalSince1970: 1_700_000_000 + Double(index)),
            results: names.map { makeResult($0, verdict) },
            truncated: false
        )
    }

    func testPersistAcrossInstances() async throws {
        let root = try makeTempDir(self)
        let s1 = session(1, names: ["one.png", "two.pdf"], verdict: .mismatch)
        let s2 = ScanSession(startedAt: Date(timeIntervalSince1970: 1_700_000_100), results: [makeResult("x.txt", .unknown)], truncated: true)
        do {
            let store = HistoryStore(root: root)
            try await store.save(s1)
            try await store.save(s2)
        }

        let reopened = HistoryStore(root: root)
        let list = try await reopened.list()
        XCTAssertEqual(list.map(\.id), [s2.id, s1.id], "newest first")
        XCTAssertEqual(list[1].mismatchCount, 2)
        XCTAssertEqual(list[1].totalCount, 2)
        XCTAssertTrue(list[0].truncated)
        let loaded = try await reopened.load(id: s1.id)
        XCTAssertEqual(loaded, s1)

        // Index is light: summaries only, no result records.
        let index = try String(contentsOf: root.appendingPathComponent("index.json"), encoding: .utf8)
        XCTAssertFalse(index.contains("one.png"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("sessions/\(s1.id.uuidString).json").path))
    }

    func testEviction() async throws {
        // 501st session evicts the oldest.
        let root = try makeTempDir(self)
        let store = HistoryStore(root: root)
        var saved: [ScanSession] = []
        for i in 0 ..< 501 {
            let s = session(i)
            saved.append(s)
            try await store.save(s)
        }
        let list = try await store.list()
        XCTAssertEqual(list.count, 500)
        XCTAssertFalse(list.contains { $0.id == saved[0].id })
        XCTAssertEqual(list.last?.id, saved[1].id)
        XCTAssertEqual(list.first?.id, saved[500].id)
        let oldest = try await store.load(id: saved[0].id)
        XCTAssertNil(oldest)
        let files = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("sessions").path)
        XCTAssertEqual(files.count, 500)
        XCTAssertEqual(HistoryStore.defaultMaxSessions, 500)
        XCTAssertEqual(HistoryStore.defaultMaxBytes, 100 * 1024 * 1024)

        // Injected small byte cap (index included) evicts oldest until under.
        let capRoot = try makeTempDir(self)
        let names = (0 ..< 20).map { "file-\($0)-with-a-reasonably-long-name.png" }
        let one = try JSONEncoder().encode(session(0, names: names)).count
        let cap = Int64(one * 3)
        let capped = HistoryStore(root: capRoot, maxBytes: cap)
        var cappedSaved: [ScanSession] = []
        for i in 0 ..< 6 {
            let s = session(i, names: names)
            cappedSaved.append(s)
            try await capped.save(s)
        }
        let kept = try await capped.list()
        XCTAssertGreaterThanOrEqual(kept.count, 1)
        XCTAssertLessThan(kept.count, 3)
        XCTAssertEqual(kept.first?.id, cappedSaved[5].id, "newest kept")
        XCTAssertEqual(kept.map(\.id), cappedSaved.suffix(kept.count).reversed().map(\.id), "oldest evicted first")
        XCTAssertLessThanOrEqual(try directorySize(capRoot), cap)
    }

    func testNoFileContent() async throws {
        let dir = try makeTempDir(self)
        let marker = "SECRET-MARKER-\(UUID().uuidString)"
        // Marker sits well past byte 16 in both a text file and a PNG-headed file.
        let text = try writeFile(dir, "notes.txt", Array(("0123456789abcdefghij " + marker + "\n").utf8))
        let png = try writeFile(dir, "image.png", pngHeader + [UInt8](repeating: 0x20, count: 32) + Array(marker.utf8))
        // Archive entry names are file content too: only distinguishing standard names may persist.
        let docx = try writeFile(dir, "report.docx", makeZip([
            (name: "[Content_Types].xml", data: Array("<Types/>".utf8)),
            (name: "word/document.xml", data: Array("<w/>".utf8)),
            (name: "word/media/\(marker).png", data: [1, 2, 3]),
            (name: "\(marker)/notes.txt", data: [4]),
        ]))
        let session = await ScanRunner(detector: Detector(oracle: NoOpinionOracle())).run([text, png, docx])
        XCTAssertEqual(session.results.count, 3)
        let docxResult = try XCTUnwrap(session.results.first { $0.fileName == "report.docx" })
        XCTAssertEqual(docxResult.actualFormat, .docx)
        XCTAssertTrue(docxResult.evidence.contains { item in
            if case let .zipEntries(names) = item { return names.contains { $0.contains(marker) } }
            return false
        }, "precondition: the engine reports the marker entry name")

        // Inject an out-of-whitelist evidence item to prove it is stripped on save.
        var tampered = session
        tampered.results[0].evidence.append(.bytes(offset: 40, data: Array(marker.utf8), highlight: 0 ..< 4))
        tampered.results[0].evidence.append(.bytes(offset: 0, data: Array(("0123456789abcdef" + marker).utf8), highlight: 0 ..< 64))

        let root = dir.appendingPathComponent("history")
        let store = HistoryStore(root: root)
        try await store.save(tampered)

        let jsonFiles = try [root.appendingPathComponent("index.json")]
            + FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("sessions"), includingPropertiesForKeys: nil)
        var checked = 0
        for url in jsonFiles where url.pathExtension == "json" {
            let data = try Data(contentsOf: url)
            XCTAssertNil(data.range(of: Data(marker.utf8)), "file content leaked into \(url.lastPathComponent)")
            checked += 1
        }
        XCTAssertEqual(checked, 2, "session file + index.json")

        let loaded = try await store.load(id: session.id)
        let storedDocx = try XCTUnwrap(loaded?.results.first { $0.fileName == "report.docx" })
        XCTAssertTrue(storedDocx.evidence.contains(.zipEntries(["[Content_Types].xml", "word/"])), "\(storedDocx.evidence)")
        for result in try XCTUnwrap(loaded).results {
            for item in result.evidence {
                if case let .bytes(offset, data, highlight) = item {
                    XCTAssertEqual(offset, 0)
                    XCTAssertLessThanOrEqual(data.count, 16)
                    XCTAssertLessThanOrEqual(highlight.upperBound, data.count)
                }
            }
            XCTAssertFalse(result.leadingBytes.isEmpty)
        }
    }

    func testReloadAndClear() async throws {
        let root = try makeTempDir(self)
        let store = HistoryStore(root: root)
        let a = session(1, names: ["Report.PDF", "photo.png"], verdict: .mismatch)
        let b = session(2, names: ["report-final.docx"])
        let c = session(3, names: ["music.mp3"])
        for s in [a, b, c] { try await store.save(s) }

        let reloaded = try await store.load(id: b.id)
        XCTAssertEqual(reloaded?.results.map(\.fileName), ["report-final.docx"])

        let hits = try await store.search(fileName: "report")
        XCTAssertEqual(hits.map(\.summary.id), [b.id, a.id])
        XCTAssertEqual(hits.last?.matches.map(\.fileName), ["Report.PDF"])
        let none = try await store.search(fileName: "nothing-here")
        XCTAssertTrue(none.isEmpty)

        try await store.clearAll()
        let afterClear = try await store.list()
        XCTAssertEqual(afterClear.count, 0)
        let gone = try await store.load(id: a.id)
        XCTAssertNil(gone)
        let afterReopen = try await HistoryStore(root: root).list()
        XCTAssertEqual(afterReopen.count, 0)

        // Store keeps working after a clear.
        try await store.save(c)
        let relisted = try await store.list()
        XCTAssertEqual(relisted.map(\.id), [c.id])
    }

    func testSanitizedContainerNames() {
        XCTAssertEqual(
            HistoryStore.distinguishingZipEntries([
                "mimetype", "Contents/section0.xml", "Contents/header.xml", "META-INF/manifest.xml",
                "Preview/secret.png", "xl/workbook.xml", "private name.txt",
            ]),
            ["mimetype", "Contents/", "META-INF/manifest.xml", "xl/"]
        )
    }

    func testIndexWriteFailureLeavesNoOrphan() async throws {
        let root = try makeTempDir(self)
        let store = HistoryStore(root: root)
        let first = session(1)
        try await store.save(first)

        // A directory where index.json should go makes the atomic index write fail.
        let indexURL = root.appendingPathComponent("index.json")
        try FileManager.default.removeItem(at: indexURL)
        try FileManager.default.createDirectory(at: indexURL, withIntermediateDirectories: false)

        let second = session(2)
        do {
            try await store.save(second)
            XCTFail("save should fail when the index cannot be written")
        } catch {}

        let files = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("sessions").path)
        XCTAssertEqual(files, ["\(first.id.uuidString).json"], "orphan session file left behind")
        let listed = try await store.list()
        XCTAssertEqual(listed.map(\.id), [first.id], "cache must match disk")
    }

    func testRebuildsMissingIndex() async throws {
        let root = try makeTempDir(self)
        let s = session(1)
        try await HistoryStore(root: root).save(s)
        try FileManager.default.removeItem(at: root.appendingPathComponent("index.json"))
        let list = try await HistoryStore(root: root).list()
        XCTAssertEqual(list.map(\.id), [s.id])
    }

    private func directorySize(_ url: URL) throws -> Int64 {
        var total: Int64 = 0
        let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])!
        for case let f as URL in e {
            let v = try f.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if v.isRegularFile == true { total += Int64(v.fileSize ?? 0) }
        }
        return total
    }
}
