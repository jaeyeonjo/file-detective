@testable import DetectiveCore
import Foundation
import XCTest

/// Truncation (10 points) and random byte corruption (100 per format) of real samples:
/// no crash, no hang, and never a *different* guaranteed format name.
/// A corrupted .png becoming a V7 mismatch is expected (user decision 1.1-1).
final class FuzzTests: XCTestCase {
    static let mutationsPerFormat = 100
    static let maxSecondsPerInspection = 1.0

    /// Acceptable outcomes for a damaged sample of `format`.
    func acceptable(_ actual: FormatID?, for format: FormatID) -> Bool {
        guard let actual else { return true } // inspection failure → V0 unknown
        if actual == format || !actual.isGuaranteed { return true }
        // A damaged OOXML/HWPX package may lose its markers and remain a plain ZIP (container parent).
        if actual == .zip, [.docx, .xlsx, .pptx, .hwpx].contains(format) { return true }
        return false
    }

    func check(_ bytes: [UInt8], format: FormatID, label: String) {
        let clock = ContinuousClock()
        let start = clock.now
        let reader = BoundedReader(bytes: bytes)
        let c = Classifier.classify(reader)
        let elapsed = clock.now - start
        XCTAssertTrue(acceptable(c.format, for: format), "\(label): \(format) damaged → \(c.format?.rawValue ?? "nil")")
        XCTAssertLessThan(elapsed, .seconds(Self.maxSecondsPerInspection), "\(label) took \(elapsed)")
        XCTAssertLessThanOrEqual(reader.bytesRead, BoundedReader.defaultBudget, label)
        XCTAssertFalse(c.evidence.isEmpty, label)
    }

    func testTruncation() throws {
        let corpus = Fixtures.realCorpus()
        XCTAssertFalse(corpus.isEmpty, "real corpus missing")
        var runs = 0
        for (format, url) in corpus {
            let bytes = try [UInt8](Data(contentsOf: url))
            for k in 0 ..< 10 {
                let length = k == 0 ? min(16, bytes.count) : bytes.count * k / 10
                check(Array(bytes.prefix(length)), format: format, label: "\(url.lastPathComponent) cut@\(length)")
                runs += 1
            }
        }
        print("FuzzTests: \(runs) truncations")
    }

    func testRandomCorruption() throws {
        var firstSample: [FormatID: URL] = [:]
        for (format, url) in Fixtures.realCorpus() where firstSample[format] == nil { firstSample[format] = url }
        XCTAssertFalse(firstSample.isEmpty, "real corpus missing")
        var runs = 0
        for (format, url) in firstSample.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            let original = try [UInt8](Data(contentsOf: url))
            guard !original.isEmpty else { continue }
            // FNV-1a of the format name: stable seed per format across runs.
            var rng = SeededGenerator(state: format.rawValue.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 })
            for i in 0 ..< Self.mutationsPerFormat {
                var bytes = original
                let flips = Int.random(in: 1 ... 8, using: &rng)
                for _ in 0 ..< flips {
                    // Half of the corruptions hit the first 4 KiB, where signatures and headers live.
                    let range = Bool.random(using: &rng) ? 0 ..< min(4096, bytes.count) : 0 ..< bytes.count
                    bytes[Int.random(in: range, using: &rng)] = UInt8.random(in: 0 ... 255, using: &rng)
                }
                check(bytes, format: format, label: "\(url.lastPathComponent) mutation#\(i)")
                runs += 1
            }
        }
        print("FuzzTests: \(runs) corruptions")
    }

    /// Pure random input of assorted sizes never crashes and always yields a classification or failure.
    func testRandomBytes() {
        var rng = SeededGenerator(state: 42)
        for size in [1, 2, 3, 7, 15, 16, 100, 511, 512, 513, 4096, 70_000] {
            for _ in 0 ..< 20 {
                let bytes = (0 ..< size).map { _ in UInt8.random(in: 0 ... 255, using: &rng) }
                let c = Classifier.classify(BoundedReader(bytes: bytes))
                XCTAssertTrue(c.format != nil || c.failure != nil)
            }
        }
    }
}
