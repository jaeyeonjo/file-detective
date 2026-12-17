import AppKit

/// App lifecycle (plan §4): stays alive in the menu bar after the last window closes,
/// reopens the main window on a Dock click, and owns the status item.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    let router = WindowRouter()
    private var statusItemController: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItemController = StatusItemController(model: model, router: router)
        Task { await model.loadHistory() }
    }

    /// Files or folders dropped on the Dock icon or sent with `open -a FileDetective <paths>`.
    func application(_ application: NSApplication, open urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty else { return }
        model.scan(files)
        router.open(.main)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !flag else { return true }
        if router.canOpenWindows {
            router.open(.main)
            return false
        }
        // Let SwiftUI restore its primary scene when the bridge is not ready yet.
        return true
    }
}
