import DetectiveCore
import ScanKit
import SwiftUI

/// Popover under the status item (mockup: MenuBar): summary chips, latest results
/// mismatch first, drop zone, 메인 창 열기 / 검사 이력 buttons.
struct MenuBarPopover: View {
    let model: AppModel
    let router: WindowRouter
    let dismiss: () -> Void

    private let maxRows = 6

    var body: some View {
        VStack(spacing: 0) {
            header
            rows
            footer
        }
        .frame(width: 400)
        .background(Theme.canvas)
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                if let session = model.session {
                    Text(Formatting.time.string(from: session.startedAt))
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(Theme.inkTertiary)
                }
            }
            if let session = model.session, !model.isScanning {
                HStack(spacing: 8) {
                    VerdictPill(verdict: .mismatch, count: session.mismatchCount)
                    VerdictPill(verdict: .match, count: session.matchCount)
                    VerdictPill(verdict: .unknown, count: session.unknownCount)
                }
            }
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
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    private var title: String {
        if model.isScanning { return "검사하는 중" }
        guard let session = model.session else { return "아직 검사한 파일이 없습니다" }
        return "방금 검사한 파일 \(session.totalCount)개"
    }

    // MARK: Rows

    @ViewBuilder private var rows: some View {
        let results = model.sortedResults
        if !results.isEmpty, !model.isScanning {
            VStack(spacing: 0) {
                ForEach(results.prefix(maxRows), id: \.path) { result in
                    Button {
                        model.selectedPath = result.path
                        model.filter = .all
                        dismiss()
                        router.open(.main)
                    } label: {
                        PopoverRow(result: result)
                    }
                    .buttonStyle(.plain)
                }
                if results.count > maxRows {
                    Button {
                        dismiss()
                        router.open(.main)
                    } label: {
                        Text("나머지 \(results.count - maxRows)개는 메인 창에서 보기")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .bottom) { Rectangle().fill(Theme.rowDivider).frame(height: 1) }
                }
            }
            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 12) {
            DropZone(size: .compact, isScanning: model.isScanning) { urls in
                model.scan(urls)
            }
            HStack(spacing: 8) {
                Button("메인 창 열기") {
                    dismiss()
                    router.open(.main)
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                Button("검사 이력") {
                    dismiss()
                    router.open(.history)
                }
                .buttonStyle(SecondaryButtonStyle(minHeight: 40))
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Theme.toolbar)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }
}

private struct PopoverRow: View {
    let result: InspectionResult
    @State private var hovering = false

    var body: some View {
        let palette = VerdictPalette(result.verdict)
        HStack(spacing: 12) {
            VerdictMark(verdict: result.verdict)
            VStack(alignment: .leading, spacing: 2) {
                Text(result.fileName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(Formatting.summaryLine(result))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.dropStroke)
                .opacity(hovering ? 1 : 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(hovering ? (result.verdict == .mismatch ? Theme.mismatchRowSelected : Theme.tile) : palette.row)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.rowDivider).frame(height: 1) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(result.verdict.style.label), \(result.fileName), \(Formatting.summaryLine(result))")
        .accessibilityHint("메인 창에서 자세히 봅니다")
    }
}
