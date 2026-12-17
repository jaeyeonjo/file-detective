import Foundation
import ScanKit
import XCTest

final class FolderWalkerTests: XCTestCase {
    private func names(_ files: [URL], relativeTo root: URL) -> Set<String> {
        let base = root.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        return Set(files.map { $0.resolvingSymlinksInPath().path.replacingOccurrences(of: base, with: "") })
    }

    func testExpandsNestedFoldersAndSkipsHiddenSymlinksPackages() throws {
        let root = try makeTempDir(self)
        try writeFile(root, "a.txt", [1])
        try writeFile(root, "sub/b.png", pngHeader)
        try writeFile(root, "sub/deeper/c.pdf", pdfHeader)
        try writeFile(root, ".hidden.txt", [1])
        try writeFile(root, ".hiddendir/d.txt", [1])
        try writeFile(root, "sub/.secret/e.txt", [1])
        try writeFile(root, "Tool.app/Contents/Info.plist", [1])
        try writeFile(root, "Tool.app/Contents/MacOS/tool", [1])
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("link.txt"), withDestinationURL: root.appendingPathComponent("a.txt"))
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("linkdir"), withDestinationURL: root.appendingPathComponent("sub"))

        let output = FolderWalker().expand([root])
        XCTAssertFalse(output.truncated)
        XCTAssertEqual(names(output.files, relativeTo: root), ["a.txt", "sub/b.png", "sub/deeper/c.pdf"])
    }

    func testMixedDropOfFilesAndFoldersDeduplicates() throws {
        let root = try makeTempDir(self)
        let single = try writeFile(root, "x/one.txt", [1])
        try writeFile(root, "x/two.txt", [2])
        let other = try writeFile(root, "y/three.txt", [3])
        let link = root.appendingPathComponent("y/alias.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: other)

        let output = FolderWalker().expand([single, root.appendingPathComponent("x"), other, link])
        XCTAssertEqual(names(output.files, relativeTo: root), ["x/one.txt", "x/two.txt", "y/three.txt"])
        XCTAssertEqual(output.files.count, 3)
    }

    func testDroppedPackageIsSkipped() throws {
        let root = try makeTempDir(self)
        try writeFile(root, "Tool.app/Contents/Info.plist", [1])
        XCTAssertEqual(FolderWalker().expand([root.appendingPathComponent("Tool.app")]).files, [])
    }

    func testCapStopsWalkAndMarksTruncated() throws {
        let root = try makeTempDir(self)
        for i in 0 ..< 7 { try writeFile(root, "d\(i % 2)/f\(i).txt", [UInt8(i)]) }

        let capped = FolderWalker(limit: 5).expand([root])
        XCTAssertTrue(capped.truncated)
        XCTAssertEqual(capped.files.count, 5)

        let exact = FolderWalker(limit: 7).expand([root])
        XCTAssertFalse(exact.truncated)
        XCTAssertEqual(exact.files.count, 7)
        XCTAssertEqual(FolderWalker.defaultLimit, 10_000)
    }
}
