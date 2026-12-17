import ScanKit
import SwiftUI

/// Main window (mockup: Window): header with filter chips, drop zone, results, detail panel.
struct MainWindowView: View {
    @Bindable var model: AppModel
    let router: WindowRouter

    var body: some View {
        VStack(spacing: 0) {
            WindowHeader {
                Text("File Detective")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.ink)
                if let session = model.session {
                    Text("\(Formatting.time.string(from: session.startedAt)) 검사")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.inkTertiary)
                }
                Spacer(minLength: 12)
                if model.session != nil {
                    FilterChips(selection: $model.filter, results: model.sortedResults)
                }
                Button("검사 이력") { router.open(.history) }
                    .buttonStyle(SecondaryButtonStyle(minHeight: 30, fullWidth: false))
                    .help("검사 이력 (⌘Y)")
            }

            if model.session == nil && !model.isScanning {
                DropZone(size: .hero, isScanning: false, onDrop: { model.scan($0) }, onChoose: model.chooseAndScan)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.canvas)
            } else {
                ResultsBrowser(
                    results: model.sortedResults,
                    filter: $model.filter,
                    selectedPath: $model.selectedPath,
                    onReveal: model.revealInFinder
                ) {
                    VStack(spacing: 10) {
                        DropZone(size: .strip, isScanning: model.isScanning, onDrop: { model.scan($0) }, onChoose: model.chooseAndScan)
                        if let progress = model.progress {
                            ScanProgressBar(progress: progress)
                        }
                        if model.session?.truncated == true, !model.isScanning {
                            TruncatedBanner()
                        }
                        if let notice = model.scanNotice, !model.isScanning {
                            Text(notice)
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.inkSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if let error = model.historyError {
                            Text(error)
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.mismatchInk)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .frame(minWidth: 900, minHeight: 560)
        .background(Theme.canvas)
        .ignoresSafeArea(.container, edges: .top)
        .animation(.easeOut(duration: 0.2), value: model.isScanning)
    }
}

struct ScanProgressBar: View {
    let progress: ScanProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(progress.total == 0 ? "파일 목록을 만드는 중…" : "검사 중 \(progress.done) / \(progress.total)")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkSecondary)
                Spacer()
            }
            if progress.total == 0 {
                ProgressView().progressViewStyle(.linear)
            } else {
                ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                    .progressViewStyle(.linear)
            }
        }
        .tint(Theme.accent)
        .accessibilityElement(children: .combine)
    }
}
