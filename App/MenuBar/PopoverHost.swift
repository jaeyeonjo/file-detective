import AppKit
import SwiftUI

/// NSPopover hosting the SwiftUI `MenuBarPopover` (AC-U8). Opening it clears the red dot.
@MainActor
final class PopoverHost: NSObject, NSPopoverDelegate {
    private let popover = NSPopover()
    var onVisibilityChange: ((Bool) -> Void)?

    init(model: AppModel, router: WindowRouter) {
        super.init()
        let root = MenuBarPopover(model: model, router: router) { [weak self] in
            self?.close()
        }
        let controller = NSHostingController(rootView: root)
        controller.sizingOptions = .preferredContentSize
        popover.contentViewController = controller
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    var isShown: Bool { popover.isShown }

    func toggle(relativeTo button: NSStatusBarButton) {
        if popover.isShown {
            close()
        } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func close() {
        popover.performClose(nil)
    }

    func popoverDidShow(_ notification: Notification) {
        onVisibilityChange?(true)
    }

    func popoverDidClose(_ notification: Notification) {
        onVisibilityChange?(false)
    }
}
