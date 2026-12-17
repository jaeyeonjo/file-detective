@testable import DetectiveCore
import Foundation
import XCTest

/// Near-miss corpus (Tests/Fixtures/nearmiss): derived formats and tricky variants must never
/// produce a false mismatch.
final class NearMissTests: XCTestCase {
    struct Detected {
        var url: URL
        var result: InspectionResult
    }

    func detectAll() async -> [Detected] {
        var out: [Detected] = []
        for url in Fixtures.files(in: Fixtures.nearmiss) + Fixtures.files(in: Fixtures.real) {
            out.append(Detected(url: url, result: await testDetector.detect(url: url)))
        }
        return out
    }

    /// Files that are *meant* to be mismatches (manifest verdict "mismatch", e.g. text named .png).
    func intendedMismatches() throws -> Set<String> {
        Set(try Fixtures.manifestEntries().filter { $0.verdict == "mismatch" }.map {
            Fixtures.root.appendingPathComponent($0.path).standardizedFileURL.path
        })
    }

    func testNoFalseMismatch() async throws {
        let files = Fixtures.files(in: Fixtures.nearmiss)
        XCTAssertFalse(files.isEmpty, "nearmiss corpus missing")
        let intended = try intendedMismatches()
        for url in files where !intended.contains(url.standardizedFileURL.path) {
            let r = await testDetector.detect(url: url)
            XCTAssertNotEqual(r.verdict, .mismatch, "false mismatch: \(url.lastPathComponent) → \(r.reason)")
        }
    }

    /// Plan §4 near-miss categories must all be present and classified as expected.
    func testRequiredCategories() async throws {
        let all = await detectAll()
        func any(_ description: String, _ predicate: (Detected) -> Bool) {
            XCTAssertTrue(all.contains(where: predicate), "near-miss category missing or misclassified: \(description)")
        }
        func leading(_ d: Detected) -> [UInt8] { d.result.leadingBytes }

        any("epub → ZIP, unknown") { $0.url.pathExtension == "epub" && $0.result.actualFormat == .zip && $0.result.verdict == .unknown }
        any("odt → ZIP, unknown") { $0.url.pathExtension == "odt" && $0.result.actualFormat == .zip && $0.result.verdict == .unknown }
        any("jar → ZIP, unknown") { $0.url.pathExtension == "jar" && $0.result.actualFormat == .zip && $0.result.verdict == .unknown }
        any("ID3 + AAC → AAC") {
            $0.result.actualFormat == .aac && leading($0).starts(with: ascii("ID3")) && $0.result.verdict == .match
        }
        any("MP3 without ID3 → MP3") {
            $0.result.actualFormat == .mp3 && !leading($0).starts(with: ascii("ID3")) && $0.result.verdict == .match
        }
        any("audio-only .mp4 → M4A, match (V6a)") {
            $0.url.pathExtension == "mp4" && $0.result.actualFormat == .m4a && $0.result.verdict == .match
        }
        any("text starting with 'BM' → text") {
            $0.result.actualFormat == .text && leading($0).starts(with: ascii("BM"))
        }
        any(".ts → MPEG-TS, unknown") { $0.result.actualFormat == .mpegTS && $0.result.verdict == .unknown }
        any("MP3 with large album art (> 1 MiB ID3) → MP3, match") {
            $0.result.actualFormat == .mp3 && ($0.result.fileSize ?? 0) > 1 << 20 && $0.result.verdict == .match
        }
        // "mif1-major HEIC" is covered synthetically in ContainerTests.testMif1MajorHEIC:
        // no real encoder output with that brand exists in the corpus, and a byte-patched
        // real HEIC would be a synthetic file presented as real (lead decision).
    }

    /// Encrypted DOCX (CFB EncryptionInfo/EncryptedPackage) → unknown (V3).
    /// Needs a real sample from the user; reported as unmet until it exists.
    func testEncryptedDocx() async {
        var found = false
        for url in Fixtures.files(in: Fixtures.nearmiss) + Fixtures.files(in: Fixtures.real) {
            let r = await testDetector.detect(url: url)
            guard r.actualFormat == .encryptedOOXML else { continue }
            found = true
            XCTAssertEqual(r.verdict, .unknown, url.lastPathComponent)
            XCTAssertEqual(r.rule, .v3, url.lastPathComponent)
        }
        if !found {
            let options = XCTExpectedFailure.Options()
            options.isStrict = false
            XCTExpectFailure("UNMET: encrypted .docx near-miss sample pending user collection", options: options) {
                XCTFail("UNMET: no encrypted .docx sample in Tests/Fixtures (user collection pending)")
            }
        }
    }
}
