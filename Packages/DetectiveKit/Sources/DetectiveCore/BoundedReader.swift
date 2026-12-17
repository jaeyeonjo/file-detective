import Foundation

/// Random-access reader with a per-file budget on bytes actually read (plan §3.1).
/// Seeking is free; only returned bytes count. Bytes inside the cached head
/// (see `loadHead`) are served from memory and are not counted again.
///
/// Not Sendable: open one per task (plan §4, Swift 6 concurrency).
public final class BoundedReader {
    public enum ReadError: Error, Equatable {
        case budgetExceeded
        case io(Int32)
    }

    public static let defaultBudget = 1 << 20

    public let size: Int
    public let budget: Int
    /// Total bytes read from the underlying source so far.
    public private(set) var bytesRead: Int = 0

    private let source: Source
    private var head: [UInt8] = []

    private enum Source {
        case file(Int32)
        case memory([UInt8])
    }

    /// Opens `url` read-only. Throws `.io(errno)` when the file cannot be opened.
    public init(url: URL, budget: Int = BoundedReader.defaultBudget) throws(ReadError) {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { throw .io(errno) }
        var st = stat()
        guard fstat(fd, &st) == 0 else {
            let err = errno
            close(fd)
            throw .io(err)
        }
        self.source = .file(fd)
        self.size = Int(st.st_size)
        self.budget = budget
    }

    /// In-memory source, used by tests with synthetic bytes.
    public init(bytes: [UInt8], budget: Int = BoundedReader.defaultBudget) {
        self.source = .memory(bytes)
        self.size = bytes.count
        self.budget = budget
    }

    deinit {
        if case let .file(fd) = source { close(fd) }
    }

    public var remainingBudget: Int { budget - bytesRead }

    /// Reads and caches the first `count` bytes (clamped to file size).
    @discardableResult
    public func loadHead(_ count: Int) throws(ReadError) -> [UInt8] {
        let wanted = min(count, size)
        if head.count >= wanted { return Array(head.prefix(wanted)) }
        head = try rawRead(at: 0, count: wanted)
        return head
    }

    /// Reads up to `count` bytes at `offset`; fewer at end of file, empty past it.
    public func read(at offset: Int, count: Int) throws(ReadError) -> [UInt8] {
        guard offset >= 0, count > 0, offset < size else { return [] }
        let clamped = min(count, size - offset)
        if offset + clamped <= head.count {
            return Array(head[offset ..< offset + clamped])
        }
        return try rawRead(at: offset, count: clamped)
    }

    private func rawRead(at offset: Int, count: Int) throws(ReadError) -> [UInt8] {
        guard count > 0 else { return [] }
        guard count <= remainingBudget else { throw .budgetExceeded }
        switch source {
        case let .memory(bytes):
            bytesRead += count
            return Array(bytes[offset ..< offset + count])
        case let .file(fd):
            var buffer = [UInt8](repeating: 0, count: count)
            var filled = 0
            while filled < count {
                let n = buffer.withUnsafeMutableBytes { raw in
                    pread(fd, raw.baseAddress! + filled, count - filled, off_t(offset + filled))
                }
                if n < 0 {
                    if errno == EINTR { continue }
                    throw .io(errno)
                }
                if n == 0 { break }
                filled += n
            }
            bytesRead += filled
            if filled < count { buffer.removeLast(count - filled) }
            return buffer
        }
    }
}
