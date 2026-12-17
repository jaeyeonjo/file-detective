@testable import DetectiveCore
import Foundation
import XCTest

/// AC-E1 / AC-E2 / AC-E3(b) against the real corpus in Tests/Fixtures/real.
final class CorpusTests: XCTestCase {
    /// AC-E1: every guaranteed format has ≥ 1 real sample in real/<FORMAT>/.
    /// Formats awaiting manual collection (HWP, HWPX, RAR) are reported as unmet via
    /// non-strict expected failures — visible in the output, never silently skipped.
    func testCoverage() {
        let present = Set(Fixtures.realCorpus().map(\.format))
        let missing = FormatID.guaranteed.filter { !present.contains($0) }
        let pending = missing.filter { Fixtures.pendingCollection.contains($0) }
        let unexpected = missing.filter { !Fixtures.pendingCollection.contains($0) }

        print("AC-E1 coverage: \(present.count)/34 formats have real samples")
        if !missing.isEmpty {
            print("AC-E1 missing formats: \(missing.map(\.displayName).joined(separator: ", "))")
        }
        for format in pending {
            let options = XCTExpectedFailure.Options()
            options.isStrict = false
            XCTExpectFailure("AC-E1 UNMET: \(format.displayName) — real sample pending user collection", options: options) {
                XCTFail("AC-E1 UNMET: no real sample in real/\(format.displayName)/ (user collection pending)")
            }
        }
        XCTAssertTrue(
            unexpected.isEmpty,
            "AC-E1: real samples missing for \(unexpected.map(\.displayName).joined(separator: ", "))"
        )
    }

    /// AC-E2: real samples with their own extension → 100% match with the right actual format.
    func testCanonicalNames() async {
        let corpus = Fixtures.realCorpus()
        XCTAssertFalse(corpus.isEmpty, "real corpus missing")
        var matched = 0
        for (format, url) in corpus {
            let r = await testDetector.detect(url: url)
            XCTAssertEqual(r.actualFormat, format, "\(url.lastPathComponent): \(r.reason)")
            XCTAssertEqual(r.verdict, .match, "\(url.lastPathComponent): \(r.reason)")
            if r.verdict == .match { matched += 1 }
        }
        print("AC-E2: \(matched)/\(corpus.count) real samples match")
    }

    /// Five different guaranteed extensions per real sample, deterministic rotation.
    static func renameTargets(for format: FormatID, count: Int = 5) -> [FormatID] {
        let all = FormatID.guaranteed
        let start = (all.firstIndex(of: format) ?? 0) + 1
        var out: [FormatID] = []
        var k = 0
        while out.count < count, k < all.count {
            let g = all[(start + k * 7) % all.count]
            k += 1
            if g == format || out.contains(g) { continue }
            if format == .m4a, g == .mp4 { continue } // V6a: legitimately a match
            if VerdictTableTests.isWebMMKVPair(format, g) { continue } // V6b: unknown by user policy
            out.append(g)
        }
        return out
    }

    /// AC-E3(b): each real sample copied under 5 other guaranteed extensions → mismatch + correct actual.
    func testRenamed() async throws {
        let dir = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let corpus = Fixtures.realCorpus()
        XCTAssertFalse(corpus.isEmpty, "real corpus missing")
        var cases = 0
        for (index, (format, url)) in corpus.enumerated() {
            let targets = Self.renameTargets(for: format)
            XCTAssertEqual(targets.count, 5)
            for g in targets {
                let copy = dir.appendingPathComponent("\(index)-\(format.rawValue).\(g.aliases[0])")
                do { try FileManager.default.linkItem(at: url, to: copy) } catch { try FileManager.default.copyItem(at: url, to: copy) }
                let r = await testDetector.detect(url: copy)
                XCTAssertEqual(r.verdict, .mismatch, "\(url.lastPathComponent) as .\(g.aliases[0])")
                XCTAssertEqual(r.actualFormat, format, "\(url.lastPathComponent) as .\(g.aliases[0])")
                XCTAssertEqual(r.claimedFormat, g)
                cases += 1
            }
        }
        print("AC-E3(b): \(cases) renamed copies checked")
    }

    /// Manifest written by the fixtures script: every listed file exists and is classified as recorded.
    func testManifestExpectations() async throws {
        let entries = try Fixtures.manifestEntries()
        XCTAssertFalse(entries.isEmpty)
        for entry in entries {
            let url = Fixtures.root.appendingPathComponent(entry.path)
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "manifest lists missing file \(entry.path)")
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let r = await testDetector.detect(url: url)
            XCTAssertEqual(r.actualFormat, entry.formatID, "\(entry.path): manifest format \(entry.format), got \(r.actualDisplayName)")
            XCTAssertEqual(r.verdict, entry.verdictValue, "\(entry.path): \(r.reason)")
        }
    }

    /// Non-circular check of the engine snapshot: every real/ entry in expected.json must agree with
    /// the independently written manifest.json on actual format and verdict.
    func testExpectedJSONAgreesWithManifest() throws {
        guard FileManager.default.fileExists(atPath: Fixtures.expectedJSON.path) else {
            return XCTFail("Tests/Fixtures/expected.json is missing")
        }
        struct Row: Decodable {
            var path: String
            var actualFormat: String?
            var verdict: String
        }
        let expected = try JSONDecoder().decode([Row].self, from: Data(contentsOf: Fixtures.expectedJSON))
        let manifest = Dictionary(
            try Fixtures.manifestEntries().filter { $0.path.hasPrefix("real/") }.map { (String($0.path.dropFirst(5)), $0) },
            uniquingKeysWith: { a, _ in a }
        )
        var compared = 0
        for row in expected where !row.path.lowercased().hasPrefix("readme") {
            guard let entry = manifest[row.path] else {
                XCTFail("expected.json lists \(row.path), which manifest.json does not")
                continue
            }
            XCTAssertEqual(row.actualFormat, entry.formatID?.rawValue, "\(row.path): format")
            XCTAssertEqual(row.verdict, entry.verdict, "\(row.path): verdict")
            compared += 1
        }
        XCTAssertEqual(compared, manifest.count, "manifest real/ entries missing from expected.json")
        print("expected.json vs manifest.json: \(compared) real/ entries compared")
    }

    /// `fdetect real --json --relative-to real --no-time` must equal Tests/Fixtures/expected.json
    /// on path, actual format and verdict.
    func testExpectedJSON() async throws {
        guard FileManager.default.fileExists(atPath: Fixtures.expectedJSON.path) else {
            return XCTFail("Tests/Fixtures/expected.json is missing (fixtures deliverable)")
        }
        struct Row: Decodable, Equatable {
            var path: String
            var actualFormat: String?
            var verdict: String
        }
        let expected = try JSONDecoder().decode([Row].self, from: Data(contentsOf: Fixtures.expectedJSON))
        var actual: [Row] = []
        let base = Fixtures.real.resolvingSymlinksInPath().path + "/"
        for url in Fixtures.allFiles(in: Fixtures.real) {
            let r = await testDetector.detect(url: url)
            let path = String(url.resolvingSymlinksInPath().path.dropFirst(base.count))
            actual.append(Row(path: path, actualFormat: r.actualFormat?.rawValue ?? r.failure?.rawValue, verdict: r.verdict.rawValue))
        }
        actual.sort { $0.path < $1.path }
        XCTAssertEqual(actual.map(\.path), expected.map(\.path), "file list differs from expected.json")
        let expectedByPath = Dictionary(expected.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        for row in actual {
            XCTAssertEqual(row, expectedByPath[row.path], row.path)
        }
    }
}

extension Fixtures {
    /// Every regular non-hidden file (README included) — mirrors what `fdetect <dir>` reports.
    static func allFiles(in dir: URL) -> [URL] {
        guard let walker = FileManager.default.enumerator(
            at: dir, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        var out: [URL] = []
        for case let url as URL in walker {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink == true { continue }
            if values?.isRegularFile == true { out.append(url) }
        }
        return out
    }
}
