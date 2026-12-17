import DetectiveCore
import SwiftUI

/// 전체 / 불일치 / 일치 / 판단 불가 segmented chips with counts (mockup: Window header).
struct FilterChips: View {
    @Binding var selection: ResultFilter
    let results: [InspectionResult]

    var body: some View {
        HStack(spacing: 6) {
            ForEach([ResultFilter.all, .mismatch, .match, .unknown]) { filter in
                chip(filter)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("결과 필터")
    }

    private func count(_ filter: ResultFilter) -> Int {
        guard let verdict = filter.verdict else { return results.count }
        return results.count { $0.verdict == verdict }
    }

    private func title(_ filter: ResultFilter) -> String {
        guard let verdict = filter.verdict else { return "전체 \(count(filter))" }
        let style = verdict.style
        return "\(style.symbol) \(style.label) \(count(filter))"
    }

    private func chip(_ filter: ResultFilter) -> some View {
        let isSelected = selection == filter
        let ink: Color = filter.verdict.map { VerdictPalette($0).ink } ?? Theme.ink
        return Button {
            withAnimation(.easeOut(duration: 0.15)) { selection = filter }
        } label: {
            Text(title(filter))
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(isSelected ? Color.white : ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isSelected ? Theme.accent : Theme.panel)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(isSelected ? Color.clear : Theme.controlBorder, lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
