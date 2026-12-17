import Foundation

/// Inspects files and produces verdicts. Stateless and Sendable; safe to share across tasks.
public struct Detector: Sendable {
    public let oracle: any FileOracle
    public let readBudget: Int

    public init(oracle: any FileOracle = SystemFileOracle(), readBudget: Int = BoundedReader.defaultBudget) {
        self.oracle = oracle
        self.readBudget = readBudget
    }

    /// Inspects one file. Never throws; failures become V0 "unknown" results.
    public func detect(url: URL) async -> InspectionResult {
        let fileName = url.lastPathComponent
        let ext = Self.declaredExtension(of: url)
        let resolved = url.resolvingSymlinksInPath()

        let values = try? resolved.resourceValues(forKeys: [
            .isRegularFileKey, .fileSizeKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey,
        ])
        let fileSize = values?.fileSize.map(Int64.init)

        func failed(_ failure: InspectionFailure, head: [UInt8] = []) -> InspectionResult {
            makeResult(
                path: url.path, fileName: fileName, ext: ext,
                classification: .init(format: nil, failure: failure, evidence: [Self.leadingEvidence(head, highlight: 0 ..< 0)]),
                fileSize: fileSize, systemMIME: nil
            )
        }

        if let values {
            if values.isRegularFile == false { return failed(.notRegularFile) }
            if let status = values.ubiquitousItemDownloadingStatus, status != .current {
                return failed(.notDownloaded)
            }
        }

        let reader: BoundedReader
        do {
            reader = try BoundedReader(url: resolved, budget: readBudget)
        } catch {
            return failed(.readError)
        }
        let classification = Classifier.classify(reader)

        var decision = decideVerdict(actual: classification.format, failure: classification.failure, ext: ext)
        var systemMIME: String?
        if decision.needsSecondOpinion, let claimed = decision.claimed {
            systemMIME = await oracle.mimeType(for: resolved)
            if let mime = systemMIME, claimed.mimeTypes.contains(mime) {
                decision.verdict = .unknown
                decision.rule = .secondOpinion
                decision.reason = "엔진·시스템 판정 불일치 (엔진: \(classification.format?.displayName ?? "미상"), 시스템: \(mime))"
            }
        }
        return InspectionResult(
            path: url.path, fileName: fileName, declaredExtension: ext,
            claimedFormat: decision.claimed, actualFormat: classification.format, failure: classification.failure,
            verdict: decision.verdict, rule: decision.rule, reason: decision.reason,
            evidence: classification.evidence, fileSize: fileSize ?? Int64(reader.size), systemMIME: systemMIME
        )
    }

    /// Inspects in-memory bytes as if they were a file named `fileName`. No second opinion.
    public func detect(bytes: [UInt8], fileName: String) -> InspectionResult {
        let reader = BoundedReader(bytes: bytes, budget: readBudget)
        let ext = Self.declaredExtension(of: URL(fileURLWithPath: fileName))
        return makeResult(
            path: fileName, fileName: fileName, ext: ext,
            classification: Classifier.classify(reader), fileSize: Int64(bytes.count), systemMIME: nil
        )
    }

    private func makeResult(
        path: String, fileName: String, ext: String?, classification: Classification,
        fileSize: Int64?, systemMIME: String?
    ) -> InspectionResult {
        let decision = decideVerdict(actual: classification.format, failure: classification.failure, ext: ext)
        return InspectionResult(
            path: path, fileName: fileName, declaredExtension: ext,
            claimedFormat: decision.claimed, actualFormat: classification.format, failure: classification.failure,
            verdict: decision.verdict, rule: decision.rule, reason: decision.reason,
            evidence: classification.evidence, fileSize: fileSize, systemMIME: systemMIME
        )
    }

    /// Lowercased extension without the dot; nil when absent.
    /// Surrounding whitespace is trimmed ("invoice.pdf " → "pdf"), a common disguise.
    public static func declaredExtension(of url: URL) -> String? {
        // URL.pathExtension is empty for "a.pdf ", so trim the name before splitting.
        let name = url.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        let ext = (name as NSString).pathExtension.lowercased()
        return ext.isEmpty ? nil : ext
    }

    static func leadingEvidence(_ head: [UInt8], highlight: Range<Int>) -> Evidence {
        let data = Array(head.prefix(16))
        let lower = min(highlight.lowerBound, data.count)
        let upper = min(max(highlight.upperBound, lower), data.count)
        return .bytes(offset: 0, data: data, highlight: lower ..< upper)
    }
}
