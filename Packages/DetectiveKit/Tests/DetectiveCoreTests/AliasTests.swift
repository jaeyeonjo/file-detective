@testable import DetectiveCore
import XCTest

/// AC-E5 / AC-E7 against real files: every canonical alias matches, family extensions are unknown.
final class AliasTests: XCTestCase {
    /// One real sample per format (first file in `real/<FORMAT>/`).
    func samples() -> [FormatID: URL] {
        var out: [FormatID: URL] = [:]
        for (format, url) in Fixtures.realCorpus() where out[format] == nil { out[format] = url }
        return out
    }

    func linkCopy(_ url: URL, into dir: URL, name: String) throws -> URL {
        let target = dir.appendingPathComponent(name)
        do {
            try FileManager.default.linkItem(at: url, to: target)
        } catch {
            try FileManager.default.copyItem(at: url, to: target)
        }
        return target
    }

    func testEveryCanonicalAliasMatchesOnRealSamples() async throws {
        let dir = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let samples = samples()
        XCTAssertFalse(samples.isEmpty, "real corpus missing")
        for (format, url) in samples.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            for (i, alias) in format.aliases.enumerated() {
                let copy = try linkCopy(url, into: dir, name: "\(format.rawValue)-\(i).\(alias)")
                let r = await testDetector.detect(url: copy)
                XCTAssertEqual(r.verdict, .match, "\(format) .\(alias): \(r.reason)")
                XCTAssertEqual(r.actualFormat, format)
                let upper = try linkCopy(url, into: dir, name: "\(format.rawValue)-\(i)-upper.\(alias.uppercased())")
                let ru = await testDetector.detect(url: upper)
                XCTAssertEqual(ru.verdict, .match, "\(format) .\(alias.uppercased())")
            }
        }
    }

    /// Audio-only MPEG-4 named .mp4 / .m4v → match (V6a).
    func testAudioOnlyMP4Alias() async throws {
        guard let m4a = samples()[.m4a] else { return XCTFail("real/M4A sample missing") }
        let dir = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        for ext in ["mp4", "m4v"] {
            let r = await testDetector.detect(url: try linkCopy(m4a, into: dir, name: "audio.\(ext)"))
            XCTAssertEqual(r.verdict, .match, ext)
            XCTAssertEqual(r.rule, .v6a)
        }
    }

    /// AC-E7: family extensions → unknown, never mismatch.
    func testFamily() async throws {
        let dir = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        var checked = 0
        for (format, url) in samples() {
            for family in FormatFamily.all {
                for ext in family.extensions.sorted() {
                    let r = await testDetector.detect(url: try linkCopy(url, into: dir, name: "\(format.rawValue)-\(checked).\(ext)"))
                    XCTAssertEqual(r.verdict, .unknown, "\(format) as .\(ext)")
                    if family.members.contains(format) { XCTAssertEqual(r.rule, .v4, "\(format) as .\(ext)") }
                    checked += 1
                }
            }
        }
        XCTAssertGreaterThan(checked, 0)
    }
}
