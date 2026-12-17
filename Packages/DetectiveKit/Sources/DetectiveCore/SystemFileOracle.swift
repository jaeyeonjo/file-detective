import Foundation

/// Second opinion on a file's type (plan §3.1). Injected so tests stay deterministic.
public protocol FileOracle: Sendable {
    /// MIME type for the file, or nil for "no opinion" (failure, timeout, unsupported).
    func mimeType(for url: URL) async -> String?
}

/// Always returns "no opinion". Used by corpus and verdict tests.
public struct NoOpinionOracle: FileOracle {
    public init() {}
    public func mimeType(for url: URL) async -> String? { nil }
}

/// Runs `/usr/bin/file -b --mime-type <path>` with a timeout.
public struct SystemFileOracle: FileOracle {
    public let executable: String
    public let timeout: Duration

    public init(executable: String = "/usr/bin/file", timeout: Duration = .milliseconds(300)) {
        self.executable = executable
        self.timeout = timeout
    }

    public func mimeType(for url: URL) async -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["-b", "--mime-type", "--", url.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        let finished = AsyncStream<Void>.makeStream()
        process.terminationHandler = { _ in
            finished.continuation.yield()
            finished.continuation.finish()
        }
        do {
            try process.run()
        } catch {
            return nil
        }

        let timeout = self.timeout
        let completed = await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                // The stream also ends without an element when the task is cancelled.
                for await _ in finished.stream { return true }
                return false
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
        // Timeout or cancellation: never read terminationStatus of a running process (it raises).
        guard completed, !process.isRunning else {
            if process.isRunning {
                process.terminate()
                // Give SIGTERM up to 100 ms, then force-kill so no child outlives the call.
                for _ in 0 ..< 20 where process.isRunning { usleep(5000) }
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
            return nil
        }
        guard process.terminationStatus == 0 else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let mime = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return mime.isEmpty ? nil : mime
    }
}
