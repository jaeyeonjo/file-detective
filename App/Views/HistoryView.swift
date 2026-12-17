import DetectiveCore
import ScanKit
import SwiftUI

/// History window (mockup: History): sessions grouped by day, file-name search,
/// open a session to see its results again, 전체 삭제 with confirmation.
struct HistoryView: View {
    let model: AppModel

    @State private var query = ""
    @State private var hits: [HistorySearchHit] = []
    @State private var isSearching = false
    @State private var opened: OpenedSession?
    @State private var confirmClear = false

    struct OpenedSession: Equatable {
        var session: ScanSession
        var filter: ResultFilter = .all
        var selectedPath: String?
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let opened {
                sessionDetail(opened)
            } else {
                searchBar
                listBody
            }
        }
        .frame(minWidth: 860, minHeight: 520)
        .background(Theme.canvas)
        .ignoresSafeArea(.container, edges: .top)
        .task { await model.loadHistory() }
        .task(id: query) { await runSearch() }
        .confirmationDialog(
            "검사 이력을 모두 삭제할까요?",
            isPresented: $confirmClear,
            titleVisibility: .visible
        ) {
            Button("전체 삭제", role: .destructive) {
                Task {
                    await model.clearHistory()
                    hits = []
                    opened = nil
                }
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("저장된 \(model.historySummaries.count)회의 검사 기록이 지워집니다. 검사한 파일 자체는 그대로 남습니다.")
        }
    }

    // MARK: Header

    private var header: some View {
        WindowHeader {
            if opened != nil {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { opened = nil }
                } label: {
                    Label("이력", systemImage: "chevron.left")
                }
                .buttonStyle(SecondaryButtonStyle(minHeight: 30, fullWidth: false))
                .keyboardShortcut(.cancelAction)
            }
            Text(opened.map { "\(Formatting.fullDate.string(from: $0.session.startedAt)) 검사" } ?? "검사 이력")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.ink)
            if let opened {
                Spacer(minLength: 12)
                FilterChips(
                    selection: Binding(get: { opened.filter }, set: { self.opened?.filter = $0 }),
                    results: opened.session.results
                )
            } else {
                Text("최근 500회까지 보관 · 파일 내용은 저장하지 않음")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.inkTertiary)
                    .lineLimit(1)
                Spacer(minLength: 12)
                Button("전체 삭제") { confirmClear = true }
                    .buttonStyle(SecondaryButtonStyle(minHeight: 30, fullWidth: false, ink: Theme.mismatchInk, border: Theme.deleteBorder))
                    .disabled(model.historySummaries.isEmpty)
            }
        }
    }

    // MARK: Search

    private var searchBar: some View {
        HStack(spacing: 10) {
            Text("검색")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.inkSecondary)
            TextField("파일명으로 찾기", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.panel))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.controlBorder, lineWidth: 1))
                .accessibilityLabel("파일명으로 찾기")
            Text(countText)
                .font(.system(size: 13))
                .monospacedDigit()
                .foregroundStyle(Theme.inkTertiary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var countText: String {
        if trimmedQuery.isEmpty { return "총 \(model.historySummaries.count)회" }
        if isSearching { return "찾는 중…" }
        return "\(hits.reduce(0) { $0 + $1.matches.count })건 일치"
    }

    private func runSearch() async {
        let q = trimmedQuery
        guard !q.isEmpty else {
            hits = []
            isSearching = false
            return
        }
        isSearching = true
        try? await Task.sleep(for: .milliseconds(200)) // debounce keystrokes
        guard !Task.isCancelled else { return }
        let found = await model.searchHistory(q)
        guard !Task.isCancelled else { return }
        hits = found
        isSearching = false
    }

    // MARK: Lists

    @ViewBuilder private var listBody: some View {
        if let error = model.historyError {
            Text(error)
                .font(.system(size: 12))
                .foregroundStyle(Theme.mismatchInk)
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        if trimmedQuery.isEmpty {
            sessionsList
        } else {
            searchResults
        }
    }

    private var sessionsList: some View {
        let groups = DayGroup.make(model.historySummaries, date: \.startedAt)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                ForEach(groups) { group in
                    Section {
                        ForEach(group.items) { summary in
                            Button { open(summary.id, select: nil) } label: { SessionRow(summary: summary) }
                                .buttonStyle(.plain)
                        }
                    } header: {
                        DayHeader(title: group.title)
                    }
                }
            }
        }
        .overlay {
            if model.historySummaries.isEmpty {
                EmptyMessage(symbol: "clock.arrow.circlepath", text: "아직 검사 이력이 없습니다.\n파일을 검사하면 여기에 회차별로 남습니다.")
            }
        }
    }

    private var searchResults: some View {
        let groups = DayGroup.make(hits, date: \.summary.startedAt)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                ForEach(groups) { group in
                    Section {
                        ForEach(group.items, id: \.summary.id) { hit in
                            ForEach(ResultSorting.sorted(hit.matches), id: \.path) { result in
                                Button { open(hit.summary.id, select: result.path) } label: {
                                    HitRow(result: result, time: hit.summary.startedAt)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    } header: {
                        DayHeader(title: group.title)
                    }
                }
            }
        }
        .overlay {
            if hits.isEmpty, !isSearching {
                EmptyMessage(symbol: "magnifyingglass", text: "‘\(trimmedQuery)’이(가) 들어간 파일이 이력에 없습니다.")
            }
        }
    }

    private func open(_ id: UUID, select path: String?) {
        Task {
            guard let session = await model.loadSession(id) else { return }
            let sorted = ResultSorting.sorted(session.results)
            withAnimation(.easeOut(duration: 0.15)) {
                opened = OpenedSession(session: session, selectedPath: path ?? sorted.first?.path)
            }
        }
    }

    // MARK: Session detail

    private func sessionDetail(_ opened: OpenedSession) -> some View {
        ResultsBrowser(
            results: ResultSorting.sorted(opened.session.results),
            filter: Binding(get: { opened.filter }, set: { self.opened?.filter = $0 }),
            selectedPath: Binding(get: { opened.selectedPath }, set: { self.opened?.selectedPath = $0 }),
            onReveal: model.revealInFinder
        ) {
            if opened.session.truncated {
                TruncatedBanner().padding(16)
            }
        }
    }
}

// MARK: Grouping

private struct DayGroup<Item>: Identifiable {
    let id: Date
    let title: String
    let items: [Item]

    /// Items are expected newest first; groups keep that order.
    static func make(_ items: [Item], date: KeyPath<Item, Date>, calendar: Calendar = .current) -> [DayGroup] {
        var groups: [DayGroup] = []
        var currentDay: Date?
        var bucket: [Item] = []
        for item in items {
            let day = calendar.startOfDay(for: item[keyPath: date])
            if day != currentDay, let currentDay, !bucket.isEmpty {
                groups.append(DayGroup(id: currentDay, title: Formatting.dayHeading(currentDay), items: bucket))
                bucket = []
            }
            currentDay = day
            bucket.append(item)
        }
        if let currentDay, !bucket.isEmpty {
            groups.append(DayGroup(id: currentDay, title: Formatting.dayHeading(currentDay), items: bucket))
        }
        return groups
    }
}

// MARK: Rows

private struct DayHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: .bold))
            .tracking(0.5)
            .foregroundStyle(Theme.inkTertiary)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.canvas)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct SessionRow: View {
    let summary: SessionSummary
    @State private var hovering = false

    private var verdict: Verdict {
        if summary.mismatchCount > 0 { return .mismatch }
        if summary.unknownCount > 0, summary.matchCount == 0 { return .unknown }
        return .match
    }

    var body: some View {
        HStack(spacing: 12) {
            VerdictMark(verdict: verdict)
            VStack(alignment: .leading, spacing: 3) {
                Text("파일 \(summary.totalCount)개 검사")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                HStack(spacing: 10) {
                    count(.mismatch, summary.mismatchCount)
                    count(.match, summary.matchCount)
                    count(.unknown, summary.unknownCount)
                    if summary.truncated {
                        Text("10,000개에서 멈춤")
                            .foregroundStyle(Color(hex: 0xB45309))
                    }
                }
                .font(.system(size: 12, design: .monospaced))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(Formatting.time.string(from: summary.startedAt))
                .font(.system(size: 13))
                .monospacedDigit()
                .foregroundStyle(Theme.inkTertiary)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.dropStroke)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 11)
        .background(hovering ? Theme.tile : Theme.canvas)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.rowDivider).frame(height: 1) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(Formatting.time.string(from: summary.startedAt)) 검사, 파일 \(summary.totalCount)개, 불일치 \(summary.mismatchCount), 일치 \(summary.matchCount), 판단 불가 \(summary.unknownCount)"
        )
        .accessibilityAddTraits(.isButton)
    }

    private func count(_ verdict: Verdict, _ value: Int) -> some View {
        let style = verdict.style
        return Text("\(style.symbol) \(style.label) \(value)")
            .foregroundStyle(value == 0 ? Theme.inkTertiary : VerdictPalette(verdict).ink)
    }
}

private struct HitRow: View {
    let result: InspectionResult
    let time: Date
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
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
            Text(detail)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(result.verdict == .mismatch ? Theme.mismatchInk : (result.verdict == .match ? Theme.ink : Theme.inkTertiary))
                .lineLimit(1)
                .frame(width: 180, alignment: .leading)
            Text(Formatting.time.string(from: time))
                .font(.system(size: 13))
                .monospacedDigit()
                .foregroundStyle(Theme.inkTertiary)
                .frame(width: 48, alignment: .trailing)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.dropStroke)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 11)
        .background(hovering ? Theme.tile : (result.verdict == .mismatch ? Theme.mismatchRow : Theme.canvas))
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.rowDivider).frame(height: 1) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(result.verdict.style.label), \(result.fileName), \(detail)")
        .accessibilityAddTraits(.isButton)
    }

    private var detail: String {
        switch result.verdict {
        case .mismatch: "\(Formatting.declaredUpper(result)) → \(result.actualFormat == .unidentified ? "미상" : result.actualDisplayName)"
        case .match: result.actualDisplayName
        case .unknown: "판단 불가"
        }
    }
}

private struct EmptyMessage: View {
    let symbol: String
    let text: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.dropStroke)
            Text(text)
                .font(.system(size: 13))
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .foregroundStyle(Theme.inkTertiary)
        }
        .padding(40)
    }
}
