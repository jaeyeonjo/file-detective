import AppKit
import SwiftUI

/// Scene identifiers and a bridge that lets AppKit code (status item, popover, Dock reopen)
/// open SwiftUI windows. The `OpenWindowAction` is captured from the first scene that appears.
@MainActor
final class WindowRouter {
    enum Scene: String {
        case main
        case history
    }

    private var openWindowAction: OpenWindowAction?

    var canOpenWindows: Bool { openWindowAction != nil }

    func install(_ action: OpenWindowAction) {
        if openWindowAction == nil { openWindowAction = action }
    }

    func open(_ scene: Scene) {
        NSApp.activate(ignoringOtherApps: true)
        openWindowAction?(id: scene.rawValue)
    }
}

private struct WindowRouterInstaller: ViewModifier {
    let router: WindowRouter
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onAppear { router.install(openWindow) }
    }
}

extension View {
    func installsWindowRouter(_ router: WindowRouter) -> some View {
        modifier(WindowRouterInstaller(router: router))
    }
}
