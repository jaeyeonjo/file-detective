import DetectiveCore
import Foundation

/// Progress of a running scan. `total` is known once the walk finishes.
public struct ScanProgress: Sendable, Hashable {
    public var done: Int
    public var total: Int

    public init(done: Int, total: Int) {
        self.done = done
        self.total = total
    }
}

/// A started scan: observe `progress`, then await `session()`.
public struct ScanJob: Sendable {
    /// Emits (0, total) after the walk, then one value per finished file; finishes at (total, total).
    public let progress: AsyncStream<ScanProgress>
    let task: Task<ScanSession, Never>

    public func session() async -> ScanSession { await task.value }

    /// Stops scheduling new files; in-flight inspections finish and `session()` returns the
    /// partial result. Callers must not persist a cancelled session (the app drops it).
    public func cancel() { task.cancel() }

    public var isCancelled: Bool { task.isCancelled }
}

/// Walks the dropped URLs and inspects files with at most `maxConcurrent` tasks (plan §4).
public struct ScanRunner: Sendable {
    public typealias Inspect = @Sendable (URL) async -> InspectionResult

    public let walker: FolderWalker
    public let maxConcurrent: Int
    private let inspect: Inspect

    public init(detector: Detector = Detector(), walker: FolderWalker = FolderWalker(), maxConcurrent: Int = 4) {
        self.init(walker: walker, maxConcurrent: maxConcurrent) { await detector.detect(url: $0) }
    }

    /// Test seam: any per-file inspection function.
    public init(walker: FolderWalker = FolderWalker(), maxConcurrent: Int = 4, inspect: @escaping Inspect) {
        self.walker = walker
        self.maxConcurrent = max(1, maxConcurrent)
        self.inspect = inspect
    }

    /// Starts a scan in a background task.
    public func start(_ urls: [URL]) -> ScanJob {
        let (stream, continuation) = AsyncStream.makeStream(of: ScanProgress.self, bufferingPolicy: .unbounded)
        let task = Task.detached(priority: .userInitiated) { [self] in
            let session = await run(urls) { continuation.yield($0) }
            continuation.finish()
            return session
        }
        return ScanJob(progress: stream, task: task)
    }

    /// Runs a scan to completion. Results keep walk order. Cancellation is cooperative: the walk
    /// stops, no new file is started, and the files that already finished are returned.
    public func run(_ urls: [URL], onProgress: (@Sendable (ScanProgress) -> Void)? = nil) async -> ScanSession {
        let startedAt = Date()
        let walk = walker.expand(urls)
        let files = walk.files
        let total = files.count
        onProgress?(ScanProgress(done: 0, total: total))

        var slots = [InspectionResult?](repeating: nil, count: total)
        await withTaskGroup(of: (Int, InspectionResult).self) { group in
            var next = 0
            var done = 0
            let inspect = self.inspect
            while next < min(maxConcurrent, total), !Task.isCancelled {
                let i = next
                group.addTask { (i, await inspect(files[i])) }
                next += 1
            }
            while let (i, result) = await group.next() {
                slots[i] = result
                done += 1
                onProgress?(ScanProgress(done: done, total: total))
                if next < total, !Task.isCancelled {
                    let j = next
                    group.addTask { (j, await inspect(files[j])) }
                    next += 1
                }
            }
        }
        return ScanSession(startedAt: startedAt, results: slots.compactMap { $0 }, truncated: walk.truncated)
    }
}
