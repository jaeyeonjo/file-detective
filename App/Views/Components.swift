import AppKit
import DetectiveCore
import ScanKit
import SwiftUI

// MARK: Verdict colors

/// Maps ScanKit's UI-agnostic `VerdictColorToken` to the mockup palette.
struct VerdictPalette {
    let dot: Color
    let ink: Color
    let tint: Color
    let row: Color

    init(_ token: VerdictColorToken) {
        switch token {
        case .red:
            dot = Theme.mismatchDot; ink = Theme.mismatchInk; tint = Theme.mismatchTint; row = Theme.mismatchRow
        case .green:
            dot = Theme.matchDot; ink = Theme.matchInk; tint = Theme.matchTint; row = Theme.canvas
        case .gray:
            dot = Theme.unknownDot; ink = Theme.unknownInk; tint = Theme.unknownTint; row = Theme.canvas
        }
    }

    init(_ verdict: Verdict) { self.init(verdict.style.color) }
}

/// Filled circle with ✕ / ✓ / ? (AC-R2: color plus symbol, never color alone).
struct VerdictMark: View {
    let verdict: Verdict
    var size: CGFloat = 26

    var body: some View {
        let style = verdict.style
        Text(style.symbol)
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Circle().fill(VerdictPalette(style.color).dot))
            .accessibilityLabel(style.label)
    }
}

/// Pill with symbol, label and optional count: "✕ 불일치 2".
struct VerdictPill: View {
    let verdict: Verdict
    var count: Int?
    var fontSize: CGFloat = 13

    var body: some View {
        let style = verdict.style
        let palette = VerdictPalette(style.color)
        Text(count.map { "\(style.symbol) \(style.label) \($0)" } ?? "\(style.symbol) \(style.label)")
            .font(.system(size: fontSize, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(palette.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(palette.tint))
    }
}

// MARK: Buttons

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.accent.opacity(configuration.isPressed ? 0.8 : 1))
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var minHeight: CGFloat = 40
    var fullWidth = true
    var ink: Color = Theme.ink
    var border: Color = Theme.controlBorder

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: minHeight >= 40 ? 14 : 13, weight: .semibold))
            .foregroundStyle(ink)
            .padding(.horizontal, 12)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: minHeight)
            .background(
                RoundedRectangle(cornerRadius: minHeight >= 40 ? 10 : 8, style: .continuous)
                    .fill(configuration.isPressed ? Theme.tile : Theme.panel)
            )
            .overlay(
                RoundedRectangle(cornerRadius: minHeight >= 40 ? 10 : 8, style: .continuous)
                    .strokeBorder(border, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: Header bar

/// 52 pt header used by the main and history windows (hidden system title bar).
/// The background drags the window, double-click zooms, like a native title bar.
struct WindowHeader<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 14) {
            content
        }
        .padding(.leading, 84) // clear the traffic lights
        .padding(.trailing, 16)
        .frame(height: 52)
        .frame(maxWidth: .infinity)
        .background(WindowDragArea().background(Theme.toolbar))
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }
}

private struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                window?.performZoom(nil)
            } else {
                window?.performDrag(with: event)
            }
        }
    }

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ nsView: DragView, context: Context) {}
}

// MARK: Formatting

enum Formatting {
    static func abbreviatedPath(_ path: String) -> String {
        (path as NSString).abbreviatingWithTildeInPath
    }

    static func parentPath(of result: InspectionResult) -> String {
        abbreviatedPath((result.path as NSString).deletingLastPathComponent)
    }

    static func declared(_ result: InspectionResult) -> String {
        result.declaredExtension.map { ".\($0)" } ?? "확장자 없음"
    }

    static func declaredUpper(_ result: InspectionResult) -> String {
        result.claimedFormat?.displayName ?? result.declaredExtension?.uppercased() ?? "없음"
    }

    /// Short one-line verdict used in the popover and history search rows.
    static func summaryLine(_ result: InspectionResult) -> String {
        switch result.verdict {
        case .mismatch:
            "\(declared(result)) 표기 → 실제 \(result.actualFormat == .unidentified ? "포맷 미상" : result.actualDisplayName)"
        case .match:
            "\(result.actualDisplayName) 일치"
        case .unknown:
            result.failure != nil ? "읽지 못함 · 판단 불가" : "\(result.actualDisplayName) · 판단 불가"
        }
    }

    static func byteCount(_ size: Int64?) -> String? {
        size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
    }

    static let time: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "HH:mm"
        return f
    }()

    static let dayTitle: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "M월 d일 (E)"
        return f
    }()

    static let fullDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "yyyy년 M월 d일 HH:mm"
        return f
    }()

    static func dayHeading(_ date: Date, calendar: Calendar = .current) -> String {
        let day = dayTitle.string(from: date)
        if calendar.isDateInToday(date) { return "오늘 · \(day)" }
        if calendar.isDateInYesterday(date) { return "어제 · \(day)" }
        return day
    }
}

// MARK: Truncated banner

struct TruncatedBanner: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color(hex: 0xB45309))
            Text("10,000개까지만 검사했습니다")
                .font(.system(size: 13, weight: .semibold))
            Text("폴더를 나눠서 다시 놓으면 나머지도 검사할 수 있습니다.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.inkSecondary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(light: 0xFEF3C7, dark: 0x3A2F12)))
        .accessibilityElement(children: .combine)
    }
}
