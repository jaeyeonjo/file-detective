import AppKit

/// Transparent overlay on the status item button that accepts file and folder drops (AC-U7).
///
/// AppKit picks the drag destination by hit-testing, so this view must stay hittable while a
/// drag is over it. Ordinary clicks are not passed to the button's own tracking loop; they are
/// forwarded to `onClick` so the controller can toggle the popover exactly as a button press would.
final class StatusDropView: NSView {
    var onDragStateChange: ((Bool) -> Void)?
    var onDrop: (([URL]) -> Void)?
    var onClick: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
        autoresizingMask = [.width, .height]
        // VoiceOver should land on the status button underneath, which carries the label and action.
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: Clicks

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func rightMouseDown(with event: NSEvent) {
        onClick?()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Dragging destination

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard !Self.fileURLs(from: sender).isEmpty else { return [] }
        onDragStateChange?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        Self.fileURLs(from: sender).isEmpty ? [] : .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        onDragStateChange?(false)
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        onDragStateChange?(false)
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        !Self.fileURLs(from: sender).isEmpty
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let urls = Self.fileURLs(from: sender)
        onDragStateChange?(false)
        guard !urls.isEmpty else { return false }
        onDrop?(urls)
        return true
    }

    private static func fileURLs(from info: any NSDraggingInfo) -> [URL] {
        let objects = info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        )
        return (objects as? [URL]) ?? []
    }
}
