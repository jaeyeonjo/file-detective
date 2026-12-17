import AppKit
import SwiftUI

/// Palette from the approved mockups (Design canvas: MenuBar / Window / History).
/// Light values are the mockup hex codes; dark values keep the same hue at lower luminance.
enum Theme {
    static let canvas = Color(light: 0xFBFBFC, dark: 0x1C1D21)
    static let toolbar = Color(light: 0xF3F4F6, dark: 0x232429)
    static let panel = Color(light: 0xFFFFFF, dark: 0x202126)
    static let tile = Color(light: 0xF3F4F6, dark: 0x2A2C32)
    static let dropFill = Color(light: 0xF6F7F9, dark: 0x24262B)
    static let dropStroke = Color(light: 0x9AA3B2, dark: 0x6B7385)
    static let hairline = Color(light: 0xE6E8EB, dark: 0x34363D)
    static let rowDivider = Color(light: 0xEEF0F2, dark: 0x2C2E34)
    static let controlBorder = Color(light: 0xD0D4DB, dark: 0x454852)

    static let ink = Color(light: 0x16181D, dark: 0xECEDEF)
    static let inkSecondary = Color(light: 0x4B5260, dark: 0xB4B9C4)
    static let inkTertiary = Color(light: 0x5B6170, dark: 0x9299A6)

    static let accent = Color(light: 0x1E40AF, dark: 0x3B63D8)

    // Verdict tones
    static let mismatchDot = Color(light: 0xB91C1C, dark: 0xDC2626)
    static let mismatchInk = Color(light: 0x991B1B, dark: 0xF87171)
    static let mismatchTint = Color(light: 0xFDE8E8, dark: 0x3A1E20)
    static let mismatchRow = Color(light: 0xFFF5F5, dark: 0x2A1D1F)
    static let mismatchRowSelected = Color(light: 0xFDE8E8, dark: 0x3F2124)
    static let mismatchLabel = Color(light: 0x7F1D1D, dark: 0xFCA5A5)
    static let deleteBorder = Color(light: 0xF1B5B5, dark: 0x7F2D2D)

    static let matchDot = Color(light: 0x15803D, dark: 0x16A34A)
    static let matchInk = Color(light: 0x166534, dark: 0x4ADE80)
    static let matchTint = Color(light: 0xE3F4E8, dark: 0x1C3324)

    static let unknownDot = Color(light: 0x6B7280, dark: 0x7C8391)
    static let unknownInk = Color(light: 0x4B5260, dark: 0xB4B9C4)
    static let unknownTint = Color(light: 0xECEEF1, dark: 0x2D3037)

    static let selectedRow = Color(light: 0xEEF2FF, dark: 0x252B40)

    // Hex evidence block (dark in both modes, as in the mockup)
    static let hexBackground = Color(hex: 0x111827)
    static let hexInk = Color(hex: 0x9CA3AF)
    static let hexHighlight = Color(hex: 0xFBBF24)
    static let hexOffset = Color(hex: 0x4B5563)

    static let mono = Font.system(size: 13, weight: .medium, design: .monospaced)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// Appearance-aware color resolved by AppKit at draw time.
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
