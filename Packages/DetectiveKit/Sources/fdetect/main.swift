import DetectiveCore
import Foundation

// fdetect <paths> [--json] [--relative-to DIR] [--no-time]
// Directories are walked recursively (hidden files, symlinks and package contents skipped).
// Output is sorted by reported path so it is deterministic.

struct Options {
    var paths: [String] = []
    var json = false
    var relativeTo: String?
    var showTime = true
}

func usage() -> Never {
    FileHandle.standardError.write(Data("usage: fdetect <paths...> [--json] [--relative-to DIR] [--no-time]\n".utf8))
    exit(2)
}

func parseOptions(_ args: [String]) -> Options {
    var options = Options()
    var i = 0
    while i < args.count {
        switch args[i] {
        case "--json": options.json = true
        case "--no-time": options.showTime = false
        case "--relative-to":
            i += 1
            guard i < args.count else { usage() }
            options.relativeTo = args[i]
        case "-h", "--help": usage()
        default:
            if args[i].hasPrefix("--") { usage() }
            options.paths.append(args[i])
        }
        i += 1
    }
    if options.paths.isEmpty { usage() }
    return options
}

func collectFiles(_ paths: [String]) -> [URL] {
    var files: [URL] = []
    let fm = FileManager.default
    for path in paths {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            FileHandle.standardError.write(Data("fdetect: no such file: \(path)\n".utf8))
            continue
        }
        guard isDirectory.boolValue else {
            files.append(url)
            continue
        }
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey]
        guard let walker = fm.enumerator(
            at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { continue }
        for case let child as URL in walker {
            let values = try? child.resourceValues(forKeys: Set(keys))
            if values?.isSymbolicLink == true { continue }
            if values?.isRegularFile == true { files.append(child.standardizedFileURL) }
        }
    }
    return files
}

func displayPath(_ url: URL, relativeTo base: String?) -> String {
    guard let base else { return url.path }
    let basePath = URL(fileURLWithPath: base).standardizedFileURL.resolvingSymlinksInPath().path
    let path = url.resolvingSymlinksInPath().path
    let prefix = basePath.hasSuffix("/") ? basePath : basePath + "/"
    return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : url.path
}

struct Row: Encodable {
    var path: String
    var declaredExtension: String?
    var actualFormat: String?
    var verdict: String
    var rule: String
    var reason: String
    var elapsedMs: Double?
}

let options = parseOptions(Array(CommandLine.arguments.dropFirst()))
let detector = Detector()
var rows: [Row] = []
for url in collectFiles(options.paths) {
    let clock = ContinuousClock()
    let started = clock.now
    let result = await detector.detect(url: url)
    let elapsed = clock.now - started
    let ms = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
    rows.append(Row(
        path: displayPath(url, relativeTo: options.relativeTo),
        declaredExtension: result.declaredExtension,
        actualFormat: result.actualFormat?.rawValue ?? result.failure?.rawValue,
        verdict: result.verdict.rawValue,
        rule: result.rule.rawValue,
        reason: result.reason,
        elapsedMs: options.showTime ? (ms * 1000).rounded() / 1000 : nil
    ))
}
rows.sort { $0.path < $1.path }

if options.json {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let data = try encoder.encode(rows)
    FileHandle.standardOutput.write(data)
    FileHandle.standardOutput.write(Data("\n".utf8))
} else {
    for row in rows {
        var line = "\(row.verdict.uppercased().padding(toLength: 8, withPad: " ", startingAt: 0)) "
            + "\(row.path)  [.\(row.declaredExtension ?? "") → \(row.actualFormat ?? "?")]  \(row.reason) (\(row.rule))"
        if let ms = row.elapsedMs { line += String(format: "  %.1fms", ms) }
        print(line)
    }
}
