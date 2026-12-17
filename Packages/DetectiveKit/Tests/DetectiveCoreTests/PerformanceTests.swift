@testable import DetectiveCore
import Foundation
import XCTest

/// AC-U4: wall-clock p95 < 1.0 s per file (20 runs each) and ≤ 1 MiB read per file,
/// including a 1 GiB sparse file, a > 1 MiB album-art MP3 and a 4,096-entry ZIP.
final class PerformanceTests: XCTestCase {
    static let runs = 20
    static let p95Limit: Duration = .seconds(1)

    func p95(_ url: URL) async -> Duration {
        let clock = ContinuousClock()
        var samples: [Duration] = []
        for _ in 0 ..< Self.runs {
            let start = clock.now
            _ = await testDetector.detect(url: url)
            samples.append(clock.now - start)
        }
        samples.sort()
        return samples[Int((Double(samples.count) * 0.95).rounded(.up)) - 1]
    }

    func bytesRead(_ url: URL) throws -> Int {
        let reader = try BoundedReader(url: url)
        _ = Classifier.classify(reader)
        return reader.bytesRead
    }

    func assertFast(_ url: URL, expect format: FormatID?, file: StaticString = #filePath, line: UInt = #line) async throws {
        let p = await p95(url)
        let read = try bytesRead(url)
        print("PerformanceTests: \(url.lastPathComponent) p95=\(p) read=\(read)B")
        XCTAssertLessThan(p, Self.p95Limit, url.lastPathComponent, file: file, line: line)
        XCTAssertLessThanOrEqual(read, BoundedReader.defaultBudget, url.lastPathComponent, file: file, line: line)
        if let format {
            let r = await testDetector.detect(url: url)
            XCTAssertEqual(r.actualFormat, format, url.lastPathComponent, file: file, line: line)
        }
    }

    func testOneGiBSparseFile() async throws {
        let dir = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("huge.bin")
        FileManager.default.createFile(atPath: url.path, contents: Data("GIF89a".utf8))
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: 1 << 30)
        try handle.close()
        try await assertFast(url, expect: .gif)
    }

    func testLargeAlbumArtMP3() async throws {
        let url = Fixtures.nearmiss.appendingPathComponent("mp3-big-art/sample.mp3")
        guard FileManager.default.fileExists(atPath: url.path) else {
            return XCTFail("nearmiss/mp3-big-art/sample.mp3 missing")
        }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        XCTAssertGreaterThan(size, 1 << 20, "album-art MP3 should exceed the 1 MiB read budget")
        try await assertFast(url, expect: .mp3)
    }

    func test4096EntryZip() async throws {
        let dir = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let src = dir.appendingPathComponent("src")
        try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        for i in 0 ..< 4096 {
            FileManager.default.createFile(atPath: src.appendingPathComponent("file-\(i).txt").path, contents: Data("\(i)\n".utf8))
        }
        let zip = dir.appendingPathComponent("many.zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-q", "-r", zip.path, "."]
        process.currentDirectoryURL = src
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)

        let entries = try ZipInspector.centralDirectory(try BoundedReader(url: zip))
        XCTAssertEqual(entries?.count, 4096)
        try await assertFast(zip, expect: .zip)
    }

    func testEveryCorpusFile() async throws {
        let files = Fixtures.files(in: Fixtures.real) + Fixtures.files(in: Fixtures.nearmiss)
        XCTAssertFalse(files.isEmpty, "corpus missing")
        let clock = ContinuousClock()
        for url in files {
            let start = clock.now
            _ = await testDetector.detect(url: url)
            XCTAssertLessThan(clock.now - start, Self.p95Limit, url.lastPathComponent)
            XCTAssertLessThanOrEqual(try bytesRead(url), BoundedReader.defaultBudget, url.lastPathComponent)
        }
    }
}
