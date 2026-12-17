import AppKit
import DetectiveCore
import Observation
import ScanKit

/// Shared app state: the current scan, its progress, the red-dot flag and the history index.
@MainActor
@Observable
final class AppModel {
    // Current scan
    private(set) var session: ScanSession?
    private(set) var sortedResults: [InspectionResult] = []
    private(set) var progress: ScanProgress?
    private(set) var isScanning = false
    var filter: ResultFilter = .all
    var selectedPath: String?

    /// Set after a scan with at least one mismatch while the popover is closed; cleared when it opens.
    private(set) var hasUnseenMismatch = false
    /// Shown instead of a silent empty result, e.g. when only hidden folders or links were dropped.
    private(set) var scanNotice: String?
    @ObservationIgnored private var isPopoverShown = false

    // History
    private(set) var historySummaries: [SessionSummary] = []
    private(set) var historyError: String?

    @ObservationIgnored private let runner = ScanRunner()
    @ObservationIgnored let history = HistoryStore()
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var currentJob: ScanJob?

    var visibleResults: [InspectionResult] {
        sortedResults.filter { filter.includes($0.verdict) }
    }

    var selectedResult: InspectionResult? {
        guard let selectedPath else { return nil }
        return sortedResults.first { $0.path == selectedPath }
    }

    // MARK: Scanning

    func scan(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        // A new drop replaces the running scan: stop its workers and drop its partial result
        // (a cancelled scan is never saved to history).
        currentJob?.cancel()
        scanTask?.cancel()
        let job = runner.start(urls)
        currentJob = job
        isScanning = true
        scanNotice = nil
        progress = ScanProgress(done: 0, total: 0)

        scanTask = Task { [weak self] in
            var lastPublished = 0
            for await step in job.progress {
                // Throttle UI updates for very large folders; always publish the first and last.
                let stride = max(1, step.total / 200)
                if step.done == 0 || step.done == step.total || step.done - lastPublished >= stride {
                    lastPublished = step.done
                    self?.progress = step
                }
            }
            let session = await job.session()
            guard !Task.isCancelled, !job.isCancelled else { return }
            // Sorting 10,000 results takes long enough to stall the UI; do it off the main actor.
            let sorted = await Task.detached(priority: .userInitiated) { ResultSorting.sorted(session.results) }.value
            guard !Task.isCancelled else { return }
            self?.finish(session, sorted: sorted)
        }
    }

    func chooseAndScan() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "검사"
        panel.message = "검사할 파일이나 폴더를 고르세요. 폴더는 하위 폴더까지 검사합니다."
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        scan(panel.urls)
    }

    private func finish(_ session: ScanSession, sorted: [InspectionResult]) {
        currentJob = nil
        self.session = session
        sortedResults = sorted
        isScanning = false
        progress = nil
        filter = .all
        selectedPath = sortedResults.first?.path
        // The user is already looking at this scan when the popover is open.
        if session.mismatchCount > 0, !isPopoverShown { hasUnseenMismatch = true }
        guard !session.results.isEmpty else {
            scanNotice = "검사할 일반 파일이 없습니다"
            return
        }
        Task { await persist(session) }
    }

    /// Called by the status item when the popover opens or closes. Opening clears the red dot.
    func popoverVisibilityChanged(_ shown: Bool) {
        isPopoverShown = shown
        if shown { hasUnseenMismatch = false }
    }

    func revealInFinder(_ result: InspectionResult) {
        NSWorkspace.shared.activateFileViewerSelecting([result.url])
    }

    // MARK: History

    func loadHistory() async {
        do {
            historySummaries = try await history.list()
            historyError = nil
        } catch {
            historyError = "이력을 불러오지 못했습니다: \(error.localizedDescription)"
        }
    }

    private func persist(_ session: ScanSession) async {
        do {
            try await history.save(session)
            historyError = nil
        } catch {
            historyError = "이력을 저장하지 못했습니다: \(error.localizedDescription)"
        }
        await loadHistory()
    }

    func loadSession(_ id: UUID) async -> ScanSession? {
        try? await history.load(id: id)
    }

    func searchHistory(_ query: String) async -> [HistorySearchHit] {
        (try? await history.search(fileName: query)) ?? []
    }

    func clearHistory() async {
        do {
            try await history.clearAll()
            historyError = nil
        } catch {
            historyError = "이력을 삭제하지 못했습니다: \(error.localizedDescription)"
        }
        await loadHistory()
    }
}

/// Filter chips (전체 / 불일치 / 판단 불가 / 일치).
enum ResultFilter: Hashable, CaseIterable, Identifiable {
    case all
    case mismatch
    case unknown
    case match

    var id: Self { self }

    var verdict: Verdict? {
        switch self {
        case .all: nil
        case .mismatch: .mismatch
        case .unknown: .unknown
        case .match: .match
        }
    }

    func includes(_ verdict: Verdict) -> Bool {
        self.verdict.map { $0 == verdict } ?? true
    }
}
