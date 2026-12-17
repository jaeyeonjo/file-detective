import DetectiveCore
import Foundation
import ScanKit
import XCTest

final class ScanRunnerTests: XCTestCase {
    func testScansRealFilesThroughDetector() async throws {
        let root = try makeTempDir(self)
        try writeFile(root, "photo.png", pngHeader + [UInt8](repeating: 0, count: 64))
        try writeFile(root, "nested/doc.pdf", pdfHeader)
        try writeFile(root, "nested/fake.pdf", pngHeader + [UInt8](repeating: 0, count: 64))
        try writeFile(root, "nested/.hidden.png", pngHeader)

        let runner = ScanRunner(detector: Detector(oracle: NoOpinionOracle()))
        let session = await runner.run([root])

        XCTAssertFalse(session.truncated)
        XCTAssertEqual(session.totalCount, 3)
        let byName = Dictionary(uniqueKeysWithValues: session.results.map { ($0.fileName, $0) })
        XCTAssertEqual(Set(byName.keys), ["photo.png", "doc.pdf", "fake.pdf"])
        XCTAssertEqual(byName["photo.png"]?.verdict, .match)
        XCTAssertEqual(byName["fake.pdf"]?.verdict, .mismatch)
        XCTAssertEqual(byName["fake.pdf"]?.actualFormat, .png)
        XCTAssertEqual(session.mismatchCount, 1)
        XCTAssertEqual(session.summary.totalCount, 3)
    }

    func testConcurrencyIsBoundedAndEveryFileInspectedOnce() async throws {
        let root = try makeTempDir(self)
        for i in 0 ..< 40 { try writeFile(root, "f\(i).bin", [UInt8(i)]) }

        let counter = ConcurrencyCounter()
        let runner = ScanRunner(maxConcurrent: 4) { url in
            await counter.enter()
            try? await Task.sleep(for: .milliseconds(5))
            await counter.leave(url.lastPathComponent)
            return makeResult(url.lastPathComponent, .unknown, dir: url.deletingLastPathComponent().path)
        }
        let session = await runner.run([root])

        let peak = await counter.peak
        let seen = await counter.seen
        XCTAssertLessThanOrEqual(peak, 4)
        XCTAssertGreaterThan(peak, 1, "expected parallel inspection")
        XCTAssertEqual(session.results.count, 40)
        XCTAssertEqual(seen.count, 40)
        XCTAssertEqual(Set(seen).count, 40, "a file was inspected twice")
        XCTAssertEqual(Set(session.results.map(\.fileName)).count, 40)
    }

    func testProgressStreamEndsAtTotal() async throws {
        let root = try makeTempDir(self)
        for i in 0 ..< 9 { try writeFile(root, "p\(i).txt", Array("hello \(i)".utf8)) }

        let job = ScanRunner(detector: Detector(oracle: NoOpinionOracle())).start([root])
        var updates: [ScanProgress] = []
        for await p in job.progress { updates.append(p) }
        let session = await job.session()

        XCTAssertEqual(updates.first, ScanProgress(done: 0, total: 9))
        XCTAssertEqual(updates.last, ScanProgress(done: 9, total: 9))
        XCTAssertEqual(updates.count, 10)
        XCTAssertEqual(updates.map(\.done), Array(0 ... 9))
        XCTAssertEqual(session.results.count, 9)
    }

    func testTruncatedFlagPropagates() async throws {
        let root = try makeTempDir(self)
        for i in 0 ..< 6 { try writeFile(root, "t\(i).txt", [0x41]) }
        let runner = ScanRunner(detector: Detector(oracle: NoOpinionOracle()), walker: FolderWalker(limit: 3))
        let session = await runner.run([root])
        XCTAssertTrue(session.truncated)
        XCTAssertEqual(session.results.count, 3)
    }

    func testCancelStopsSchedulingNewFiles() async throws {
        let root = try makeTempDir(self)
        for i in 0 ..< 200 { try writeFile(root, "c\(i).bin", [UInt8(i % 256)]) }

        let counter = ConcurrencyCounter()
        let runner = ScanRunner(maxConcurrent: 4) { url in
            await counter.enter()
            try? await Task.sleep(for: .milliseconds(20))
            await counter.leave(url.lastPathComponent)
            return makeResult(url.lastPathComponent, .unknown, dir: url.deletingLastPathComponent().path)
        }
        let job = runner.start([root])
        for await p in job.progress where p.done >= 4 {
            job.cancel()
            break
        }
        let session = await job.session()
        let inspected = await counter.seen.count

        XCTAssertTrue(job.isCancelled)
        XCTAssertLessThan(session.results.count, 200)
        XCTAssertLessThanOrEqual(inspected, 4 + 4 + 4, "workers kept going after cancel")
        XCTAssertEqual(session.results.count, inspected)
    }

    func testEmptyDropProducesEmptySession() async {
        let job = ScanRunner().start([])
        var updates: [ScanProgress] = []
        for await p in job.progress { updates.append(p) }
        let session = await job.session()
        XCTAssertEqual(updates, [ScanProgress(done: 0, total: 0)])
        XCTAssertTrue(session.results.isEmpty)
    }
}

actor ConcurrencyCounter {
    private(set) var current = 0
    private(set) var peak = 0
    private(set) var seen: [String] = []

    func enter() {
        current += 1
        peak = max(peak, current)
    }

    func leave(_ name: String) {
        current -= 1
        seen.append(name)
    }
}
