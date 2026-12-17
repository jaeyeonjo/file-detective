import Foundation

/// Expands dropped files and folders into the regular files to inspect (plan §4).
///
/// Rules: folders are walked recursively; hidden files and folders, symbolic links and
/// package interiors (`.app`, `.bundle`, ...) are skipped; packages themselves are not files
/// and are skipped too. Duplicates are removed. Walking stops at `limit` files and reports
/// `truncated = true`.
public struct FolderWalker: Sendable {
    public static let defaultLimit = 10_000

    public struct Output: Sendable, Hashable {
        public var files: [URL]
        public var truncated: Bool

        public init(files: [URL], truncated: Bool) {
            self.files = files
            self.truncated = truncated
        }
    }

    public let limit: Int

    public init(limit: Int = FolderWalker.defaultLimit) {
        self.limit = max(0, limit)
    }

    private static let keys: [URLResourceKey] = [
        .isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .isHiddenKey,
    ]

    public func expand(_ urls: [URL]) -> Output {
        var files: [URL] = []
        var seen = Set<String>()

        /// Returns false once the limit is reached.
        func add(_ url: URL) -> Bool {
            let path = url.standardizedFileURL.path
            if seen.contains(path) { return true }
            if files.count >= limit { return false }
            seen.insert(path)
            files.append(url.standardizedFileURL)
            return true
        }

        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(Self.keys)) else { continue }
            if values.isSymbolicLink == true { continue }
            if values.isRegularFile == true {
                if !add(url) { return Output(files: files, truncated: true) }
                continue
            }
            guard values.isDirectory == true, values.isPackage != true else { continue }
            if values.isHidden == true || url.lastPathComponent.hasPrefix(".") { continue }

            guard let enumerator = FileManager.default.enumerator(
                at: url,
                includingPropertiesForKeys: Self.keys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }

            for case let child as URL in enumerator {
                if Task.isCancelled { return Output(files: files, truncated: false) }
                guard let v = try? child.resourceValues(forKeys: Set(Self.keys)) else { continue }
                if v.isSymbolicLink == true { continue }
                if v.isHidden == true || child.lastPathComponent.hasPrefix(".") {
                    if v.isDirectory == true { enumerator.skipDescendants() }
                    continue
                }
                guard v.isRegularFile == true else { continue }
                if !add(child) { return Output(files: files, truncated: true) }
            }
        }
        return Output(files: files, truncated: false)
    }
}
