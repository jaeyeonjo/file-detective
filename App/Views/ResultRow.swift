import DetectiveCore
import SwiftUI

/// Column widths shared by the header and rows (mockup grid: 36 / 1fr / 90 / 110).
enum ResultColumns {
    static let mark: CGFloat = 26
    static let declared: CGFloat = 96
    static let actual: CGFloat = 150
    static let spacing: CGFloat = 12
    static let horizontalPadding: CGFloat = 20
}

struct ResultTableHeader: View {
    var body: some View {
        HStack(spacing: ResultColumns.spacing) {
            Color.clear.frame(width: ResultColumns.mark, height: 1)
            Text("파일").frame(maxWidth: .infinity, alignment: .leading)
            Text("표기").frame(width: ResultColumns.declared, alignment: .leading)
            Text("실제 포맷").frame(width: ResultColumns.actual, alignment: .leading)
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(Theme.inkTertiary)
        .padding(.horizontal, ResultColumns.horizontalPadding)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .accessibilityHidden(true)
    }
}

/// One file: ✕/✓/? mark, name, folder, declared extension, actual format.
struct ResultRow: View {
    let result: InspectionResult
    let isSelected: Bool

    var body: some View {
        let palette = VerdictPalette(result.verdict)
        HStack(spacing: ResultColumns.spacing) {
            VerdictMark(verdict: result.verdict)
            VStack(alignment: .leading, spacing: 2) {
                Text(result.fileName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(Formatting.parentPath(of: result))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.inkTertiary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(Formatting.declared(result))
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .frame(width: ResultColumns.declared, alignment: .leading)
            Text(actualText)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(actualColor(palette))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: ResultColumns.actual, alignment: .leading)
        }
        .padding(.horizontal, ResultColumns.horizontalPadding)
        .padding(.vertical, 11)
        .background(background(palette))
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle().fill(result.verdict == .mismatch ? Theme.mismatchDot : Theme.accent).frame(width: 3)
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.rowDivider).frame(height: 1) }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var actualText: String {
        switch result.verdict {
        case .unknown where result.failure != nil: "판단 불가"
        case .unknown: result.actualDisplayName
        default: result.actualFormat == .unidentified ? "포맷 미상" : result.actualDisplayName
        }
    }

    private func actualColor(_ palette: VerdictPalette) -> Color {
        switch result.verdict {
        case .mismatch: palette.ink
        case .match: Theme.ink
        case .unknown: Theme.inkTertiary
        }
    }

    private func background(_ palette: VerdictPalette) -> Color {
        if isSelected {
            return result.verdict == .mismatch ? Theme.mismatchRowSelected : Theme.selectedRow
        }
        return palette.row
    }

    private var accessibilityText: String {
        "\(result.verdict.style.label), \(result.fileName), 표기 \(Formatting.declared(result)), 실제 \(actualText)"
    }
}
