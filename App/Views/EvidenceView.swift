import DetectiveCore
import ScanKit
import SwiftUI

/// Evidence for one result: hex dump of the leading bytes with the matched signature highlighted,
/// plus container facts (ZIP entries, CFB streams, BMFF brands, EBML DocType, text encoding).
struct EvidenceView: View {
    let result: InspectionResult

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(result.evidence.enumerated()), id: \.offset) { _, item in
                section(for: item)
            }
        }
    }

    @ViewBuilder private func section(for item: Evidence) -> some View {
        switch item {
        case let .bytes(offset, data, highlight):
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(offset == 0 ? "판단 근거 · 앞부분 \(data.count)바이트" : "판단 근거 · 오프셋 \(offset)")
                if data.isEmpty {
                    Text("읽은 바이트가 없습니다")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.inkTertiary)
                } else {
                    HexDump(offset: offset, bytes: data, highlight: highlight)
                    if offset == 0, case let note = EvidenceExplanation.sentences(for: result), !note.isEmpty {
                        Text(note.joined(separator: " "))
                            .font(.system(size: 13))
                            .lineSpacing(3)
                            .foregroundStyle(Theme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

        case let .zipEntries(names):
            NameList(title: "ZIP 엔트리", names: names)

        case let .cfbStreams(names):
            NameList(title: "CFB 스트림", names: names)

        case let .bmffBrands(major, compatible, handler):
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("ISO BMFF 정보")
                FactGrid(rows: [
                    ("major brand", major),
                    ("compatible", compatible.isEmpty ? "없음" : compatible.joined(separator: ", ")),
                    ("handler", handler ?? "없음"),
                ])
            }

        case let .ebmlDocType(docType):
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("EBML 정보")
                FactGrid(rows: [("DocType", docType)])
            }

        case let .text(encoding):
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("텍스트 판별")
                FactGrid(rows: [("인코딩", encoding)])
            }
        }
    }
}

private struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Theme.ink)
    }
}

/// 8 bytes per line: hex on the left, printable ASCII on the right; highlight in amber.
struct HexDump: View {
    let offset: Int
    let bytes: [UInt8]
    let highlight: Range<Int>

    private let perLine = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(stride(from: 0, to: bytes.count, by: perLine)), id: \.self) { start in
                let end = min(start + perLine, bytes.count)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    hexLine(start ..< end)
                        .lineLimit(1)
                        .fixedSize()
                    Spacer(minLength: 0)
                    asciiLine(start ..< end)
                        .lineLimit(1)
                        .fixedSize()
                }
                .help(String(format: "오프셋 0x%04X", offset + start))
            }
        }
        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
        .minimumScaleFactor(0.8)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.hexBackground))
        .textSelection(.enabled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("앞부분 바이트")
        .accessibilityValue(bytes.map { String(format: "%02X", $0) }.joined(separator: " "))
    }

    private func isHighlighted(_ index: Int) -> Bool { highlight.contains(index) }

    private func hexLine(_ range: Range<Int>) -> Text {
        var text = Text("")
        for i in range {
            let separator = i == range.lowerBound ? "" : " "
            let byte = Text(String(format: "%02X", bytes[i]))
            text = text + Text(separator) + (isHighlighted(i)
                ? byte.foregroundColor(Theme.hexHighlight).bold()
                : byte.foregroundColor(Theme.hexInk))
        }
        // Pad short last lines so the ASCII column stays aligned.
        let missing = perLine - range.count
        if missing > 0 { text = text + Text(String(repeating: "   ", count: missing)) }
        return text
    }

    private func asciiLine(_ range: Range<Int>) -> Text {
        var text = Text("")
        for i in range {
            let b = bytes[i]
            let char = (0x20 ..< 0x7F).contains(b) ? String(UnicodeScalar(b)) : "·"
            text = text + (isHighlighted(i)
                ? Text(char).foregroundColor(Theme.hexHighlight)
                : Text(char).foregroundColor(Theme.hexOffset))
        }
        return text
    }
}

private struct NameList: View {
    let title: String
    let names: [String]
    private let shown = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("\(title) \(names.count)개")
            VStack(alignment: .leading, spacing: 3) {
                ForEach(names.prefix(shown), id: \.self) { name in
                    Text(name)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if names.count > shown {
                    Text("외 \(names.count - shown)개")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.inkTertiary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.tile))
            .textSelection(.enabled)
        }
    }
}

private struct FactGrid: View {
    let rows: [(String, String)]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    Text(row.0)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.inkTertiary)
                    Text(row.1)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.ink)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.tile))
    }
}
