import SwiftUI

/// Dashed drop target for files and folders. Folders are scanned recursively by ScanKit.
struct DropZone: View {
    enum Size {
        /// Strip above the results list (mockup: Window).
        case strip
        /// Fills the empty main window before the first scan.
        case hero
        /// Popover footer (mockup: MenuBar).
        case compact
    }

    let size: Size
    let isScanning: Bool
    let onDrop: ([URL]) -> Void
    var onChoose: (() -> Void)?

    @State private var isTargeted = false

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: size == .hero ? .infinity : nil)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isTargeted ? Theme.accent.opacity(0.08) : (size == .compact ? Color.clear : Theme.dropFill))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isTargeted ? Theme.accent : Theme.dropStroke,
                        style: StrokeStyle(lineWidth: isTargeted ? 2 : 1.5, dash: isTargeted ? [] : [6, 4])
                    )
            )
            .scaleEffect(isTargeted ? 1.01 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isTargeted)
            .dropDestination(for: URL.self) { urls, _ in
                let files = urls.filter(\.isFileURL)
                guard !files.isEmpty else { return false }
                onDrop(files)
                return true
            } isTargeted: { isTargeted = $0 }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("파일 놓는 곳")
    }

    @ViewBuilder private var content: some View {
        switch size {
        case .strip:
            HStack(spacing: 10) {
                arrow(20)
                Text(isTargeted ? "놓으면 바로 검사합니다" : "파일이나 폴더를 여기에 놓으세요 · 하위 폴더까지 검사")
                    .font(.system(size: 14))
                    .foregroundStyle(isTargeted ? Theme.accent : Theme.inkSecondary)
                if let onChoose {
                    Button("파일 선택…", action: onChoose)
                        .buttonStyle(SecondaryButtonStyle(minHeight: 28, fullWidth: false))
                        .disabled(isScanning)
                }
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 16)

        case .hero:
            VStack(spacing: 14) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 112, height: 112)
                    .accessibilityHidden(true)
                Text(isTargeted ? "놓으면 바로 검사합니다" : "파일이나 폴더를 여기에 놓으세요")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(isTargeted ? Theme.accent : Theme.ink)
                Text("확장자와 실제 내용이 다른 파일을 찾아냅니다. 폴더는 하위 폴더까지 검사합니다.\n메뉴 막대의 여우 아이콘에 놓아도 됩니다.")
                    .font(.system(size: 13))
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .foregroundStyle(Theme.inkSecondary)
                if let onChoose {
                    Button("파일 선택…", action: onChoose)
                        .buttonStyle(SecondaryButtonStyle(minHeight: 32, fullWidth: false))
                        .help("파일 열기 (⌘O)")
                        .padding(.top, 4)
                }
            }
            .padding(32)

        case .compact:
            Text(isTargeted ? "놓으면 바로 검사합니다" : "여기나 메뉴 막대 아이콘에 파일을 놓으세요")
                .font(.system(size: 13))
                .foregroundStyle(isTargeted ? Theme.accent : Theme.inkSecondary)
                .frame(maxWidth: .infinity)
                .padding(14)
        }
    }

    private func arrow(_ size: CGFloat) -> some View {
        Image(systemName: "arrow.down.to.line")
            .font(.system(size: size * 0.8, weight: .medium))
            .foregroundStyle(isTargeted ? Theme.accent : Theme.inkSecondary)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
