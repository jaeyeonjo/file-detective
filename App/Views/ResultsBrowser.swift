import DetectiveCore
import SwiftUI

/// Results list (mismatch first) + detail panel. Used by the main window and by history sessions.
struct ResultsBrowser<Top: View>: View {
    /// Already sorted with `ResultSorting`.
    let results: [InspectionResult]
    @Binding var filter: ResultFilter
    @Binding var selectedPath: String?
    let onReveal: (InspectionResult) -> Void
    @ViewBuilder var top: Top

    @FocusState private var listFocused: Bool

    private var visible: [InspectionResult] {
        results.filter { filter.includes($0.verdict) }
    }

    private var selected: InspectionResult? {
        guard let selectedPath else { return nil }
        return results.first { $0.path == selectedPath }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                top
                ResultTableHeader()
                list
            }
            .frame(minWidth: 520, maxWidth: .infinity)
            .background(Theme.canvas)

            Rectangle().fill(Theme.hairline).frame(width: 1)

            DetailPanel(result: selected, onReveal: onReveal)
                .animation(.easeOut(duration: 0.12), value: selectedPath)
        }
    }

    private var list: some View {
        let rows = visible
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows, id: \.path) { result in
                        ResultRow(result: result, isSelected: result.path == selectedPath)
                            .id(result.path)
                            .onTapGesture {
                                selectedPath = result.path
                                listFocused = true
                            }
                    }
                }
            }
            .overlay {
                if rows.isEmpty {
                    Text(results.isEmpty ? "검사한 파일이 없습니다" : "이 조건에 맞는 파일이 없습니다")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.inkTertiary)
                }
            }
            .focusable()
            .focusEffectDisabled()
            .focused($listFocused)
            .onKeyPress(.downArrow) { move(1, in: rows, proxy: proxy) }
            .onKeyPress(.upArrow) { move(-1, in: rows, proxy: proxy) }
            .onKeyPress(.return) {
                guard let selected else { return .ignored }
                onReveal(selected)
                return .handled
            }
            .onChange(of: filter) {
                if let selectedPath, rows.contains(where: { $0.path == selectedPath }) { return }
                selectedPath = rows.first?.path
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("검사 결과 목록")
        }
    }

    private func move(_ delta: Int, in rows: [InspectionResult], proxy: ScrollViewProxy) -> KeyPress.Result {
        guard !rows.isEmpty else { return .ignored }
        let current = rows.firstIndex { $0.path == selectedPath } ?? (delta > 0 ? -1 : rows.count)
        let next = min(max(current + delta, 0), rows.count - 1)
        selectedPath = rows[next].path
        proxy.scrollTo(rows[next].path)
        return .handled
    }
}
