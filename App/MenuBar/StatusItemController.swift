import AppKit
import Observation

/// Owns the menu bar item: icon state (default / alert / dragging), the drop overlay and the popover.
@MainActor
final class StatusItemController {
    enum IconState: Equatable {
        case normal
        case alert
    }

    private let statusItem: NSStatusItem
    private let dropView: StatusDropView
    private let popover: PopoverHost
    private let model: AppModel

    private lazy var normalImage: NSImage? = {
        let image = NSImage(named: "MenuBarIcon")
        image?.isTemplate = true
        image?.accessibilityDescription = "File Detective"
        return image
    }()

    private lazy var alertImage: NSImage = Self.makeAlertImage()

    init(model: AppModel, router: WindowRouter) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        popover = PopoverHost(model: model, router: router)
        dropView = StatusDropView(frame: .zero)

        guard let button = statusItem.button else { return }
        button.image = normalImage
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(buttonPressed(_:))
        button.setAccessibilityLabel("File Detective")
        button.setAccessibilityHelp("클릭하면 최근 검사 결과를 보여 줍니다. 파일이나 폴더를 놓으면 검사합니다.")

        dropView.frame = button.bounds
        button.addSubview(dropView)

        dropView.onClick = { [weak self] in self?.togglePopover() }
        dropView.onDragStateChange = { [weak self] dragging in
            self?.statusItem.button?.highlight(dragging || (self?.popover.isShown ?? false))
        }
        dropView.onDrop = { [weak self] urls in
            self?.model.scan(urls)
        }
        popover.onVisibilityChange = { [weak self] shown in
            guard let self else { return }
            self.statusItem.button?.highlight(shown)
            self.model.popoverVisibilityChanged(shown)
        }

        observeAlert()
    }

    @objc private func buttonPressed(_ sender: Any?) {
        togglePopover()
    }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        popover.toggle(relativeTo: button)
    }

    /// Re-arms itself after each change (Observation tracking fires once per registration).
    private func observeAlert() {
        let hasAlert = withObservationTracking {
            model.hasUnseenMismatch
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeAlert() }
        }
        apply(hasAlert ? .alert : .normal)
    }

    private func apply(_ state: IconState) {
        guard let button = statusItem.button else { return }
        switch state {
        case .normal:
            button.image = normalImage
            button.setAccessibilityValue(nil)
        case .alert:
            button.image = alertImage
            button.setAccessibilityValue("불일치 파일 있음")
        }
    }

    /// Template silhouette tinted with the bar's label color, plus a red dot drawn in code
    /// (Design/icon/README.md: centre (15.14, 3.27) pt, radius 2.70 pt in a flipped 18 pt image).
    private static func makeAlertImage() -> NSImage {
        let base = NSImage(named: "MenuBarIconAlert")
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
            if let base {
                NSColor.labelColor.set()
                rect.fill()
                base.draw(
                    in: rect, from: .zero, operation: .destinationIn, fraction: 1,
                    respectFlipped: true, hints: nil
                )
            }
            NSColor.systemRed.setFill()
            NSBezierPath(ovalIn: NSRect(x: 15.14 - 2.70, y: 3.27 - 2.70, width: 5.40, height: 5.40)).fill()
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = "File Detective, 불일치 있음"
        return image
    }
}
