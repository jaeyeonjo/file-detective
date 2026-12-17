@testable import DetectiveCore
import Foundation
import XCTest

/// Plan §3.1 verdict table, exhaustively.
final class VerdictTableTests: XCTestCase {
    let guaranteed = FormatID.guaranteed
    let nonGuaranteedExtensions = ["txt", "csv", "json", "html", "exe"]
    let nonGuaranteedContent: [FormatID] = [.text, .unidentified, .zipOther, .cfbOther, .bmffOther, .mpegTS]

    func testRegistryHas34GuaranteedFormats() {
        XCTAssertEqual(guaranteed.count, 34)
        XCTAssertEqual(Set(guaranteed).count, 34)
        XCTAssertTrue(FormatID.special.allSatisfy { !$0.isGuaranteed })
        XCTAssertEqual(FormatID.allCases.count, 34 + FormatID.special.count)
        // Aliases are unique across formats.
        let aliases = guaranteed.flatMap(\.aliases)
        XCTAssertEqual(aliases.count, Set(aliases).count)
        // Family extensions never overlap canonical aliases.
        XCTAssertTrue(FormatFamily.allExtensions.isDisjoint(with: aliases))
        XCTAssertTrue(guaranteed.allSatisfy { !$0.mimeTypes.isEmpty && !$0.aliases.isEmpty })
    }

    func testCanonicalAliasesMatch() {
        var cases = 0
        for a in guaranteed {
            for alias in a.aliases {
                let d = decideVerdict(actual: a, failure: nil, ext: alias)
                XCTAssertEqual(d.verdict, .match, "\(a) .\(alias)")
                XCTAssertEqual(d.rule, .v2)
                XCTAssertFalse(d.needsSecondOpinion)
                // Case-insensitive extension.
                XCTAssertEqual(decideVerdict(actual: a, failure: nil, ext: alias.uppercased()).verdict, .match)
                cases += 1
            }
        }
        XCTAssertEqual(cases, guaranteed.reduce(0) { $0 + $1.aliases.count })
    }

    /// The two WebM/Matroska cross pairs: unknown by user policy (V6b).
    static func isWebMMKVPair(_ a: FormatID, _ g: FormatID) -> Bool {
        (a == .webm && g == .mkv) || (a == .mkv && g == .webm)
    }

    /// AC-E3(a): 34 × 33 cross aliases = 1,122 cases. All mismatch (V6) except the V6a pair
    /// (M4A content named .mp4 → match) and the two V6b pairs (WebM ↔ MKV → unknown, user policy).
    func testCrossAlias1122() {
        var mismatches = 0
        var v6a = 0
        var v6b = 0
        var cases = 0
        for a in guaranteed {
            for g in guaranteed where g != a {
                let d = decideVerdict(actual: a, failure: nil, ext: g.aliases[0])
                cases += 1
                if a == .m4a, g == .mp4 {
                    XCTAssertEqual(d.verdict, .match)
                    XCTAssertEqual(d.rule, .v6a)
                    v6a += 1
                } else if Self.isWebMMKVPair(a, g) {
                    XCTAssertEqual(d.verdict, .unknown, "\(a) as .\(g.aliases[0])")
                    XCTAssertEqual(d.rule, .v6b)
                    XCTAssertEqual(d.reason, "WebM은 Matroska(MKV) 하위 형식이라 판단 불가")
                    XCTAssertFalse(d.needsSecondOpinion)
                    v6b += 1
                } else {
                    XCTAssertEqual(d.verdict, .mismatch, "\(a) as .\(g.aliases[0])")
                    XCTAssertEqual(d.rule, .v6)
                    XCTAssertEqual(d.claimed, g)
                    XCTAssertTrue(d.needsSecondOpinion)
                    mismatches += 1
                }
            }
        }
        XCTAssertEqual(cases, 1122)
        XCTAssertEqual(mismatches, 1119)
        XCTAssertEqual(v6a, 1)
        XCTAssertEqual(v6b, 2)
    }

    /// Every alias (not only the first) of every other guaranteed format.
    func testCrossAliasAllAliases() {
        for a in guaranteed {
            for g in guaranteed where g != a {
                for alias in g.aliases {
                    let d = decideVerdict(actual: a, failure: nil, ext: alias)
                    let expected: Verdict = (a == .m4a && g == .mp4) ? .match : Self.isWebMMKVPair(a, g) ? .unknown : .mismatch
                    XCTAssertEqual(d.verdict, expected, "\(a) as .\(alias)")
                }
            }
        }
    }

    /// User policy: WebM content named .mkv and Matroska content named .webm are both unknown,
    /// with the reason in Korean, and the oracle is not consulted.
    func testWebMAndMKVCrossNamesAreUnknown() {
        for (a, ext) in [(FormatID.webm, "mkv"), (.mkv, "webm"), (.webm, "MKV")] {
            let d = decideVerdict(actual: a, failure: nil, ext: ext)
            XCTAssertEqual(d.verdict, .unknown, "\(a) .\(ext)")
            XCTAssertEqual(d.rule, .v6b)
            XCTAssertEqual(d.reason, "WebM은 Matroska(MKV) 하위 형식이라 판단 불가")
            XCTAssertFalse(d.needsSecondOpinion)
        }
        // Other formats named .mkv/.webm are still mismatches.
        XCTAssertEqual(decideVerdict(actual: .mp4, failure: nil, ext: "mkv").verdict, .mismatch)
        XCTAssertEqual(decideVerdict(actual: .mkv, failure: nil, ext: "mp4").verdict, .mismatch)
    }

    func testFamilyExtensionsAreUnknown() {
        for a in FormatID.allCases {
            for family in FormatFamily.all {
                for ext in family.extensions {
                    let d = decideVerdict(actual: a, failure: nil, ext: ext)
                    XCTAssertEqual(d.verdict, .unknown, "\(a) .\(ext)")
                    if a == .encryptedOOXML || a == .drmWrapped {
                        XCTAssertEqual(d.rule, .v3)
                    } else if family.members.contains(a) {
                        XCTAssertEqual(d.rule, .v4, "\(a) .\(ext)")
                    } else {
                        XCTAssertEqual(d.rule, .v8, "\(a) .\(ext)")
                    }
                }
            }
        }
    }

    func testNonGuaranteedExtensionsAreUnknown() {
        for a in FormatID.allCases {
            for ext in nonGuaranteedExtensions {
                let d = decideVerdict(actual: a, failure: nil, ext: ext)
                XCTAssertEqual(d.verdict, .unknown, "\(a) .\(ext)")
                XCTAssertFalse(d.needsSecondOpinion)
                XCTAssertNil(d.claimed)
            }
        }
    }

    /// AC-E7: no extension → unknown with the actual format in the reason.
    func testNoExtension() {
        for a in FormatID.allCases {
            for ext in [nil, ""] as [String?] {
                let d = decideVerdict(actual: a, failure: nil, ext: ext)
                XCTAssertEqual(d.verdict, .unknown)
                XCTAssertEqual(d.rule, .v1)
                XCTAssertTrue(d.reason.contains(a.displayName), d.reason)
            }
        }
        let r = detect([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + [UInt8](repeating: 0, count: 32), "README")
        XCTAssertEqual(r.verdict, .unknown)
        XCTAssertEqual(r.actualFormat, .png)
        XCTAssertNil(r.declaredExtension)
    }

    /// AC-E6: guaranteed extension + non-guaranteed content (6 classes × 34 = 204 cases) → mismatch,
    /// except zip-other named .zip, which is a valid ZIP container (review H1) → 203 mismatch + 1 match.
    func testGuaranteedExtNonGuaranteedContent() {
        var cases = 0
        var mismatches = 0
        var matches = 0
        for a in nonGuaranteedContent {
            for g in guaranteed {
                let d = decideVerdict(actual: a, failure: nil, ext: g.aliases[0])
                XCTAssertEqual(d.claimed, g)
                cases += 1
                if a == .zipOther, g == .zip {
                    XCTAssertEqual(d.verdict, .match)
                    XCTAssertEqual(d.rule, .v2)
                    XCTAssertFalse(d.needsSecondOpinion)
                    matches += 1
                    continue
                }
                XCTAssertEqual(d.verdict, .mismatch, "\(a) as .\(g.aliases[0])")
                XCTAssertTrue(d.rule == .v5 || d.rule == .v7)
                XCTAssertTrue(d.needsSecondOpinion)
                mismatches += 1
            }
        }
        XCTAssertEqual(cases, 204)
        XCTAssertEqual(mismatches, 203)
        XCTAssertEqual(matches, 1)
        XCTAssertEqual(decideVerdict(actual: .zipOther, failure: nil, ext: "docx").rule, .v5)
        XCTAssertEqual(decideVerdict(actual: .cfbOther, failure: nil, ext: "hwp").rule, .v5)
        XCTAssertEqual(decideVerdict(actual: .bmffOther, failure: nil, ext: "mov").rule, .v5)
        XCTAssertEqual(decideVerdict(actual: .zipOther, failure: nil, ext: "png").rule, .v7)
        XCTAssertTrue(decideVerdict(actual: .unidentified, failure: nil, ext: "png").reason.contains("미상"))
    }

    func testEncryptedAndDRMAreUnknown() {
        for a in [FormatID.encryptedOOXML, .drmWrapped] {
            for g in guaranteed {
                let d = decideVerdict(actual: a, failure: nil, ext: g.aliases[0])
                XCTAssertEqual(d.verdict, .unknown)
                XCTAssertEqual(d.rule, .v3)
            }
        }
    }

    func testFailuresAreUnknown() {
        for failure in InspectionFailure.allCases {
            for ext in ["png", "txt", "", "epub"] {
                let d = decideVerdict(actual: nil, failure: failure, ext: ext)
                XCTAssertEqual(d.verdict, .unknown)
                XCTAssertEqual(d.rule, .v0)
                XCTAssertEqual(d.reason, failure.reason)
            }
        }
    }

    // MARK: - Second opinion (Detector + injected oracle)

    struct FixedOracle: FileOracle {
        let mime: String?
        func mimeType(for url: URL) async -> String? { mime }
    }

    func testSecondOpinionDowngradesWhenSystemAgreesWithExtension() async throws {
        let dir = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("disguised.png")
        try Data(ascii("GIF89a") + [UInt8](repeating: 0, count: 64)).write(to: url)

        let agree = await Detector(oracle: FixedOracle(mime: "image/png")).detect(url: url)
        XCTAssertEqual(agree.verdict, .unknown)
        XCTAssertEqual(agree.rule, .secondOpinion)
        XCTAssertEqual(agree.systemMIME, "image/png")
        XCTAssertEqual(agree.actualFormat, .gif)

        let disagree = await Detector(oracle: FixedOracle(mime: "image/gif")).detect(url: url)
        XCTAssertEqual(disagree.verdict, .mismatch)
        XCTAssertEqual(disagree.rule, .v6)

        let noOpinion = await Detector(oracle: FixedOracle(mime: nil)).detect(url: url)
        XCTAssertEqual(noOpinion.verdict, .mismatch)
    }

    func testSecondOpinionNotRequestedForMatches() async throws {
        actor Counter: FileOracle {
            var calls = 0
            func mimeType(for url: URL) async -> String? { calls += 1; return nil }
        }
        let dir = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("real.gif")
        try Data(ascii("GIF89a") + [UInt8](repeating: 0, count: 64)).write(to: url)
        let counter = Counter()
        let r = await Detector(oracle: counter).detect(url: url)
        XCTAssertEqual(r.verdict, .match)
        let calls = await counter.calls
        XCTAssertEqual(calls, 0)
    }

    func testSystemFileOracleReportsMIME() async throws {
        let dir = try Fixtures.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("a.gif")
        try Data(ascii("GIF89a") + [1, 0, 1, 0, 0, 0, 0] + [UInt8](repeating: 0, count: 64)).write(to: url)
        let mime = await SystemFileOracle(timeout: .seconds(5)).mimeType(for: url)
        XCTAssertEqual(mime, "image/gif")
        let missing = await SystemFileOracle(executable: "/nonexistent/file").mimeType(for: url)
        XCTAssertNil(missing)
    }
}
