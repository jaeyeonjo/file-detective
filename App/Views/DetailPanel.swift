import DetectiveCore
import SwiftUI

/// Right-hand panel: verdict, 표기 vs 실제 tiles, 사유, evidence, 경로, Finder에서 보기.
struct DetailPanel: View {
    let result: InspectionResult?
    let onReveal: (InspectionResult) -> Void

    var body: some View {
        Group {
            if let result {
                ScrollView {
                    content(result)
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    Button("Finder에서 보기") { onReveal(result) }
                        .buttonStyle(SecondaryButtonStyle(minHeight: 44))
                        .disabled(!FileManager.default.fileExists(atPath: result.path))
                        .help(FileManager.default.fileExists(atPath: result.path) ? result.path : "파일이 더 이상 이 위치에 없습니다")
                        .padding(20)
                        .background(Theme.panel)
                }
                .id(result.path)
                .transition(.opacity)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(Theme.dropStroke)
                    Text("파일을 고르면 판단 근거를 보여 줍니다")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.inkTertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 340)
        .frame(maxHeight: .infinity)
        .background(Theme.panel)
    }

    private func content(_ result: InspectionResult) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                VerdictPill(verdict: result.verdict, fontSize: 12)
                Text(result.fileName)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Text(Formatting.parentPath(of: result))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.inkTertiary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                FormatTile(label: "표기 확장자", value: Formatting.declaredUpper(result), tone: .neutral)
                FormatTile(
                    label: "실제 포맷",
                    value: result.actualFormat == .unidentified ? "미상" : result.actualDisplayName,
                    tone: result.verdict == .mismatch ? .alert : .neutral
                )
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("판정 사유")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.ink)
                Text(result.reason)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.inkSecondary)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                metaLine(result)
            }

            EvidenceView(result: result)
        }
    }

    private func metaLine(_ result: InspectionResult) -> some View {
        var parts = ["규칙 \(result.rule.rawValue)"]
        if let size = Formatting.byteCount(result.fileSize) { parts.append(size) }
        if let mime = result.systemMIME { parts.append("시스템 판정 \(mime)") }
        return Text(parts.joined(separator: "  ·  "))
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(Theme.inkTertiary)
            .textSelection(.enabled)
    }
}

private struct FormatTile: View {
    enum Tone { case neutral, alert }

    let label: String
    let value: String
    let tone: Tone

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(tone == .alert ? Theme.mismatchLabel : Theme.inkTertiary)
            Text(value)
                .font(.system(size: value.count > 10 ? 14 : 18, weight: .bold, design: .monospaced))
                .foregroundStyle(tone == .alert ? Theme.mismatchInk : Theme.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(tone == .alert ? Theme.mismatchTint : Theme.tile)
        )
        .accessibilityElement(children: .combine)
    }
}
