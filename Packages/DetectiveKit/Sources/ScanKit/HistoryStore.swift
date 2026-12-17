import DetectiveCore
import Foundation

/// A session that contains at least one result whose file name matched a search.
public struct HistorySearchHit: Sendable, Hashable {
    public var summary: SessionSummary
    public var matches: [InspectionResult]
}

/// Scan history on disk (plan §4): `sessions/<id>.json` plus a light `index.json`.
///
/// Limits: `maxSessions` (500, FIFO) and `maxBytes` (100 MiB including the index; oldest
/// sessions are evicted until under, the newest one is always kept). Only a whitelist of
/// result fields is persisted and byte evidence is cut to the leading 16 bytes, so no file
/// content beyond that is ever written (AC-H3). Container evidence keeps only the standard
/// names that distinguish formats (ZIP markers, CFB root streams); other entry names are dropped.
public actor HistoryStore {
    public static let defaultMaxSessions = 500
    public static let defaultMaxBytes: Int64 = 100 * 1024 * 1024

    public static var defaultRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FileDetective", isDirectory: true)
            .appendingPathComponent("History", isDirectory: true)
    }

    struct IndexEntry: Codable, Sendable {
        var summary: SessionSummary
        /// Size of the session file in bytes.
        var bytes: Int64
    }

    struct IndexFile: Codable {
        var version = 1
        /// Oldest first.
        var entries: [IndexEntry]
    }

    public let root: URL
    public let maxSessions: Int
    public let maxBytes: Int64
    private var cache: [IndexEntry]?

    public init(root: URL = HistoryStore.defaultRoot, maxSessions: Int = defaultMaxSessions, maxBytes: Int64 = defaultMaxBytes) {
        self.root = root
        self.maxSessions = max(1, maxSessions)
        self.maxBytes = maxBytes
    }

    private var sessionsDir: URL { root.appendingPathComponent("sessions", isDirectory: true) }
    private var indexURL: URL { root.appendingPathComponent("index.json") }
    private func sessionURL(_ id: UUID) -> URL { sessionsDir.appendingPathComponent("\(id.uuidString).json") }

    // MARK: Public API

    /// Persists a session, then applies FIFO and byte-cap eviction.
    public func save(_ session: ScanSession) throws {
        try FileManager.default.createDirectory(at: sessionsDir, withIntermediateDirectories: true)
        var entries = try loadIndex()
        let replacing = entries.contains { $0.summary.id == session.id }
        let stored = Self.sanitized(session)
        let data = try Self.encoder.encode(stored)

        entries.removeAll { $0.summary.id == session.id }
        entries.append(IndexEntry(summary: stored.summary, bytes: Int64(data.count)))
        entries.sort { $0.summary.startedAt < $1.summary.startedAt }

        var evicted: [IndexEntry] = []
        while entries.count > maxSessions {
            evicted.append(entries.removeFirst())
        }
        while entries.count > 1, try totalBytes(entries) > maxBytes {
            evicted.append(entries.removeFirst())
        }

        // Session file first, then the index. If the index cannot be written, the new session
        // file is removed again so no orphan escapes the byte cap, and the cache keeps the old
        // index. Evicted files are only deleted once the index no longer lists them.
        let url = sessionURL(session.id)
        let keepsNew = entries.contains { $0.summary.id == session.id }
        if keepsNew { try data.write(to: url, options: .atomic) }
        do {
            try writeIndex(entries)
        } catch {
            if keepsNew, !replacing { try? FileManager.default.removeItem(at: url) }
            throw error
        }
        for entry in evicted {
            remove(entry)
        }
    }

    /// Session summaries, newest first.
    public func list() throws -> [SessionSummary] {
        try loadIndex().reversed().map(\.summary)
    }

    public func load(id: UUID) throws -> ScanSession? {
        let url = sessionURL(id)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try Self.decoder.decode(ScanSession.self, from: Data(contentsOf: url))
    }

    /// Case-insensitive file-name substring search. Session files are loaded one at a time.
    public func search(fileName query: String) throws -> [HistorySearchHit] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        var hits: [HistorySearchHit] = []
        for entry in try loadIndex().reversed() {
            guard let session = try? load(id: entry.summary.id) else { continue }
            let matches = session.results.filter { $0.fileName.localizedCaseInsensitiveContains(q) }
            if !matches.isEmpty { hits.append(HistorySearchHit(summary: entry.summary, matches: matches)) }
        }
        return hits
    }

    /// Deletes every stored session and the index.
    public func clearAll() throws {
        if FileManager.default.fileExists(atPath: root.path) {
            for name in ["sessions", "index.json"] {
                let url = root.appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: url.path) {
                    try FileManager.default.removeItem(at: url)
                }
            }
        }
        cache = []
    }

    // MARK: Persistence whitelist

    /// Copies only whitelisted fields; byte evidence is reduced to the leading 16 bytes at offset 0.
    static func sanitized(_ session: ScanSession) -> ScanSession {
        ScanSession(id: session.id, startedAt: session.startedAt, results: session.results.map(sanitized), truncated: session.truncated)
    }

    static func sanitized(_ r: InspectionResult) -> InspectionResult {
        let evidence: [Evidence] = r.evidence.compactMap { item in
            switch item {
            case let .bytes(offset, data, highlight):
                guard offset == 0 else { return nil }
                let head = Array(data.prefix(16))
                let lower = min(highlight.lowerBound, head.count)
                let upper = min(max(highlight.upperBound, lower), head.count)
                return .bytes(offset: 0, data: head, highlight: lower ..< upper)
            case let .zipEntries(names):
                return .zipEntries(Self.distinguishingZipEntries(names))
            case let .cfbStreams(names):
                return .cfbStreams(names.filter { EvidenceExplanation.cfbMarkerStreams.contains($0) })
            case .bmffBrands, .ebmlDocType, .text:
                return item
            }
        }
        return InspectionResult(
            path: r.path, fileName: r.fileName, declaredExtension: r.declaredExtension,
            claimedFormat: r.claimedFormat, actualFormat: r.actualFormat, failure: r.failure,
            verdict: r.verdict, rule: r.rule, reason: r.reason, evidence: evidence,
            fileSize: r.fileSize, systemMIME: r.systemMIME
        )
    }

    /// Archive entry names are file content (they can name private files), so only the
    /// standard names that tell ZIP-based formats apart are kept; `word/...`-style paths are
    /// reduced to their top-level prefix.
    public static func distinguishingZipEntries(_ names: [String]) -> [String] {
        var kept: [String] = []
        for name in names {
            let marker: String? = EvidenceExplanation.zipMarkerNames.contains(name)
                ? name
                : EvidenceExplanation.zipMarkerPrefixes.first { name.hasPrefix($0) }
            if let marker, !kept.contains(marker) { kept.append(marker) }
        }
        return kept
    }

    // MARK: Index

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    private static let decoder = JSONDecoder()

    private func loadIndex() throws -> [IndexEntry] {
        if let cache { return cache }
        let entries: [IndexEntry]
        if let data = try? Data(contentsOf: indexURL),
           let file = try? Self.decoder.decode(IndexFile.self, from: data) {
            entries = file.entries
        } else {
            entries = rebuildIndex()
        }
        cache = entries
        return entries
    }

    /// Recovers the index from session files when it is missing or unreadable.
    private func rebuildIndex() -> [IndexEntry] {
        let files = (try? FileManager.default.contentsOfDirectory(at: sessionsDir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.compactMap { url -> IndexEntry? in
            guard url.pathExtension == "json",
                  let data = try? Data(contentsOf: url),
                  let session = try? Self.decoder.decode(ScanSession.self, from: data) else { return nil }
            return IndexEntry(summary: session.summary, bytes: Int64(data.count))
        }
        .sorted { $0.summary.startedAt < $1.summary.startedAt }
    }

    private func writeIndex(_ entries: [IndexEntry]) throws {
        try Self.encoder.encode(IndexFile(entries: entries)).write(to: indexURL, options: .atomic)
        cache = entries
    }

    private func totalBytes(_ entries: [IndexEntry]) throws -> Int64 {
        let indexBytes = Int64(try Self.encoder.encode(IndexFile(entries: entries)).count)
        return entries.reduce(indexBytes) { $0 + $1.bytes }
    }

    private func remove(_ entry: IndexEntry) {
        try? FileManager.default.removeItem(at: sessionURL(entry.summary.id))
    }
}
