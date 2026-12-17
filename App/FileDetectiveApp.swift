import SwiftUI

@main
struct FileDetectiveApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Single-instance main window: the status item and Dock reopen always bring back this one.
        Window("File Detective", id: WindowRouter.Scene.main.rawValue) {
            MainWindowView(model: appDelegate.model, router: appDelegate.router)
                .installsWindowRouter(appDelegate.router)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1080, height: 700)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("파일 열기…") { appDelegate.model.chooseAndScan() }
                    .keyboardShortcut("o")
            }
            CommandGroup(after: .windowArrangement) {
                Button("검사 결과") { appDelegate.router.open(.main) }
                    .keyboardShortcut("1")
                Button("검사 이력") { appDelegate.router.open(.history) }
                    .keyboardShortcut("y")
            }
        }

        Window("검사 이력", id: WindowRouter.Scene.history.rawValue) {
            HistoryView(model: appDelegate.model)
                .installsWindowRouter(appDelegate.router)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 980, height: 700)
        .windowResizability(.contentMinSize)
    }
}
